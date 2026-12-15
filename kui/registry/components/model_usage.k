// ModelUsage — AI provider usage breakdown with stacked model segments, metric switching,
// floating model breakdown tooltip, and dynamic task share filtering.
// 1:1 source-level, layout, motion, and interaction pure-K port of upstream KUI:
//   - registry/src/components/model_usage.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_model_usage;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.brand_mark;
import primitives.pro_icons;
import components.pro_chrome;

const MAX_METRICS: i64 = 3;
const MAX_COMPANIES: i64 = 12;
const MAX_MODELS_PER_COMPANY: i64 = 8;
const MAX_TASKS_PER_MODEL: i64 = 8;
const MAX_TASK_KINDS: i64 = 8;
const MAX_EVENTS: i64 = 16;

let TASK_SEARCH_SVG: const u8[:] = "<path d=\"M17 17l4 4M19 11a8 8 0 1 0-16 0 8 8 0 0 0 16 0Z\" stroke=\"currentColor\" stroke-width=\"1.85\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
let TASK_ANALYZE_SVG: const u8[:] = "<path d=\"M3 3v15a3 3 0 0 0 3 3h15M8 16v-4M12.5 16V8M17 16v-6\" stroke=\"currentColor\" stroke-width=\"1.85\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
let TASK_CODE_SVG: const u8[:] = "<path d=\"M7.5 7.5 3 12l4.5 4.5M16.5 7.5 21 12l-4.5 4.5M14 4l-4 16\" stroke=\"currentColor\" stroke-width=\"1.85\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
let TASK_TEST_SVG: const u8[:] = "<path d=\"M9 3h6M10 3v6.5L4.6 18.4A1.7 1.7 0 0 0 6 21h12a1.7 1.7 0 0 0 1.4-2.6L14 9.5V3M7 15h10\" stroke=\"currentColor\" stroke-width=\"1.85\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:model_usage:slot0",  "demo:model_usage:slot1",
    "demo:model_usage:slot2",  "demo:model_usage:slot3",
    "demo:model_usage:slot4",  "demo:model_usage:slot5",
    "demo:model_usage:slot6",  "demo:model_usage:slot7",
    "demo:model_usage:slot8",  "demo:model_usage:slot9",
    "demo:model_usage:slot10", "demo:model_usage:slot11",
    "demo:model_usage:slot12", "demo:model_usage:slot13",
    "demo:model_usage:slot14", "demo:model_usage:slot15",
];

// --- ElementId Helpers ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn loading_eid(base: u64) -> u64 { eid_key(base, "loading") }
fn head_title_eid(base: u64) -> u64 { eid_key(base, "head-title") }
fn grand_tot_eid(base: u64) -> u64 { eid_key(base, "grand-tot") }
fn chg_pct_eid(base: u64) -> u64 { eid_key(base, "chg-pct") }
fn mtabs_eid(base: u64) -> u64 { eid_key(base, "mtabs") }
fn mtab_eid(base: u64, metric: UsageMetric) -> u64 { eid_key(base, str("mtab-", metric.key())) }
fn plot_eid(base: u64) -> u64 { eid_key(base, "plot") }
fn col_eid(base: u64, comp_id: const u8[:]) -> u64 { eid_key(base, str("col-", comp_id)) }
fn ctop_eid(base: u64, comp_id: const u8[:]) -> u64 { eid_key(base, str("ctop-", comp_id)) }
fn seg_eid(base: u64, ci: i64, model_id: const u8[:]) -> u64 { eid_key(base, str("seg-", ci, "-", model_id)) }
fn tip_comp_eid(base: u64) -> u64 { eid_key(base, "tip-comp") }
fn tip_tot_eid(base: u64) -> u64 { eid_key(base, "tip-tot") }
fn tasks_head_eid(base: u64) -> u64 { eid_key(base, "tasks-head") }
fn tbar_eid(base: u64, task_id: const u8[:]) -> u64 { eid_key(base, str("tbar-", task_id)) }
fn tpct_eid(base: u64, task_id: const u8[:]) -> u64 { eid_key(base, str("tpct-", task_id)) }

// --- UTF-8 Buffer & String Helpers ---

fn utf8_clip(src: const u8[:], cap: i64) -> i64 {
    var n = min(src.len, cap);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 {
        n -= 1;
    }
    n
}

