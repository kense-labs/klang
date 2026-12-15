// PromptExplorerScreen — AI prompt and keyword explorer with drifting atmospheric light hero,
// single/URL/bulk multi-line LongEditor composer, floating combobox completion listbox,
// per-engine breakdown inspector, loading skeletons, empty states, and side-by-side
// Popular & Trending sparkline tables inside full AppShell or standalone mode.
// 1:1 source-level pure-K port of KUI registry/src/components/prompt_explorer.rs.

namespace kui_prompt_explorer;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.draw;
import engine.path;
import engine.style;
import engine.text;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.editor;
import primitives.family;
import primitives.pro_icons;
import components.pro_chrome;
import components.app_shell;

const ARROW_UP_SVG: const u8[:] = "<path d=\"M12 5.5V19\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"2\"></path><path d=\"M18 11C18 11 13.5811 5.00001 12 5C10.4188 4.99999 6 11 6 11\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"2\"></path>";

const ARROW_DOWN_SVG: const u8[:] = "<path d=\"M12 18.502V5.00195\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"2\"></path><path d=\"M18 13.002C18 13.002 13.5811 19.0019 12 19.002C10.4188 19.002 6 13.002 6 13.002\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"2\"></path>";

const CHART_RISING_SVG: const u8[:] = "<path d=\"M21 21H10C6.70017 21 5.05025 21 4.02513 19.9749C3 18.9497 3 17.2998 3 14V3\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"1.9\"></path><path d=\"M7.99707 16.999C11.5286 16.999 18.9122 15.5348 18.6979 6.43269M16.4886 8.04302L18.3721 6.14612C18.5656 5.95127 18.8798 5.94981 19.0751 6.14286L20.9971 8.04302\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

const CHART_FALLING_SVG: const u8[:] = "<path d=\"M21 21H10C6.70017 21 5.05025 21 4.02513 19.9749C3 18.9497 3 17.2998 3 14V3\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"1.9\"></path><path d=\"M6.99707 5.99902C10.5286 5.999 17.9122 7.46328 17.6979 16.5654M15.4886 14.955L17.3721 16.8519C17.5656 17.0468 17.8798 17.0482 18.0751 16.8552L19.9971 14.955\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

const HERO_TEX_W: i32 = 160;
const HERO_TEX_H: i32 = 88;
const MAX_CATALOG: i64 = 48;
const MAX_COLUMN_ITEMS: i64 = 16;
const MAX_BULK_RESULTS: i64 = 24;
const MAX_EVENTS: i64 = 16;

// --- Public Enums, Data Models & Events (1:1 Rust Parity) ---

enum PromptAnalyseMode {
    Keyword,
    Url,
}

fn mode_all() -> PromptAnalyseMode[2] {
    [PromptAnalyseMode.Keyword, PromptAnalyseMode.Url]
}

fn mode_slug(m: PromptAnalyseMode) -> const u8[:] {
    match m {
        Keyword => "keyword",
        Url => "url",
    }
}

fn mode_label(m: PromptAnalyseMode, ui: const kui_ui::Ui&) -> const u8[:] {
    match m {
        Keyword => kui::tr(ui, "Prompts and keywords", "提问与关键词"),
        Url => kui::tr(ui, "A page's address", "网页地址"),
    }
}

enum PromptTrendDirection {
    Rising,
    Falling,
}

fn trend_all() -> PromptTrendDirection[2] {
    [PromptTrendDirection.Rising, PromptTrendDirection.Falling]
}

fn trend_slug(d: PromptTrendDirection) -> const u8[:] {
    match d {
        Rising => "rising",
        Falling => "falling",
    }
}

fn trend_label(d: PromptTrendDirection, ui: const kui_ui::Ui&) -> const u8[:] {
    match d {
        Rising => kui::tr(ui, "Rising", "上升趋势"),
        Falling => kui::tr(ui, "Falling", "下降趋势"),
    }
}

// One prompt suggestion or keyword entry with id, monthly volume, delta, and 12-month sparkline.
struct PromptKeywordItem {
    id: u8[..64] = [],
    text: u8[..128] = [],
    volume: i64 = 0,
    change: i64 = 0,
    trend: i64[12] = [0; 12],
}

// One analysed prompt row returned when running "Analyse".
struct PromptAnalysisRow {
    text: u8[..128] = [],
    volume: i64 = 0,
    change: i64 = 0,
    trend: i64[12] = [0; 12],
    share: f32 = 0.0,
}

// All 6 typed events emitted by PromptExplorerScreen.
enum PromptExplorerEvent {
    Navigate { label: u8[..64] },
    ModeChanged { mode: PromptAnalyseMode },
    BulkToggled { enabled: bool },
    TrendDirectionChanged { direction: PromptTrendDirection },
    Analyse { count: i64, mode: PromptAnalyseMode, first_prompt: u8[..128] },
    ClearAnalysis,
}

