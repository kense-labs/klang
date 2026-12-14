// PromptExplorerScreen — AI prompt and keyword explorer with drifting atmospheric light hero,
// single/URL/bulk prompt composer, live completion dropdown, per-engine breakdown inspector,
// and side-by-side Popular & Trending sparkline tables.
// Faithful pure-K source-to-source port of KUI registry/src/components/prompt_explorer.rs.

namespace kui_prompt_explorer;

import std;
import math;
import engine.color;
import engine.geom;
import engine.motion;
import engine.draw;
import engine.path;
import engine.style;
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

let ARROW_UP_SVG: const u8[:] = "<path d=\"M12 5.5V19\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"2\"></path><path d=\"M18 11C18 11 13.5811 5.00001 12 5C10.4188 4.99999 6 11 6 11\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"2\"></path>";

let ARROW_DOWN_SVG: const u8[:] = "<path d=\"M12 18.502V5.00195\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"2\"></path><path d=\"M18 13.002C18 13.002 13.5811 19.0019 12 19.002C10.4188 19.002 6 13.002 6 13.002\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"2\"></path>";

let CHART_RISING_SVG: const u8[:] = "<path d=\"M21 21H10C6.70017 21 5.05025 21 4.02513 19.9749C3 18.9497 3 17.2998 3 14V3\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"1.9\"></path><path d=\"M7.99707 16.999C11.5286 16.999 18.9122 15.5348 18.6979 6.43269M16.4886 8.04302L18.3721 6.14612C18.5656 5.95127 18.8798 5.94981 19.0751 6.14286L20.9971 8.04302\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

let CHART_FALLING_SVG: const u8[:] = "<path d=\"M21 21H10C6.70017 21 5.05025 21 4.02513 19.9749C3 18.9497 3 17.2998 3 14V3\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"1.9\"></path><path d=\"M6.99707 5.99902C10.5286 5.999 17.9122 7.46328 17.6979 16.5654M15.4886 14.955L17.3721 16.8519C17.5656 17.0468 17.8798 17.0482 18.0751 16.8552L19.9971 14.955\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

enum PromptAnalyseMode {
    Keyword,
    Url,
}

enum PromptTrendDirection {
    Rising,
    Falling,
}

struct PromptKeywordItem {
    text: const u8[:],
    volume: i64,
    change: i64,
}

struct PromptAnalysisResult {
    text: u8[..128] = [],
    volume: i64 = 0,
    change: i64 = 0,
    share: f32 = 0.0,
    trend: f32[12] = [0.0; 12],
}

struct State {
    id_str: const u8[:],
    active_nav: i64 = 3,        // Conversations
    sidebar_open: bool = true,
    mode: i64 = 0,              // 0=Keyword, 1=Url
    bulk: bool = false,
    trend_dir: i64 = 0,         // 0=Rising, 1=Falling
    has_results: bool = false,
    selected_result: i64 = -1,  // -1=none; 0..5 expanded engine breakdown row
    dropdown_dismissed: bool = false,
    toast_kind: i64 = 0,        // 0=none, 1=empty keyword, 2=empty url
    toast_ts: f32 = 0.0,
}