fn buf32(src: const u8[:]) -> u8[..32] {
    var out: u8[..32] = [];
    let n = utf8_clip(src, 32);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf48(src: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    let n = utf8_clip(src, 48);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf64(src: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    let n = utf8_clip(src, 64);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn bytes_eq(lhs: const u8[:], rhs: const u8[:]) -> bool {
    if lhs.len != rhs.len { return false; }
    var idx: i64 = 0;
    while idx < lhs.len {
        if lhs[idx] != rhs[idx] { return false; }
        idx += 1;
    }
    true
}

fn is_ascii_ws(ch: u8) -> bool {
    ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n'
}

fn trim_lower_48(src: const u8[:]) -> u8[..48] {
    var lo: i64 = 0;
    while lo < src.len && is_ascii_ws(src[lo]) { lo += 1; }
    var hi: i64 = src.len;
    while hi > lo && is_ascii_ws(src[hi - 1]) { hi -= 1; }
    let trimmed = src[lo..hi];
    var out: u8[..48] = [];
    let n = utf8_clip(trimmed, 48);
    var idx: i64 = 0;
    while idx < n {
        var b = trimmed[idx];
        if b >= 'A' && b <= 'Z' { b += 32; }
        out.push(b);
        idx += 1;
    }
    out
}

fn starts_with(hay: const u8[:], prefix: const u8[:]) -> bool {
    if prefix.len > hay.len { return false; }
    var idx: i64 = 0;
    while idx < prefix.len {
        if hay[idx] != prefix[idx] { return false; }
        idx += 1;
    }
    true
}

fn clampf(val: f32, lo: f32, hi: f32) -> f32 {
    if val < lo { lo } else if val > hi { hi } else { val }
}

// --- Public Data Model (1:1 Rust Parity) ---

// Selectable usage unit in the top switcher of `ModelUsage`.
enum UsageMetric {
    Tokens,
    Cost,
    Requests,
}

fn key(metric: UsageMetric) -> const u8[:] {
    match metric {
        Tokens => "tokens",
        Cost => "cost",
        Requests => "requests",
    }
}

fn label(metric: UsageMetric, ui: const kui_ui::Ui&) -> const u8[:] {
    match metric {
        Tokens => kui::tr(ui, "Tokens", "Token"),
        Cost => kui::tr(ui, "Cost", "费用"),
        Requests => kui::tr(ui, "Requests", "请求数"),
    }
}

// Measured usage tuple across tokens, dollar cost, and request count.
struct UsageAmounts {
    tokens: f64 = 0.0,
    cost: f64 = 0.0,
    requests: f64 = 0.0,
}

fn usage_amounts_new(tokens: f64, cost: f64, requests: f64) -> UsageAmounts {
    UsageAmounts { tokens: tokens, cost: cost, requests: requests }
}

fn get(amounts: UsageAmounts, metric: UsageMetric) -> f64 {
    let raw: f64 = match metric {
        Tokens => amounts.tokens,
        Cost => amounts.cost,
        Requests => amounts.requests,
    };
    if is_finite(raw) && raw > 0.0 { raw } else { 0.0 }
}

// Per-task usage entry attached to a `UsageModel`.
struct UsageTaskEntry {
    kind: u8[..32] = [],
    amounts: UsageAmounts = UsageAmounts {},
}

// Single model segment inside a `UsageCompany` stacked column.
struct UsageModel {
    id: u8[..48] = [],
    name: u8[..64] = [],
    usage: UsageAmounts = UsageAmounts {},
    tasks: UsageTaskEntry[..MAX_TASKS_PER_MODEL] = [],
}

fn usage_model_new(id: const u8[:], name: const u8[:], usage: UsageAmounts) -> UsageModel {
    UsageModel {
        id: buf48(id),
        name: buf64(name),
        usage: usage,
        tasks: [],
    }
}

fn with_task(model: UsageModel, kind: const u8[:], amounts: UsageAmounts) -> UsageModel {
    var out = model;
    let key_b = buf32(kind);
    var idx: i64 = 0;
    while idx < out.tasks.len {
        if bytes_eq(out.tasks[idx].kind, key_b) {
            out.tasks[idx].amounts = amounts;
            return out;
        }
        idx += 1;
    }
    if out.tasks.len < MAX_TASKS_PER_MODEL {
        out.tasks.push(UsageTaskEntry { kind: key_b, amounts: amounts });
    }
    out
}

fn model_task_amount(model: const UsageModel&, kind: const u8[:], metric: UsageMetric) -> f64 {
    var idx: i64 = 0;
    while idx < model.tasks.len {
        if bytes_eq(model.tasks[idx].kind, kind) {
            return model.tasks[idx].amounts.get(metric);
        }
        idx += 1;
    }
    0.0
}

// One AI provider stacked bar in `ModelUsage`.
struct UsageCompany {
    id: u8[..48] = [],
    name: u8[..64] = [],
    brand: u8[..48] = [],
    has_brand: bool = false,
    color: kgpui::Hsla = kgpui::Hsla { .. },
    has_color: bool = false,
    models: UsageModel[..MAX_MODELS_PER_COMPANY] = [],
}

fn usage_company_new(id: const u8[:], name: const u8[:]) -> UsageCompany {
    UsageCompany {
        id: buf48(id),
        name: buf64(name),
        brand: [],
        has_brand: false,
        color: kgpui::Hsla { .. },
        has_color: false,
        models: [],
    }
}

fn with_brand(comp: UsageCompany, brand: const u8[:]) -> UsageCompany {
    var out = comp;
    out.brand = buf48(brand);
    out.has_brand = out.brand.len > 0;
    out
}

fn with_color(comp: UsageCompany, color: kgpui::Hsla) -> UsageCompany {
    var out = comp;
    out.color = color;
    out.has_color = true;
    out
}

fn with_models(comp: UsageCompany, models: const UsageModel[:]) -> UsageCompany {
    var out = comp;
    out.models = [];
    var idx: i64 = 0;
    while idx < models.len && out.models.len < MAX_MODELS_PER_COMPANY {
        out.models.push(models[idx]);
        idx += 1;
    }
    out
}

fn add_model(comp: UsageCompany, model: UsageModel) -> UsageCompany {
    var out = comp;
    if out.models.len < MAX_MODELS_PER_COMPANY {
        out.models.push(model);
    }
    out
}

fn total(comp: const UsageCompany&, metric: UsageMetric) -> f64 {
    var sum: f64 = 0.0;
    var idx: i64 = 0;
    while idx < comp.models.len {
        sum += comp.models[idx].usage.get(metric);
        idx += 1;
    }
    sum
}

// Task category definition in the bottom breakdown of `ModelUsage`.
struct UsageTaskKind {
    id: u8[..32] = [],
    label: u8[..48] = [],
    color: kgpui::Hsla = kgpui::Hsla { .. },
}

fn usage_task_kind_new(id: const u8[:], label_str: const u8[:], color: kgpui::Hsla) -> UsageTaskKind {
    UsageTaskKind {
        id: buf32(id),
        label: buf48(label_str),
        color: color,
    }
}

// Computed task share row returned by `task_shares`.
struct TaskShare {
    id: u8[..32] = [],
    raw: f64 = 0.0,
    pct: u32 = 0,
}

// Typed interaction events emitted by `ModelUsage`.
enum ModelUsageEvent {
    MetricChanged { metric: UsageMetric },
    HoverCompanyChanged { company_id: u8[..48], has_company: bool },
}

// --- Number Formatting & Scale Math (1:1 Rust Parity) ---

fn format_fixed_f64(value: f64, decimals: i64) -> u8[..32] {
    var out: u8[..32] = [];
    let safe: f64 = if is_finite(value) { value } else { 0.0 };
    let dec = max(0, min(6, decimals));
    var scale: i64 = 1;
    var di: i64 = 0;
    while di < dec {
        scale *= 10;
        di += 1;
    }
    let neg = safe < 0.0;
    let av = if neg { -safe } else { safe };
    let scaled: i64 = floor(av * scale + 0.5) as i64;
    let whole: i64 = scaled / scale;
    let frac: i64 = scaled % scale;
    if neg && scaled > 0 {
        out.push('-');
    }
    var rev: u8[..24] = [];
    if whole == 0 {
        rev.push('0');
    } else {
        var tmp = whole;
        while tmp > 0 {
            rev.push(('0' + (tmp % 10)) as u8);
            tmp /= 10;
        }
    }
    var ri = rev.len - 1;
    while ri >= 0 {
        out.push(rev[ri]);
        ri -= 1;
    }
    if dec > 0 {
        out.push('.');
        var fdigits: u8[..8] = [];
        var ftmp = frac;
        var fi: i64 = 0;
        while fi < dec {
            fdigits.push(('0' + (ftmp % 10)) as u8);
            ftmp /= 10;
            fi += 1;
        }
        var fj = dec - 1;
        while fj >= 0 {
            out.push(fdigits[fj]);
            fj -= 1;
        }
    }
    out
}

fn trim_decimal_zeros(src: const u8[:]) -> u8[..32] {
    var has_dot = false;
    var idx: i64 = 0;
    while idx < src.len {
        if src[idx] == '.' { has_dot = true; break; }
        idx += 1;
    }
    var hi = src.len;
    if has_dot {
        while hi > 0 && src[hi - 1] == '0' { hi -= 1; }
        if hi > 0 && src[hi - 1] == '.' { hi -= 1; }
    }
    buf32(src[0..hi])
}

// Format a usage figure concisely for any scale (`9.76M`, `$68.40`, `3.91k`, `$0`).
fn format_usage_short(value: f64, metric: UsageMetric) -> u8[..32] {
    let v: f64 = if is_finite(value) && value > 0.0 { value } else { 0.0 };
    let prefix: const u8[:] = if metric == UsageMetric.Cost { "$" } else { "" };
    if v == 0.0 {
        if metric == UsageMetric.Cost { return buf32("$0"); }
        return buf32("0");
    }
    if v >= 1000000000000.0 {
        let num = format_fixed_f64(v / 1000000000000.0, 2);
        return buf32(str(prefix, num, "T"));
    }
    if v >= 1000000000.0 {
        let num = format_fixed_f64(v / 1000000000.0, 2);
        return buf32(str(prefix, num, "B"));
    }
    if v >= 1000000.0 {
        let m = v / 1000000.0;
        let frac = abs(m - floor(m));
        if frac < 0.01 {
            let num = format_fixed_f64(m, 0);
            return buf32(str(prefix, num, "M"));
        }
        let num = format_fixed_f64(m, 2);
        return buf32(str(prefix, num, "M"));
    }
    if v >= 1000.0 {
        let k = v / 1000.0;
        let frac = abs(k - floor(k));
        if frac < 0.05 || k >= 100.0 {
            let num = format_fixed_f64(k, 0);
            return buf32(str(prefix, num, "k"));
        }
        let raw_k = format_fixed_f64(k, 2);
        let trimmed = trim_decimal_zeros(raw_k);
        return buf32(str(prefix, trimmed, "k"));
    }
    if metric == UsageMetric.Cost {
        let frac = abs(v - floor(v));
        if frac < 0.005 {
            let num = format_fixed_f64(v, 0);
            return buf32(str("$", num));
        }
        let num = format_fixed_f64(v, 2);
        return buf32(str("$", num));
    }
    format_fixed_f64(v, 0)
}

fn format_compact_unit(n: f64, prefix: const u8[:], unit: const u8[:]) -> u8[..32] {
    let dec: i64 = if n >= 100.0 { 0 } else if n >= 10.0 { 1 } else { 2 };
    let raw = format_fixed_f64(n, dec);
    let trimmed = trim_decimal_zeros(raw);
    buf32(str(prefix, trimmed, unit))
}

fn format_compact_clean(value: f64, metric: UsageMetric) -> u8[..32] {
    let v: f64 = if is_finite(value) && value > 0.0 { value } else { 0.0 };
    let prefix: const u8[:] = if metric == UsageMetric.Cost { "$" } else { "" };
    if v == 0.0 {
        return buf32(str(prefix, "0"));
    }
    if v >= 1000000000000.0 {
        return format_compact_unit(v / 1000000000000.0, prefix, "T");
    }
    if v >= 1000000000.0 {
        return format_compact_unit(v / 1000000000.0, prefix, "B");
    }
    if v >= 1000000.0 {
        return format_compact_unit(v / 1000000.0, prefix, "M");
    }
    if v >= 1000.0 {
        return format_compact_unit(v / 1000.0, prefix, "k");
    }
    if metric == UsageMetric.Cost {
        let num = format_fixed_f64(v, 2);
        return buf32(str("$", num));
    }
    format_fixed_f64(v, 0)
}

fn default_company_color(id: const u8[:], index: i64) -> kgpui::Hsla {
    let low = trim_lower_48(id);
    if low == "anthropic" || low == "claude" { return kui_ui::rgb(0xf04438); }
    if low == "openai" || low == "gpt" { return kui_ui::rgb(0xe8b000); }
    if low == "google" || low == "gemini" { return kui_ui::rgb(0x5fc88a); }
    if low == "deepseek" || low == "xai" || low == "grok" { return kui_ui::rgb(0x0190fe); }
    if low == "mistral" { return kui_ui::rgb(0xf28a2e); }
    let slot = ((index % 5) + 5) % 5;
    if slot == 0 { return kui_ui::rgb(0xf04438); }
    if slot == 1 { return kui_ui::rgb(0xe8b000); }
    if slot == 2 { return kui_ui::rgb(0x5fc88a); }
    if slot == 3 { return kui_ui::rgb(0x0190fe); }
    kui_ui::rgb(0xa651f0)
}

fn nice_company_ceiling(max_val: f64) -> f64 {
    if !is_finite(max_val) || max_val <= 0.0 {
        return 100.0;
    }
    let exp = pow(10.0, floor(log10(max_val)));
    let norm = max_val / exp;
    let step: f64 = if norm <= 1.2 {
        1.2
    } else if norm <= 2.0 {
        2.0
    } else if norm <= 2.5 {
        2.5
    } else if norm <= 4.0 {
        4.0
    } else if norm <= 5.0 {
        5.0
    } else if norm <= 8.0 {
        8.0
    } else {
        10.0
    };
    step * exp
}

struct RollingSpec {
    val: f64 = 0.0,
    decimals: i64 = 0,
    prefix: const u8[:] = "",
    suffix: const u8[:] = "",
}

fn scaled_rolling_spec(val: f64, metric: UsageMetric) -> RollingSpec {
    let prefix: const u8[:] = if metric == UsageMetric.Cost { "$" } else { "" };
    let v: f64 = if is_finite(val) && val > 0.0 { val } else { 0.0 };
    if v >= 1000000000.0 {
        return RollingSpec { val: v / 1000000000.0, decimals: 2, prefix: prefix, suffix: "B" };
    }
    if v >= 1000000.0 {
        return RollingSpec { val: v / 1000000.0, decimals: 2, prefix: prefix, suffix: "M" };
    }
    if v >= 10000.0 {
        return RollingSpec { val: v / 1000.0, decimals: 1, prefix: prefix, suffix: "k" };
    }
    if v >= 1000.0 {
        return RollingSpec { val: v / 1000.0, decimals: 2, prefix: prefix, suffix: "k" };
    }
    if metric == UsageMetric.Cost {
        return RollingSpec { val: v, decimals: 2, prefix: "$", suffix: "" };
    }
    RollingSpec { val: v, decimals: 0, prefix: "", suffix: "" }
}

// --- Brand Artwork & Icon Helpers ---

fn identify_brand_mark(name: const u8[:]) -> kui::BrandMark, bool {
    let low = trim_lower_48(name);
    if low.len == 0 { return kui::BrandMark.Kense, false; }
    if low == "kense" || low == "kense assistant" || low == "kense 助手" { return kui::BrandMark.Kense, true; }
    if low == "anthropic" || low == "claude" || starts_with(low, "claude ") { return kui::BrandMark.Claude, true; }
    if low == "openai" || low == "chatgpt" || low == "gpt" || starts_with(low, "gpt-") || starts_with(low, "gpt ") { return kui::BrandMark.OpenAi, true; }
    if low == "google ai" || low == "google gemini" || low == "gemini" || starts_with(low, "gemini ") { return kui::BrandMark.Gemini, true; }
    if low == "mistral" || low == "mistral ai" || starts_with(low, "mistral ") { return kui::BrandMark.Mistral, true; }
    if low == "deepseek" || starts_with(low, "deepseek ") { return kui::BrandMark.DeepSeek, true; }
    if low == "meta" || starts_with(low, "llama ") { return kui::BrandMark.Meta, true; }
    if low == "qwen" || starts_with(low, "qwen ") { return kui::BrandMark.Qwen, true; }
    if low == "xai" || low == "x.ai" || low == "grok" || starts_with(low, "grok ") { return kui::BrandMark.XAi, true; }
    if low == "github" { return kui::BrandMark.GitHub, true; }
    if low == "linear" { return kui::BrandMark.Linear, true; }
    if low == "postgres" || low == "postgresql" { return kui::BrandMark.Postgres, true; }
    if low == "google meet" { return kui::BrandMark.Meet, true; }
    if low == "zoom" { return kui::BrandMark.Zoom, true; }
    if low == "slack" { return kui::BrandMark.Slack, true; }
    if low == "notion" { return kui::BrandMark.Notion, true; }
    if low == "figma" { return kui::BrandMark.Figma, true; }
    if low == "vercel" { return kui::BrandMark.Vercel, true; }
    if low == "stripe" { return kui::BrandMark.Stripe, true; }
    if low == "supabase" { return kui::BrandMark.Supabase, true; }
    if low == "raycast" { return kui::BrandMark.Raycast, true; }
    if low == "jira" { return kui::BrandMark.Jira, true; }
    if low == "amazon bedrock" || low == "aws" { return kui::BrandMark.Aws, true; }
    if low == "gmail" { return kui::BrandMark.Gmail, true; }
    if low == "google drive" { return kui::BrandMark.Drive, true; }
    if low == "retool" { return kui::BrandMark.Retool, true; }
    if low == "intercom" { return kui::BrandMark.Intercom, true; }
    if low == "zendesk" { return kui::BrandMark.Zendesk, true; }
    if low == "hubspot" { return kui::BrandMark.HubSpot, true; }
    return kui::BrandMark.Kense, false;
}

// Resolve full-color app artwork or provider brand mark (matching Rust `pro_app_artwork`).
fn provider_artwork_el(ui: kui_ui::Ui&, brand_key: const u8[:], side: f32, fallback_color: kgpui::Hsla) -> kui_ui::El, bool {
    let low = trim_lower_48(brand_key);
    let art = kui::pro_app_artwork(low);
    if art.len > 0 {
        return kui_ui::svg_el(ui, art, side, 24.0, fallback_color), true;
    }
    let bm, ok = identify_brand_mark(low);
    if ok {
        return kui::brand_mark_el(ui, bm, side, fallback_color), true;
    }
    return kui_ui::div(ui), false;
}

fn render_task_icon(ui: kui_ui::Ui&, task_id: const u8[:], color: kgpui::Hsla) -> kui_ui::El {
    let low = trim_lower_48(task_id);
    let icon_el = if low == "search" || low == "read" {
        kui::pro_svg(ui, TASK_SEARCH_SVG, 13.0, 24.0, color)
    } else if low == "analyze" || low == "plan" {
        kui::pro_svg(ui, TASK_ANALYZE_SVG, 13.0, 24.0, color)
    } else if low == "code" || low == "write" {
        kui::pro_svg(ui, TASK_CODE_SVG, 13.0, 24.0, color)
    } else if low == "test" || low == "check" {
        kui::pro_svg(ui, TASK_TEST_SVG, 13.0, 24.0, color)
    } else {
        kui_ui::div(ui).size(8.0).rounded(2.0).bg(color)
    };
    kui_ui::div(ui)
        .size(20.0)
        .flex_none()
        .rounded(5.0)
        .bg(color.opacity(0.13))
        .flex_row()
        .items_center()
        .justify_center()
        .child(icon_el)
}

fn pro_card_shadow_token(dark: bool) -> kgpui::BoxShadow {
    if dark {
        return kui_ui::box_shadow(kgpui::black().opacity(0.38), kui_ui::point(0.0, 2.0), 8.0, -1.0);
    }
    kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 4.0), 12.0, -2.0)
}

fn rolling_number_el(
    ui: kui_ui::Ui&,
    eid: u64,
    value: f64,
    decimals: i64,
    prefix: const u8[:],
    suffix: const u8[:],
    font_size: f32,
    medium: bool,
    color: kgpui::Hsla,
) -> kui_ui::El {
    let safe: f64 = if is_finite(value) { value } else { 0.0 };
    let shown, dy = kui::pro_rolling_value(ui, eid, safe);
    let num_s = format_fixed_f64(shown, decimals);
    var txt_el = kui_ui::text_el(ui, str(prefix, num_s, suffix))
        .relative()
        .top(dy)
        .text_size(font_size)
        .text_color(color)
        .whitespace_nowrap();
    if medium { txt_el = txt_el.font_medium(); }
    txt_el
}

// --- ModelUsage State & Builders (1:1 Rust Parity) ---

struct ModelUsage {
    id_str: u8[..48] = [],
    title: u8[..64] = [],
    has_custom_title: bool = false,
    since: u8[..64] = [],
    has_custom_since: bool = false,
    previous: UsageAmounts = UsageAmounts {},
    has_previous: bool = false,
    metrics: UsageMetric[..MAX_METRICS] = [],
    active_metric_val: UsageMetric = UsageMetric.Tokens,
    companies: UsageCompany[..MAX_COMPANIES] = [],
    task_kinds: UsageTaskKind[..MAX_TASK_KINDS] = [],
    hovered_company_idx: i64 = -1,
    last_pointer_hover: i64 = -1,
    col_height_slides: kui_ui::Slide[MAX_COMPANIES] = [kui_ui::Slide {}; MAX_COMPANIES],
    col_spotlights: kui_ui::Slide[MAX_COMPANIES] = [kui_ui::Slide {}; MAX_COMPANIES],
    cols_seeded: bool = false,
    tooltip_x: kui_ui::Slide = kui_ui::Slide {},
    tooltip_presence: kui_ui::Slide = kui_ui::Slide {},
    tooltip_ready: bool = false,
    plot_width: f32 = 460.0,
    loading: bool = false,
    empty: bool = false,
    started_at: f64 = -1.0,
    events: ModelUsageEvent[..MAX_EVENTS] = [],
}

fn reset_column_slides(s: ModelUsage&) {
    var idx: i64 = 0;
    while idx < MAX_COMPANIES {
        s.col_height_slides[idx] = kui_ui::slide_new(0.0);
        s.col_spotlights[idx] = kui_ui::slide_snappy(1.0);
        idx += 1;
    }
    s.cols_seeded = false;
}

fn init_default(s: ModelUsage&, id: const u8[:] = "model-usage") {
    s.id_str = buf48(id);
    s.title = buf64("This week");
    s.has_custom_title = false;
    s.since = buf64("since last week");
    s.has_custom_since = false;
    s.previous = usage_amounts_new(7072000.0, 51.80, 4390.0);
    s.has_previous = true;
    s.metrics = [];
    s.metrics.push(UsageMetric.Tokens);
    s.metrics.push(UsageMetric.Cost);
    s.metrics.push(UsageMetric.Requests);
    s.active_metric_val = UsageMetric.Tokens;

    s.companies = [];

    // 1. Anthropic
    var anth = usage_company_new("anthropic", "Anthropic")
        .with_brand("anthropic")
        .with_color(kui_ui::rgb(0xf04438));
    anth = anth.add_model(
        usage_model_new("claude-sonnet", "Claude Sonnet 4.6", usage_amounts_new(2180000.0, 13.08, 1420.0))
            .with_task("search", usage_amounts_new(720000.0, 4.32, 490.0))
            .with_task("analyze", usage_amounts_new(480000.0, 2.88, 310.0))
            .with_task("code", usage_amounts_new(690000.0, 4.14, 430.0))
            .with_task("test", usage_amounts_new(290000.0, 1.74, 190.0))
    );
    anth = anth.add_model(
        usage_model_new("claude-opus", "Claude Opus 4.6", usage_amounts_new(1260000.0, 18.90, 520.0))
            .with_task("search", usage_amounts_new(340000.0, 5.10, 140.0))
            .with_task("analyze", usage_amounts_new(420000.0, 6.30, 175.0))
            .with_task("code", usage_amounts_new(360000.0, 5.40, 145.0))
            .with_task("test", usage_amounts_new(140000.0, 2.10, 60.0))
    );
    anth = anth.add_model(
        usage_model_new("claude-haiku", "Claude Haiku 4.5", usage_amounts_new(620000.0, 1.86, 610.0))
            .with_task("search", usage_amounts_new(360000.0, 1.08, 355.0))
            .with_task("analyze", usage_amounts_new(120000.0, 0.36, 118.0))
            .with_task("code", usage_amounts_new(70000.0, 0.21, 69.0))
            .with_task("test", usage_amounts_new(70000.0, 0.21, 68.0))
    );
    s.companies.push(anth);

    // 2. OpenAI
    var openai = usage_company_new("openai", "OpenAI")
        .with_brand("openai")
        .with_color(kui_ui::rgb(0xe8b000));
    openai = openai.add_model(
        usage_model_new("gpt-5", "GPT-5", usage_amounts_new(1540000.0, 15.40, 810.0))
            .with_task("search", usage_amounts_new(620000.0, 6.20, 325.0))
            .with_task("analyze", usage_amounts_new(410000.0, 4.10, 215.0))
            .with_task("code", usage_amounts_new(330000.0, 3.30, 175.0))
            .with_task("test", usage_amounts_new(180000.0, 1.80, 95.0))
    );
    openai = openai.add_model(
        usage_model_new("o4-mini", "o4-mini", usage_amounts_new(910000.0, 4.55, 490.0))
            .with_task("search", usage_amounts_new(310000.0, 1.55, 168.0))
            .with_task("analyze", usage_amounts_new(220000.0, 1.10, 118.0))
            .with_task("code", usage_amounts_new(240000.0, 1.20, 128.0))
            .with_task("test", usage_amounts_new(140000.0, 0.70, 76.0))
    );
    openai = openai.add_model(
        usage_model_new("gpt-5-mini", "GPT-5 mini", usage_amounts_new(310000.0, 0.93, 280.0))
            .with_task("search", usage_amounts_new(180000.0, 0.54, 162.0))
            .with_task("analyze", usage_amounts_new(60000.0, 0.18, 54.0))
            .with_task("code", usage_amounts_new(40000.0, 0.12, 36.0))
            .with_task("test", usage_amounts_new(30000.0, 0.09, 28.0))
    );
    s.companies.push(openai);

    // 3. Google
    var google = usage_company_new("google", "Google")
        .with_brand("gemini")
        .with_color(kui_ui::rgb(0x5fc88a));
    google = google.add_model(
        usage_model_new("gemini-pro", "Gemini 2.5 Pro", usage_amounts_new(1140000.0, 7.98, 540.0))
            .with_task("search", usage_amounts_new(560000.0, 3.92, 265.0))
            .with_task("analyze", usage_amounts_new(310000.0, 2.17, 147.0))
            .with_task("code", usage_amounts_new(170000.0, 1.19, 80.0))
            .with_task("test", usage_amounts_new(100000.0, 0.70, 48.0))
    );
    google = google.add_model(
        usage_model_new("gemini-flash", "Gemini 2.5 Flash", usage_amounts_new(840000.0, 2.10, 620.0))
            .with_task("search", usage_amounts_new(490000.0, 1.22, 360.0))
            .with_task("analyze", usage_amounts_new(170000.0, 0.43, 126.0))
            .with_task("code", usage_amounts_new(100000.0, 0.25, 74.0))
            .with_task("test", usage_amounts_new(80000.0, 0.20, 60.0))
    );
    s.companies.push(google);

    // 4. DeepSeek
    var deepseek = usage_company_new("deepseek", "DeepSeek")
        .with_brand("deepseek")
        .with_color(kui_ui::rgb(0x0190fe));
    deepseek = deepseek.add_model(
        usage_model_new("deepseek-v3", "DeepSeek V3.2", usage_amounts_new(560000.0, 1.68, 340.0))
            .with_task("search", usage_amounts_new(190000.0, 0.57, 115.0))
            .with_task("analyze", usage_amounts_new(110000.0, 0.33, 67.0))
            .with_task("code", usage_amounts_new(160000.0, 0.48, 97.0))
            .with_task("test", usage_amounts_new(100000.0, 0.30, 61.0))
    );
    deepseek = deepseek.add_model(
        usage_model_new("deepseek-r1", "DeepSeek R1", usage_amounts_new(400000.0, 1.92, 210.0))
            .with_task("search", usage_amounts_new(120000.0, 0.58, 63.0))
            .with_task("analyze", usage_amounts_new(60000.0, 0.29, 31.0))
            .with_task("code", usage_amounts_new(120000.0, 0.57, 63.0))
            .with_task("test", usage_amounts_new(100000.0, 0.48, 53.0))
    );
    s.companies.push(deepseek);

    s.task_kinds = [];
    s.task_kinds.push(usage_task_kind_new("search", "Search", kui_ui::rgb(0xf04438)));
    s.task_kinds.push(usage_task_kind_new("analyze", "Analyze", kui_ui::rgb(0xe8b000)));
    s.task_kinds.push(usage_task_kind_new("code", "Code", kui_ui::rgb(0x5fc88a)));
    s.task_kinds.push(usage_task_kind_new("test", "Test", kui_ui::rgb(0x0190fe)));

    s.hovered_company_idx = -1;
    s.last_pointer_hover = -1;
    reset_column_slides(s);
    s.tooltip_x = kui_ui::slide_snappy(0.0);
    s.tooltip_presence = kui_ui::slide_snappy(0.0);
    s.tooltip_ready = false;
    s.plot_width = 460.0;
    s.loading = false;
    s.empty = false;
    s.started_at = kui_ui::now_secs();
    s.events = [];
}

fn new(id: const u8[:] = "model-usage") -> ModelUsage {
    var out = ModelUsage {};
    init_default(out, id);
    out
}

fn with_title(s: ModelUsage, title: const u8[:]) -> ModelUsage {
    var out = s;
    out.title = buf64(title);
    out.has_custom_title = true;
    out
}

fn with_since(s: ModelUsage, since: const u8[:]) -> ModelUsage {
    var out = s;
    out.since = buf64(since);
    out.has_custom_since = true;
    out
}

fn with_previous(s: ModelUsage, previous: UsageAmounts, has_previous: bool = true) -> ModelUsage {
    var out = s;
    out.previous = previous;
    out.has_previous = has_previous;
    out
}

fn without_previous(s: ModelUsage) -> ModelUsage {
    var out = s;
    out.previous = UsageAmounts {};
    out.has_previous = false;
    out
}

fn with_companies(s: ModelUsage, companies: const UsageCompany[:]) -> ModelUsage {
    var out = s;
    out.companies = [];
    var idx: i64 = 0;
    while idx < companies.len && out.companies.len < MAX_COMPANIES {
        out.companies.push(companies[idx]);
        idx += 1;
    }
    reset_column_slides(out);
    out.hovered_company_idx = -1;
    out.last_pointer_hover = -1;
    out
}

fn with_metrics(s: ModelUsage, metrics: const UsageMetric[:]) -> ModelUsage {
    var out = s;
    out.metrics = [];
    var idx: i64 = 0;
    while idx < metrics.len && out.metrics.len < MAX_METRICS {
        out.metrics.push(metrics[idx]);
        idx += 1;
    }
    if out.metrics.len > 0 {
        var found = false;
        var mi: i64 = 0;
        while mi < out.metrics.len {
            if out.metrics[mi] == out.active_metric_val { found = true; break; }
            mi += 1;
        }
        if !found { out.active_metric_val = out.metrics[0]; }
    }
    out
}

fn with_default_metric(s: ModelUsage, metric: UsageMetric) -> ModelUsage {
    var out = s;
    out.active_metric_val = metric;
    out
}

fn with_task_kinds(s: ModelUsage, kinds: const UsageTaskKind[:]) -> ModelUsage {
    var out = s;
    out.task_kinds = [];
    var idx: i64 = 0;
    while idx < kinds.len && out.task_kinds.len < MAX_TASK_KINDS {
        out.task_kinds.push(kinds[idx]);
        idx += 1;
    }
    out
}

fn with_loading(s: ModelUsage, loading: bool) -> ModelUsage {
    var out = s;
    out.loading = loading;
    out
}

fn with_empty(s: ModelUsage, empty: bool) -> ModelUsage {
    var out = s;
    out.empty = empty;
    out
}

// --- Getters, Mutations & Queries ---

fn emit_event(s: ModelUsage&, ev: ModelUsageEvent) {
    if s.events.len >= MAX_EVENTS {
        var idx: i64 = 1;
        while idx < s.events.len {
            s.events[idx - 1] = s.events[idx];
            idx += 1;
        }
        s.events[s.events.len - 1] = ev;
        return;
    }
    s.events.push(ev);
}

fn take_events(s: ModelUsage&) -> ModelUsageEvent[..MAX_EVENTS] {
    let out = s.events;
    s.events = [];
    out
}

fn clear_events(s: ModelUsage&) {
    s.events = [];
}

fn last_event(s: const ModelUsage&) -> ModelUsageEvent, bool {
    if s.events.len == 0 {
        return ModelUsageEvent.MetricChanged { metric: s.active_metric_val }, false;
    }
    return s.events[s.events.len - 1], true;
}

fn active_metric(s: const ModelUsage&) -> UsageMetric {
    s.active_metric_val
}

fn hovered_company_index(s: const ModelUsage&) -> i64 {
    if s.hovered_company_idx >= 0 && s.hovered_company_idx < s.companies.len {
        return s.hovered_company_idx;
    }
    -1
}

fn hovered_company(s: const ModelUsage&) -> const u8[:], bool {
    let idx = s.hovered_company_index();
    if idx < 0 { return "", false; }
    return s.companies[idx].id, true;
}

fn set_metric(s: ModelUsage&, metric: UsageMetric) {
    if s.active_metric_val != metric {
        s.active_metric_val = metric;
        emit_event(s, ModelUsageEvent.MetricChanged { metric: metric });
    }
}

fn set_hovered_company(s: ModelUsage&, next_in: i64) {
    let next: i64 = if next_in >= 0 && next_in < s.companies.len { next_in } else { -1 };
    if s.hovered_company_idx != next {
        s.hovered_company_idx = next;
        if next >= 0 {
            emit_event(s, ModelUsageEvent.HoverCompanyChanged {
                company_id: s.companies[next].id,
                has_company: true,
            });
        } else {
            emit_event(s, ModelUsageEvent.HoverCompanyChanged {
                company_id: [],
                has_company: false,
            });
        }
    }
}

fn period_total(s: const ModelUsage&, metric: UsageMetric) -> f64 {
    var sum: f64 = 0.0;
    var ci: i64 = 0;
    while ci < s.companies.len {
        sum += s.companies[ci].total(metric);
        ci += 1;
    }
    sum
}

fn primary_order_metric(s: const ModelUsage&) -> UsageMetric {
    if s.metrics.len > 0 { return s.metrics[0]; }
    UsageMetric.Tokens
}

// Stable descending sort of model indices by `primary` metric so segment order stays stable across metric switches.
fn ordered_model_indices(models: const UsageModel[:], primary: UsageMetric) -> i64[..MAX_MODELS_PER_COMPANY] {
    var order: i64[..MAX_MODELS_PER_COMPANY] = [];
    var idx: i64 = 0;
    while idx < models.len && idx < MAX_MODELS_PER_COMPANY {
        order.push(idx);
        idx += 1;
    }
    var i: i64 = 1;
    while i < order.len {
        let cur_idx = order[i];
        let cur_val = models[cur_idx].usage.get(primary);
        var j = i;
        while j > 0 && models[order[j - 1]].usage.get(primary) < cur_val {
            order[j] = order[j - 1];
            j -= 1;
        }
        order[j] = cur_idx;
        i += 1;
    }
    order
}

// Compute `(id, raw, pct)` for `company_idx` (`< 0` aggregates across all companies), summing to 100 when non-empty.
fn task_shares(s: const ModelUsage&, company_idx: i64, metric: UsageMetric) -> TaskShare[..MAX_TASK_KINDS] {
    var out: TaskShare[..MAX_TASK_KINDS] = [];
    var totals: f64[MAX_TASK_KINDS] = [0.0; MAX_TASK_KINDS];
    let n_tk = min(s.task_kinds.len, MAX_TASK_KINDS);
    var grand: f64 = 0.0;

    var ti: i64 = 0;
    while ti < n_tk {
        var sum: f64 = 0.0;
        var ci: i64 = 0;
        while ci < s.companies.len {
            if company_idx < 0 || company_idx == ci {
                var mi: i64 = 0;
                while mi < s.companies[ci].models.len {
                    sum += model_task_amount(s.companies[ci].models[mi], s.task_kinds[ti].id, metric);
                    mi += 1;
                }
            }
            ci += 1;
        }
        totals[ti] = sum;
        grand += sum;
        ti += 1;
    }

    if grand <= 0.000000001 {
        ti = 0;
        while ti < n_tk {
            out.push(TaskShare { id: s.task_kinds[ti].id, raw: 0.0, pct: 0 });
            ti += 1;
        }
        return out;
    }

    var floors: u32[MAX_TASK_KINDS] = [0; MAX_TASK_KINDS];
    var rem_idx: i64[MAX_TASK_KINDS] = [0; MAX_TASK_KINDS];
    var rem_val: f64[MAX_TASK_KINDS] = [0.0; MAX_TASK_KINDS];
    var sum_f: u32 = 0;
    ti = 0;
    while ti < n_tk {
        let exact = (totals[ti] / grand) * 100.0;
        let fl = floor(exact) as u32;
        floors[ti] = fl;
        sum_f += fl;
        rem_idx[ti] = ti;
        rem_val[ti] = exact - fl;
        ti += 1;
    }

    // Stable descending insertion sort by fractional remainder.
    var si: i64 = 1;
    while si < n_tk {
        let cur_ri = rem_idx[si];
        let cur_rv = rem_val[si];
        var sj = si;
        while sj > 0 && rem_val[sj - 1] < cur_rv {
            rem_idx[sj] = rem_idx[sj - 1];
            rem_val[sj] = rem_val[sj - 1];
            sj -= 1;
        }
        rem_idx[sj] = cur_ri;
        rem_val[sj] = cur_rv;
        si += 1;
    }

    let deficit: i64 = if sum_f < 100 { 100 - sum_f } else { 0 };
    var di: i64 = 0;
    while di < deficit && di < n_tk {
        let target_i = rem_idx[di];
        floors[target_i] += 1;
        di += 1;
    }

    ti = 0;
    while ti < n_tk {
        out.push(TaskShare { id: s.task_kinds[ti].id, raw: totals[ti], pct: floors[ti] });
        ti += 1;
    }
    out
}

// --- Pre-Render Interaction & Keyboard Handling ---

fn has_focus_within(
    focused: u64,
    base: u64,
    metrics: const UsageMetric[:],
    companies: const UsageCompany[:],
) -> bool {
    if focused == 0 { return false; }
    if focused == base { return true; }
    var mi: i64 = 0;
    while mi < metrics.len {
        if focused == mtab_eid(base, metrics[mi]) { return true; }
        mi += 1;
    }
    var ci: i64 = 0;
    while ci < companies.len {
        if focused == col_eid(base, companies[ci].id) { return true; }
        ci += 1;
    }
    false
}

fn process_interactions(s: ModelUsage&, ui: kui_ui::Ui&, base: u64) {
    if s.loading || s.empty { return; }

    // 1. Metric tab switcher clicks
    var mi: i64 = 0;
    while mi < s.metrics.len {
        let m = s.metrics[mi];
        if ui.was_clicked(mtab_eid(base, m)) {
            s.set_metric(m);
        }
        mi += 1;
    }

    // 2. Column pointer hover edge detection (exact GPUI on_hover semantics)
    var cur_ptr_hover: i64 = -1;
    var ci: i64 = 0;
    while ci < s.companies.len {
        let cid = col_eid(base, s.companies[ci].id);
        if ui.is_hovered(cid) {
            cur_ptr_hover = ci;
            break;
        }
        ci += 1;
    }

    let entered_this_frame = cur_ptr_hover >= 0 && cur_ptr_hover != s.last_pointer_hover;
    if cur_ptr_hover != s.last_pointer_hover {
        if cur_ptr_hover >= 0 {
            s.set_hovered_company(cur_ptr_hover);
        } else if s.last_pointer_hover >= 0 && s.hovered_company_idx == s.last_pointer_hover {
            s.set_hovered_company(-1);
        }
        s.last_pointer_hover = cur_ptr_hover;
    }

    // 3. Column click toggle (supports both desktop hover->click toggle and single-frame tap)
    ci = 0;
    while ci < s.companies.len {
        let cid = col_eid(base, s.companies[ci].id);
        if ui.was_clicked(cid) {
            if entered_this_frame && cur_ptr_hover == ci {
                s.set_hovered_company(ci);
            } else {
                let next: i64 = if s.hovered_company_idx == ci { -1 } else { ci };
                s.set_hovered_company(next);
            }
        }
        ci += 1;
    }

    // 4. Native keyboard navigation when focus is inside the card
    if s.companies.len > 0 && has_focus_within(ui.focused_eid, base, s.metrics, s.companies) {
        let max_i = s.companies.len - 1;
        var ev_i: i64 = 0;
        while ev_i < ui.events.len {
            let ev = ui.events[ev_i];
            if ev.kind == kui_ui::UiEventKind.KeyDown {
                let kname = ui.event_key_name(ev);
                if kname == "Left" {
                    let next: i64 = if s.hovered_company_idx >= 0 {
                        max(0, s.hovered_company_idx - 1)
                    } else {
                        max_i
                    };
                    s.set_hovered_company(next);
                } else if kname == "Right" {
                    let next: i64 = if s.hovered_company_idx >= 0 {
                        min(max_i, s.hovered_company_idx + 1)
                    } else {
                        0
                    };
                    s.set_hovered_company(next);
                } else if kname == "Home" {
                    s.set_hovered_company(0);
                } else if kname == "End" {
                    s.set_hovered_company(max_i);
                } else if kname == "Escape" {
                    s.set_hovered_company(-1);
                }
            }
            ev_i += 1;
        }
    }
}

// --- Extracted Loop-Bearing UI Builders (`libtcc -O2` Safe) ---

fn build_metric_tabs(
    ui: kui_ui::Ui&,
    base: u64,
    metrics: const UsageMetric[:],
    active: UsageMetric,
    line: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let dark = p.dark;
    let track_bg = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.045) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.035) };
    let sel_fill = if dark { kui_ui::rgb(0x28282c) } else { kui_ui::rgb(0xffffff) };
    let sel_border = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.11) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.08) };
    let surf_id = mtabs_eid(base);
    let act_id = mtab_eid(base, active);
    let pill_ready = ui.bounds_of(surf_id).size.width >= 1.0 && ui.bounds_of(act_id).size.height >= 1.0;

    var row = kui_ui::div(ui)
        .id_u64(surf_id)
        .p(2.0)
        .rounded(8.0)
        .bg(track_bg)
        .border_1()
        .border_color(line)
        .relative()
        .flex_none()
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(kui::pro_pill_indicator(ui, surf_id, act_id, 6.0, sel_fill, sel_border, !dark));

    var mi: i64 = 0;
    while mi < metrics.len {
        let m = metrics[mi];
        let selected = m == active;
        let tid = mtab_eid(base, m);
        let lbl = m.label(ui);
        let hovered = ui.is_hovered(tid);
        let fg = if selected { p.strong } else if hovered { p.ink } else { p.text };

        var lbl_el = kui_ui::text_el(ui, lbl)
            .text_size(13.0)
            .text_color(fg)
            .whitespace_nowrap();
        if selected { lbl_el = lbl_el.font_medium(); }

        var tab_btn = kui_ui::div(ui)
            .id_u64(tid)
            .role(kgpui::Role.Button)
            .aria_label(lbl)
            .selected(selected)
            .tab_index(0)
            .focus_ring(p.focus)
            .h(25.0)
            .px_pad(10.0)
            .relative()
            .flex_none()
            .rounded(6.0)
            .flex_row()
            .items_center()
            .justify_center()
            .cursor_pointer()
            .child(lbl_el);

        if selected && !pill_ready {
            tab_btn = tab_btn.bg(sel_fill).border_1().border_color(sel_border);
            if !dark { tab_btn = tab_btn.shadow_sm(); }
        }
        row = row.child(tab_btn);
        mi += 1;
    }
    row
}