// --- Fixed-Buffer & String Helpers ---

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn buf64(s: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    var n = min(s.len, 64);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf128(s: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    var n = min(s.len, 128);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf256(s: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    var n = min(s.len, 256);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(s[0..n]); }
    out
}

fn is_ws_byte(b: u8) -> bool {
    b == ' ' || b == '\t' || b == '\r' || b == '\n'
}

fn trim_ws(s: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    var hi: i64 = s.len;
    while lo < hi && is_ws_byte(s[lo]) { lo += 1; }
    while hi > lo && is_ws_byte(s[hi - 1]) { hi -= 1; }
    s[lo..hi]
}

fn ascii_lower(b: u8) -> u8 {
    if b >= 'A' && b <= 'Z' { return b + 32; }
    b
}

fn eq_ci(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len {
        if ascii_lower(a[i]) != ascii_lower(b[i]) { return false; }
    }
    true
}

fn starts_with_ci(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 || needle.len > hay.len { return false; }
    for i in 0..needle.len {
        if ascii_lower(hay[i]) != ascii_lower(needle[i]) { return false; }
    }
    true
}

fn find_ci(hay: const u8[:], needle: const u8[:]) -> i64 {
    if needle.len == 0 || needle.len > hay.len { return -1; }
    for i in 0..(hay.len - needle.len + 1) {
        var ok = true;
        for j in 0..needle.len {
            if ascii_lower(hay[i + j]) != ascii_lower(needle[j]) {
                ok = false;
                break;
            }
        }
        if ok { return i; }
    }
    -1
}

// --- Canonical Math, Formatting & Synthesis (Bit-for-Bit Parity with Rust) ---

fn js_u32(val: f64) -> u32 {
    let modulus: f64 = 4294967296.0;
    var rem: f64 = val - floor(val / modulus) * modulus;
    if rem < 0.0 { rem += modulus; }
    rem as u32
}

// Generate the canonical 12-point monthly sparkline series for (text, volume, change).
// Uses exact UTF-16 code-unit hashing + IEEE-754 f64 LCG + floor(val + 0.5) matching Rust.
fn deterministic_trend(text: const u8[:], volume: i64, change: i64) -> i64[12] {
    var r: u32 = 0;
    var off: i64 = 0;
    while off < text.len {
        let cp, nxt = kui_ui::utf8_next(text, off);
        if nxt <= off { off += 1; } else { off = nxt; }
        if cp <= 0xFFFF {
            r = js_u32(r * 31.0 + cp);
        } else {
            let adj = cp - 0x10000;
            let hi = 0xD800 + (adj >> 10);
            let lo = 0xDC00 + (adj & 0x3FF);
            r = js_u32(r * 31.0 + hi);
            r = js_u32(r * 31.0 + lo);
        }
    }
    let vol_f: f64 = if volume < 0 { 0.0 } else { volume };
    let start_raw: f64 = vol_f - change * 6.0;
    let start: f64 = if start_raw > 1.0 { start_raw } else { 1.0 };
    var out: i64[12] = [0; 12];
    for n in 0..12 {
        r = js_u32(r * 1103515245.0 + 12345.0);
        let unit: f64 = r / 4294967296.0;
        let frac: f64 = n / 11.0;
        let jitter: f64 = (unit - 0.5) * vol_f * 0.12;
        let raw: f64 = floor(start + (vol_f - start) * frac + jitter + 0.5);
        out[n] = if raw <= 0.0 { 0 } else { raw as i64 };
    }
    out
}

fn keyword_item(id_s: const u8[:], text_s: const u8[:], volume: i64, change: i64) -> PromptKeywordItem {
    PromptKeywordItem {
        id: buf64(id_s),
        text: buf128(text_s),
        volume: volume,
        change: change,
        trend: deterministic_trend(text_s, volume, change),
    }
}

fn with_trend(item: PromptKeywordItem, trend: const i64[12]) -> PromptKeywordItem {
    var out = item;
    out.trend = trend;
    out
}

fn analysis_row(text: const u8[:], volume: i64, change: i64, trend: const i64[12], share: f32) -> PromptAnalysisRow {
    PromptAnalysisRow {
        text: buf128(text),
        volume: volume,
        change: change,
        trend: trend,
        share: kui_ui::clamp01(share),
    }
}

fn format_scaled_1dec(val_times_10: i64, suffix: const u8[:]) -> u8[..16] {
    var out: u8[..16] = [];
    let whole = val_times_10 / 10;
    let dec = val_times_10 % 10;
    let s = if dec == 0 { str(whole, suffix) } else { str(whole, ".", dec, suffix) };
    let n = min(s.len, 16);
    if n > 0 { out.append(s[0..n]); }
    out
}

// Exact upstream formatter: 205_000 -> "205k", 88_100 -> "88.1k", 2_100 -> "2.1k", 35_000 -> "35k", 1_260_000 -> "1.3M".
fn format_volume(value: i64) -> u8[..16] {
    let av = if value < 0 { -value } else { value };
    if av >= 999950000 {
        let t10 = (av + 50000000) / 100000000;
        return format_scaled_1dec(t10, "B");
    }
    if av >= 999950 {
        let t10 = (av + 50000) / 100000;
        return format_scaled_1dec(t10, "M");
    }
    if av >= 100000 {
        var out: u8[..16] = [];
        let k = (av + 500) / 1000;
        let s = str(k, "k");
        let n = min(s.len, 16);
        if n > 0 { out.append(s[0..n]); }
        return out;
    }
    if av >= 1000 {
        let t10 = (av + 50) / 100;
        return format_scaled_1dec(t10, "k");
    }
    var out: u8[..16] = [];
    let s = str(av);
    let n = min(s.len, 16);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn format_prompt_volume(value: i64) -> u8[..16] {
    format_volume(value)
}

fn format_signed_delta(change: i64) -> u8[..20] {
    var out: u8[..20] = [];
    if change == 0 {
        out.append("0");
        return out;
    }
    let mag = format_volume(change);
    let s = if change > 0 { str("+", mag) } else { str("−", mag) };
    let n = min(s.len, 20);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn synthesize_engine_breakdown(query: const u8[:], base_share: f32) -> f32[4] {
    var h: u32 = 2166136261;
    for b in query {
        h = (h ^ b) * 16777619;
    }
    let o0: f32 = ((h & 31) as i64 - 15) * 0.008;
    let o1: f32 = (((h >> 5) & 31) as i64 - 14) * 0.009;
    let o2: f32 = (((h >> 10) & 31) as i64 - 16) * 0.007;
    let o3: f32 = (((h >> 15) & 31) as i64 - 15) * 0.008;
    [
        kui_ui::clampf(base_share + o0 + 0.04, 0.02, 0.96),
        kui_ui::clampf(base_share + o1 + 0.01, 0.02, 0.94),
        kui_ui::clampf(base_share + o2 - 0.03, 0.01, 0.92),
        kui_ui::clampf(base_share + o3 - 0.01, 0.02, 0.94),
    ]
}

fn synthesize_prompt_result(query: const u8[:], catalog: const PromptKeywordItem[:]) -> PromptAnalysisRow {
    let trimmed = trim_ws(query);
    var hash: u32 = 0;
    var off: i64 = 0;
    while off < trimmed.len {
        let cp, nxt = kui_ui::utf8_next(trimmed, off);
        if nxt <= off { off += 1; } else { off = nxt; }
        if cp <= 0xFFFF {
            hash = hash * 33 + cp;
        } else {
            let adj = cp - 0x10000;
            let hi = 0xD800 + (adj >> 10);
            let lo = 0xDC00 + (adj & 0x3FF);
            hash = hash * 33 + hi;
            hash = hash * 33 + lo;
        }
    }

    var vol: i64 = 800 + ((hash % 64000) as i64);
    var chg: i64 = (((hash >> 5) % 4000) as i64) - 1400;
    var matched_idx: i64 = -1;
    for i in 0..catalog.len {
        if eq_ci(catalog[i].text, trimmed) {
            vol = catalog[i].volume;
            chg = catalog[i].change;
            matched_idx = i;
            break;
        }
    }
    let trend = if matched_idx >= 0 {
        catalog[matched_idx].trend
    } else {
        deterministic_trend(trimmed, vol, chg)
    };
    let sh_num: f32 = ((hash >> 9) % 70);
    let share = kui_ui::clamp01(sh_num / 100.0 + 0.04);
    analysis_row(trimmed, vol, chg, trend, share)
}

fn rank_suggestions(
    query: const u8[:],
    mode: PromptAnalyseMode,
    catalog: const PromptKeywordItem[:],
) -> PromptKeywordItem[..5] {
    var out: PromptKeywordItem[..5] = [];
    let trimmed = trim_ws(query);
    if trimmed.len == 0 || mode == PromptAnalyseMode.Url {
        return out;
    }
    for i in 0..catalog.len {
        if out.len >= 5 { break; }
        if starts_with_ci(catalog[i].text, trimmed) {
            out.push(catalog[i]);
        }
    }
    for i in 0..catalog.len {
        if out.len >= 5 { break; }
        if !starts_with_ci(catalog[i].text, trimmed) && find_ci(catalog[i].text, trimmed) >= 0 {
            out.push(catalog[i]);
        }
    }
    out
}

fn rank_prompt_suggestions(
    query: const u8[:],
    mode: PromptAnalyseMode,
    catalog: const PromptKeywordItem[:],
) -> PromptKeywordItem[..5] {
    rank_suggestions(query, mode, catalog)
}

// --- Canonical Default Datasets ---

fn default_prompt_catalog() -> PromptKeywordItem[..48] {
    var out: PromptKeywordItem[..48] = [];
    out.push(keyword_item("northwind ai visibility", "northwind ai visibility", 549400, 76200));
    out.push(keyword_item("northwind ai", "northwind ai", 35000, -2700));
    out.push(keyword_item("northwind against semrush", "northwind against semrush", 6400, 1500));
    out.push(keyword_item("northwind pricing", "northwind pricing", 18900, 2100));
    out.push(keyword_item("northwind vs semrush", "northwind vs semrush", 195000, 2100));
    out.push(keyword_item("northwind review", "northwind review", 12300, 900));
    out.push(keyword_item("northwind alternatives", "northwind alternatives", 9800, -400));
    out.push(keyword_item("generative ai tools", "generative ai tools", 135000, 2100));
    out.push(keyword_item("generative ai", "generative ai", 97000, 1800));
    out.push(keyword_item("generative engine optimization", "generative engine optimization", 41200, 6900));
    out.push(keyword_item("geo", "geo", 133000, -2100));
    out.push(keyword_item("geo vs seo", "geo vs seo", 28400, 3300));
    out.push(keyword_item("aeo", "aeo", 120000, 1400));
    out.push(keyword_item("aeo tools", "aeo tools", 22700, 4100));
    out.push(keyword_item("answer engine optimization", "answer engine optimization", 58600, 5200));
    out.push(keyword_item("ai search visibility", "ai search visibility", 47300, 7800));
    out.push(keyword_item("ai content optimization", "ai content optimization", 64000, 6400));
    out.push(keyword_item("ai overviews tracking", "ai overviews tracking", 15600, 2600));
    out.push(keyword_item("google ai overviews", "google ai overviews", 70000, 2900));
    out.push(keyword_item("boost ai visibility", "boost ai visibility", 72000, 3400));
    out.push(keyword_item("best seo tools 2026", "best seo tools 2026", 88100, -5600));
    out.push(keyword_item("seo", "seo", 42000, 7100));
    out.push(keyword_item("seo vs aeo", "seo vs aeo", 108000, -2100));
    out.push(keyword_item("chatgpt brand mentions", "chatgpt brand mentions", 19800, 4400));
    out.push(keyword_item("chatgpt rank tracking", "chatgpt rank tracking", 11400, 2300));
    out.push(keyword_item("perplexity citations", "perplexity citations", 8900, 1900));
    out
}

fn default_popular_keywords() -> PromptKeywordItem[..16] {
    var out: PromptKeywordItem[..16] = [];
    out.push(keyword_item("Northwind ai", "Northwind ai", 205000, 2100));
    out.push(keyword_item("northwind vs semrush", "northwind vs semrush", 195000, 2100));
    out.push(keyword_item("northwind ai visibility", "northwind ai visibility", 147000, 2100));
    out.push(keyword_item("geo", "geo", 133000, -2100));
    out.push(keyword_item("aeo", "aeo", 131000, 2100));
    out.push(keyword_item("seo vs aeo", "seo vs aeo", 108000, -2100));
    out.push(keyword_item("boost ai visibility", "boost ai visibility", 114000, 2100));
    out
}

fn default_rising_keywords() -> PromptKeywordItem[..16] {
    var out: PromptKeywordItem[..16] = [];
    out.push(keyword_item("generative ai tools", "generative ai tools", 135000, 2100));
    out.push(keyword_item("aeo", "aeo", 120000, 1400));
    out.push(keyword_item("generative ai", "generative ai", 97000, 1800));
    out.push(keyword_item("boost ai visibility", "boost ai visibility", 72000, 3400));
    out.push(keyword_item("google ai overviews", "google ai overviews", 70000, 2900));
    out.push(keyword_item("ai content optimization", "ai content optimization", 64000, 6400));
    out.push(keyword_item("seo", "seo", 42000, 7100));
    out
}

fn default_falling_keywords() -> PromptKeywordItem[..16] {
    var out: PromptKeywordItem[..16] = [];
    out.push(keyword_item("best seo tools 2026", "best seo tools 2026", 88100, -5600));
    out.push(keyword_item("geo", "geo", 133000, -2100));
    out.push(keyword_item("seo vs aeo", "seo vs aeo", 108000, -2100));
    out.push(keyword_item("northwind ai", "northwind ai", 35000, -2700));
    out.push(keyword_item("keyword research tool", "keyword research tool", 51200, -1900));
    out.push(keyword_item("backlink checker", "backlink checker", 33800, -1400));
    out.push(keyword_item("rank tracker", "rank tracker", 27500, -1100));
    out
}

// --- Multi-Layer Drifting Atmospheric Hero Aurora (160x88 RGBA8, 1:1 with Rust) ---

struct HeroGlowCache {
    valid: bool = false,
    dark: bool = false,
    pr: u8 = 0,
    pg: u8 = 0,
    pb: u8 = 0,
    static_pose: bool = false,
    step: i64 = -1,
    wq: i64 = 0,
    hq: i64 = 0,
    pixels: u8[56320] = [0; 56320], // 160 * 88 * 4
}

var hero_glow_cache: HeroGlowCache = HeroGlowCache {};

fn radial_falloff(u: f32, v: f32, cx: f32, cy: f32, rx: f32, ry: f32, stop: f32) -> f32 {
    let dx = (u - cx) / max(0.01, rx);
    let dy = (v - cy) / max(0.01, ry);
    let dist = sqrt(dx * dx + dy * dy) / max(0.01, stop);
    let t = kui_ui::clamp01(1.0 - dist);
    t * t * (3.0 - 2.0 * t)
}

fn rasterize_hero_glow_into(
    dark: bool,
    panel_rgba: u8[4],
    elapsed: f32,
    hero_w: f32,
    hero_h: f32,
    out: u8[56320]&,
) {
    let tau: f32 = 6.2831853;
    let wa = (elapsed / 9.0) * tau * 0.5;
    let wb = (elapsed / 11.0) * tau * 0.5;
    let wc = (elapsed / 13.0) * tau * 0.5;

    let ax = 0.10 * sin(wa);
    let ay = -0.045 * cos(wa);
    let ascale = 1.0 + 0.06 * sin(wa * 1.3);

    let bx = -0.08 * sin(wb);
    let by = 0.04 * cos(wb);
    let brot = 0.09 * sin(wb);
    let cos_r = cos(brot);
    let sin_r = sin(brot);

    let cx_off = -0.09 * cos(wc);
    let cy_off = 0.045 * sin(wc);

    let page_r: f32 = panel_rgba[0] / 255.0;
    let page_g: f32 = panel_rgba[1] / 255.0;
    let page_b: f32 = panel_rgba[2] / 255.0;

    let bayer: f32[16] = [
        0.0, 8.0, 2.0, 10.0,
        12.0, 4.0, 14.0, 6.0,
        3.0, 11.0, 1.0, 9.0,
        15.0, 7.0, 13.0, 5.0,
    ];
    let hw = max(40.0, hero_w);
    let hh = max(40.0, hero_h);
    let corner_r: f32 = 12.0;

    for y in 0..88 {
        let v: f32 = (y + 0.5) / 88.0;
        let py_px: f32 = v * hh;
        let mask: f32 = if v <= 0.50 {
            1.0
        } else if v >= 0.94 {
            0.0
        } else {
            let mt = kui_ui::clamp01((0.94 - v) / 0.44);
            mt * mt * (3.0 - 2.0 * mt)
        };
        for x in 0..160 {
            let u: f32 = (x + 0.5) / 160.0;
            let ua = 0.5 + (u - 0.5 - ax) / ascale;
            let va = 0.5 + (v - 0.5 - ay) / ascale;

            let du = u - 0.5 - bx;
            let dv = v - 0.5 - by;
            let ub = 0.5 + du * cos_r - dv * sin_r;
            let vb = 0.5 + du * sin_r + dv * cos_r;

            let uc = u - cx_off;
            let vc = v - cy_off;

            var cr: f32 = 0.0;
            var cg: f32 = 0.0;
            var cb: f32 = 0.0;

            if dark {
                cr = 21.0 / 255.0;
                cg = 26.0 / 255.0;
                cb = 56.0 / 255.0;

                let lr = (23.0 + 7.0 * va) / 255.0;
                let lg = (29.0 + 9.0 * va) / 255.0;
                let lb = (62.0 + 10.0 * va) / 255.0;
                cr = cr * 0.16 + lr * 0.84;
                cg = cg * 0.16 + lg * 0.84;
                cb = cb * 0.16 + lb * 0.84;

                let a1 = 0.62 * radial_falloff(ua, va, 0.16, 0.54, 0.78, 0.94, 0.72);
                cr = cr * (1.0 - a1) + (76.0 / 255.0) * a1;
                cg = cg * (1.0 - a1) + (134.0 / 255.0) * a1;
                cb = cb * (1.0 - a1) + (248.0 / 255.0) * a1;

                let a2 = 0.42 * radial_falloff(ua, va, 0.50, 0.28, 0.85, 0.72, 0.68);
                cr = cr * (1.0 - a2) + (64.0 / 255.0) * a2;
                cg = cg * (1.0 - a2) + (118.0 / 255.0) * a2;
                cb = cb * (1.0 - a2) + (236.0 / 255.0) * a2;

                let a3 = 0.42 * radial_falloff(ua, va, 0.85, 0.54, 0.68, 0.84, 0.74);
                cr = cr * (1.0 - a3) + (66.0 / 255.0) * a3;
                cg = cg * (1.0 - a3) + (178.0 / 255.0) * a3;
                cb = cb * (1.0 - a3) + (224.0 / 255.0) * a3;

                let flank = kui_ui::clampf(abs(ub - 0.50) * 1.55, 0.22, 1.0);
                let sw = 0.5 + 0.5 * (sin(ub * 4.2 + vb * 2.1) * 0.6 + cos(ub * 7.5 - vb * 3.4) * 0.4);
                let silk = flank * sw * kui_ui::clamp01(1.0 - abs(vb - 0.38) * 1.05);
                cr = kui_ui::clamp01(cr + 0.14 * silk);
                cg = kui_ui::clamp01(cg + 0.22 * silk);
                cb = kui_ui::clamp01(cb + 0.38 * silk);

                let a4 = 0.38 * radial_falloff(uc, vc, 0.85, 0.80, 1.18, 1.18, 0.68);
                cr = cr * (1.0 - a4) + (126.0 / 255.0) * a4;
                cg = cg * (1.0 - a4) + (98.0 / 255.0) * a4;
                cb = cb * (1.0 - a4) + (232.0 / 255.0) * a4;

                let a5 = 0.38 * radial_falloff(uc, vc, 0.14, 0.22, 1.14, 1.14, 0.64);
                cr = cr * (1.0 - a5) + (72.0 / 255.0) * a5;
                cg = cg * (1.0 - a5) + (112.0 / 255.0) * a5;
                cb = cb * (1.0 - a5) + (218.0 / 255.0) * a5;
            } else {
                cr = 232.0 / 255.0;
                cg = 240.0 / 255.0;
                cb = 1.0;

                let wr = 1.0 - 0.02 * va;
                let wg = 1.0 - 0.015 * va;
                let wb_c = 1.0 - 0.005 * va;
                cr = cr * 0.48 + wr * 0.52;
                cg = cg * 0.48 + wg * 0.52;
                cb = cb * 0.48 + wb_c * 0.52;

                let a1 = 0.56 * radial_falloff(ua, va, 0.12, 0.62, 0.72, 0.92, 0.76);
                cr = cr * (1.0 - a1) + (104.0 / 255.0) * a1;
                cg = cg * (1.0 - a1) + (166.0 / 255.0) * a1;
                cb = cb * (1.0 - a1) + (244.0 / 255.0) * a1;

                let a2 = 0.44 * radial_falloff(ua, va, 0.86, 0.58, 0.64, 0.82, 0.76);
                cr = cr * (1.0 - a2) + (118.0 / 255.0) * a2;
                cg = cg * (1.0 - a2) + (212.0 / 255.0) * a2;
                cb = cb * (1.0 - a2) + (238.0 / 255.0) * a2;

                let flank = kui_ui::clampf(abs(ub - 0.50) * 1.75, 0.18, 1.0);
                let sw = 0.5 + 0.5 * (sin(ub * 4.4 + vb * 2.0) * 0.65 + cos(ub * 7.2 - vb * 3.1) * 0.35);
                let silk = flank * sw * kui_ui::clamp01(1.0 - abs(vb - 0.42) * 1.05);
                let a3 = 0.36 * silk;
                cr = cr * (1.0 - a3) + (154.0 / 255.0) * a3;
                cg = cg * (1.0 - a3) + (192.0 / 255.0) * a3;
                cb = cb * (1.0 - a3) + (250.0 / 255.0) * a3;

                let a4 = 0.46 * radial_falloff(uc, vc, 0.85, 0.84, 1.18, 1.18, 0.66);
                cr = cr * (1.0 - a4) + (218.0 / 255.0) * a4;
                cg = cg * (1.0 - a4) + (200.0 / 255.0) * a4;
                cb = cb * (1.0 - a4) + 1.0 * a4;

                let a5 = 0.48 * radial_falloff(uc, vc, 0.14, 0.24, 1.12, 1.12, 0.62);
                cr = cr * (1.0 - a5) + (204.0 / 255.0) * a5;
                cg = cg * (1.0 - a5) + (229.0 / 255.0) * a5;
                cb = cb * (1.0 - a5) + 1.0 * a5;
            }

            // Smooth top-left & top-right 12px corner rounding + bottom v=0.50..0.94 mask
            var eff_mask = mask;
            if py_px < corner_r {
                let px_px: f32 = u * hw;
                var corner_dx: f32 = 0.0;
                if px_px < corner_r {
                    corner_dx = corner_r - px_px;
                } else if px_px > hw - corner_r {
                    corner_dx = px_px - (hw - corner_r);
                }
                if corner_dx > 0.0 {
                    let corner_dy = corner_r - py_px;
                    let cdist = sqrt(corner_dx * corner_dx + corner_dy * corner_dy);
                    let cov = kui_ui::clamp01(corner_r + 1.0 - cdist);
                    eff_mask *= cov;
                }
            }

            let out_r = page_r * (1.0 - eff_mask) + cr * eff_mask;
            let out_g = page_g * (1.0 - eff_mask) + cg * eff_mask;
            let out_b = page_b * (1.0 - eff_mask) + cb * eff_mask;
            let dither = (bayer[(y & 3) * 4 + (x & 3)] / 16.0 - 0.5) * 0.75;

            let dst = (y * 160 + x) * 4;
            out[dst] = kui_ui::clampf(out_r * 255.0 + dither + 0.5, 0.0, 255.0) as u8;
            out[dst + 1] = kui_ui::clampf(out_g * 255.0 + dither + 0.5, 0.0, 255.0) as u8;
            out[dst + 2] = kui_ui::clampf(out_b * 255.0 + dither + 0.5, 0.0, 255.0) as u8;
            out[dst + 3] = 255;
        }
    }
}

fn render_hero_glow(
    ui: kui_ui::Ui&,
    dark: bool,
    page_surface: kgpui::Hsla,
    hero_w: f32,
    hero_h: f32,
    elapsed: f32,
    rm: bool,
) -> kui_ui::El {
    let animate = !rm;
    if animate {
        ui.request_animation_frame();
    }
    let panel_rgba = kui_ui::to_u8_rgba(page_surface);
    let step: i64 = if animate { floor(elapsed * 30.0) as i64 } else { 0 };
    let wq: i64 = (max(40.0, hero_w) / 16.0) as i64;
    let hq: i64 = (max(40.0, hero_h) / 16.0) as i64;
    if !hero_glow_cache.valid
        || hero_glow_cache.dark != dark
        || hero_glow_cache.pr != panel_rgba[0]
        || hero_glow_cache.pg != panel_rgba[1]
        || hero_glow_cache.pb != panel_rgba[2]
        || hero_glow_cache.static_pose != !animate
        || hero_glow_cache.step != step
        || hero_glow_cache.wq != wq
        || hero_glow_cache.hq != hq
    {
        rasterize_hero_glow_into(
            dark,
            panel_rgba,
            if animate { elapsed } else { 0.0 },
            hero_w,
            hero_h,
            hero_glow_cache.pixels,
        );
        hero_glow_cache.valid = true;
        hero_glow_cache.dark = dark;
        hero_glow_cache.pr = panel_rgba[0];
        hero_glow_cache.pg = panel_rgba[1];
        hero_glow_cache.pb = panel_rgba[2];
        hero_glow_cache.static_pose = !animate;
        hero_glow_cache.step = step;
        hero_glow_cache.wq = wq;
        hero_glow_cache.hq = hq;
    }
    kui_ui::raster_el(ui, hero_w, hero_h, HERO_TEX_W, HERO_TEX_H, hero_glow_cache.pixels)
        .absolute()
        .inset_0()
        .w_full()
        .h_full()
}

// --- Screen Struct, Constructors, Builders & State Mutators ---

struct PromptExplorerScreen {
    id_str: const u8[:] = "prompt-explorer",
    standalone: bool = false,
    layout: kui::AppShellLayout = kui::AppShellLayout.Inset,
    shell: kui::AppShell = kui::AppShell {
        id_str: "prompt-explorer-shell",
        layout: kui::AppShellLayout.Inset,
        preset: kui::AppShellPreset.Chat,
        workspace_idx: 2,
        active_nav: 3,
        side_cards: true,
        news_count: 2,
        guide_open: false,
        guide_mask: 1,
        has_work_area: false,
        panel_open: false,
        ..
    },
    workspace: u8[..64] = [],
    user_name: u8[..64] = [],
    user_email: u8[..128] = [],
    has_custom_title: bool = false,
    custom_title: u8[..128] = [],
    prompts: PromptKeywordItem[..48] = [],
    popular: PromptKeywordItem[..16] = [],
    rising: PromptKeywordItem[..16] = [],
    falling: PromptKeywordItem[..16] = [],
    mode: PromptAnalyseMode = PromptAnalyseMode.Keyword,
    bulk: bool = false,
    trend_dir: PromptTrendDirection = PromptTrendDirection.Rising,
    editor: kui::LongEditor = kui::LongEditor { id: 0, mode: kui::InputMode.InlineSingle, .. },
    editor_focused: bool = false,
    dropdown_open: bool = false,
    active_suggestion: i64 = 0,
    last_suggestions: PromptKeywordItem[..5] = [],
    last_typed_token: u8[..128] = [],
    last_bulk_count: i64 = 1,
    has_results: bool = false,
    results: PromptAnalysisRow[..24] = [],
    last_results: PromptAnalysisRow[..24] = [],
    selected_result: i64 = -1,
    has_last_selected: bool = false,
    last_selected_result: PromptAnalysisRow = PromptAnalysisRow {},
    loading: bool = false,
    empty: bool = false,
    toast_kind: i64 = 0,
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    boot_at: f64 = -1.0,
    page_width: f32 = 660.0,
    last_vp_w: f32 = 0.0,
    events: PromptExplorerEvent[..16] = [],
}

fn sync_shell_workspace(s: PromptExplorerScreen&) {
    if s.workspace == "Acme" {
        s.shell.workspace_idx = 0;
        s.shell.custom_workspace = "";
    } else if s.workspace == "Fieldwork" {
        s.shell.workspace_idx = 1;
        s.shell.custom_workspace = "";
    } else if s.workspace == "Northwind" {
        s.shell.workspace_idx = 2;
        s.shell.custom_workspace = "";
    } else {
        // Bound app_shell_page uses the passed `workspace` slice when workspace_idx == 0 and custom_workspace == "".
        s.shell.workspace_idx = 0;
        s.shell.custom_workspace = "";
    }
}

fn init_screen(s: PromptExplorerScreen&, id_str: const u8[:], is_standalone: bool) {
    let base = kui_ui::eid_hash(id_str);
    s.id_str = id_str;
    s.standalone = is_standalone;
    s.layout = kui::AppShellLayout.Inset;
    s.shell = kui::app_shell_new(id_str, kui::AppShellLayout.Inset);
    s.shell.preset = kui::AppShellPreset.Chat;
    s.shell.workspace_idx = 2;
    s.shell.active_nav = 3;
    s.shell.side_cards = true;
    s.shell.news_count = 2;
    s.shell.guide_open = false;
    s.shell.guide_mask = 1;
    s.shell.has_work_area = false;
    s.shell.panel_open = false;
    s.workspace = buf64("Northwind");
    s.user_name = buf64("Alex Morgan");
    s.user_email = buf128("alex@northwind.ai");
    s.has_custom_title = false;
    s.custom_title.resize(0);
    s.prompts = default_prompt_catalog();
    s.popular = default_popular_keywords();
    s.rising = default_rising_keywords();
    s.falling = default_falling_keywords();
    s.mode = PromptAnalyseMode.Keyword;
    s.bulk = false;
    s.trend_dir = PromptTrendDirection.Rising;
    s.editor = kui::LongEditor {
        id: key(base, "composer-ed"),
        mode: kui::InputMode.InlineSingle,
        ..
    };
    s.editor_focused = false;
    s.dropdown_open = false;
    s.active_suggestion = 0;
    s.last_suggestions.resize(0);
    s.last_typed_token.resize(0);
    s.last_bulk_count = 1;
    s.has_results = false;
    s.results.resize(0);
    s.last_results.resize(0);
    s.selected_result = -1;
    s.has_last_selected = false;
    s.last_selected_result = PromptAnalysisRow {};
    s.loading = false;
    s.empty = false;
    s.toast_kind = 0;
    s.toast_timer = kui::ProToastTimer {};
    s.boot_at = kui_ui::now_secs();
    s.page_width = 660.0;
    s.last_vp_w = 0.0;
    s.events.resize(0);
}

fn new(id: const u8[:] = "prompt-explorer") -> PromptExplorerScreen {
    var s = PromptExplorerScreen {};
    init_screen(s, id, false);
    s
}

fn standalone(id: const u8[:] = "prompt-explorer") -> PromptExplorerScreen {
    var s = PromptExplorerScreen {};
    init_screen(s, id, true);
    s
}

fn with_standalone(s: PromptExplorerScreen, is_standalone: bool) -> PromptExplorerScreen {
    var out = s;
    out.standalone = is_standalone;
    out
}

fn with_layout(s: PromptExplorerScreen, layout: kui::AppShellLayout) -> PromptExplorerScreen {
    var out = s;
    out.layout = layout;
    out.shell.layout = layout;
    out
}

fn with_workspace(s: PromptExplorerScreen, workspace: const u8[:]) -> PromptExplorerScreen {
    var out = s;
    out.workspace = buf64(workspace);
    sync_shell_workspace(out);
    out
}

fn with_user(s: PromptExplorerScreen, name: const u8[:], email: const u8[:]) -> PromptExplorerScreen {
    var out = s;
    out.user_name = buf64(name);
    out.user_email = buf128(email);
    out
}

fn with_title(s: PromptExplorerScreen, title: const u8[:]) -> PromptExplorerScreen {
    var out = s;
    out.has_custom_title = true;
    out.custom_title = buf128(title);
    out
}

fn with_prompts(s: PromptExplorerScreen, items: const PromptKeywordItem[:]) -> PromptExplorerScreen {
    var out = s;
    out.prompts.resize(0);
    let n = min(items.len, MAX_CATALOG);
    for i in 0..n {
        out.prompts.push(items[i]);
    }
    out
}

fn with_popular(s: PromptExplorerScreen, items: const PromptKeywordItem[:]) -> PromptExplorerScreen {
    var out = s;
    out.popular.resize(0);
    let n = min(items.len, MAX_COLUMN_ITEMS);
    for i in 0..n {
        out.popular.push(items[i]);
    }
    out
}

fn with_rising(s: PromptExplorerScreen, items: const PromptKeywordItem[:]) -> PromptExplorerScreen {
    var out = s;
    out.rising.resize(0);
    let n = min(items.len, MAX_COLUMN_ITEMS);
    for i in 0..n {
        out.rising.push(items[i]);
    }
    out
}

fn with_falling(s: PromptExplorerScreen, items: const PromptKeywordItem[:]) -> PromptExplorerScreen {
    var out = s;
    out.falling.resize(0);
    let n = min(items.len, MAX_COLUMN_ITEMS);
    for i in 0..n {
        out.falling.push(items[i]);
    }
    out
}

fn with_mode(s: PromptExplorerScreen, m: PromptAnalyseMode) -> PromptExplorerScreen {
    var out = s;
    out.mode = m;
    if m == PromptAnalyseMode.Url {
        out.bulk = false;
    }
    out
}

fn with_bulk_analysis(s: PromptExplorerScreen, bulk: bool) -> PromptExplorerScreen {
    var out = s;
    out.bulk = bulk && out.mode == PromptAnalyseMode.Keyword;
    out
}

fn with_trend_direction(s: PromptExplorerScreen, direction: PromptTrendDirection) -> PromptExplorerScreen {
    var out = s;
    out.trend_dir = direction;
    out
}

fn with_loading(s: PromptExplorerScreen, loading: bool) -> PromptExplorerScreen {
    var out = s;
    out.loading = loading;
    out
}

fn with_empty(s: PromptExplorerScreen, empty: bool) -> PromptExplorerScreen {
    var out = s;
    out.empty = empty;
    out
}

// --- Getters, Mutators & Event Queue ---

fn emit(s: PromptExplorerScreen&, ev: PromptExplorerEvent) {
    if s.events.len >= MAX_EVENTS {
        for i in 1..s.events.len {
            s.events[i - 1] = s.events[i];
        }
        s.events[s.events.len - 1] = ev;
        return;
    }
    s.events.push(ev);
}

fn events(s: const PromptExplorerScreen&) -> const PromptExplorerEvent[:] {
    s.events
}

fn clear_events(s: PromptExplorerScreen&) {
    s.events.resize(0);
}

fn shell(s: PromptExplorerScreen&) -> kui::AppShell& {
    s.shell
}

fn is_loading(s: const PromptExplorerScreen&) -> bool {
    s.loading
}

fn set_loading(s: PromptExplorerScreen&, loading: bool) {
    if s.loading != loading {
        s.loading = loading;
        s.boot_at = kui_ui::now_secs();
    }
}

fn is_empty(s: const PromptExplorerScreen&) -> bool {
    s.empty
}

fn set_empty(s: PromptExplorerScreen&, empty: bool) {
    s.empty = empty;
}

fn mode(s: const PromptExplorerScreen&) -> PromptAnalyseMode {
    s.mode
}

fn set_mode(s: PromptExplorerScreen&, m: PromptAnalyseMode) {
    if s.mode != m {
        s.mode = m;
        if m == PromptAnalyseMode.Url {
            s.bulk = false;
            s.dropdown_open = false;
        }
        s.emit(PromptExplorerEvent.ModeChanged { mode: m });
    }
}

fn is_bulk_analysis(s: const PromptExplorerScreen&) -> bool {
    s.bulk && s.mode == PromptAnalyseMode.Keyword
}

fn set_bulk_analysis(s: PromptExplorerScreen&, bulk: bool) {
    if s.mode == PromptAnalyseMode.Url { return; }
    if s.bulk != bulk {
        s.bulk = bulk;
        s.emit(PromptExplorerEvent.BulkToggled { enabled: bulk });
    }
}

fn trend_direction(s: const PromptExplorerScreen&) -> PromptTrendDirection {
    s.trend_dir
}

fn set_trend_direction(s: PromptExplorerScreen&, dir: PromptTrendDirection) {
    if s.trend_dir != dir {
        s.trend_dir = dir;
        s.emit(PromptExplorerEvent.TrendDirectionChanged { direction: dir });
    }
}

fn has_analysis(s: const PromptExplorerScreen&) -> bool {
    s.has_results && s.results.len > 0
}

fn results(s: const PromptExplorerScreen&) -> const PromptAnalysisRow[:] {
    s.results
}

fn selected_result_index(s: const PromptExplorerScreen&) -> i64 {
    s.selected_result
}

fn clear_analysis(s: PromptExplorerScreen&) {
    if s.has_results {
        s.last_results = s.results;
        s.results.resize(0);
        s.has_results = false;
        s.selected_result = -1;
        s.emit(PromptExplorerEvent.ClearAnalysis);
    }
}

fn trigger_empty_toast(s: PromptExplorerScreen&) {
    s.toast_kind = if s.mode == PromptAnalyseMode.Url { 2 } else { 1 };
    s.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

fn commit_computed_rows(s: PromptExplorerScreen&, computed: const PromptAnalysisRow[:]) {
    if computed.len == 0 {
        s.trigger_empty_toast();
        return;
    }
    s.dropdown_open = false;
    // Inspector stays CLOSED (-1) until the user explicitly clicks a result row!
    // Only clamp/update if the user already had an inspector row open.
    if s.selected_result >= 0 {
        if s.selected_result < computed.len {
            s.last_selected_result = computed[s.selected_result];
            s.has_last_selected = true;
        } else {
            s.selected_result = 0;
            s.last_selected_result = computed[0];
            s.has_last_selected = true;
        }
    }
    s.results.resize(0);
    s.last_results.resize(0);
    for i in 0..computed.len {
        s.results.push(computed[i]);
        s.last_results.push(computed[i]);
    }
    s.has_results = true;
    s.emit(PromptExplorerEvent.Analyse {
        count: computed.len,
        mode: s.mode,
        first_prompt: computed[0].text,
    });
}

fn analyse_queries(s: PromptExplorerScreen&, raw_queries: const (const u8[:])[:]) {
    var computed: PromptAnalysisRow[..24] = [];
    for i in 0..raw_queries.len {
        if computed.len >= MAX_BULK_RESULTS { break; }
        let cleaned = trim_ws(raw_queries[i]);
        if cleaned.len > 0 {
            computed.push(synthesize_prompt_result(cleaned, s.prompts));
        }
    }
    commit_computed_rows(s, computed);
}

fn analyse_text(s: PromptExplorerScreen&, raw_text: const u8[:], split_lines: bool) {
    var computed: PromptAnalysisRow[..24] = [];
    if !split_lines {
        let cleaned = trim_ws(raw_text);
        if cleaned.len > 0 {
            computed.push(synthesize_prompt_result(cleaned, s.prompts));
        }
        commit_computed_rows(s, computed);
        return;
    }
    var start: i64 = 0;
    for i in 0..raw_text.len {
        if raw_text[i] == '\n' {
            let line = trim_ws(raw_text[start..i]);
            if line.len > 0 && computed.len < MAX_BULK_RESULTS {
                computed.push(synthesize_prompt_result(line, s.prompts));
            }
            start = i + 1;
        }
    }
    if start < raw_text.len && computed.len < MAX_BULK_RESULTS {
        let tail = trim_ws(raw_text[start..raw_text.len]);
        if tail.len > 0 {
            computed.push(synthesize_prompt_result(tail, s.prompts));
        }
    }
    commit_computed_rows(s, computed);
}

// --- Composer Line & Keyword Pick Helpers ---

fn last_line_slice(raw: const u8[:]) -> const u8[:] {
    var start: i64 = 0;
    for i in 0..raw.len {
        if raw[i] == '\n' { start = i + 1; }
    }
    trim_ws(raw[start..raw.len])
}

fn count_raw_lines(raw: const u8[:]) -> i64 {
    var cnt: i64 = 1;
    for i in 0..raw.len {
        if raw[i] == '\n' { cnt += 1; }
    }
    cnt
}

fn count_nonempty_lines(raw: const u8[:]) -> i64 {
    var cnt: i64 = 0;
    var start: i64 = 0;
    for i in 0..raw.len {
        if raw[i] == '\n' {
            if trim_ws(raw[start..i]).len > 0 { cnt += 1; }
            start = i + 1;
        }
    }
    if start < raw.len && trim_ws(raw[start..raw.len]).len > 0 { cnt += 1; }
    cnt
}

fn current_query_token(s: const PromptExplorerScreen&) -> const u8[:] {
    if s.is_bulk_analysis() {
        return last_line_slice(s.editor.value);
    }
    trim_ws(s.editor.value)
}

fn submit_from_editor(s: PromptExplorerScreen&) {
    var snap: u8[..4096] = [];
    snap.append(s.editor.value);
    s.analyse_text(snap, s.is_bulk_analysis());
}

// Replace ONLY the last line in Bulk mode (preserving earlier lines!) and analyse all lines.
fn pick_keyword(s: PromptExplorerScreen&, ui: kui_ui::Ui&, chosen: const u8[:]) {
    var next_val: u8[..4096] = [];
    if s.is_bulk_analysis() {
        var last_nl: i64 = -1;
        for i in 0..s.editor.value.len {
            if s.editor.value[i] == '\n' { last_nl = i; }
        }
        if last_nl >= 0 {
            let prefix_len = min(last_nl + 1, 4096);
            next_val.append(s.editor.value[0..prefix_len]);
        }
        let rem = max(0, 4096 - next_val.len);
        var add_n = min(chosen.len, rem);
        while add_n > 0 && add_n < chosen.len && (chosen[add_n] & 0xc0) == 0x80 { add_n -= 1; }
        if add_n > 0 { next_val.append(chosen[0..add_n]); }
    } else {
        var add_n = min(chosen.len, 4096);
        while add_n > 0 && add_n < chosen.len && (chosen[add_n] & 0xc0) == 0x80 { add_n -= 1; }
        if add_n > 0 { next_val.append(chosen[0..add_n]); }
    }
    kui::long_set_text(s.editor, next_val);
    ui.set_focus(s.editor.id, false);
    s.editor_focused = true;
    s.dropdown_open = false;
    s.analyse_text(next_val, s.is_bulk_analysis());
}

// --- Frame Update (Input, Keyboard Shortcuts & Clicks) ---

fn update(s: PromptExplorerScreen&, ui: kui_ui::Ui&, base: u64) {
    let ed_id = key(base, "composer-ed");
    if s.editor.id != ed_id {
        s.editor.id = ed_id;
    }
    if s.boot_at < 0.0 {
        s.boot_at = kui_ui::now_secs();
    }

    // Check clicks on floating autocomplete suggestion rows FIRST (before focus shifts close dropdown)
    let cur_tok = current_query_token(s);
    let pre_sugs = rank_suggestions(cur_tok, s.mode, s.prompts);
    var sug_picked: u8[..128] = [];
    let moved_mouse = ui.has_mouse_move();
    let sug_check_len = if pre_sugs.len > 0 { pre_sugs.len } else { s.last_suggestions.len };
    for si in 0..sug_check_len {
        let oid = kui_ui::eid_index(base, 150 + si);
        if ui.was_clicked(oid) {
            let txt: const u8[:] = if si < pre_sugs.len { pre_sugs[si].text } else { s.last_suggestions[si].text };
            sug_picked = buf128(txt);
        } else if moved_mouse && ui.is_hovered(oid) && s.active_suggestion != si {
            s.active_suggestion = si;
        }
    }

    // Track editor focus transitions (opening dropdown when newly focused, matching EditEvent::Focused)
    let now_focused = ui.is_focused(s.editor.id);
    if now_focused && !s.editor_focused {
        s.dropdown_open = true;
    }
    s.editor_focused = now_focused;

    // Mode switcher clicks + Left/Right radio group keyboard navigation
    let mode_kw_id = key(base, "mode-keyword");
    let mode_url_id = key(base, "mode-url");
    if ui.was_clicked(mode_kw_id) {
        s.set_mode(PromptAnalyseMode.Keyword);
    } else if ui.was_clicked(mode_url_id) {
        s.set_mode(PromptAnalyseMode.Url);
    }
    let mode_focused = ui.is_focused(mode_kw_id) || ui.is_focused(mode_url_id);

    // Trend switcher clicks + Left/Right radio group keyboard navigation
    let trend_rise_id = key(base, "trend-rising");
    let trend_fall_id = key(base, "trend-falling");
    if ui.was_clicked(trend_rise_id) {
        s.set_trend_direction(PromptTrendDirection.Rising);
    } else if ui.was_clicked(trend_fall_id) {
        s.set_trend_direction(PromptTrendDirection.Falling);
    }
    let trend_focused = ui.is_focused(trend_rise_id) || ui.is_focused(trend_fall_id);

    // Bulk label click (switch click handled by pro_switch_aria in render_page, or via its eid)
    let bulk_sw_eid = kui_ui::eid_hash(str(s.id_str, "-bulk-sw"));
    let bulk_lbl_id = key(base, "bulk-label");
    if s.mode == PromptAnalyseMode.Keyword && (ui.was_clicked(bulk_sw_eid) || ui.was_clicked(bulk_lbl_id)) {
        let next_bulk = !s.bulk;
        s.set_bulk_analysis(next_bulk);
        ui.set_focus(s.editor.id, false);
        s.editor_focused = true;
    }

    // Sync editor mode before processing keystrokes
    let is_bulk = s.is_bulk_analysis();
    s.editor.mode = if is_bulk { kui::InputMode.Multi } else { kui::InputMode.InlineSingle };

    // Keyboard shortcuts & editor input
    var triggered_submit = false;
    let shell_cmd_open = !s.standalone && s.shell.cmd_open;
    if s.editor_focused && !shell_cmd_open {
        let active_sugs = rank_suggestions(current_query_token(s), s.mode, s.prompts);
        let popup_active = s.dropdown_open && active_sugs.len > 0;
        var intercepted = false;

        for idx in 0..ui.events.len {
            let ev = ui.events[idx];
            if ev.kind == kui_ui::UiEventKind.KeyDown {
                let k = ui.event_key_name(ev);
                if k == "Down" && active_sugs.len > 0 && (!is_bulk || popup_active) {
                    if !s.dropdown_open {
                        s.dropdown_open = true;
                        s.active_suggestion = 0;
                    } else {
                        s.active_suggestion = (s.active_suggestion + 1) % active_sugs.len;
                    }
                    intercepted = true;
                } else if k == "Up" && active_sugs.len > 0 && (!is_bulk || popup_active) {
                    if !s.dropdown_open {
                        s.dropdown_open = true;
                        s.active_suggestion = 0;
                    } else {
                        s.active_suggestion = (s.active_suggestion + active_sugs.len - 1) % active_sugs.len;
                    }
                    intercepted = true;
                } else if k == "Escape" && s.dropdown_open {
                    s.dropdown_open = false;
                    intercepted = true;
                } else if k == "Return" && popup_active && !ev.ctrl && !ev.meta && !ev.shift {
                    let pick_i = min(max(0, s.active_suggestion), active_sugs.len - 1);
                    sug_picked = active_sugs[pick_i].text;
                    intercepted = true;
                }
            }
        }

        if !intercepted {
            let edit_ev = kui::long_edit_input(s.editor, ui, true);
            if edit_ev == kui::EditEvent.Changed {
                s.dropdown_open = true;
                s.active_suggestion = 0;
            } else if edit_ev == kui::EditEvent.Submitted {
                triggered_submit = true;
            } else if edit_ev == kui::EditEvent.Cancelled {
                if s.dropdown_open { s.dropdown_open = false; }
            }
        }
    } else if !shell_cmd_open {
        for idx in 0..ui.events.len {
            let ev = ui.events[idx];
            if ev.kind == kui_ui::UiEventKind.KeyDown {
                let k = ui.event_key_name(ev);
                if (k == "Left" || k == "Right") && mode_focused {
                    let next_m = if s.mode == PromptAnalyseMode.Keyword { PromptAnalyseMode.Url } else { PromptAnalyseMode.Keyword };
                    s.set_mode(next_m);
                    ui.set_focus(if next_m == PromptAnalyseMode.Keyword { mode_kw_id } else { mode_url_id }, true);
                } else if (k == "Left" || k == "Right") && trend_focused {
                    let next_d = if s.trend_dir == PromptTrendDirection.Rising { PromptTrendDirection.Falling } else { PromptTrendDirection.Rising };
                    s.set_trend_direction(next_d);
                    ui.set_focus(if next_d == PromptTrendDirection.Rising { trend_rise_id } else { trend_fall_id }, true);
                } else if k == "/" && !ev.ctrl && !ev.meta {
                    ui.set_focus(s.editor.id, false);
                    s.editor_focused = true;
                    s.dropdown_open = true;
                } else if k == "Escape" && s.has_results {
                    s.clear_analysis();
                }
            } else if ev.kind == kui_ui::UiEventKind.TextInput && ev.codepoint == '/' {
                ui.set_focus(s.editor.id, false);
                s.editor_focused = true;
                s.dropdown_open = true;
            }
        }
    }

    // Analyse button click
    let analyse_eid = kui_ui::eid_hash(str(s.id_str, "-analyse-btn"));
    if ui.was_clicked(analyse_eid) {
        triggered_submit = true;
    }

    // Keyword column row clicks (Popular / Rising / Falling)
    var kw_picked: u8[..128] = [];
    if !s.loading && !s.empty {
        for pi in 0..s.popular.len {
            if ui.was_clicked(kui_ui::eid_index(base, 200 + pi)) {
                kw_picked = s.popular[pi].text;
            }
        }
        if s.trend_dir == PromptTrendDirection.Rising {
            for ri in 0..s.rising.len {
                if ui.was_clicked(kui_ui::eid_index(base, 220 + ri)) {
                    kw_picked = s.rising[ri].text;
                }
            }
        } else {
            for fi in 0..s.falling.len {
                if ui.was_clicked(kui_ui::eid_index(base, 240 + fi)) {
                    kw_picked = s.falling[fi].text;
                }
            }
        }
    }

    // Apply picked suggestion/keyword OR submit composer
    if sug_picked.len > 0 {
        s.pick_keyword(ui, sug_picked);
    } else if kw_picked.len > 0 {
        s.pick_keyword(ui, kw_picked);
    } else if triggered_submit {
        s.submit_from_editor();
    }

    // Clear analysis & inspector close buttons + result row toggle clicks
    if ui.was_clicked(kui_ui::eid_hash(str(s.id_str, "-clear-analysis"))) {
        s.clear_analysis();
    }
    if ui.was_clicked(kui_ui::eid_hash(str(s.id_str, "-close-res-inspector"))) {
        s.selected_result = -1;
    }
    if s.has_results {
        for ri in 0..s.results.len {
            if ui.was_clicked(kui_ui::eid_index(base, 300 + ri)) {
                if s.selected_result == ri {
                    s.selected_result = -1;
                } else {
                    s.selected_result = ri;
                    s.last_selected_result = s.results[ri];
                    s.has_last_selected = true;
                }
            }
        }
    }
}

// --- Visual Sub-Components (Extracted Helpers for Compiler Safety) ---

fn pro_card_shadow_token(dark: bool) -> kgpui::BoxShadow {
    if dark {
        return kui_ui::box_shadow(kgpui::black().opacity(0.38), kui_ui::point(0.0, 2.0), 8.0, -1.0);
    }
    kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 4.0), 12.0, -2.0)
}

fn rolling_prompt_volume(
    ui: kui_ui::Ui&,
    eid: u64,
    value: i64,
    signed: bool,
    font_size: f32,
    medium: bool,
    color: kgpui::Hsla,
) -> kui_ui::El {
    let shown_f, dy = kui::pro_rolling_value(ui, eid, value);
    let shown: i64 = if shown_f >= 0.0 {
        floor(shown_f + 0.5) as i64
    } else {
        -floor(-shown_f + 0.5) as i64
    };
    let txt_el = if signed {
        let sgn = format_signed_delta(shown);
        kui_ui::text_el(ui, sgn)
    } else {
        let mag = format_volume(shown);
        kui_ui::text_el(ui, mag)
    };
    var out = txt_el
        .relative()
        .top(dy)
        .text_size(font_size)
        .font_mono()
        .text_color(color)
        .whitespace_nowrap();
    if medium { out = out.font_medium(); }
    out
}

fn rolling_percent(
    ui: kui_ui::Ui&,
    eid: u64,
    pct_val: i64,
    font_size: f32,
    medium: bool,
    color: kgpui::Hsla,
) -> kui_ui::El {
    let shown_f, dy = kui::pro_rolling_value(ui, eid, pct_val);
    let shown: i64 = max(0, floor(shown_f + 0.5) as i64);
    var out = kui_ui::text_el(ui, str(shown, "%"))
        .relative()
        .top(dy)
        .text_size(font_size)
        .font_mono()
        .text_color(color)
        .whitespace_nowrap();
    if medium { out = out.font_medium(); }
    out
}

fn render_mini_sparkline(
    ui: kui_ui::Ui&,
    vals: const i64[12],
    w: f32,
    h: f32,
    col: kgpui::Hsla,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var min_v: f32 = vals[0];
    var max_v: f32 = vals[0];
    for i in 1..12 {
        let vf: f32 = vals[i];
        if vf < min_v { min_v = vf; }
        if vf > max_v { max_v = vf; }
    }
    let span = max_v - min_v;
    var pb = kui_ui::PathBuilder { .. };
    for i in 0..12 {
        let vf: f32 = vals[i];
        let px = 1.0 + (i / 11.0) * (w - 2.0);
        let py = if abs(span) < 0.0001 {
            h * 0.5
        } else {
            h - 1.5 - ((vf - min_v) / span) * (h - 3.0)
        };
        if i == 0 {
            pb.move_to(kui_ui::point(px, py));
        } else {
            pb.line_to(kui_ui::point(px, py));
        }
    }
    pb.stroke_into(dl, 1.4, col, true);
    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn render_change_badge(
    ui: kui_ui::Ui&,
    eid: u64,
    change: i64,
    with_arrow: bool,
    up_color: kgpui::Hsla,
    down_color: kgpui::Hsla,
    muted: kgpui::Hsla,
) -> kui_ui::El {
    let col = if change > 0 { up_color } else if change < 0 { down_color } else { muted };
    var row = kui_ui::div(ui).flex_row().items_center().justify_end().gap(4.0);
    if with_arrow && change != 0 {
        let svg = if change > 0 { ARROW_UP_SVG } else { ARROW_DOWN_SVG };
        row = row
            .child(kui::pro_svg(ui, svg, 13.5, 24.0, col))
            .child(rolling_prompt_volume(ui, eid, change, false, 13.0, false, col));
    } else {
        row = row.child(rolling_prompt_volume(ui, eid, change, true, 13.0, false, col));
    }
    row
}

fn render_highlighted_completion(
    ui: kui_ui::Ui&,
    text: const u8[:],
    typed: const u8[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    var wrap = kui_ui::div(ui).min_w(0.0).flex_1().overflow_hidden().flex_row().items_center();
    let pos = find_ci(text, typed);
    if typed.len > 0 && pos >= 0 && pos + typed.len <= text.len {
        if pos > 0 {
            wrap = wrap.child(kui_ui::text_el(ui, text[0..pos]).text_size(13.0).text_color(p.muted).whitespace_nowrap());
        }
        wrap = wrap.child(kui_ui::text_el(ui, text[pos..(pos + typed.len)]).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap());
        if pos + typed.len < text.len {
            wrap = wrap.child(kui_ui::text_el(ui, text[(pos + typed.len)..text.len]).text_size(13.0).text_color(p.muted).whitespace_nowrap());
        }
        return wrap;
    }
    wrap.child(kui_ui::text_el(ui, text).text_size(13.0).text_color(p.muted).truncate())
}

fn render_mode_button(
    ui: kui_ui::Ui&,
    base: u64,
    m: PromptAnalyseMode,
    active_mode: PromptAnalyseMode,
    pill_ready: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let checked = active_mode == m;
    let slug = mode_slug(m);
    let mid = key(base, str("mode-", slug));
    let tip = mode_label(m, ui);
    let ic = if m == PromptAnalyseMode.Keyword { kui::ProIcon.Search } else { kui::ProIcon.Link };
    let ink_t = kui_ui::clamp01(kui::pro_spring_f32(ui, key(base, str("mode-ink-", slug)), if checked { 1.0 } else { 0.0 }, 0.18));
    let fg = kui::pro_mix_color(p.faint, p.ink, ink_t);
    let hov = ui.is_hovered(mid);
    let tip_amt = kui::pro_phase(ui, key(base, str("mode-tip-", slug)), hov, 0.16, 0.12);

    var btn = kui_ui::div(ui)
        .id_u64(mid)
        .role(kgpui::Role.RadioButton)
        .aria_label(tip)
        .tab_index(if checked { 0 } else { -1 })
        .checked(checked)
        .size(28.0)
        .rounded(6.0)
        .cursor_pointer()
        .focus_ring(p.focus)
        .bg(if checked && !pill_ready { p.chip } else { kgpui::transparent_black() })
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui::pro_icon(ui, ic, 15.0, fg));
    if !checked {
        btn = btn.hover_bg(p.hover);
    }

    var wrap = kui_ui::div(ui).relative().flex_none().child(btn);
    if tip_amt > 0.001 {
        wrap = wrap.child(
            kui_ui::div(ui)
                .absolute()
                .overlay()
                .z_index(18)
                .bottom(34.0 - 3.0 * (1.0 - tip_amt))
                .left(-16.0)
                .opacity(tip_amt)
                .px_pad(7.0)
                .py_pad(3.0)
                .rounded(6.0)
                .bg(kgpui::hsla(0.0, 0.0, 0.0, 0.86))
                .child(kui_ui::text_el(ui, tip).text_size(12.0).font_medium().text_color(kui_ui::rgb(0xffffff)).whitespace_nowrap())
        );
    }
    wrap
}

fn render_trend_button(
    ui: kui_ui::Ui&,
    base: u64,
    dir: PromptTrendDirection,
    active_dir: PromptTrendDirection,
    pill_ready: bool,
    up_color: kgpui::Hsla,
    down_color: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let checked = active_dir == dir;
    let slug = trend_slug(dir);
    let did = key(base, str("trend-", slug));
    let tip = trend_label(dir, ui);
    let svg = if dir == PromptTrendDirection.Rising { CHART_RISING_SVG } else { CHART_FALLING_SVG };
    let act_fg = if dir == PromptTrendDirection.Rising { up_color } else { down_color };
    let tint_t = kui_ui::clamp01(kui::pro_spring_f32(ui, key(base, str("trend-ink-", slug)), if checked { 1.0 } else { 0.0 }, 0.18));
    let fg = kui::pro_mix_color(p.faint, act_fg, tint_t);
    let hov = ui.is_hovered(did);
    let tip_amt = kui::pro_phase(ui, key(base, str("trend-tip-", slug)), hov, 0.16, 0.12);

    var btn = kui_ui::div(ui)
        .id_u64(did)
        .role(kgpui::Role.RadioButton)
        .aria_label(tip)
        .tab_index(if checked { 0 } else { -1 })
        .checked(checked)
        .w(32.0)
        .h(28.0)
        .rounded(6.0)
        .cursor_pointer()
        .focus_ring(p.focus)
        .bg(if checked && !pill_ready { p.chip } else { kgpui::transparent_black() })
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui::pro_svg(ui, svg, 16.0, 24.0, fg));
    if !checked {
        btn = btn.hover_bg(p.hover);
    }

    var wrap = kui_ui::div(ui).relative().flex_none().child(btn);
    if tip_amt > 0.001 {
        wrap = wrap.child(
            kui_ui::div(ui)
                .absolute()
                .overlay()
                .z_index(18)
                .bottom(34.0 - 3.0 * (1.0 - tip_amt))
                .right(0.0)
                .opacity(tip_amt)
                .px_pad(7.0)
                .py_pad(3.0)
                .rounded(6.0)
                .bg(kgpui::hsla(0.0, 0.0, 0.0, 0.86))
                .child(kui_ui::text_el(ui, tip).text_size(12.0).font_medium().text_color(kui_ui::rgb(0xffffff)).whitespace_nowrap())
        );
    }
    wrap
}

fn render_skeleton_row(
    ui: kui_ui::Ui&,
    idx: i64,
    bar_w: f32,
    show_spark: bool,
    chg_w: f32,
    vol_w: f32,
    row_gap: f32,
    skel_phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    var row = kui_ui::div(ui)
        .h(44.0)
        .px_pad(8.0)
        .flex_row()
        .items_center()
        .gap(row_gap)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, bar_w, 10.0, 4.0, skel_phase))
        );
    if show_spark {
        row = row.child(kui::pro_skeleton_bar_shimmer(ui, 42.0, 8.0, 4.0, skel_phase));
    }
    row = row
        .child(
            kui_ui::div(ui)
                .w(chg_w)
                .flex_none()
                .flex_row()
                .justify_end()
                .child(kui::pro_skeleton_bar_shimmer(ui, 42.0, 10.0, 4.0, skel_phase))
        )
        .child(
            kui_ui::div(ui)
                .w(vol_w)
                .flex_none()
                .flex_row()
                .justify_end()
                .child(kui::pro_skeleton_bar_shimmer(ui, 34.0, 10.0, 4.0, skel_phase))
        );
    if idx > 0 {
        row = row.border_t_1().border_color(p.line);
    }
    row
}