fn new(id: const u8[:] = "prompt-explorer") -> State {
    State { id_str: id, .. }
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

// Canonical 12-point monthly sparkline series derived deterministically from (text, volume, change).
fn deterministic_trend(text: const u8[:], volume: i64, change: i64) -> f32[12] {
    var r: u32 = 0;
    for b in text {
        r = r * 31 + b;
    }
    let vf: f32 = volume;
    let vol_f: f32 = max(1.0, vf);
    let start: f32 = max(1.0, vol_f - change * 6.0);
    var out: f32[12] = [0.0; 12];
    for n in 0..12 {
        r = r * 1103515245 + 12345;
        let unit: f32 = ((r >> 8) & 0xFFFF) / 65536.0;
        let frac: f32 = n / 11.0;
        let jitter: f32 = (unit - 0.5) * vol_f * 0.12;
        let v: f32 = start + (vol_f - start) * frac + jitter;
        out[n] = if v < 0.0 { 0.0 } else { v };
    }
    out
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

// Exact upstream formatter: 205_000 -> "205k", 88_100 -> "88.1k", 2_100 -> "2.1k", 1_260_000 -> "1.3M".
fn format_prompt_volume(value: i64) -> u8[..16] {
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

fn format_signed_delta(change: i64) -> u8[..20] {
    var out: u8[..20] = [];
    if change == 0 {
        out.append("0");
        return out;
    }
    let mag = format_prompt_volume(change);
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

fn default_prompt_catalog() -> PromptKeywordItem[26] {
    [
        PromptKeywordItem { text: "northwind ai visibility", volume: 549400, change: 76200 },
        PromptKeywordItem { text: "northwind ai", volume: 35000, change: -2700 },
        PromptKeywordItem { text: "northwind against semrush", volume: 6400, change: 1500 },
        PromptKeywordItem { text: "northwind pricing", volume: 18900, change: 2100 },
        PromptKeywordItem { text: "northwind vs semrush", volume: 195000, change: 2100 },
        PromptKeywordItem { text: "northwind review", volume: 12300, change: 900 },
        PromptKeywordItem { text: "northwind alternatives", volume: 9800, change: -400 },
        PromptKeywordItem { text: "generative ai tools", volume: 135000, change: 2100 },
        PromptKeywordItem { text: "generative ai", volume: 97000, change: 1800 },
        PromptKeywordItem { text: "generative engine optimization", volume: 41200, change: 6900 },
        PromptKeywordItem { text: "geo", volume: 133000, change: -2100 },
        PromptKeywordItem { text: "geo vs seo", volume: 28400, change: 3300 },
        PromptKeywordItem { text: "aeo", volume: 120000, change: 1400 },
        PromptKeywordItem { text: "aeo tools", volume: 22700, change: 4100 },
        PromptKeywordItem { text: "answer engine optimization", volume: 58600, change: 5200 },
        PromptKeywordItem { text: "ai search visibility", volume: 47300, change: 7800 },
        PromptKeywordItem { text: "ai content optimization", volume: 64000, change: 6400 },
        PromptKeywordItem { text: "ai overviews tracking", volume: 15600, change: 2600 },
        PromptKeywordItem { text: "google ai overviews", volume: 70000, change: 2900 },
        PromptKeywordItem { text: "boost ai visibility", volume: 72000, change: 3400 },
        PromptKeywordItem { text: "best seo tools 2026", volume: 88100, change: -5600 },
        PromptKeywordItem { text: "seo", volume: 42000, change: 7100 },
        PromptKeywordItem { text: "seo vs aeo", volume: 108000, change: -2100 },
        PromptKeywordItem { text: "chatgpt brand mentions", volume: 19800, change: 4400 },
        PromptKeywordItem { text: "chatgpt rank tracking", volume: 11400, change: 2300 },
        PromptKeywordItem { text: "perplexity citations", volume: 8900, change: 1900 },
    ]
}

fn default_popular_keywords() -> PromptKeywordItem[7] {
    [
        PromptKeywordItem { text: "Northwind ai", volume: 205000, change: 2100 },
        PromptKeywordItem { text: "northwind vs semrush", volume: 195000, change: 2100 },
        PromptKeywordItem { text: "northwind ai visibility", volume: 147000, change: 2100 },
        PromptKeywordItem { text: "geo", volume: 133000, change: -2100 },
        PromptKeywordItem { text: "aeo", volume: 131000, change: 2100 },
        PromptKeywordItem { text: "seo vs aeo", volume: 108000, change: -2100 },
        PromptKeywordItem { text: "boost ai visibility", volume: 114000, change: 2100 },
    ]
}

fn default_rising_keywords() -> PromptKeywordItem[7] {
    [
        PromptKeywordItem { text: "generative ai tools", volume: 135000, change: 2100 },
        PromptKeywordItem { text: "aeo", volume: 120000, change: 1400 },
        PromptKeywordItem { text: "generative ai", volume: 97000, change: 1800 },
        PromptKeywordItem { text: "boost ai visibility", volume: 72000, change: 3400 },
        PromptKeywordItem { text: "google ai overviews", volume: 70000, change: 2900 },
        PromptKeywordItem { text: "ai content optimization", volume: 64000, change: 6400 },
        PromptKeywordItem { text: "seo", volume: 42000, change: 7100 },
    ]
}

fn default_falling_keywords() -> PromptKeywordItem[7] {
    [
        PromptKeywordItem { text: "best seo tools 2026", volume: 88100, change: -5600 },
        PromptKeywordItem { text: "geo", volume: 133000, change: -2100 },
        PromptKeywordItem { text: "seo vs aeo", volume: 108000, change: -2100 },
        PromptKeywordItem { text: "northwind ai", volume: 35000, change: -2700 },
        PromptKeywordItem { text: "keyword research tool", volume: 51200, change: -1900 },
        PromptKeywordItem { text: "backlink checker", volume: 33800, change: -1400 },
        PromptKeywordItem { text: "rank tracker", volume: 27500, change: -1100 },
    ]
}

fn synthesize_prompt_result(query: const u8[:], catalog: const PromptKeywordItem[:]) -> PromptAnalysisResult {
    let trimmed = trim(query);
    var res = PromptAnalysisResult { .. };
    let n = min(trimmed.len, 128);
    if n > 0 { res.text.append(trimmed[0..n]); }

    var h: u32 = 0;
    for b in trimmed {
        h = h * 33 + b;
    }

    var matched = false;
    var vol: i64 = 800 + ((h % 64000) as i64);
    var chg: i64 = (((h >> 5) % 4000) as i64) - 1400;
    for i in 0..catalog.len {
        if eq_ci(catalog[i].text, trimmed) {
            vol = catalog[i].volume;
            chg = catalog[i].change;
            matched = true;
            break;
        }
    }
    let _ = matched;
    res.volume = vol;
    res.change = chg;
    let sh_num: f32 = ((h >> 9) % 70);
    res.share = kui_ui::clamp01(sh_num / 100.0 + 0.04);
    res.trend = deterministic_trend(trimmed, vol, chg);
    res
}

fn rank_prompt_suggestions(query: const u8[:], mode: i64, catalog: const PromptKeywordItem[:]) -> i64[5], i64 {
    var out: i64[5] = [0; 5];
    var cnt: i64 = 0;
    let trimmed = trim(query);
    if trimmed.len == 0 || mode == 1 { return out, 0; }
    for i in 0..catalog.len {
        if cnt >= 5 { break; }
        if starts_with_ci(catalog[i].text, trimmed) {
            out[cnt] = i;
            cnt += 1;
        }
    }
    for i in 0..catalog.len {
        if cnt >= 5 { break; }
        if !starts_with_ci(catalog[i].text, trimmed) && find_ci(catalog[i].text, trimmed) >= 0 {
            out[cnt] = i;
            cnt += 1;
        }
    }
    return out, cnt;
}

fn render_mini_sparkline(ui: kui_ui::Ui&, vals: const f32[:], w: f32, h: f32, col: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    if vals.len >= 2 {
        var min_v = vals[0];
        var max_v = vals[0];
        for v in vals {
            if v < min_v { min_v = v; }
            if v > max_v { max_v = v; }
        }
        let span = max_v - min_v;
        var pb = kui_ui::PathBuilder { .. };
        for i in 0..vals.len {
            let px = 1.0 + (i / (vals.len - 1.0)) * (w - 2.0);
            let py = if abs(span) < 0.0001 {
                h * 0.5
            } else {
                h - 1.5 - ((vals[i] - min_v) / span) * (h - 3.0)
            };
            if i == 0 { pb.move_to(kui_ui::point(px, py)); }
            else { pb.line_to(kui_ui::point(px, py)); }
        }
        pb.stroke_into(dl, 1.4, col, true);
    }
    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn render_change_badge(
    ui: kui_ui::Ui&,
    change: i64,
    with_arrow: bool,
    up_color: kgpui::Hsla,
    down_color: kgpui::Hsla,
    muted: kgpui::Hsla,
) -> kui_ui::El {
    let col = if change > 0 { up_color } else if change < 0 { down_color } else { muted };
    var row = kui_ui::div(ui).flex_row().items_center().justify_end().gap(3.5);
    if with_arrow && change != 0 {
        let svg = if change > 0 { ARROW_UP_SVG } else { ARROW_DOWN_SVG };
        let mag_buf = format_prompt_volume(change);
        row = row
            .child(kui::pro_svg(ui, svg, 13.0, 24.0, col))
            .child(kui_ui::text_el(ui, mag_buf).text_size(12.5).font_mono().text_color(col).whitespace_nowrap());
    } else {
        let sgn_buf = format_signed_delta(change);
        row = row.child(kui_ui::text_el(ui, sgn_buf).text_size(12.5).font_mono().text_color(col).whitespace_nowrap());
    }
    row
}

fn render_highlighted_completion(ui: kui_ui::Ui&, text: const u8[:], typed: const u8[:], p: kui::ProPalette) -> kui_ui::El {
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

fn render_hero_glow(ui: kui_ui::Ui&, dark: bool, hero_w: f32, hero_h: f32, elapsed: f32, rm: bool) -> kui_ui::El {
    let t = if rm { 0.0 } else { elapsed };
    let wa = (t / 9.0) * 3.14159265;
    let wb = (t / 11.0) * 3.14159265;
    let wc = (t / 13.0) * 3.14159265;
    let dx1 = 26.0 * sin(wa);
    let dy1 = -10.0 * cos(wa);
    let dx2 = -24.0 * sin(wb);
    let dy2 = 10.0 * cos(wb);
    let dx3 = -22.0 * cos(wc);
    let dy3 = 12.0 * sin(wc);

    let bg_top = if dark { kui_ui::rgb(0x161a36) } else { kui_ui::rgb(0xe8f0ff) };
    let bg_bot = if dark { kui_ui::rgb(0x141417) } else { kui_ui::rgb(0xffffff) };
    let c_sky = if dark { kui_ui::rgb(0x4c86f8) } else { kui_ui::rgb(0x68a6f4) };
    let c_cyan = if dark { kui_ui::rgb(0x42b2e0) } else { kui_ui::rgb(0x76d4ee) };
    let c_lav = if dark { kui_ui::rgb(0x7e62e8) } else { kui_ui::rgb(0xc8b4ff) };
    let a1: f32 = if dark { 0.42 } else { 0.34 };
    let a2: f32 = if dark { 0.32 } else { 0.28 };
    let a3: f32 = if dark { 0.30 } else { 0.30 };

    kui_ui::div(ui)
        .absolute().inset_0().rounded_tl(12.0).rounded_tr(12.0).overflow_hidden()
        .bg_gradient(bg_top, bg_bot, 1.5708)
        .child(kui_ui::radial_glow_el(ui, hero_w * 0.72, hero_h * 1.45, c_sky.with_alpha(a1)).absolute().left(-hero_w * 0.14 + dx1).top(-hero_h * 0.28 + dy1))
        .child(kui_ui::radial_glow_el(ui, hero_w * 0.64, hero_h * 1.35, c_cyan.with_alpha(a2)).absolute().left(hero_w * 0.48 + dx2).top(-hero_h * 0.22 + dy2))
        .child(kui_ui::radial_glow_el(ui, hero_w * 0.62, hero_h * 1.25, c_lav.with_alpha(a3)).absolute().left(hero_w * 0.38 + dx3).top(hero_h * 0.04 + dy3))
}

fn last_line_slice(s: const u8[:]) -> const u8[:] {
    var start: i64 = 0;
    for i in 0..s.len {
        if s[i] == '\n' { start = i + 1; }
    }
    trim(s[start..s.len])
}

fn count_nonempty_lines(s: const u8[:]) -> i64 {
    var cnt: i64 = 0;
    var start: i64 = 0;
    for i in 0..s.len {
        if s[i] == '\n' {
            if trim(s[start..i]).len > 0 { cnt += 1; }
            start = i + 1;
        }
    }
    if start < s.len && trim(s[start..s.len]).len > 0 { cnt += 1; }
    cnt
}

fn parse_queries_from_text(s: const u8[:], bulk: bool, catalog: const PromptKeywordItem[:]) -> PromptAnalysisResult[6], i64 {
    var out: PromptAnalysisResult[6] = [
        PromptAnalysisResult { .. }, PromptAnalysisResult { .. }, PromptAnalysisResult { .. },
        PromptAnalysisResult { .. }, PromptAnalysisResult { .. }, PromptAnalysisResult { .. },
    ];
    var cnt: i64 = 0;
    if !bulk {
        let t = trim(s);
        if t.len > 0 {
            out[0] = synthesize_prompt_result(t, catalog);
            cnt = 1;
        }
        return out, cnt;
    }
    var start: i64 = 0;
    for i in 0..s.len {
        if s[i] == '\n' {
            let line = trim(s[start..i]);
            if line.len > 0 && cnt < 6 {
                out[cnt] = synthesize_prompt_result(line, catalog);
                cnt += 1;
            }
            start = i + 1;
        }
    }
    if start < s.len && cnt < 6 {
        let tail = trim(s[start..s.len]);
        if tail.len > 0 {
            out[cnt] = synthesize_prompt_result(tail, catalog);
            cnt += 1;
        }
    }
    return out, cnt;
}

fn render_inline_composer_editor(
    ui: kui_ui::Ui&,
    ed: kui::Editor&,
    min_h_px: f32,
    fs: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let focused = ui.is_focused(ed.id);
    let has_text = ed.value.len > 0;
    let display_str: const u8[:] = if has_text { ed.value } else { ed.placeholder };
    let text_col = if has_text { p.ink } else { p.faint };
    var inner = kui_ui::div(ui)
        .id_u64(ed.id).role(kgpui::Role.TextInput).aria_label(ed.placeholder).tab_index(0)
        .w_full().min_h(min_h_px).pt(12.0).px_pad(16.0).pb(4.0).cursor_text()
        .flex_row().items_center().gap(1.0)
        .child(kui_ui::text_el(ui, display_str).text_size(fs).text_color(text_col).truncate());
    if focused {
        inner = inner.child(kui_ui::div(ui).w(1.5).h(fs + 3.0).rounded_full().bg(p.ink));
    }
    inner
}

fn render_keyword_column(
    ui: kui_ui::Ui&,
    base: u64,
    slot_base: i64,
    items: const PromptKeywordItem[:],
    with_spark: bool,
    tight_cols: bool,
    mobile: bool,
    analysed_text: const u8[:],
    has_results: bool,
    up_color: kgpui::Hsla,
    down_color: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El, i64 {
    var clicked_idx: i64 = -1;
    let show_spark = with_spark && !mobile;
    let chg_w: f32 = if mobile || tight_cols { 58.0 } else { 70.0 };
    let vol_w: f32 = if mobile || tight_cols { 44.0 } else { 50.0 };
    let row_gap: f32 = if tight_cols { 8.0 } else { 14.0 };

    var list = kui_ui::div(ui).w_full().flex_col();
    for idx in 0..items.len {
        let item = items[idx];
        let rid = kui_ui::eid_index(base, slot_base + idx);
        if ui.was_clicked(rid) { clicked_idx = idx; }
        let is_analysed = has_results && eq_ci(analysed_text, item.text);
        let vol_buf = format_prompt_volume(item.volume);

        var row_content = kui_ui::div(ui)
            .id_u64(rid).role(kgpui::Role.Button).tab_index(0)
            .w_full().h(42.0).px_pad(8.0).rounded(6.0).cursor_pointer()
            .bg(if is_analysed { p.select } else { kgpui::transparent_black() }).hover_bg(p.hover)
            .flex_row().items_center().gap(row_gap)
            .child(kui_ui::text_el(ui, item.text).flex_1().min_w(0.0).truncate().text_size(13.0).text_color(p.ink));

        if show_spark {
            let trend = deterministic_trend(item.text, item.volume, item.change);
            row_content = row_content.child(
                kui_ui::div(ui).w(if tight_cols { 44.0 } else { 52.0 }).flex_none().flex_row().items_center().justify_center()
                    .child(render_mini_sparkline(ui, trend, if tight_cols { 40.0 } else { 46.0 }, 16.0, p.faint))
            );
        }

        row_content = row_content
            .child(
                kui_ui::div(ui).w(chg_w).flex_none().flex_row().justify_end()
                    .child(render_change_badge(ui, item.change, true, up_color, down_color, p.muted))
            )
            .child(
                kui_ui::div(ui).w(vol_w).flex_none().flex_row().justify_end()
                    .child(kui_ui::text_el(ui, vol_buf).text_size(12.5).font_mono().text_color(p.ink).whitespace_nowrap())
            );

        var wrap = kui_ui::div(ui).w_full().child(row_content);
        if idx > 0 { wrap = wrap.border_t_1().border_color(p.line); }
        list = list.child(wrap);
    }
    return list, clicked_idx;
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(st.id_str);
    let rm = kui::disabled_motion();
    let now_s = kui_ui::now_secs() as f32;

    let up_color = if p.dark { kui_ui::rgb(0x3dd68c) } else { kui_ui::rgb(0x12a150) };
    let down_color = if p.dark { kui_ui::rgb(0xff6369) } else { kui_ui::rgb(0xe5484d) };
    let on_blue = if p.dark { kui_ui::rgb(0x4fb0fe) } else { kui_ui::rgb(0x0a84ff) };
    let hero_ink = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.94) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.88) };
    let page_surface = if p.dark { kui_ui::rgb(0x141417) } else { p.panel };
    let box_bg = if p.dark { kui_ui::rgb(0x1b1b20) } else { kui_ui::rgb(0xffffff) };
    let card_surface = if p.dark { kui_ui::rgb(0x18181d) } else { kui_ui::rgb(0xffffff) };
    let card_border = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { p.line };
    let divider_border = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { p.line_strong };

    let content_w = max(420.0, ui.viewport_w - (if st.sidebar_open { 236.0 } else { 52.0 }));
    let stack_cols = content_w < 580.0;
    let tight_cols = content_w < 780.0;
    let mobile = content_w < 500.0;

    let catalog = default_prompt_catalog();
    let popular = default_popular_keywords();
    let rising = default_rising_keywords();
    let falling = default_falling_keywords();

    // Persistent text states for composer & analysed queries (bound before branches per §9.2)
    let ed_text_id = kui_ui::eid_hash(str(st.id_str, ":ed-text"));
    let res_text_id = kui_ui::eid_hash(str(st.id_str, ":res-text"));
    let stored_ed = ui.read_text_state(ed_text_id, "");
    let stored_res = ui.read_text_state(res_text_id, "");

    var cur_ed_buf: u8[..256] = [];
    let en = min(stored_ed.len, 256);
    if en > 0 { cur_ed_buf.append(stored_ed[0..en]); }

    var cur_res_buf: u8[..256] = [];
    let rn = min(stored_res.len, 256);
    if rn > 0 { cur_res_buf.append(stored_res[0..rn]); }

    // Inline editor setup & input processing
    let is_bulk = st.bulk && st.mode == 0;
    let placeholder = if st.mode == 1 {
        kui::tr(ui, "Paste a page – see which prompts it answers", "粘贴网页链接 — 查看它回答了哪些提问")
    } else if is_bulk {
        kui::tr(ui, "One prompt per line…", "每行输入一条提问或关键词…")
    } else {
        kui::tr(ui, "Type a prompt or keyword…", "输入提问或关键词…")
    };
    var ed = kui::editor_new(str(st.id_str, "-composer-ed"), if is_bulk { kui::InputMode.InlineMulti } else { kui::InputMode.InlineSingle }, placeholder);
    ed.set_text(cur_ed_buf);
    let ev = ed.handle_input(ui);
    if ev == kui::EditEvent.Changed {
        cur_ed_buf.resize(0);
        cur_ed_buf.append(ed.value);
        ui.write_text_state(ed_text_id, cur_ed_buf);
        st.dropdown_dismissed = false;
    } else if ev == kui::EditEvent.Cancelled {
        st.dropdown_dismissed = true;
    }

    // Mode switcher clicks (0=Keyword, 1=Url)
    for mi in 0..2 {
        if ui.was_clicked(kui_ui::eid_index(base, 10 + mi)) {
            st.mode = mi;
            if mi == 1 {
                st.bulk = false;
                st.dropdown_dismissed = true;
            }
        }
    }

    // Trend switcher clicks (0=Rising, 1=Falling)
    for di in 0..2 {
        if ui.was_clicked(kui_ui::eid_index(base, 20 + di)) {
            st.trend_dir = di;
        }
    }

    // Rank autocomplete suggestions for current query token
    let query_tok = if is_bulk { last_line_slice(cur_ed_buf) } else { trim(cur_ed_buf) };
    let sug_indices, sug_cnt = rank_prompt_suggestions(query_tok, st.mode, catalog);

    // Check clicks on suggestion rows, Analyse button, Clear analysis, and Result row inspector
    var triggered_submit = ev == kui::EditEvent.Submitted;
    var picked_kw: u8[..128] = [];
    for si in 0..sug_cnt {
        if ui.was_clicked(kui_ui::eid_index(base, 150 + si)) {
            let txt = catalog[sug_indices[si]].text;
            picked_kw.resize(0);
            picked_kw.append(txt[0..min(txt.len, 128)]);
        }
    }

    // Build Popular & Trending keyword columns (and capture keyword row clicks!)
    let pop_el, pop_clicked = render_keyword_column(ui, base, 200, popular, false, tight_cols, mobile, cur_res_buf, st.has_results, up_color, down_color, p);
    if pop_clicked >= 0 && pop_clicked < 7 {
        let txt = popular[pop_clicked].text;
        picked_kw.resize(0);
        picked_kw.append(txt[0..min(txt.len, 128)]);
    }

    var trend_el = kui_ui::div(ui);
    var trend_clicked: i64 = -1;
    if st.trend_dir == 0 {
        let te, tc = render_keyword_column(ui, base, 220, rising, true, tight_cols, mobile, cur_res_buf, st.has_results, up_color, down_color, p);
        trend_el = te;
        trend_clicked = tc;
    } else {
        let te, tc = render_keyword_column(ui, base, 240, falling, true, tight_cols, mobile, cur_res_buf, st.has_results, up_color, down_color, p);
        trend_el = te;
        trend_clicked = tc;
    }
    if trend_clicked >= 0 && trend_clicked < 7 {
        let txt = if st.trend_dir == 0 { rising[trend_clicked].text } else { falling[trend_clicked].text };
        picked_kw.resize(0);
        picked_kw.append(txt[0..min(txt.len, 128)]);
    }

    // Bulk switch + Analyse button
    var bulk_checked = st.bulk && st.mode == 0;
    let bulk_sw_el, bulk_sw_toggled = kui::pro_switch(ui, str(st.id_str, "-bulk-sw"), bulk_checked, "");
    let bulk_lbl_id = kui_ui::eid_index(base, 32);
    if st.mode == 0 && (bulk_sw_toggled || ui.was_clicked(bulk_lbl_id)) {
        st.bulk = !st.bulk;
    }

    let analyse_el, analyse_clicked = kui::pro_btn(ui, str(st.id_str, "-analyse-btn"), kui::tr(ui, "Analyse", "分析"), kui::ProBtnStyle.Primary, 30.0);
    if analyse_clicked { triggered_submit = true; }

    // Apply picked keyword (from Popular/Trending/Suggestions) OR Analyse submission
    if picked_kw.len > 0 {
        cur_ed_buf.resize(0);
        cur_ed_buf.append(picked_kw);
        ui.write_text_state(ed_text_id, cur_ed_buf);
        ed.set_text(cur_ed_buf);
        cur_res_buf.resize(0);
        cur_res_buf.append(picked_kw);
        ui.write_text_state(res_text_id, cur_res_buf);
        st.has_results = true;
        st.selected_result = 0;
        st.dropdown_dismissed = true;
    } else if triggered_submit {
        if trim(cur_ed_buf).len == 0 {
            st.toast_kind = if st.mode == 1 { 2 } else { 1 };
            st.toast_ts = now_s;
        } else {
            cur_res_buf.resize(0);
            cur_res_buf.append(cur_ed_buf);
            ui.write_text_state(res_text_id, cur_res_buf);
            st.has_results = true;
            st.selected_result = 0;
            st.dropdown_dismissed = true;
        }
    }

    // Clear analysis & inspector close buttons
    let clear_el, clear_clicked = kui::pro_icon_btn(ui, str(st.id_str, "-clear-res"), kui::ProIcon.Close, kui::tr(ui, "Clear the analysis", "关闭分析结果"), 28.0, false);
    if clear_clicked {
        st.has_results = false;
        st.selected_result = -1;
    }
    let insp_close_el, insp_close_clicked = kui::pro_icon_btn(ui, str(st.id_str, "-close-insp"), kui::ProIcon.Close, kui::tr(ui, "Close breakdown", "收起明细"), 24.0, false);
    if insp_close_clicked {
        st.selected_result = -1;
    }

    // Parse active analysis results rows
    let res_rows, res_cnt = parse_queries_from_text(cur_res_buf, is_bulk, catalog);
    if res_cnt == 0 { st.has_results = false; }
    for ri in 0..res_cnt {
        if ui.was_clicked(kui_ui::eid_index(base, 300 + ri)) {
            st.selected_result = if st.selected_result == ri { -1 } else { ri };
        }
    }
    if st.selected_result >= res_cnt { st.selected_result = if res_cnt > 0 { 0 } else { -1 }; }

    // --- Hero Section with Drifting Atmospheric Glow + Title + Composer ---
    let ed_focused = ui.is_focused(ed.id);
    let show_dropdown = !st.dropdown_dismissed && ed_focused && sug_cnt > 0 && st.mode == 0;
    let hero_h: f32 = if mobile { 200.0 } else { 270.0 };

    let title_el = if mobile {
        kui_ui::div(ui).max_w(440.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Explore what people are prompting ChatGPT", "探索大家正在向 ChatGPT 提问什么")).text_size(21.0).line_height(27.0).font_medium().text_color(hero_ink).text_center())
    } else {
        kui_ui::div(ui).max_w(520.0).flex_col().items_center()
            .child(kui_ui::text_el(ui, kui::tr(ui, "Explore what people are", "探索大家正在向")).text_size(27.0).line_height(35.0).font_medium().text_color(hero_ink).text_center())
            .child(kui_ui::text_el(ui, kui::tr(ui, "prompting ChatGPT", "ChatGPT 提问什么")).text_size(27.0).line_height(35.0).font_medium().text_color(hero_ink).text_center())
    };

    // Mode switcher (Search / Link)
    var mode_group = kui_ui::div(ui).flex_row().items_center().gap(2.0);
    for mi in 0..2 {
        let checked = st.mode == mi;
        let mid = kui_ui::eid_index(base, 10 + mi);
        let tip = if mi == 0 { kui::tr(ui, "Prompts and keywords", "提问与关键词") } else { kui::tr(ui, "A page's address", "网页地址") };
        let ic = if mi == 0 { kui::ProIcon.Search } else { kui::ProIcon.Link };
        let hov = ui.is_hovered(mid);
        var btn_wrap = kui_ui::div(ui).relative().flex_none()
            .child(
                kui_ui::div(ui)
                    .id_u64(mid).role(kgpui::Role.RadioButton).aria_label(tip).tab_index(0).checked(checked)
                    .size(28.0).rounded(6.0).cursor_pointer()
                    .bg(if checked { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover)
                    .flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, ic, 15.0, if checked { p.ink } else { p.faint }))
            );
        if hov {
            btn_wrap = btn_wrap.child(
                kui_ui::div(ui)
                    .absolute().overlay().z_index(18).bottom(34.0).left(-10.0)
                    .px_pad(7.0).py_pad(3.0).rounded(6.0).bg(kgpui::hsla(0.0, 0.0, 0.0, 0.86))
                    .child(kui_ui::text_el(ui, tip).text_size(11.5).font_medium().text_color(kui_ui::rgb(0xffffff)).whitespace_nowrap())
            );
        }
        mode_group = mode_group.child(btn_wrap);
    }

    let bulk_lbl = kui::tr(ui, "Bulk analysis", "批量分析");
    let bulk_ctrl = kui_ui::div(ui)
        .flex_none().flex_row().items_center().gap(6.0).opacity(if st.mode == 1 { 0.45 } else { 1.0 })
        .child(bulk_sw_el)
        .child(
            kui_ui::div(ui).id_u64(bulk_lbl_id).px_pad(3.0).py_pad(2.0).rounded(5.0).hover_bg(p.hover).cursor_pointer()
                .child(kui_ui::text_el(ui, bulk_lbl).text_size(12.5).text_color(p.text).whitespace_nowrap())
        );

    let line_cnt = if is_bulk { count_nonempty_lines(cur_ed_buf) } else { 0 };
    var composer_bar = kui_ui::div(ui)
        .w_full().pt(6.0).pr(10.0).pb(10.0).pl(12.0)
        .flex_row().items_center().flex_wrap().gap(if mobile { 8.0 } else { 10.0 })
        .child(mode_group)
        .child(kui_ui::div(ui).flex_1());
    if is_bulk && line_cnt > 0 {
        let cnt_txt = if line_cnt == 1 {
            str("1 ", kui::tr(ui, "prompt", "条提问"))
        } else {
            str(line_cnt, " ", kui::tr(ui, "prompts", "条提问"))
        };
        composer_bar = composer_bar.child(kui_ui::text_el(ui, cnt_txt).text_size(12.0).text_color(p.muted).whitespace_nowrap());
    }
    composer_bar = composer_bar.child(bulk_ctrl).child(analyse_el);

    let box_border = if ed_focused || show_dropdown { p.line_strong } else if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.10) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.08) };
    let field_h: f32 = if is_bulk { 68.0 } else { 42.0 };
    var composer_box = kui_ui::div(ui)
        .w_full().max_w(600.0).bg(box_bg).border_1().border_color(box_border).shadow_lg().flex_col()
        .child(render_inline_composer_editor(ui, ed, field_h, if mobile { 15.0 } else { 14.0 }, p))
        .child(composer_bar);
    if show_dropdown {
        composer_box = composer_box.rounded_tl(10.0).rounded_tr(10.0);
    } else {
        composer_box = composer_box.rounded(10.0);
    }

    var composer_wrap = kui_ui::div(ui).relative().w_full().max_w(600.0).flex_col().child(composer_box);
    if show_dropdown {
        var list_rows = kui_ui::div(ui).w_full().flex_col();
        for si in 0..sug_cnt {
            let opt = catalog[sug_indices[si]];
            let vol_s = format_prompt_volume(opt.volume);
            list_rows = list_rows.child(
                kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(base, 150 + si)).role(kgpui::Role.ListBoxOption).tab_index(0)
                    .w_full().h(34.0).px_pad(10.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().justify_between().gap(14.0)
                    .child(render_highlighted_completion(ui, opt.text, query_tok, p))
                    .child(
                        kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0)
                            .child(kui_ui::text_el(ui, vol_s).text_size(12.5).font_mono().text_color(p.ink))
                            .child(render_change_badge(ui, opt.change, false, up_color, down_color, p.muted))
                    )
            );
        }
        composer_wrap = composer_wrap.child(
            kui_ui::div(ui)
                .w_full().p(6.0).rounded_bl(10.0).rounded_br(10.0).bg(box_bg)
                .border_l_1().border_r_1().border_b_1().border_color(p.line_strong).shadow_lg().flex_col()
                .child(
                    kui_ui::div(ui).px_pad(10.0).pt(4.0).pb(5.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Relevant searches", "相关搜索")).text_size(12.0).text_color(p.muted))
                )
                .child(list_rows)
        );
    }

    let hero_section = kui_ui::div(ui)
        .relative().w_full().flex_none()
        .pt(if mobile { 28.0 } else { 52.0 })
        .px_pad(if mobile { 12.0 } else { 24.0 })
        .pb(if mobile { 20.0 } else { 56.0 })
        .flex_col().items_center().gap(if mobile { 18.0 } else { 24.0 })
        .child(render_hero_glow(ui, p.dark, content_w - 24.0, hero_h, now_s, rm))
        .child(kui_ui::div(ui).relative().child(title_el))
        .child(composer_wrap);

    // --- Optional Analysis Results Card (with per-engine breakdown inspector) ---
    var content_col = kui_ui::div(ui).w_full().flex_col().gap(if mobile { 12.0 } else { 16.0 });
    if st.has_results && res_cnt > 0 {
        var total_vol: i64 = 0;
        var sum_share: f32 = 0.0;
        for ri in 0..res_cnt {
            total_vol += res_rows[ri].volume;
            sum_share += res_rows[ri].share;
        }
        let avg_share: f32 = sum_share / res_cnt;
        let avg_pct = (avg_share * 100.0 + 0.5) as i64;
        let tot_vol_buf = format_prompt_volume(total_vol);
        let res_heading_multi = str(res_cnt, " ", kui::tr(ui, "prompts", "条提问"));
        let res_heading: const u8[:] = if res_cnt > 1 { res_heading_multi } else { kui::tr(ui, "Analysis", "分析结果") };

        var thead = kui_ui::div(ui)
            .w_full().h(28.0).px_pad(8.0).flex_row().items_center().gap(14.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "PROMPT", "提问")).flex_1().min_w(0.0).text_size(10.5).font_medium().text_color(p.muted))
            .child(kui_ui::div(ui).w(if stack_cols { 76.0 } else { 92.0 }).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, kui::tr(ui, "PROMPTS / MO", "月提问量")).text_size(10.5).font_medium().text_color(p.muted)))
            .child(kui_ui::div(ui).w(if stack_cols { 66.0 } else { 76.0 }).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, kui::tr(ui, "CHANGE", "环比变化")).text_size(10.5).font_medium().text_color(p.muted)));
        if !stack_cols {
            thead = thead
                .child(kui_ui::div(ui).w(88.0).flex_none().flex_row().justify_center().child(kui_ui::text_el(ui, kui::tr(ui, "12 MONTHS", "近 12 个月")).text_size(10.5).font_medium().text_color(p.muted)))
                .child(kui_ui::div(ui).w(140.0).flex_none().child(kui_ui::text_el(ui, kui::tr(ui, "MENTIONS YOU", "品牌提及率")).text_size(10.5).font_medium().text_color(p.muted)));
        }

        var table = kui_ui::div(ui).w_full().px_pad(12.0).pb(8.0).flex_col().child(thead);
        for ri in 0..res_cnt {
            let row = res_rows[ri];
            let sel = st.selected_result == ri;
            let rvol_buf = format_prompt_volume(row.volume);
            let spct = (row.share * 100.0 + 0.5) as i64;
            var rbody = kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(base, 300 + ri)).role(kgpui::Role.Button).tab_index(0)
                .w_full().h(42.0).px_pad(8.0).rounded(6.0).cursor_pointer()
                .bg(if sel { p.select } else { kgpui::transparent_black() }).hover_bg(p.hover)
                .flex_row().items_center().gap(14.0)
                .child(kui_ui::text_el(ui, row.text).flex_1().min_w(0.0).truncate().text_size(13.0).text_color(p.ink))
                .child(kui_ui::div(ui).w(if stack_cols { 76.0 } else { 92.0 }).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, rvol_buf).text_size(13.0).font_mono().text_color(p.ink)))
                .child(kui_ui::div(ui).w(if stack_cols { 66.0 } else { 76.0 }).flex_none().flex_row().justify_end().child(render_change_badge(ui, row.change, true, up_color, down_color, p.muted)));
            if !stack_cols {
                rbody = rbody
                    .child(kui_ui::div(ui).w(88.0).flex_none().flex_row().items_center().justify_center().child(render_mini_sparkline(ui, row.trend, 68.0, 18.0, p.faint)))
                    .child(
                        kui_ui::div(ui).w(140.0).flex_none().flex_row().items_center().gap(10.0)
                            .child(kui_ui::div(ui).flex_1().min_w(0.0).child(kui::pro_spring_bar(ui, row.share, on_blue, 6.0)))
                            .child(kui_ui::div(ui).w(34.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, str(spct, "%")).text_size(12.5).font_mono().text_color(p.text)))
                    );
            }
            table = table.child(kui_ui::div(ui).w_full().border_t_1().border_color(p.line).child(rbody));
        }

        var res_hdr_right = kui_ui::div(ui).flex_row().items_center().gap(12.0);
        if !stack_cols {
            res_hdr_right = res_hdr_right
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(5.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Total", "月总计")).text_size(12.0).text_color(p.muted))
                        .child(kui_ui::text_el(ui, tot_vol_buf).text_size(12.0).font_mono().font_medium().text_color(p.ink))
                )
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Avg share", "平均提及")).text_size(12.0).text_color(p.muted))
                        .child(kui_ui::div(ui).w(40.0).child(kui::pro_spring_bar(ui, avg_share, on_blue, 5.0)))
                        .child(kui_ui::text_el(ui, str(avg_pct, "%")).text_size(12.0).font_mono().font_medium().text_color(p.ink))
                );
        }
        res_hdr_right = res_hdr_right.child(clear_el);

        var res_card = kui_ui::div(ui)
            .w_full().rounded(10.0).bg(card_surface).border_1().border_color(card_border).shadow_sm().flex_col()
            .child(
                kui_ui::div(ui).pt(12.0).pr(14.0).pb(4.0).pl(18.0).flex_row().items_center().justify_between().gap(10.0)
                    .child(kui_ui::text_el(ui, res_heading).text_size(15.0).font_medium().text_color(p.strong))
                    .child(res_hdr_right)
            )
            .child(table);

        // Per-engine Answer Engine Breakdown Inspector
        if st.selected_result >= 0 && st.selected_result < res_cnt {
            let irow = res_rows[st.selected_result];
            let eng_vals = synthesize_engine_breakdown(irow.text, irow.share);
            let eng_names: const u8[:][4] = ["ChatGPT", "Perplexity", "AI Overviews", "Claude"];
            var eng_grid = kui_ui::div(ui).w_full().flex_row().gap(8.0);
            if stack_cols { eng_grid = eng_grid.flex_wrap(); }
            for ei in 0..4 {
                let es = eng_vals[ei];
                let cited = es >= 0.20;
                let epct = (es * 100.0 + 0.5) as i64;
                var ehead_left = kui_ui::div(ui).flex_row().items_center().gap(5.0).min_w(0.0);
                if cited { ehead_left = ehead_left.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, on_blue)); }
                ehead_left = ehead_left.child(kui_ui::text_el(ui, eng_names[ei]).text_size(12.0).font_medium().text_color(p.ink).truncate());

                var ecard = kui_ui::div(ui)
                    .px_pad(10.0).py_pad(8.0).rounded(8.0).bg(p.card).border_1().border_color(p.line).flex_col().gap(6.0)
                    .child(
                        kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(6.0)
                            .child(ehead_left)
                            .child(kui_ui::text_el(ui, str(epct, "%")).text_size(12.0).font_mono().font_medium().text_color(p.strong))
                    )
                    .child(kui::pro_spring_bar(ui, es, on_blue, 5.0));
                if stack_cols { ecard = ecard.min_w(136.0).flex_1(); } else { ecard = ecard.flex_1().min_w(0.0); }
                eng_grid = eng_grid.child(ecard);
            }

            let insp_sub = str(kui::tr(ui, "Answer engine breakdown", "各答案引擎品牌提及率"), " · Northwind");
            res_card = res_card.child(
                kui_ui::div(ui).ml(12.0).mr(12.0).mb(12.0).p(12.0).rounded(8.0).bg(p.tray).border_1().border_color(p.line).flex_col().gap(10.0)
                    .child(
                        kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                            .child(
                                kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(8.0)
                                    .child(kui_ui::text_el(ui, irow.text).text_size(13.0).font_medium().text_color(p.strong).truncate())
                                    .child(kui_ui::text_el(ui, insp_sub).text_size(11.5).text_color(p.muted).truncate())
                            )
                            .child(insp_close_el)
                    )
                    .child(eng_grid)
            );
        }

        content_col = content_col.child(res_card);
    }

    // --- Side-by-Side Popular Keywords & Trending Keywords Card ---
    var trend_switcher = kui_ui::div(ui).flex_none().flex_row().items_center().gap(2.0);
    for di in 0..2 {
        let checked = st.trend_dir == di;
        let did = kui_ui::eid_index(base, 20 + di);
        let svg = if di == 0 { CHART_RISING_SVG } else { CHART_FALLING_SVG };
        let act_c = if di == 0 { up_color } else { down_color };
        let tip = if di == 0 { kui::tr(ui, "Rising", "上升趋势") } else { kui::tr(ui, "Falling", "下降趋势") };
        let hov = ui.is_hovered(did);
        var dw = kui_ui::div(ui).relative().flex_none()
            .child(
                kui_ui::div(ui)
                    .id_u64(did).role(kgpui::Role.RadioButton).aria_label(tip).tab_index(0).checked(checked)
                    .w(32.0).h(28.0).rounded(6.0).cursor_pointer()
                    .bg(if checked { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover)
                    .flex_row().items_center().justify_center()
                    .child(kui::pro_svg(ui, svg, 16.0, 24.0, if checked { act_c } else { p.faint }))
            );
        if hov {
            dw = dw.child(
                kui_ui::div(ui)
                    .absolute().overlay().z_index(18).bottom(34.0).right(0.0)
                    .px_pad(7.0).py_pad(3.0).rounded(6.0).bg(kgpui::hsla(0.0, 0.0, 0.0, 0.86))
                    .child(kui_ui::text_el(ui, tip).text_size(11.5).font_medium().text_color(kui_ui::rgb(0xffffff)).whitespace_nowrap())
            );
        }
        trend_switcher = trend_switcher.child(dw);
    }

    let col_px: f32 = if mobile { 12.0 } else if tight_cols { 14.0 } else { 18.0 };
    let left_col = kui_ui::div(ui)
        .flex_1().min_w(0.0).pt(14.0).px_pad(col_px).pb(8.0).flex_col()
        .child(
            kui_ui::div(ui).min_h(28.0).mb(6.0).flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Popular Keywords", "热门关键词")).text_size(15.0).font_medium().text_color(p.strong))
        )
        .child(pop_el);

    var right_col = kui_ui::div(ui)
        .flex_1().min_w(0.0).pt(14.0).px_pad(col_px).pb(8.0).flex_col()
        .child(
            kui_ui::div(ui).min_h(28.0).mb(6.0).flex_row().items_center().justify_between().gap(10.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Trending Keywords", "趋势关键词")).text_size(15.0).font_medium().text_color(p.strong))
                .child(trend_switcher)
        )
        .child(trend_el);
    if stack_cols {
        right_col = right_col.border_t_1().border_color(divider_border);
    } else {
        right_col = right_col.border_l_1().border_color(divider_border);
    }

    var keywords_card = kui_ui::div(ui)
        .w_full().rounded(10.0).bg(card_surface).border_1().border_color(card_border).shadow_sm();
    if stack_cols {
        keywords_card = keywords_card.flex_col().child(left_col).child(right_col);
    } else {
        keywords_card = keywords_card.flex_row().child(left_col).child(right_col);
    }

    content_col = content_col.child(keywords_card);

    let scroll = kui_ui::div(ui)
        .id_u64(kui_ui::eid_index(base, 80))
        .size_full().min_h(0.0).overflow_y_scroll()
        .pt(12.0).px_pad(if mobile { 8.0 } else { 12.0 }).pb(if mobile { 16.0 } else { 24.0 })
        .flex_col().gap(if mobile { 12.0 } else { 16.0 })
        .child(hero_section)
        .child(content_col);

    var page = kui_ui::div(ui)
        .id_u64(base).relative().size_full().min_h(0.0).bg(page_surface).overflow_hidden()
        .child(scroll);

    if st.toast_kind != 0 && (now_s - st.toast_ts) < 2.6 {
        let tmsg = if st.toast_kind == 2 {
            kui::tr(ui, "Paste a page's address first", "请先粘贴网页链接")
        } else {
            kui::tr(ui, "Type a prompt first", "请先输入提问或关键词")
        };
        page = page.child(
            kui_ui::div(ui).absolute().overlay().z_index(24).bottom(16.0).right(20.0)
                .child(kui::pro_toast_banner(ui, tmsg, on_blue))
        );
    }

    let nav_items: kui::ShellNavItem[5] = [
        kui::ShellNavItem { id: "overview", label: kui::tr(ui, "Overview", "概览"), icon: kui::ProIcon.Grid, badge: "" },
        kui::ShellNavItem { id: "answer-engine-insights", label: kui::tr(ui, "Answer Engine Insights", "答案引擎洞察"), icon: kui::ProIcon.Bolt, badge: "" },
        kui::ShellNavItem { id: "my-website", label: kui::tr(ui, "My Website", "我的网站"), icon: kui::ProIcon.Globe, badge: "" },
        kui::ShellNavItem { id: "conversations", label: kui::tr(ui, "Conversations", "对话探索"), icon: kui::ProIcon.Thread, badge: "" },
        kui::ShellNavItem { id: "actions", label: kui::tr(ui, "Actions", "自动化动作"), icon: kui::ProIcon.Refresh, badge: "" },
    ];
    let shell_el, _ = kui::render_app_shell(ui, str(st.id_str, "-shell"), "Northwind", nav_items, st.active_nav, st.sidebar_open, page, false);
    shell_el
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid0 = kui_ui::eid_hash("demo:prompt-explorer:s0");
    let sid1 = kui_ui::eid_hash("demo:prompt-explorer:s1");
    var st = new("prompt-explorer");

    {
        let r0 .= ui.state_of(sid0);
        if r0.initialized {
            let v = r0.int_val;
            st.mode = v & 1;
            st.bulk = ((v >> 1) & 1) != 0;
            st.trend_dir = (v >> 2) & 1;
            st.has_results = ((v >> 3) & 1) != 0;
            let raw_sel = (v >> 4) & 15;
            st.selected_result = if raw_sel == 15 { -1 } else { raw_sel };
            st.dropdown_dismissed = ((v >> 8) & 1) != 0;
            st.toast_kind = (v >> 9) & 3;
            st.sidebar_open = r0.bool_val;
            st.toast_ts = r0.float_val;
        }
    }
    {
        let r1 .= ui.state_of(sid1);
        if r1.initialized {
            st.active_nav = r1.int_val;
        }
    }

    let out = render(st, ui);

    {
        let w0 .= ui.state_of(sid0);
        w0.initialized = true;
        let enc_sel = if st.selected_result < 0 { 15 } else { st.selected_result & 15 };
        w0.int_val = (st.mode & 1)
            | ((if st.bulk { 1 } else { 0 }) << 1)
            | ((st.trend_dir & 1) << 2)
            | ((if st.has_results { 1 } else { 0 }) << 3)
            | (enc_sel << 4)
            | ((if st.dropdown_dismissed { 1 } else { 0 }) << 8)
            | ((st.toast_kind & 3) << 9);
        w0.bool_val = st.sidebar_open;
        w0.float_val = st.toast_ts;
    }
    {
        let w1 .= ui.state_of(sid1);
        w1.initialized = true;
        w1.int_val = st.active_nav;
    }
    out
}