// Build top-to-bottom stacked model segments inside one provider bar (dark-mode safe card_bg mixing).
fn build_stack_segments(
    ui: kui_ui::Ui&,
    base: u64,
    ci: i64,
    models: const UsageModel[:],
    order: const i64[:],
    comp_total: f64,
    metric: UsageMetric,
    bar_px: f32,
    base_c: kgpui::Hsla,
    card_bg: kgpui::Hsla,
) -> kui_ui::El {
    let seg_count = order.len;
    var vis_rev: i64[MAX_MODELS_PER_COMPANY] = [0; MAX_MODELS_PER_COMPANY];
    var vis_share: f32[MAX_MODELS_PER_COMPANY] = [0.0; MAX_MODELS_PER_COMPANY];
    var vis_count: i64 = 0;
    var share_sum: f32 = 0.0;

    // Sample per-model segment shares (0.38s spring) top-to-bottom (smallest/lightest top -> largest/fullest bottom).
    var rev_i = seg_count - 1;
    while rev_i >= 0 {
        let model_idx = order[rev_i];
        let m_val = models[model_idx].usage.get(metric);
        let share: f32 = if comp_total > 0.000000001 {
            (m_val / comp_total) as f32
        } else {
            0.0
        };
        let sp_share = kui_ui::clamp01(kui::pro_spring_f32(ui, seg_eid(base, ci, models[model_idx].id), share, 0.38));
        if sp_share > 0.002 && vis_count < MAX_MODELS_PER_COMPANY {
            vis_rev[vis_count] = rev_i;
            vis_share[vis_count] = sp_share;
            share_sum += sp_share;
            vis_count += 1;
        }
        rev_i -= 1;
    }

    let seg_gap: f32 = 2.0;
    let total_gap: f32 = if vis_count > 1 { (vis_count - 1) * seg_gap } else { 0.0 };
    let avail_h: f32 = max(0.0, bar_px - total_gap);

    // Exact proportional heights within `avail_h`, honoring min_h(3.0) without ever overflowing `bar_px`.
    var seg_h: f32[MAX_MODELS_PER_COMPANY] = [0.0; MAX_MODELS_PER_COMPANY];
    if vis_count > 0 && avail_h > 0.0 && share_sum > 0.0001 {
        let min_seg: f32 = if avail_h >= vis_count * 3.0 { 3.0 } else { 0.0 };
        var fixed_sum: f32 = 0.0;
        var free_share: f32 = 0.0;
        var vi: i64 = 0;
        while vi < vis_count {
            let raw_h = avail_h * (vis_share[vi] / share_sum);
            if min_seg > 0.0 && raw_h < min_seg {
                seg_h[vi] = min_seg;
                fixed_sum += min_seg;
            } else {
                seg_h[vi] = -1.0;
                free_share += vis_share[vi];
            }
            vi += 1;
        }
        let rem_h = max(0.0, avail_h - fixed_sum);
        vi = 0;
        while vi < vis_count {
            if seg_h[vi] < 0.0 {
                seg_h[vi] = if free_share > 0.0001 { rem_h * (vis_share[vi] / free_share) } else { 0.0 };
            }
            vi += 1;
        }
    }

    var stack_col = kui_ui::div(ui)
        .w_full()
        .max_w(68.0)
        .h(bar_px)
        .flex_none()
        .rounded_tl(6.0)
        .rounded_tr(6.0)
        .rounded_bl(2.0)
        .rounded_br(2.0)
        .overflow_hidden()
        .flex_col()
        .gap(seg_gap);

    var vi: i64 = 0;
    while vi < vis_count {
        let r_idx = vis_rev[vi];
        let strength: f32 = if r_idx == 0 {
            1.0
        } else if r_idx == 1 {
            0.58
        } else if r_idx == 2 {
            0.35
        } else {
            max(0.15, 0.24 - ((r_idx - 3) as f32) * 0.04)
        };
        let seg_color = if seg_count <= 1 || r_idx == 0 {
            base_c
        } else {
            kui::pro_mix_color(card_bg, base_c, strength)
        };
        stack_col = stack_col.child(
            kui_ui::div(ui)
                .w_full()
                .h(seg_h[vi])
                .flex_none()
                .rounded(1.5)
                .bg(seg_color)
        );
        vi += 1;
    }
    stack_col
}