fn render_keyword_row(
    ui: kui_ui::Ui&,
    base: u64,
    slot_base: i64,
    metric_base: i64,
    idx: i64,
    item: const PromptKeywordItem&,
    show_spark: bool,
    tight_cols: bool,
    chg_w: f32,
    vol_w: f32,
    row_gap: f32,
    is_analysed: bool,
    up_color: kgpui::Hsla,
    down_color: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let rid = kui_ui::eid_index(base, slot_base + idx);
    let vol_s = format_volume(item.volume);
    let chg_s = format_volume(item.change);
    let dir_word: const u8[:] = if item.change >= 0 { "up" } else { "down" };
    let aria = str(item.text, ", ", vol_s, " prompts a month, ", dir_word, " ", chg_s, " – analyse");

    var row_content = kui_ui::div(ui)
        .id_u64(rid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .tab_index(0)
        .selected(is_analysed)
        .w_full()
        .h(44.0)
        .px_pad(8.0)
        .rounded(6.0)
        .cursor_pointer()
        .focus_ring(p.focus)
        .bg(if is_analysed { p.select } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .flex_row()
        .items_center()
        .gap(row_gap)
        .child(kui_ui::text_el(ui, item.text).flex_1().min_w(0.0).truncate().text_size(13.0).text_color(p.ink));

    if show_spark {
        row_content = row_content.child(
            kui_ui::div(ui)
                .w(if tight_cols { 44.0 } else { 56.0 })
                .flex_none()
                .flex_row()
                .items_center()
                .justify_center()
                .child(render_mini_sparkline(ui, item.trend, if tight_cols { 40.0 } else { 48.0 }, 16.0, p.faint))
        );
    }

    row_content = row_content
        .child(
            kui_ui::div(ui)
                .w(chg_w)
                .flex_none()
                .flex_row()
                .justify_end()
                .child(render_change_badge(
                    ui,
                    kui_ui::eid_index(base, metric_base + idx),
                    item.change,
                    true,
                    up_color,
                    down_color,
                    p.muted,
                ))
        )
        .child(
            kui_ui::div(ui)
                .w(vol_w)
                .flex_none()
                .flex_row()
                .justify_end()
                .child(rolling_prompt_volume(
                    ui,
                    kui_ui::eid_index(base, metric_base + 50 + idx),
                    item.volume,
                    false,
                    13.0,
                    false,
                    p.ink,
                ))
        );

    var wrap = kui_ui::div(ui).w_full().child(row_content);
    if idx > 0 { wrap = wrap.border_t_1().border_color(p.line); }
    wrap
}

fn is_text_analysed(s: const PromptExplorerScreen&, kw_text: const u8[:]) -> bool {
    if !s.has_results { return false; }
    for ri in 0..s.results.len {
        if eq_ci(s.results[ri].text, kw_text) { return true; }
    }
    false
}

fn render_keyword_column(
    s: const PromptExplorerScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    slot_base: i64,
    metric_base: i64,
    items: const PromptKeywordItem[:],
    with_spark: bool,
    mobile: bool,
    width: f32,
    skel_phase: f32,
    up_color: kgpui::Hsla,
    down_color: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let tight_cols = width < 760.0;
    let show_spark = with_spark && !mobile && width >= 620.0;
    let chg_w: f32 = if mobile || tight_cols { 58.0 } else { 72.0 };
    let vol_w: f32 = if mobile || tight_cols { 44.0 } else { 52.0 };
    let row_gap: f32 = if tight_cols { 8.0 } else { 16.0 };

    if s.loading {
        let widths: f32[7] = [160.0, 130.0, 176.0, 116.0, 148.0, 108.0, 140.0];
        var list = kui_ui::div(ui).ml(-8.0).mr(-8.0).flex_col();
        for idx in 0..7 {
            list = list.child(render_skeleton_row(ui, idx, widths[idx], show_spark, chg_w, vol_w, row_gap, skel_phase, p));
        }
        return list;
    }

    if s.empty || items.len == 0 {
        let title = if s.empty || !with_spark {
            kui::tr(ui, "No keywords yet", "暂无关键词数据")
        } else if s.trend_dir == PromptTrendDirection.Rising {
            kui::tr(ui, "Nothing rising right now", "当前暂无上升关键词")
        } else {
            kui::tr(ui, "Nothing falling right now", "当前暂无下降关键词")
        };
        let caption = if s.empty || !with_spark {
            kui::tr(
                ui,
                "Once your prompts are tracked for a few days, the keywords people ask most show up here.",
                "连续追踪几天提问后，用户最常询问的关键词将显示在这里。",
            )
        } else {
            kui::tr(
                ui,
                "Check back in a few days – it updates every morning.",
                "每天早晨自动更新，请几天后再查看。",
            )
        };
        return kui::pro_empty_state(ui, kui::ProIcon.Search, title, caption);
    }

    var list = kui_ui::div(ui).ml(-8.0).mr(-8.0).flex_col();
    for idx in 0..items.len {
        let analysed = is_text_analysed(s, items[idx].text);
        list = list.child(render_keyword_row(
            ui,
            base,
            slot_base,
            metric_base,
            idx,
            items[idx],
            show_spark,
            tight_cols,
            chg_w,
            vol_w,
            row_gap,
            analysed,
            up_color,
            down_color,
            p,
        ));
    }
    list
}

fn render_engine_card(
    ui: kui_ui::Ui&,
    base: u64,
    ei: i64,
    engine_name: const u8[:],
    eng_share: f32,
    stack_cols: bool,
    on_blue: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let cited = eng_share >= 0.20;
    let pct_val = floor(eng_share * 100.0 + 0.5) as i64;
    var card = kui_ui::div(ui)
        .px_pad(10.0)
        .py_pad(8.0)
        .rounded(8.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(6.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .min_w(0.0)
                        // Always render pro_check_draw so uncited cards display the unchecked ring (1:1 Rust).
                        .child(kui::pro_check_draw(ui, kui_ui::eid_index(base, 500 + ei), cited, 13.0, false, on_blue))
                        .child(kui_ui::text_el(ui, engine_name).text_size(12.0).font_medium().text_color(p.ink).truncate())
                )
                .child(rolling_percent(ui, kui_ui::eid_index(base, 510 + ei), pct_val, 12.0, true, p.strong))
        )
        .child(kui::pro_spring_bar_keyed(
            ui,
            kui_ui::eid_index(base, 520 + ei),
            eng_share,
            on_blue,
            p.chip,
            5.0,
            2.5,
        ));
    if stack_cols {
        card = card.min_w(140.0).flex_1();
    } else {
        card = card.flex_1().min_w(0.0);
    }
    card
}

fn render_result_inspector(
    s: const PromptExplorerScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    row: const PromptAnalysisRow&,
    stack_cols: bool,
    on_blue: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let eng_vals = synthesize_engine_breakdown(row.text, row.share);
    let eng_names: (const u8[:])[4] = ["ChatGPT", "Perplexity", "AI Overviews", "Claude"];
    let ws: const u8[:] = if s.workspace.len > 0 { s.workspace } else { "Northwind" };
    let subtitle = str(kui::tr(ui, "Answer engine breakdown", "各答案引擎品牌提及率"), " · ", ws);

    var grid = kui_ui::div(ui).w_full().flex_row().gap(8.0);
    if stack_cols { grid = grid.flex_wrap(); }
    for ei in 0..4 {
        grid = grid.child(render_engine_card(ui, base, ei, eng_names[ei], eng_vals[ei], stack_cols, on_blue, p));
    }

    let close_el, _ = kui::pro_icon_btn(
        ui,
        str(s.id_str, "-close-res-inspector"),
        kui::ProIcon.Close,
        kui::tr(ui, "Close breakdown", "收起明细"),
        24.0,
        false,
    );

    kui_ui::div(ui)
        .id_u64(key(base, "res-inspector"))
        .ml(12.0)
        .mr(12.0)
        .mb(12.0)
        .p(12.0)
        .rounded(8.0)
        .bg(p.tray)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(kui::pro_swap_label(ui, key(base, "res-insp-title"), row.text, 13.0, p.strong, true))
                        .child(kui_ui::text_el(ui, subtitle).text_size(11.5).text_color(p.muted).truncate())
                )
                .child(close_el)
        )
        .child(grid)
}