fn build_company_columns(
    ui: kui_ui::Ui&,
    base: u64,
    companies: const UsageCompany[:],
    bar_heights: const f32[:],
    col_alphas: const f32[:],
    hovered_idx: i64,
    metric: UsageMetric,
    primary_metric: UsageMetric,
    card_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    var cols_row = kui_ui::div(ui)
        .relative()
        .size_full()
        .px_pad(8.0)
        .flex_row()
        .items_end()
        .gap(12.0);

    var ci: i64 = 0;
    while ci < companies.len {
        let comp = companies[ci];
        let comp_total = comp.total(metric);
        let base_c = if comp.has_color { comp.color } else { default_company_color(comp.id, ci) };
        let order = ordered_model_indices(comp.models, primary_metric);
        let is_on = hovered_idx == ci;
        let col_alpha = col_alphas[ci];
        let bar_px = bar_heights[ci];

        let stack_col = build_stack_segments(
            ui,
            base,
            ci,
            comp.models,
            order,
            comp_total,
            metric,
            bar_px,
            base_c,
            card_bg,
        );

        let val_str = format_compact_clean(comp_total, metric);
        let spec = scaled_rolling_spec(comp_total, metric);
        let ctop = kui_ui::div(ui)
            .mb(6.0)
            .flex_none()
            .child(rolling_number_el(
                ui,
                ctop_eid(base, comp.id),
                spec.val,
                spec.decimals,
                spec.prefix,
                spec.suffix,
                12.0,
                is_on,
                if is_on { p.strong } else { p.muted },
            ));

        cols_row = cols_row.child(
            kui_ui::div(ui)
                .id_u64(col_eid(base, comp.id))
                .role(kgpui::Role.Button)
                .aria_label(str(comp.name, ": ", val_str))
                .tab_index(0)
                .focus_ring(p.focus)
                .flex_1()
                .min_w_0()
                .h_full()
                .relative()
                .flex_col()
                .items_center()
                .justify_end()
                .opacity(col_alpha)
                .cursor_pointer()
                .child(ctop)
                .child(stack_col)
        );
        ci += 1;
    }
    cols_row
}

fn build_tooltip_model_rows(
    ui: kui_ui::Ui&,
    models: const UsageModel[:],
    order: const i64[:],
    comp_total: f64,
    metric: UsageMetric,
    base_c: kgpui::Hsla,
    card_bg: kgpui::Hsla,
    line: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    var rows = kui_ui::div(ui).w_full().flex_col().gap(3.0);
    let seg_count = order.len;
    var mi: i64 = 0;
    while mi < seg_count {
        let model = models[order[mi]];
        let mv = model.usage.get(metric);
        var pct_buf: u8[..16] = [];
        if comp_total <= 0.000000001 || mv <= 0.0 {
            pct_buf.append("0%");
        } else {
            let exact = (mv / comp_total) * 100.0;
            if exact > 0.0 && exact < 1.0 {
                pct_buf.append("<1%");
            } else {
                let rounded = floor(exact + 0.5) as i64;
                let s_pct = str(rounded, "%");
                let n = utf8_clip(s_pct, 16);
                if n > 0 { pct_buf.append(s_pct[0..n]); }
            }
        }
        let strength: f32 = if mi == 0 {
            1.0
        } else if mi == 1 {
            0.54
        } else if mi == 2 {
            0.32
        } else {
            0.20
        };
        let swatch_c = if seg_count <= 1 || mi == 0 {
            base_c
        } else {
            kui::pro_mix_color(card_bg, base_c, strength)
        };
        let amt_str = format_compact_clean(mv, metric);

        rows = rows.child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .size(8.0)
                        .flex_none()
                        .rounded(2.0)
                        .bg(swatch_c)
                        .border_1()
                        .border_color(line)
                )
                .child(
                    kui_ui::text_el(ui, model.name)
                        .flex_1()
                        .min_w_0()
                        .text_size(12.0)
                        .line_height(18.0)
                        .text_color(p.text)
                        .truncate()
                )
                .child(
                    kui_ui::text_el(ui, pct_buf)
                        .flex_none()
                        .text_size(12.0)
                        .line_height(18.0)
                        .text_color(p.muted)
                        .whitespace_nowrap()
                )
                .child(
                    kui_ui::div(ui)
                        .min_w(44.0)
                        .flex_none()
                        .flex_row()
                        .justify_end()
                        .child(
                            kui_ui::text_el(ui, amt_str)
                                .text_size(12.0)
                                .line_height(18.0)
                                .font_medium()
                                .text_color(p.strong)
                                .whitespace_nowrap()
                        )
                )
        );
        mi += 1;
    }
    rows
}