fn render_result_row(
    ui: kui_ui::Ui&,
    base: u64,
    ri: i64,
    row: const PromptAnalysisRow&,
    row_sel: bool,
    compact_cols: bool,
    up_color: kgpui::Hsla,
    down_color: kgpui::Hsla,
    on_blue: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let share_pct_val = floor(kui_ui::clamp01(row.share) * 100.0 + 0.5) as i64;
    let vol_s = format_volume(row.volume);
    let aria = str(row.text, ", ", vol_s, " prompts a month");

    var rbody = kui_ui::div(ui)
        .id_u64(kui_ui::eid_index(base, 300 + ri))
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .tab_index(0)
        .selected(row_sel)
        .w_full()
        .h(44.0)
        .px_pad(8.0)
        .rounded(6.0)
        .cursor_pointer()
        .focus_ring(p.focus)
        .bg(if row_sel { p.select } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .flex_row()
        .items_center()
        .gap(16.0)
        .child(kui_ui::text_el(ui, row.text).flex_1().min_w(0.0).truncate().text_size(13.0).text_color(p.ink))
        .child(
            kui_ui::div(ui)
                .w(if compact_cols { 80.0 } else { 96.0 })
                .flex_none()
                .flex_row()
                .justify_end()
                .child(rolling_prompt_volume(ui, kui_ui::eid_index(base, 600 + ri), row.volume, false, 13.0, false, p.ink))
        )
        .child(
            kui_ui::div(ui)
                .w(if compact_cols { 70.0 } else { 80.0 })
                .flex_none()
                .flex_row()
                .justify_end()
                .child(render_change_badge(ui, kui_ui::eid_index(base, 640 + ri), row.change, true, up_color, down_color, p.muted))
        );

    if !compact_cols {
        rbody = rbody
            .child(
                kui_ui::div(ui)
                    .w(96.0)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(render_mini_sparkline(ui, row.trend, 72.0, 18.0, p.faint))
            )
            .child(
                kui_ui::div(ui)
                    .w(150.0)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .gap(10.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w(0.0)
                            .child(kui::pro_spring_bar_keyed(
                                ui,
                                kui_ui::eid_index(base, 680 + ri),
                                row.share,
                                on_blue,
                                p.chip,
                                6.0,
                                3.0,
                            ))
                    )
                    .child(
                        kui_ui::div(ui)
                            .w(34.0)
                            .flex_none()
                            .flex_row()
                            .justify_end()
                            .child(rolling_percent(ui, kui_ui::eid_index(base, 720 + ri), share_pct_val, 13.0, false, p.text))
                    )
            );
    }
    kui_ui::div(ui).w_full().border_t_1().border_color(p.line).child(rbody)
}

fn render_results_card(
    s: const PromptExplorerScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    rows: const PromptAnalysisRow[:],
    compact_cols: bool,
    up_color: kgpui::Hsla,
    down_color: kgpui::Hsla,
    on_blue: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let multi_hdr = str(rows.len, " ", kui::tr(ui, "prompts", "条提问"));
    let heading: const u8[:] = if rows.len > 1 { multi_hdr } else { kui::tr(ui, "Analysis", "分析结果") };

    var total_vol: i64 = 0;
    var sum_share: f32 = 0.0;
    for ri in 0..rows.len {
        total_vol += rows[ri].volume;
        sum_share += kui_ui::clamp01(rows[ri].share);
    }
    let avg_share: f32 = if rows.len > 0 { sum_share / rows.len } else { 0.0 };
    let avg_share_pct = floor(avg_share * 100.0 + 0.5) as i64;

    var thead = kui_ui::div(ui)
        .w_full()
        .h(28.0)
        .px_pad(8.0)
        .flex_row()
        .items_center()
        .gap(16.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "PROMPT", "提问")).flex_1().min_w(0.0).text_size(10.5).font_medium().text_color(p.muted))
        .child(
            kui_ui::div(ui)
                .w(if compact_cols { 80.0 } else { 96.0 })
                .flex_none()
                .flex_row()
                .justify_end()
                .child(kui_ui::text_el(ui, kui::tr(ui, "PROMPTS / MO", "月提问量")).text_size(10.5).font_medium().text_color(p.muted))
        )
        .child(
            kui_ui::div(ui)
                .w(if compact_cols { 70.0 } else { 80.0 })
                .flex_none()
                .flex_row()
                .justify_end()
                .child(kui_ui::text_el(ui, kui::tr(ui, "CHANGE", "环比变化")).text_size(10.5).font_medium().text_color(p.muted))
        );
    if !compact_cols {
        thead = thead
            .child(
                kui_ui::div(ui)
                    .w(96.0)
                    .flex_none()
                    .flex_row()
                    .justify_center()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "12 MONTHS", "近 12 个月")).text_size(10.5).font_medium().text_color(p.muted))
            )
            .child(
                kui_ui::div(ui)
                    .w(150.0)
                    .flex_none()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "MENTIONS YOU", "品牌提及率")).text_size(10.5).font_medium().text_color(p.muted))
            );
    }

    var table = kui_ui::div(ui).w_full().px_pad(12.0).pb(8.0).flex_col().child(thead);
    for ri in 0..rows.len {
        let row_sel = s.selected_result == ri;
        table = table.child(render_result_row(ui, base, ri, rows[ri], row_sel, compact_cols, up_color, down_color, on_blue, p));
    }

    let clear_el, _ = kui::pro_icon_btn(
        ui,
        str(s.id_str, "-clear-analysis"),
        kui::ProIcon.Close,
        kui::tr(ui, "Clear the analysis", "关闭分析结果"),
        28.0,
        false,
    );

    var hdr_right = kui_ui::div(ui).flex_row().items_center().gap(12.0);
    if !compact_cols {
        hdr_right = hdr_right
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(5.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Total", "月总计")).text_size(12.0).text_color(p.muted))
                    .child(rolling_prompt_volume(ui, key(base, "res-sum-vol"), total_vol, false, 12.0, true, p.ink))
            )
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Avg share", "平均提及")).text_size(12.0).text_color(p.muted))
                    .child(
                        kui_ui::div(ui)
                            .w(40.0)
                            .child(kui::pro_spring_bar_keyed(ui, key(base, "res-sum-bar"), avg_share, on_blue, p.chip, 5.0, 2.5))
                    )
                    .child(rolling_percent(ui, key(base, "res-sum-pct"), avg_share_pct, 12.0, true, p.ink))
            );
    }
    hdr_right = hdr_right.child(clear_el);

    let card_surface = if p.dark { kui_ui::rgb(0x18181d) } else { kui_ui::rgb(0xffffff) };
    let card_border = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { p.line };

    var card = kui_ui::div(ui)
        .id_u64(key(base, "results-card"))
        .w_full()
        .rounded(10.0)
        .bg(card_surface)
        .border_1()
        .border_color(card_border)
        .shadow(pro_card_shadow_token(p.dark))
        .flex_col()
        .child(
            kui_ui::div(ui)
                .pt(14.0)
                .pr(16.0)
                .pb(4.0)
                .pl(20.0)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(12.0)
                .child(kui::pro_swap_label(ui, key(base, "res-heading"), heading, 15.0, p.strong, true))
                .child(hdr_right)
        )
        .child(table);

    let insp_open = s.selected_result >= 0 && s.selected_result < rows.len;
    let has_insp_row = insp_open || s.has_last_selected;
    let insp_amt = kui::pro_phase(ui, key(base, "res-insp-phase"), insp_open, 0.24, 0.18);
    if insp_amt > 0.001 && has_insp_row {
        let insp_row = if insp_open { rows[s.selected_result] } else { s.last_selected_result };
        let insp_el = render_result_inspector(s, ui, base, insp_row, compact_cols, on_blue, p);
        let insp_wrap = kui_ui::div(ui).w_full().flex_col().child(insp_el);
        card = card.child(kui::pro_fold(ui, key(base, "res-inspector-fold"), insp_amt, 104.0, insp_wrap));
    }
    card
}