fn build_axis_row(
    ui: kui_ui::Ui&,
    companies: const UsageCompany[:],
    col_alphas: const f32[:],
    hovered_idx: i64,
    p: kui::ProPalette,
) -> kui_ui::El {
    var axis_row = kui_ui::div(ui)
        .ml(44.0)
        .mt(12.0)
        .px_pad(8.0)
        .flex_row()
        .items_center()
        .gap(12.0);

    var ci: i64 = 0;
    while ci < companies.len {
        let comp = companies[ci];
        let is_on = hovered_idx == ci;
        let label_alpha = clampf(0.35 + 0.65 * col_alphas[ci], 0.45, 1.0);
        let brand_key: const u8[:] = if comp.has_brand { comp.brand } else { comp.id };
        let logo_el, has_logo = provider_artwork_el(ui, brand_key, 14.0, p.ink);

        var name_el = kui_ui::text_el(ui, comp.name)
            .min_w_0()
            .flex_shrink(1.0)
            .text_size(12.5)
            .line_height(18.0)
            .text_color(if is_on { p.strong } else { p.text })
            .truncate();
        if is_on { name_el = name_el.font_medium(); }

        var item = kui_ui::div(ui)
            .flex_1()
            .min_w_0()
            .flex_row()
            .items_center()
            .justify_center()
            .gap(6.0)
            .opacity(label_alpha);
        if has_logo { item = item.child(logo_el); }
        item = item.child(name_el);
        axis_row = axis_row.child(item);
        ci += 1;
    }
    axis_row
}

fn build_task_row(
    ui: kui_ui::Ui&,
    base: u64,
    tk: const UsageTaskKind&,
    raw_amt: f64,
    pct: u32,
    has_usage: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let sp_bar = kui_ui::clamp01(kui::pro_spring_f32(ui, tbar_eid(base, tk.id), pct / 100.0, 0.36));
    let track_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.07) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.06) };

    kui_ui::div(ui)
        .flex_1()
        .min_w(180.0)
        .h(30.0)
        .px_pad(8.0)
        .flex_row()
        .items_center()
        .gap(8.0)
        .opacity(if raw_amt <= 0.0 && has_usage { 0.42 } else { 1.0 })
        .child(render_task_icon(ui, tk.id, tk.color))
        .child(
            kui_ui::text_el(ui, tk.label)
                .flex_1()
                .min_w_0()
                .text_size(13.0)
                .text_color(p.text)
                .truncate()
        )
        .child(
            kui_ui::div(ui)
                .w(56.0)
                .h(4.0)
                .flex_none()
                .rounded(2.0)
                .bg(track_bg)
                .overflow_hidden()
                .child(
                    kui_ui::div(ui)
                        .h_full()
                        .w_pct(sp_bar)
                        .rounded(2.0)
                        .bg(tk.color)
                )
        )
        .child(
            kui_ui::div(ui)
                .min_w(34.0)
                .flex_none()
                .flex_row()
                .justify_end()
                .child(rolling_number_el(
                    ui,
                    tpct_eid(base, tk.id),
                    pct,
                    0,
                    "",
                    "%",
                    13.0,
                    false,
                    p.ink,
                ))
        )
}

fn build_tasks_grid(
    ui: kui_ui::Ui&,
    base: u64,
    task_kinds: const UsageTaskKind[:],
    shares: const TaskShare[:],
    has_usage: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var grid = kui_ui::div(ui).w_full().flex_col().gap(6.0);
    var ti: i64 = 0;
    while ti < task_kinds.len {
        let raw_l: f64 = if ti < shares.len { shares[ti].raw } else { 0.0 };
        let pct_l: u32 = if ti < shares.len { shares[ti].pct } else { 0 };
        var line_row = kui_ui::div(ui)
            .w_full()
            .flex_row()
            .flex_wrap()
            .gap_x(16.0)
            .child(build_task_row(ui, base, task_kinds[ti], raw_l, pct_l, has_usage, p));
        if ti + 1 < task_kinds.len {
            let r_i = ti + 1;
            let raw_r: f64 = if r_i < shares.len { shares[r_i].raw } else { 0.0 };
            let pct_r: u32 = if r_i < shares.len { shares[r_i].pct } else { 0 };
            line_row = line_row.child(build_task_row(ui, base, task_kinds[r_i], raw_r, pct_r, has_usage, p));
        }
        grid = grid.child(line_row);
        ti += 2;
    }
    grid
}

fn render_empty_card_body(ui: kui_ui::Ui&, p: kui::ProPalette) -> kui_ui::El {
    kui_ui::div(ui)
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
                .flex_none()
                .rounded(10.0)
                .bg(p.chip)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 18.0, p.muted))
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "No model usage", "暂无模型调用数据"))
                .text_size(14.0)
                .font_medium()
                .text_color(p.ink)
                .text_center()
        )
        .child(
            kui_ui::text_el(
                ui,
                kui::tr(
                    ui,
                    "Token, cost, and request shares by provider appear once models run.",
                    "产生模型请求后，此处将按厂商与任务类型汇总 Token、费用与调用次数。",
                ),
            )
            .max_w(340.0)
            .text_size(12.5)
            .text_color(p.muted)
            .text_center()
        )
}

// --- Main Render ---