fn render_suggestion_row(
    ui: kui_ui::Ui&,
    base: u64,
    si: i64,
    opt: const PromptKeywordItem&,
    typed: const u8[:],
    selected: bool,
    pill_ready: bool,
    up_color: kgpui::Hsla,
    down_color: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let oid = kui_ui::eid_index(base, 150 + si);
    kui_ui::div(ui)
        .id_u64(oid)
        .role(kgpui::Role.ListBoxOption)
        .aria_label(opt.text)
        .tab_index(-1)
        .selected(selected)
        .relative()
        .w_full()
        .h(34.0)
        .px_pad(10.0)
        .rounded(6.0)
        .bg(if selected && !pill_ready { p.hover } else { kgpui::transparent_black() })
        .cursor_pointer()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(16.0)
        .child(render_highlighted_completion(ui, opt.text, typed, p))
        .child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(rolling_prompt_volume(ui, kui_ui::eid_index(base, 400 + si), opt.volume, false, 13.0, false, p.ink))
                .child(render_change_badge(ui, kui_ui::eid_index(base, 420 + si), opt.change, false, up_color, down_color, p.muted))
        )
}

// --- Page Body Render ---

fn render_page(s: PromptExplorerScreen&, ui: kui_ui::Ui&, base: u64, width: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let stack_cols = width < 540.0;
    let mobile = width < 500.0;

    let now_s = kui_ui::now_secs();
    let elapsed: f32 = max(0.0, (now_s - s.boot_at) as f32);
    let skel_phase: f32 = if rm {
        0.25
    } else {
        let cyc = elapsed / 1.4;
        cyc - floor(cyc)
    };
    if s.loading && !rm {
        ui.request_animation_frame();
    }

    let up_color = if p.dark { kui_ui::rgb(0x3dd68c) } else { kui_ui::rgb(0x12a150) };
    let down_color = if p.dark { kui_ui::rgb(0xff6369) } else { kui_ui::rgb(0xe5484d) };
    let on_blue = if p.dark { kui_ui::rgb(0x4fb0fe) } else { kui_ui::rgb(0x0a84ff) };
    let hero_ink = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.94) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.88) };
    let page_surface = if p.dark { kui_ui::rgb(0x141417) } else { p.panel };
    let box_bg = if p.dark { kui_ui::rgb(0x1b1b20) } else { kui_ui::rgb(0xffffff) };
    let card_surface = if p.dark { kui_ui::rgb(0x18181d) } else { kui_ui::rgb(0xffffff) };
    let card_border = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { p.line };
    let divider_border = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { p.line_strong };

    // Suggestions & dropdown state
    let typed_token = current_query_token(s);
    let suggestions = rank_suggestions(typed_token, s.mode, s.prompts);
    if suggestions.len > 0 {
        s.last_suggestions = suggestions;
        s.last_typed_token = buf128(typed_token);
    }
    let show_dropdown = s.dropdown_open && s.editor_focused && suggestions.len > 0;
    let shown_suggestions = if suggestions.len > 0 { suggestions } else { s.last_suggestions };
    let shown_typed: const u8[:] = if suggestions.len > 0 { typed_token } else { s.last_typed_token };
    let active_idx: i64 = if shown_suggestions.len == 0 {
        0
    } else {
        min(max(0, s.active_suggestion), shown_suggestions.len - 1)
    };

    // Bulk count & auto-growing multiline editor height (clamp(rows*22 + 18, 68, 148))
    let is_bulk = s.is_bulk_analysis();
    let bulk_line_count = if is_bulk { count_nonempty_lines(s.editor.value) } else { 0 };
    if bulk_line_count > 0 {
        s.last_bulk_count = bulk_line_count;
    }
    let raw_line_rows = max(2, count_raw_lines(s.editor.value));
    let field_h: f32 = if is_bulk {
        kui_ui::clampf(raw_line_rows * 22.0 + 18.0, 68.0, 148.0)
    } else {
        44.0
    };
    let target_fs: f32 = if mobile { 16.0 } else { 14.0 };

    // Hero title (custom or responsive default)
    let title_el = if s.has_custom_title {
        kui_ui::div(ui)
            .max_w(520.0)
            .child(
                kui_ui::text_el(ui, s.custom_title)
                    .text_size(if mobile { 22.0 } else { 28.0 })
                    .line_height(if mobile { 28.0 } else { 36.0 })
                    .font_medium()
                    .text_color(hero_ink)
                    .text_center()
            )
    } else if mobile {
        kui_ui::div(ui)
            .max_w(460.0)
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Explore what people are prompting ChatGPT", "探索大家正在向 ChatGPT 提问什么"))
                    .text_size(22.0)
                    .line_height(28.0)
                    .font_medium()
                    .text_color(hero_ink)
                    .text_center()
            )
    } else {
        kui_ui::div(ui)
            .max_w(520.0)
            .flex_col()
            .items_center()
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Explore what people are", "探索大家正在向"))
                    .text_size(28.0)
                    .line_height(36.0)
                    .font_medium()
                    .text_color(hero_ink)
                    .text_center()
            )
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "prompting ChatGPT", "ChatGPT 提问什么"))
                    .text_size(28.0)
                    .line_height(36.0)
                    .font_medium()
                    .text_color(hero_ink)
                    .text_center()
            )
    };

    // Mode switcher (Keyword / Url) with sliding pro_pill_indicator
    let mode_surface_id = key(base, "mode-group");
    let active_mode_id = key(base, str("mode-", mode_slug(s.mode)));
    let mode_pill_ready = ui.bounds_of(mode_surface_id).size.width >= 1.0 && ui.bounds_of(active_mode_id).size.height >= 1.0;
    let modes = mode_all();
    var mode_group = kui_ui::div(ui)
        .id_u64(mode_surface_id)
        .role(kgpui::Role.RadioGroup)
        .aria_label(kui::tr(ui, "Analyse", "分析模式"))
        .relative()
        .flex_none()
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(kui::pro_pill_indicator(
            ui,
            mode_surface_id,
            active_mode_id,
            6.0,
            p.chip,
            kgpui::transparent_black(),
            false,
        ));
    for mi in 0..2 {
        mode_group = mode_group.child(render_mode_button(ui, base, modes[mi], s.mode, mode_pill_ready, p));
    }

    // Monochrome Bulk analysis switch via pro_switch_aria (ZERO duplicate labels!) + clickable label
    let url_disabled = s.mode == PromptAnalyseMode.Url;
    let bulk_op = kui_ui::clampf(kui::pro_spring_f32(ui, key(base, "bulk-op"), if url_disabled { 0.45 } else { 1.0 }, 0.18), 0.35, 1.0);
    let bulk_checked = is_bulk;
    let bulk_lbl = kui::tr(ui, "Bulk analysis", "批量分析");
    let bulk_sw_eid = kui_ui::eid_hash(str(s.id_str, "-bulk-sw"));
    let sw_in = if ui.was_clicked(bulk_sw_eid) { !bulk_checked } else { bulk_checked };
    let bulk_sw_el, _ = kui::pro_switch_aria(
        ui,
        str(s.id_str, "-bulk-sw"),
        sw_in,
        bulk_lbl,
        34.0,
        20.0,
        false,
    );
    var bulk_lbl_el = kui_ui::div(ui)
        .id_u64(key(base, "bulk-label"))
        .role(kgpui::Role.Button)
        .aria_label(bulk_lbl)
        .tab_index(-1)
        .flex_none()
        .px_pad(4.0)
        .py_pad(2.0)
        .rounded(5.0)
        .cursor_pointer()
        .child(kui_ui::text_el(ui, bulk_lbl).text_size(13.0).text_color(p.text).whitespace_nowrap());
    if !url_disabled {
        bulk_lbl_el = bulk_lbl_el.hover_bg(p.hover);
    }
    let bulk_control = kui_ui::div(ui)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(6.0)
        .opacity(bulk_op)
        .child(bulk_sw_el)
        .child(bulk_lbl_el);

    let analyse_btn, _ = kui::pro_btn(
        ui,
        str(s.id_str, "-analyse-btn"),
        kui::tr(ui, "Analyse", "分析"),
        kui::ProBtnStyle.Primary,
        28.0,
    );

    // Animated bulk prompt count badge via pro_phase + pro_swap_label
    let show_bulk_cnt = bulk_checked && bulk_line_count > 0;
    let bulk_cnt_amt = kui::pro_phase(ui, key(base, "bulk-cnt-pop"), show_bulk_cnt, 0.16, 0.12);
    let shown_cnt = if bulk_line_count > 0 { bulk_line_count } else { s.last_bulk_count };
    let cnt_lbl = if shown_cnt == 1 {
        str("1 ", kui::tr(ui, "prompt", "条提问"))
    } else {
        str(shown_cnt, " ", kui::tr(ui, "prompts", "条提问"))
    };

    var composer_bar = kui_ui::div(ui)
        .w_full()
        .pt(8.0)
        .pr(10.0)
        .pb(10.0)
        .pl(12.0)
        .flex_row()
        .items_center()
        .flex_wrap()
        .gap(if mobile { 8.0 } else { 12.0 })
        .child(mode_group)
        .child(kui_ui::div(ui).flex_1());
    if bulk_cnt_amt > 0.001 {
        composer_bar = composer_bar.child(
            kui_ui::div(ui)
                .id_u64(key(base, "bulk-cnt-badge"))
                .flex_none()
                .opacity(bulk_cnt_amt)
                .child(kui::pro_swap_label(ui, key(base, "bulk-cnt-lbl"), cnt_lbl, 12.0, p.muted, false))
        );
    }
    composer_bar = composer_bar.child(bulk_control).child(analyse_btn);

    // Composer editor widget: LongEditor rendered via long_input_multi (Bulk) or input_line (Single)
    let placeholder: const u8[:] = if s.mode == PromptAnalyseMode.Url {
        kui::tr(ui, "Paste a page – see which prompts it answers", "粘贴网页链接 — 查看它回答了哪些提问")
    } else if is_bulk {
        kui::tr(ui, "One prompt per line…", "每行输入一条提问或关键词…")
    } else {
        kui::tr(ui, "Type a prompt or keyword…", "输入提问或关键词…")
    };
    let ed_aria: const u8[:] = if s.mode == PromptAnalyseMode.Url {
        kui::tr(ui, "A page's address", "网页地址")
    } else if is_bulk {
        kui::tr(ui, "Prompts, one per line", "多行批量提问")
    } else {
        kui::tr(ui, "A prompt or keyword", "提问或关键词")
    };

    let ed_el = if is_bulk {
        let inner_h = max(44.0, field_h - 18.0);
        kui::long_input_multi(ui, s.editor, placeholder, target_fs, 22.0, inner_h, inner_h, p.ink, p.faint, p.accent_soft)
            .aria_label(ed_aria)
    } else {
        let single_view = kui::Editor {
            id: s.editor.id,
            mode: kui::InputMode.InlineSingle,
            placeholder: placeholder,
            value: buf256(s.editor.value),
            cursor: min(s.editor.cursor, 256),
            select_all: s.editor.select_all,
            ..
        };
        kui::input_line(ui, single_view, placeholder, target_fs, 26.0, p.ink, p.faint, p.accent_soft)
            .aria_label(ed_aria)
            .expanded(show_dropdown)
    };

    // Composer box with spring border focus glow
    let firm_edge = s.editor_focused || show_dropdown;
    let edge_t = kui_ui::clamp01(kui::pro_spring_f32(ui, key(base, "composer-edge"), if firm_edge { 1.0 } else { 0.0 }, 0.18));
    let rest_edge = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.10) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.07) };
    let box_border = kui::pro_mix_color(rest_edge, p.line_strong, edge_t);

    var composer_box = kui_ui::div(ui)
        .id_u64(key(base, "composer-box"))
        .relative()
        .w_full()
        .max_w(600.0)
        .bg(box_bg)
        .border_1()
        .border_color(box_border)
        .shadow_lg()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "composer-field-wrap"))
                .w_full()
                .h(field_h)
                .pt(14.0)
                .px_pad(16.0)
                .pb(4.0)
                .flex_col()
                .child(ed_el)
        )
        .child(composer_bar);
    if show_dropdown {
        composer_box = composer_box.rounded_tl(10.0).rounded_tr(10.0).rounded_bl(0.0).rounded_br(0.0);
    } else {
        composer_box = composer_box.rounded(10.0);
    }

    // Hero section with live drifting 160x88 atmospheric aurora
    let hero_id = key(base, "hero-section");
    let hb = ui.bounds_of(hero_id);
    let hero_w: f32 = if hb.size.width > 40.0 { hb.size.width } else { max(260.0, width - (if mobile { 16.0 } else { 24.0 })) };
    let hero_h: f32 = if hb.size.height > 40.0 { hb.size.height } else { if mobile { 216.0 } else { 324.0 } };

    let hero_section = kui_ui::div(ui)
        .id_u64(hero_id)
        .relative()
        .w_full()
        .flex_none()
        .pt(if mobile { 40.0 } else { 72.0 })
        .px_pad(if mobile { 12.0 } else { 24.0 })
        .pb(if mobile { 20.0 } else { 88.0 })
        .flex_col()
        .items_center()
        .gap(if mobile { 22.0 } else { 28.0 })
        .child(render_hero_glow(ui, p.dark, page_surface, hero_w, hero_h, elapsed, rm))
        .child(kui_ui::div(ui).relative().child(title_el))
        .child(composer_box);

    // Trending switcher (Rising / Falling) with sliding pro_pill_indicator
    let trend_surface_id = key(base, "trend-group");
    let active_trend_id = key(base, str("trend-", trend_slug(s.trend_dir)));
    let trend_pill_ready = ui.bounds_of(trend_surface_id).size.width >= 1.0 && ui.bounds_of(active_trend_id).size.height >= 1.0;
    let dirs = trend_all();
    var trend_switcher = kui_ui::div(ui)
        .id_u64(trend_surface_id)
        .role(kgpui::Role.RadioGroup)
        .aria_label(kui::tr(ui, "Trend", "趋势方向"))
        .relative()
        .flex_none()
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(kui::pro_pill_indicator(
            ui,
            trend_surface_id,
            active_trend_id,
            6.0,
            p.chip,
            kgpui::transparent_black(),
            false,
        ));
    for di in 0..2 {
        trend_switcher = trend_switcher.child(render_trend_button(ui, base, dirs[di], s.trend_dir, trend_pill_ready, up_color, down_color, p));
    }

    // Popular & Trending columns (with pro_view_transition on Rising/Falling switch)
    let pop_body = render_keyword_column(
        s, ui, base, 200, 800, s.popular, false, mobile, width, skel_phase, up_color, down_color, p,
    );
    let trend_body_raw = if s.trend_dir == PromptTrendDirection.Rising {
        render_keyword_column(s, ui, base, 220, 900, s.rising, true, mobile, width, skel_phase, up_color, down_color, p)
    } else {
        render_keyword_column(s, ui, base, 240, 900, s.falling, true, mobile, width, skel_phase, up_color, down_color, p)
    };
    let trend_tx_key: i64 = if s.trend_dir == PromptTrendDirection.Rising { 1 } else { 2 };
    let trend_body = kui::pro_view_transition(ui, key(base, "trend-list-tx"), trend_tx_key, trend_body_raw);

    let col_px: f32 = if mobile { 14.0 } else if width < 760.0 { 16.0 } else { 20.0 };
    let left_col = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .pt(16.0)
        .px_pad(col_px)
        .pb(10.0)
        .flex_col()
        .child(
            kui_ui::div(ui)
                .min_h(28.0)
                .mb(8.0)
                .flex_row()
                .items_center()
                .justify_between()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Popular Keywords", "热门关键词")).text_size(15.0).line_height(24.0).font_medium().text_color(p.strong))
        )
        .child(pop_body);

    var right_col = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .pt(16.0)
        .px_pad(col_px)
        .pb(10.0)
        .flex_col()
        .child(
            kui_ui::div(ui)
                .min_h(28.0)
                .mb(8.0)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(12.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Trending Keywords", "趋势关键词")).text_size(15.0).line_height(24.0).font_medium().text_color(p.strong))
                .child(trend_switcher)
        )
        .child(trend_body);
    if stack_cols {
        right_col = right_col.border_t_1().border_color(divider_border);
    } else {
        right_col = right_col.border_l_1().border_color(divider_border);
    }

    var keywords_card = kui_ui::div(ui)
        .id_u64(key(base, "keywords-card"))
        .w_full()
        .rounded(10.0)
        .bg(card_surface)
        .border_1()
        .border_color(card_border)
        .shadow(pro_card_shadow_token(p.dark));
    if stack_cols {
        keywords_card = keywords_card.flex_col().child(left_col).child(right_col);
    } else {
        keywords_card = keywords_card.flex_row().child(left_col).child(right_col);
    }

    // Folded Results Card above Keywords Card
    let section_gap: f32 = if mobile { 12.0 } else { 16.0 };
    let show_res = s.has_results && s.results.len > 0;
    let res_amt = kui::pro_phase(ui, key(base, "results-fold-phase"), show_res, 0.24, 0.18);
    var lower_stack = kui_ui::div(ui).w_full().flex_col();
    if res_amt > 0.001 && (s.results.len > 0 || s.last_results.len > 0) {
        let res_card = if s.results.len > 0 {
            render_results_card(s, ui, base, s.results, stack_cols, up_color, down_color, on_blue, p)
        } else {
            render_results_card(s, ui, base, s.last_results, stack_cols, up_color, down_color, on_blue, p)
        };
        let res_wrap = kui_ui::div(ui).w_full().pb(section_gap).flex_col().child(res_card);
        lower_stack = lower_stack.child(kui::pro_fold(ui, key(base, "results-fold"), res_amt, 136.0, res_wrap));
    }
    lower_stack = lower_stack.child(keywords_card);

    let scroll = kui_ui::div(ui)
        .id_u64(key(base, "scroll"))
        .size_full()
        .min_h(0.0)
        .overflow_y_scroll()
        .pt(12.0)
        .px_pad(if mobile { 8.0 } else { 12.0 })
        .pb(if mobile { 16.0 } else { 24.0 })
        .flex_col()
        .gap(section_gap)
        .child(hero_section)
        .child(lower_stack);

    var page = kui_ui::div(ui)
        .id_u64(key(base, "page-root"))
        .relative()
        .size_full()
        .min_h(0.0)
        .bg(page_surface)
        .overflow_hidden()
        .child(scroll);

    // Floating combobox autocomplete listbox anchored to composer_bounds.bottom() - 1
    let pop_amt = kui::pro_phase(ui, key(base, "relevant-pop"), show_dropdown, 0.16, 0.12);
    if (show_dropdown || pop_amt > 0.001) && shown_suggestions.len > 0 {
        let cb = ui.bounds_of(key(base, "composer-box"));
        let pb = ui.bounds_of(key(base, "page-root"));
        if cb.size.width > 1.0 && pb.size.width > 1.0 {
            let left_px = max(8.0, cb.origin.x - pb.origin.x);
            let top_px = (cb.origin.y + cb.size.height) - pb.origin.y - 1.0;
            let list_w = max(220.0, cb.size.width);

            let sug_surface_id = key(base, "relevant-rows");
            let active_opt_id = kui_ui::eid_index(base, 150 + active_idx);
            let sug_pill_ready = ui.bounds_of(sug_surface_id).size.width >= 1.0
                && ui.bounds_of(active_opt_id).size.height >= 1.0;

            var list_rows = kui_ui::div(ui)
                .id_u64(sug_surface_id)
                .relative()
                .w_full()
                .flex_col()
                .child(kui::pro_pill_indicator(
                    ui,
                    sug_surface_id,
                    active_opt_id,
                    6.0,
                    p.hover,
                    kgpui::transparent_black(),
                    false,
                ));
            for si in 0..shown_suggestions.len {
                list_rows = list_rows.child(render_suggestion_row(
                    ui,
                    base,
                    si,
                    shown_suggestions[si],
                    shown_typed,
                    si == active_idx,
                    sug_pill_ready,
                    up_color,
                    down_color,
                    p,
                ));
            }

            let popup = kui_ui::div(ui)
                .id_u64(key(base, "relevant-listbox"))
                .role(kgpui::Role.ListBox)
                .aria_label(kui::tr(ui, "Relevant searches", "相关搜索"))
                .w_full()
                .p(6.0)
                .rounded_bl(10.0)
                .rounded_br(10.0)
                .bg(box_bg)
                .border_1()
                .border_color(p.line_strong)
                .shadow_lg()
                .flex_col()
                .child(
                    kui_ui::div(ui)
                        .px_pad(10.0)
                        .pt(6.0)
                        .pb(5.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Relevant searches", "相关搜索")).text_size(12.0).text_color(p.muted))
                )
                .child(list_rows);
            if show_dropdown {
                ui.nodes[popup.idx].style.stop_propagation = true;
            }

            page = page.child(
                kui_ui::div(ui)
                    .id_u64(key(base, "relevant-overlay"))
                    .absolute()
                    .overlay()
                    .z_index(22)
                    .left(left_px)
                    .top(top_px - 4.0 * (1.0 - pop_amt))
                    .w(list_w)
                    .opacity(pop_amt)
                    .child(popup)
            );
        } else {
            ui.request_animation_frame();
        }
    }

    // Bottom-right auto-dismissing timed toast
    if s.toast_kind != 0 {
        let tmsg = if s.toast_kind == 2 {
            kui::tr(ui, "Paste a page's address first", "请先粘贴网页链接")
        } else {
            kui::tr(ui, "Type a prompt first", "请先输入提问或关键词")
        };
        page = page.child(kui::pro_timed_toast(ui, key(base, "toast"), s.toast_timer, tmsg));
    }

    page
}

// --- Top-Level Screen Render (Full AppShell + Standalone Mode) ---

fn render(s: PromptExplorerScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let base = kui_ui::eid_hash(s.id_str);
    let shell_base = key(base, "shell");

    s.update(ui, base);

    let fallback_w: f32 = if s.standalone {
        ui.viewport_w
    } else {
        let side_w = s.shell.page_sidebar_width(ui, shell_base);
        let inset: f32 = if s.layout == kui::AppShellLayout.Flat {
            0.0
        } else if side_w == 0.0 {
            16.0
        } else {
            8.0
        };
        max(1.0, ui.viewport_w - side_w - inset - 2.0)
    };
    let measured = ui.bounds_of(key(base, "page-root")).size.width;
    let vp_changed = abs(ui.viewport_w - s.last_vp_w) > 0.5;
    s.last_vp_w = ui.viewport_w;
    if s.standalone && measured <= 1.0 {
        ui.request_animation_frame();
    }
    let page_w = if measured > 1.0 && !vp_changed { measured } else { fallback_w };
    s.page_width = page_w;

    let page = s.render_page(ui, base, page_w);
    if s.standalone {
        return page;
    }

    // Northwind 5-item sidebar with Conversations active (exact match with build_northwind_sidebar)
    let nav_items: kui::ShellNavItem[5] = [
        kui::ShellNavItem { id: "overview", label: kui::tr(ui, "Overview", "概览"), icon: kui::ProIcon.Grid },
        kui::ShellNavItem { id: "answer-engine-insights", label: kui::tr(ui, "Answer Engine Insights", "答案引擎洞察"), icon: kui::ProIcon.Bolt },
        kui::ShellNavItem { id: "my-website", label: kui::tr(ui, "My Website", "我的网站"), icon: kui::ProIcon.Globe },
        kui::ShellNavItem { id: "conversations", label: kui::tr(ui, "Conversations", "对话探索"), icon: kui::ProIcon.Thread },
        kui::ShellNavItem { id: "actions", label: kui::tr(ui, "Actions", "自动化动作"), icon: kui::ProIcon.Refresh },
    ];
    let nav_groups: kui::ShellNavGroup[1] = [
        kui::ShellNavGroup { heading: "", start_idx: 0, count: 5 },
    ];

    let ws_str: const u8[:] = if s.workspace.len > 0 { s.workspace } else { "Northwind" };
    let uname_str: const u8[:] = if s.user_name.len > 0 { s.user_name } else { "Alex Morgan" };
    let uemail_str: const u8[:] = if s.user_email.len > 0 { s.user_email } else { "alex@northwind.ai" };

    let root = s.shell.app_shell_page(
        ui,
        page,
        true,
        shell_base,
        ws_str,
        uname_str,
        uemail_str,
        nav_items,
        nav_groups,
    );

    if s.shell.last_event == kui::AppShellEvent.Navigate {
        s.emit(PromptExplorerEvent.Navigate { label: buf64(s.shell.last_event_arg) });
    }
    root
}

// --- Session-Isolated Preview Demo ---

var previews: PromptExplorerScreen[16] = [PromptExplorerScreen {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if ui.begin_demo("prompt-explorer:preview") {
        init_screen(s, "prompt-explorer", false);
    }
    s.render(ui)
}