fn render(s: ModelUsage&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let dark = p.dark;
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let base = kui_ui::eid_hash(if s.id_str.len > 0 { s.id_str } else { "model-usage" });

    let now = kui_ui::now_secs();
    if s.started_at < 0.0 || now < s.started_at {
        s.started_at = now;
    }
    let elapsed = max(0.0, (now - s.started_at) as f32);

    let card_bg = if dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let pop_bg = if dark { kui_ui::rgb(0x242427) } else { kui_ui::rgb(0xffffff) };
    let card_border = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.065) };
    let line = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.06) };
    let grid_c = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.07) };

    // 1. Loading skeleton state
    if s.loading {
        let phase: f32 = if rm {
            0.25
        } else {
            ui.request_animation_frame();
            let cyc = elapsed / 1.4;
            cyc - floor(cyc)
        };
        let sk_head = kui_ui::div(ui)
            .w_full()
            .flex_row()
            .flex_wrap()
            .items_center()
            .justify_between()
            .gap(12.0)
            .child(kui::pro_skeleton_bar_shimmer(ui, 210.0, 22.0, 6.0, phase).max_w(210.0))
            .child(kui::pro_skeleton_bar_shimmer(ui, 168.0, 26.0, 6.0, phase).max_w(168.0));
        let sk_chart = kui::pro_skeleton_bar_shimmer(ui, 516.0, 196.0, 8.0, phase).w_full().max_w(516.0);
        let sk_tasks = kui::pro_skeleton_bar_shimmer(ui, 516.0, 76.0, 6.0, phase).w_full().max_w(516.0);

        return kui_ui::div(ui)
            .id_u64(loading_eid(base))
            .w_full()
            .max_w(560.0)
            .rounded(12.0)
            .bg(card_bg)
            .border_1()
            .border_color(card_border)
            .shadow(pro_card_shadow_token(dark))
            .p(20.0)
            .flex_col()
            .gap(18.0)
            .child(sk_head)
            .child(sk_chart)
            .child(sk_tasks);
    }

    // 2. Empty card state
    if s.empty {
        return kui_ui::div(ui)
            .id_u64(base)
            .w_full()
            .max_w(560.0)
            .rounded(12.0)
            .bg(card_bg)
            .border_1()
            .border_color(card_border)
            .shadow(pro_card_shadow_token(dark))
            .flex_col()
            .child(render_empty_card_body(ui, p));
    }

    // 3. Pre-render interaction & keyboard updates
    process_interactions(s, ui, base);

    // Keep mount stagger animation running until all columns settle
    let n_comp = s.companies.len;
    let rise_limit: f32 = max(0.85, 0.50 + (max(0, n_comp - 1) as f32) * 0.06 + 0.15);
    if !rm && elapsed < rise_limit {
        ui.request_animation_frame();
    }

    // Measure live plot width for gliding tooltip placement
    let measured_plot_w = ui.bounds_of(plot_eid(base)).size.width;
    if measured_plot_w > 20.0 {
        s.plot_width = measured_plot_w;
    }

    let metric = s.active_metric_val;
    let grand_total = s.period_total(metric);
    let hovered_idx = s.hovered_company_index();
    let has_hover = hovered_idx >= 0;

    let title_text: const u8[:] = if s.has_custom_title {
        s.title
    } else {
        kui::tr(ui, "This week", "本周用量")
    };
    let since_text: const u8[:] = if s.has_custom_since {
        s.since
    } else {
        kui::tr(ui, "since last week", "较上周")
    };

    // 4. Headline total & change/share pill
    let shown_raw: f64 = if has_hover {
        s.companies[hovered_idx].total(metric)
    } else {
        grand_total
    };
    let shown_heading: const u8[:] = if has_hover {
        s.companies[hovered_idx].name
    } else {
        title_text
    };
    let head_spec = scaled_rolling_spec(shown_raw, metric);

    var has_change_pill = false;
    var change_pill_el = kui_ui::div(ui);
    if has_hover && grand_total > 0.000000001 {
        let share_pct = (s.companies[hovered_idx].total(metric) / grand_total) * 100.0;
        let cbg = if dark { kgpui::hsla(218.0 / 360.0, 1.0, 0.65, 0.14) } else { kgpui::hsla(215.0 / 360.0, 1.0, 0.44, 0.08) };
        let cfg = if dark { kui_ui::rgb(0x90cdfe) } else { kui_ui::rgb(0x0070d6) };
        has_change_pill = true;
        change_pill_el = kui_ui::div(ui)
            .h(22.0)
            .px_pad(7.0)
            .flex_none()
            .rounded(6.0)
            .bg(cbg)
            .flex_row()
            .items_center()
            .gap(4.0)
            .child(rolling_number_el(ui, chg_pct_eid(base), share_pct, 0, "", "%", 12.5, true, cfg))
            .child(kui_ui::text_el(ui, kui::tr(ui, "of total", "占比")).text_size(12.5).text_color(cfg).whitespace_nowrap());
    } else if !has_hover && s.has_previous {
        let prev_v = s.previous.get(metric);
        if prev_v > 0.000000001 {
            let pct = ((grand_total - prev_v) / prev_v) * 100.0;
            let up = pct >= 0.0;
            let cbg = if up {
                if dark { kgpui::hsla(145.0 / 360.0, 0.48, 0.58, 0.14) } else { kgpui::hsla(144.0 / 360.0, 0.69, 0.39, 0.10) }
            } else {
                if dark { kgpui::hsla(4.0 / 360.0, 0.86, 0.58, 0.16) } else { kgpui::hsla(4.0 / 360.0, 0.86, 0.58, 0.10) }
            };
            let cfg = if up {
                if dark { kui_ui::rgb(0x5fd08f) } else { kui_ui::rgb(0x1a7f45) }
            } else {
                if dark { kui_ui::rgb(0xff7a6b) } else { kui_ui::rgb(0xc2341f) }
            };
            let sign: const u8[:] = if up { "+" } else { "−" };
            has_change_pill = true;
            change_pill_el = kui_ui::div(ui)
                .h(22.0)
                .px_pad(7.0)
                .flex_none()
                .rounded(6.0)
                .bg(cbg)
                .flex_row()
                .items_center()
                .gap(4.0)
                .child(rolling_number_el(ui, chg_pct_eid(base), abs(pct), 0, sign, "%", 12.5, true, cfg))
                .child(kui_ui::text_el(ui, since_text).text_size(12.5).text_color(cfg).whitespace_nowrap());
        }
    }

    var left_head = kui_ui::div(ui)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(8.0)
        .min_w_0()
        .child(kui::pro_swap_label(
            ui,
            head_title_eid(base),
            shown_heading,
            13.0,
            if has_hover { p.ink } else { p.text },
            has_hover,
        ))
        .child(rolling_number_el(
            ui,
            grand_tot_eid(base),
            head_spec.val,
            head_spec.decimals,
            head_spec.prefix,
            head_spec.suffix,
            13.5,
            true,
            p.strong,
        ));
    if has_change_pill {
        left_head = left_head.child(change_pill_el);
    }

    var header = kui_ui::div(ui)
        .w_full()
        .mb(28.0)
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(left_head);
    if s.metrics.len > 1 {
        header = header.child(build_metric_tabs(ui, base, s.metrics, metric, line, p));
    }

    // 5. Dynamic Y-axis ceiling & column height / spotlight springs
    var max_comp: f64 = 0.0;
    var ci: i64 = 0;
    while ci < n_comp {
        let ct = s.companies[ci].total(metric);
        if ct > max_comp { max_comp = ct; }
        ci += 1;
    }
    let has_usage = grand_total > 0.0 && max_comp > 0.0;
    let ceil_val = nice_company_ceiling(max_comp);
    let chart_h: f32 = 200.0;

    var bar_heights: f32[MAX_COMPANIES] = [0.0; MAX_COMPANIES];
    var col_alphas: f32[MAX_COMPANIES] = [1.0; MAX_COMPANIES];
    let first_seed = !s.cols_seeded;
    var any_moving = false;

    ci = 0;
    while ci < n_comp {
        let is_dim = has_hover && hovered_idx != ci;
        s.col_spotlights[ci].set(if is_dim { 0.34 } else { 1.0 }, rm);
        let sp_a, sp_mov = s.col_spotlights[ci].value(rm);
        if sp_mov { any_moving = true; }
        col_alphas[ci] = clampf(sp_a, 0.25, 1.0);

        let comp_total = s.companies[ci].total(metric);
        let target_h: f32 = if has_usage {
            let raw_h = ((comp_total / ceil_val) as f32) * chart_h;
            let min_h: f32 = if comp_total > 0.0 { 4.0 } else { 0.0 };
            clampf(raw_h, min_h, chart_h)
        } else {
            0.0
        };
        if first_seed {
            s.col_height_slides[ci].reset(target_h);
        } else {
            s.col_height_slides[ci].duration(target_h, 0.38, rm);
        }
        let spring_h, h_mov = s.col_height_slides[ci].value(rm);
        if h_mov { any_moving = true; }

        let rise: f32 = if rm {
            1.0
        } else {
            let delay = (ci as f32) * 0.06;
            kui::pro_ease(kui_ui::clamp01((elapsed - delay) / 0.50))
        };
        bar_heights[ci] = max(0.0, spring_h * rise);
        ci += 1;
    }
    s.cols_seeded = true;

    // 6. Gliding tooltip spring (`tooltip_x` & `tooltip_presence`)
    let eff_plot_w = max(200.0, s.plot_width);
    let card_w = min(238.0, max(160.0, eff_plot_w - 8.0));
    if has_hover {
        let n_cols = max(1, n_comp);
        let col_cx = ((hovered_idx + 0.5) / n_cols) * eff_plot_w;
        let on_right_half = hovered_idx * 2 >= n_cols;
        let target_left: f32 = if on_right_half {
            max(4.0, col_cx - card_w - 18.0)
        } else {
            min(max(4.0, eff_plot_w - card_w - 4.0), col_cx + 18.0)
        };
        if !s.tooltip_ready {
            s.tooltip_x.reset(target_left);
            s.tooltip_ready = true;
        } else {
            s.tooltip_x.set(target_left, rm);
        }
        s.tooltip_presence.set(1.0, rm);
    } else {
        s.tooltip_presence.set(0.0, rm);
        let pres_cur, _ = s.tooltip_presence.value(rm);
        if pres_cur < 0.04 {
            s.tooltip_ready = false;
        }
    }
    let tip_left_px, tx_mov = s.tooltip_x.value(rm);
    let tip_alpha_raw, ta_mov = s.tooltip_presence.value(rm);
    if tx_mov || ta_mov { any_moving = true; }
    let tip_alpha = kui_ui::clamp01(tip_alpha_raw);
    if any_moving { ui.request_animation_frame(); }

    let prim_metric = s.primary_order_metric();
    let cols_row = build_company_columns(
        ui,
        base,
        s.companies,
        bar_heights[0..n_comp],
        col_alphas[0..n_comp],
        hovered_idx,
        metric,
        prim_metric,
        card_bg,
        p,
    );

    let gridlines = kui_ui::div(ui)
        .absolute()
        .inset_0()
        .flex_col()
        .justify_between()
        .child(kui_ui::div(ui).w_full().h(1.0).flex_none().bg(grid_c))
        .child(kui_ui::div(ui).w_full().h(1.0).flex_none().bg(grid_c))
        .child(kui_ui::div(ui).w_full().h(1.0).flex_none().bg(grid_c));

    var plot_box = kui_ui::div(ui)
        .id_u64(plot_eid(base))
        .flex_1()
        .min_w_0()
        .h_full()
        .relative()
        .child(gridlines)
        .child(cols_row);

    if !has_usage {
        plot_box = plot_box.child(
            kui_ui::div(ui)
                .absolute()
                .inset_0()
                .flex_row()
                .items_center()
                .justify_center()
                .child(
                    kui_ui::div(ui)
                        .px_pad(10.0)
                        .bg(card_bg)
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "No usage this week", "本周暂无用量"))
                                .text_size(12.5)
                                .text_color(p.muted)
                                .whitespace_nowrap()
                        )
                )
        );
    }

    if has_hover {
        let comp = s.companies[hovered_idx];
        let comp_total = comp.total(metric);
        let base_c = if comp.has_color { comp.color } else { default_company_color(comp.id, hovered_idx) };
        let order = ordered_model_indices(comp.models, prim_metric);
        let brand_key: const u8[:] = if comp.has_brand { comp.brand } else { comp.id };
        let logo_el, has_logo = provider_artwork_el(ui, brand_key, 13.0, p.ink);

        var tip_hdr = kui_ui::div(ui)
            .mb(6.0)
            .flex_row()
            .items_center()
            .gap(6.0);
        if has_logo { tip_hdr = tip_hdr.child(logo_el); }
        tip_hdr = tip_hdr.child(kui::pro_swap_label(ui, tip_comp_eid(base), comp.name, 12.5, p.ink, true));

        let model_rows = build_tooltip_model_rows(
            ui,
            comp.models,
            order,
            comp_total,
            metric,
            base_c,
            card_bg,
            line,
            p,
        );

        let tot_spec = scaled_rolling_spec(comp_total, metric);
        let tip_footer = kui_ui::div(ui)
            .mt(6.0)
            .pt(6.0)
            .border_t_1()
            .border_color(line)
            .flex_row()
            .items_center()
            .justify_between()
            .child(kui_ui::text_el(ui, kui::tr(ui, "Total", "小计")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
            .child(rolling_number_el(
                ui,
                tip_tot_eid(base),
                tot_spec.val,
                tot_spec.decimals,
                tot_spec.prefix,
                tot_spec.suffix,
                12.0,
                true,
                p.strong,
            ));

        let tip_card = kui_ui::div(ui)
            .w(card_w)
            .px_pad(12.0)
            .py_pad(10.0)
            .rounded(10.0)
            .bg(pop_bg)
            .border_1()
            .border_color(p.line_strong)
            .shadow_lg()
            .flex_col()
            .child(tip_hdr)
            .child(model_rows)
            .child(tip_footer);

        plot_box = plot_box.child(
            kui_ui::div(ui)
                .absolute()
                .overlay()
                .top(24.0 + 3.0 * (1.0 - tip_alpha))
                .left(tip_left_px)
                .opacity(tip_alpha)
                .child(tip_card)
        );
    }

    let y_top = format_compact_clean(ceil_val, metric);
    let y_mid = format_compact_clean(ceil_val * 0.5, metric);
    let y_bot: const u8[:] = if metric == UsageMetric.Cost { "$0" } else { "0" };

    let y_axis = kui_ui::div(ui)
        .w(34.0)
        .h_full()
        .flex_none()
        .flex_col()
        .justify_between()
        .items_end()
        .child(kui_ui::text_el(ui, y_top).text_size(12.0).line_height(16.0).text_color(p.muted).whitespace_nowrap())
        .child(kui_ui::text_el(ui, y_mid).text_size(12.0).line_height(16.0).text_color(p.muted).whitespace_nowrap())
        .child(kui_ui::text_el(ui, y_bot).text_size(12.0).line_height(16.0).text_color(p.muted).whitespace_nowrap());

    let chart_row = kui_ui::div(ui)
        .w_full()
        .flex_none()
        .h(chart_h)
        .flex_row()
        .items_stretch()
        .gap(10.0)
        .child(y_axis)
        .child(plot_box);

    // 7. Provider axis row
    let axis_row = build_axis_row(ui, s.companies, col_alphas[0..n_comp], hovered_idx, p);

    // 8. Outer card + optional 2x2 tasks breakdown
    var card = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .aria_label(title_text)
        .tab_index(0)
        .focus_ring(p.focus)
        .w_full()
        .max_w(560.0)
        .rounded(12.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .shadow(pro_card_shadow_token(dark))
        .px_pad(20.0)
        .pt(18.0)
        .pb(16.0)
        .flex_col()
        .child(header)
        .child(chart_row)
        .child(axis_row);

    if s.task_kinds.len > 0 {
        let shares = s.task_shares(hovered_idx, metric);
        var tasks_heading = kui_ui::div(ui);
        if has_hover {
            let comp = s.companies[hovered_idx];
            let brand_key: const u8[:] = if comp.has_brand { comp.brand } else { comp.id };
            let logo_el, has_logo = provider_artwork_el(ui, brand_key, 12.0, p.ink);
            let h_lbl = str(kui::tr(ui, "Tasks for", "任务分布 ·"), " ", comp.name);
            var h_row = kui_ui::div(ui)
                .px_pad(8.0)
                .flex_row()
                .items_center()
                .gap(5.0);
            if has_logo { h_row = h_row.child(logo_el); }
            tasks_heading = h_row.child(kui::pro_swap_label(ui, tasks_head_eid(base), h_lbl, 12.0, p.ink, true));
        } else {
            tasks_heading = kui_ui::div(ui)
                .px_pad(8.0)
                .flex_row()
                .items_center()
                .child(kui::pro_swap_label(
                    ui,
                    tasks_head_eid(base),
                    kui::tr(ui, "Tasks across all models", "全部模型任务分布"),
                    12.0,
                    p.muted,
                    false,
                ));
        }

        let tasks_grid = build_tasks_grid(ui, base, s.task_kinds, shares, has_usage, p);
        card = card.child(
            kui_ui::div(ui)
                .mt(16.0)
                .ml(-8.0)
                .mr(-8.0)
                .pt(12.0)
                .border_t_1()
                .border_color(line)
                .flex_col()
                .gap(6.0)
                .child(tasks_heading)
                .child(tasks_grid)
        );
    }

    card
}

// --- Session-Isolated Preview Demo (previews[16] + begin_demo) ---

var previews: ModelUsage[16] = [ModelUsage {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("model-usage"); }
    buf48(str("model-usage-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let mu .= previews[slot];
    if kui_ui::begin_demo(ui, PREVIEW_DEMO_KEYS[slot]) {
        let sid = preview_slot_id(slot);
        init_default(mu, sid);
    }
    mu.render(ui)
}
