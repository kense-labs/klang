// LlmCostCalculator — Interactive LLM token cost estimator with live sliders, cache toggle, ranked bars, and breakdown.
// Source-to-source pure-K port of KUI `registry/src/components/llm_cost_calculator.rs` & `extra_story/llm_cost_calculator.rs`.

namespace kui_llm_cost_calculator;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.style;
import engine.state;
import engine.element;
import foundation.init;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.brand_mark;
import components.slider;

struct LlmModelPrice {
    id: u8[..24] = [],
    name: u8[..32] = [],
    provider: u8[..24] = [],
    input: f64 = 0.0,
    has_cached_input: bool = false,
    cached_input: f64 = 0.0,
    output: f64 = 0.0,
    brand: kui::BrandMark = kui::BrandMark.Claude,
}

struct LlmUsage {
    input_tokens: f64 = 8000.0,
    output_tokens: f64 = 500.0,
    requests_per_day: f64 = 5000.0,
    cache_enabled: bool = true,
    cache_hit_rate: f64 = 0.6,
    days_per_month: f64 = 30.0,
}

struct LlmCost {
    valid: bool = false,
    input: f64 = 0.0,
    cached_input: f64 = 0.0,
    output: f64 = 0.0,
    total: f64 = 0.0,
    per_request: f64 = 0.0,
}

enum LlmCostEvent {
    UsageChanged,
    Selected,
}

root struct LlmCostCalculator {
    initialized: bool = false,
    models: LlmModelPrice[>..] = [],
    usage: LlmUsage = LlmUsage {},
    initial: LlmUsage = LlmUsage {},
    selected_idx: i64 = 0,
    simulated: bool = false,
}

fn set_u8_24(dst: u8[..24]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 24) { dst.push(s[i]); }
}
fn set_u8_32(dst: u8[..32]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 32) { dst.push(s[i]); }
}

fn make_model(id: const u8[:], name: const u8[:], prov: const u8[:], input: f64, has_cached: bool, cached: f64, output: f64, bm: kui::BrandMark) -> LlmModelPrice {
    var m = LlmModelPrice { input: input, has_cached_input: has_cached, cached_input: cached, output: output, brand: bm };
    set_u8_24(m.id, id);
    set_u8_32(m.name, name);
    set_u8_24(m.provider, prov);
    m
}

fn compute_llm_cost(model: const LlmModelPrice&, usage: LlmUsage) -> LlmCost {
    if model.input < 0.0 || model.output < 0.0 || usage.input_tokens < 0.0
        || usage.output_tokens < 0.0 || usage.requests_per_day < 0.0 || usage.days_per_month < 0.0
        || usage.cache_hit_rate < 0.0 || usage.cache_hit_rate > 1.0
    {
        return LlmCost { valid: false };
    }
    let cached_price = if model.has_cached_input { model.cached_input } else { model.input };
    if cached_price < 0.0 { return LlmCost { valid: false }; }
    let share = if usage.cache_enabled { usage.cache_hit_rate } else { 0.0 };
    let multiplier = usage.requests_per_day * usage.days_per_month / 1000000.0;
    let input = usage.input_tokens * (1.0 - share) * model.input * multiplier;
    let cached_input = usage.input_tokens * share * cached_price * multiplier;
    let output = usage.output_tokens * model.output * multiplier;
    let per_request = (usage.input_tokens * ((1.0 - share) * model.input + share * cached_price)
        + usage.output_tokens * model.output) / 1000000.0;
    let total = input + cached_input + output;
    LlmCost { valid: true, input: input, cached_input: cached_input, output: output, total: total, per_request: per_request }
}

fn format_money(valid: bool, v: f64) -> u8[..24] {
    var out: u8[..24] = [];
    if !valid {
        let dash = "—";
        for i in 0..dash.len { out.push(dash[i]); }
        return out;
    }
    let val = max(0.0, v);
    if val >= 1000000.0 {
        let c = round((val / 1000000.0) * 100.0) as i64;
        let w = c / 100;
        let f = c % 100;
        let s = if f < 10 { str("$", w, ".0", f, "M") } else { str("$", w, ".", f, "M") };
        for i in 0..min(s.len, 24) { out.push(s[i]); }
        return out;
    }
    if val >= 100000.0 {
        let c = round((val / 1000.0) * 10.0) as i64;
        let w = c / 10;
        let f = c % 10;
        let s = str("$", w, ".", f, "K");
        for i in 0..min(s.len, 24) { out.push(s[i]); }
        return out;
    }
    let cents = round(val * 100.0) as i64;
    let whole = cents / 100;
    let frac = cents % 100;
    let wdig = str(whole);
    out.push('$');
    for i in 0..wdig.len {
        if i > 0 && ((wdig.len - i) % 3) == 0 && out.len < 24 { out.push(','); }
        if out.len < 24 { out.push(wdig[i]); }
    }
    if out.len < 24 { out.push('.'); }
    if frac < 10 {
        if out.len < 24 { out.push('0'); }
        let fs = str(frac);
        if fs.len > 0 && out.len < 24 { out.push(fs[0]); }
    } else {
        let fs = str(frac);
        for i in 0..fs.len { if out.len < 24 { out.push(fs[i]); } }
    }
    out
}

fn format_per_request(v: f64) -> u8[..24] {
    var out: u8[..24] = [];
    let scaled = round(max(0.0, v) * 100000.0) as i64;
    let whole = scaled / 100000;
    let frac = scaled % 100000;
    let fdig = str(frac);
    let prefix = str("$", whole, ".");
    for i in 0..min(prefix.len, 24) { out.push(prefix[i]); }
    for _ in 0..(5 - fdig.len) { if out.len < 24 { out.push('0'); } }
    for i in 0..fdig.len { if out.len < 24 { out.push(fdig[i]); } }
    out
}

fn init_demo(st: LlmCostCalculator&) {
    if st.initialized { return; }
    st.initialized = true;
    st.models.resize(0);
    st.models.push(make_model("claude", "Claude Sonnet 5.5", "Anthropic", 1.2, true, 0.25, 4.8, kui::BrandMark.Claude));
    st.models.push(make_model("gpt", "GPT-6.1 Sol", "OpenAI", 0.5, true, 0.15, 3.0, kui::BrandMark.OpenAi));
    st.models.push(make_model("gemini", "Gemini 4 Argon", "Google AI", 2.5, false, 0.0, 7.0, kui::BrandMark.Gemini));
    st.usage = LlmUsage {
        input_tokens: 8000.0,
        output_tokens: 500.0,
        requests_per_day: 5000.0,
        cache_enabled: true,
        cache_hit_rate: 0.6,
        days_per_month: 30.0,
    };
    st.initial = st.usage;
    st.selected_idx = 0;
}

fn render(st: LlmCostCalculator&, ui: kui_ui::Ui&) -> kui_ui::El {
    init_demo(st);

    let p = kui::paint_get();
    let rad = kui::surface_radius();
    let slider_w: f32 = min(420.0, max(300.0, ui.viewport_w - 110.0));

    var s_in = kui_slider::new("llm-sl-in", kui::tr(ui, "Input tokens", "输入 token"), 0.0, 200000.0, 100.0, kui_slider::SlideValue { low: st.usage.input_tokens });
    s_in.width = slider_w;
    let el_in, ch_in = kui_slider::render(s_in, ui, []);
    if ch_in { st.usage.input_tokens = s_in.value.low; }

    var s_out = kui_slider::new("llm-sl-out", kui::tr(ui, "Output tokens", "输出 token"), 0.0, 16000.0, 100.0, kui_slider::SlideValue { low: st.usage.output_tokens });
    s_out.width = slider_w;
    let el_out, ch_out = kui_slider::render(s_out, ui, []);
    if ch_out { st.usage.output_tokens = s_out.value.low; }

    var s_req = kui_slider::new("llm-sl-req", kui::tr(ui, "Requests per day", "每日请求"), 0.0, 1000000.0, 100.0, kui_slider::SlideValue { low: st.usage.requests_per_day });
    s_req.width = slider_w;
    let el_req, ch_req = kui_slider::render(s_req, ui, []);
    if ch_req { st.usage.requests_per_day = s_req.value.low; }

    var s_cache = kui_slider::with_suffix(
        kui_slider::new("llm-sl-cache", kui::tr(ui, "Cache hit rate", "缓存命中率"), 0.0, 100.0, 1.0, kui_slider::SlideValue { low: round(st.usage.cache_hit_rate * 100.0) }),
        "%"
    );
    s_cache.width = slider_w;
    let el_cache, ch_cache = kui_slider::render(s_cache, ui, []);
    if ch_cache { st.usage.cache_hit_rate = s_cache.value.low / 100.0; }

    let cache_btn_id = kui_ui::eid_hash("llm-cache");
    if ui.was_clicked(cache_btn_id) { st.usage.cache_enabled = !st.usage.cache_enabled; }
    let reset_btn_id = kui_ui::eid_hash("llm-reset");
    if ui.was_clicked(reset_btn_id) { st.usage = st.initial; }

    var costs: LlmCost[..8] = [];
    var ranking: i64[..8] = [];
    var max_total: f64 = 0.0;
    for i in 0..st.models.len {
        let c = compute_llm_cost(st.models[i], st.usage);
        costs.push(c);
        ranking.push(i);
        if c.valid && c.total > max_total { max_total = c.total; }
    }
    for i in 0..ranking.len {
        for j in (i + 1)..ranking.len {
            let ca = costs[ranking[i]];
            let cb = costs[ranking[j]];
            let swap = if ca.valid && cb.valid { cb.total < ca.total } else if !ca.valid && cb.valid { true } else { false };
            if swap {
                let tmp = ranking[i];
                ranking[i] = ranking[j];
                ranking[j] = tmp;
            }
        }
    }

    let sel_i = min(max(0, st.selected_idx), max(0, st.models.len - 1));
    let sel_cost = if sel_i < costs.len { costs[sel_i] } else { LlmCost {} };

    var sel_meta = kui_ui::div(ui).flex().items_center().gap(5.0);
    if st.models.len > 0 {
        sel_meta = sel_meta
            .child(kui::brand_mark_el(ui, st.models[sel_i].brand, 14.0, p.secondary))
            .child(kui_ui::text_el(ui, st.models[sel_i].name).text_size(12.0).text_color(p.secondary).whitespace_nowrap());
    } else {
        sel_meta = sel_meta.child(kui_ui::text_el(ui, kui::tr(ui, "No model selected", "未选择模型")).text_size(12.0).text_color(p.secondary));
    }

    let header = kui_ui::div(ui).w_full().pb(14.0).border_b_1().border_color(p.line)
        .flex().items_start().justify_between().gap(12.0)
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex().flex_col().gap(2.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Estimated monthly cost", "每月费用估算")).text_size(15.0).font_semibold().text_color(p.ink))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Prices per one million tokens", "每百万 token 的价格")).text_size(12.0).text_color(p.faint))
        )
        .child(
            kui_ui::div(ui).flex().flex_col().items_end().gap(3.0).flex_none()
                .child(kui_ui::text_el(ui, format_money(sel_cost.valid, sel_cost.total)).text_size(24.0).font_semibold().text_color(p.ink).whitespace_nowrap())
                .child(sel_meta)
        );

    let cache_pct = round(st.usage.cache_hit_rate * 100.0) as i64;
    let controls_row = kui_ui::div(ui).w_full().flex().items_center().justify_between().gap(8.0).flex_wrap()
        .child(
            kui_ui::div(ui).id_u64(cache_btn_id).h(34.0).px_pad(12.0).rounded(rad)
                .bg(if st.usage.cache_enabled { p.bright } else { p.stage })
                .border_1().border_color(if st.usage.cache_enabled { p.bright } else { p.line })
                .flex().items_center().justify_center().cursor_pointer().flex_none()
                .child(kui_ui::text_el(ui, str(kui::tr(ui, "Cached input", "输入缓存"), " · ", cache_pct, "%")).text_size(12.5).font_medium().text_color(if st.usage.cache_enabled { p.inverse } else { p.ink }).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).id_u64(reset_btn_id).h(34.0).px_pad(12.0).rounded(rad)
                .bg(p.stage).border_1().border_color(p.line)
                .flex().items_center().justify_center().cursor_pointer().flex_none()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Reset", "重置")).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
        );

    var list = kui_ui::div(ui).w_full().flex().flex_col().gap(4.0).pt(14.0).border_t_1().border_color(p.line);
    for r in 0..ranking.len {
        let idx = ranking[r];
        let c = costs[idx];
        let is_sel = idx == sel_i;
        let rid = kui_ui::eid_hash(str("llm-model-", idx));
        let hot = ui.is_hovered(rid);
        if ui.was_clicked(rid) { st.selected_idx = idx; }

        let share: f32 = if max_total > 0.0 && c.valid {
            max(0.05, min(1.0, (c.total / max_total) as f32))
        } else { 0.05 };
        let bar_col = if is_sel { p.bright } else if hot { p.ink.opacity(0.36) } else { p.ink.opacity(0.22) };
        let row_bg = if is_sel { p.tray } else if hot { p.ink.opacity(0.04) } else { kui_ui::transparent_black() };
        let row_border = if is_sel { p.line.blend(p.bright.opacity(0.42)) } else { kui_ui::transparent_black() };

        let name_el = if is_sel {
            kui_ui::text_el(ui, st.models[idx].name).text_size(13.0).font_semibold().text_color(p.ink).whitespace_nowrap()
        } else {
            kui_ui::text_el(ui, st.models[idx].name).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap()
        };
        let amt_el = if is_sel {
            kui_ui::text_el(ui, format_money(c.valid, c.total)).text_size(13.0).font_semibold().text_color(p.ink).whitespace_nowrap()
        } else {
            kui_ui::text_el(ui, format_money(c.valid, c.total)).text_size(13.0).font_medium().text_color(p.secondary).whitespace_nowrap()
        };

        list = list.child(
            kui_ui::div(ui).id_u64(rid).w_full().h(46.0).px_pad(10.0).rounded(rad)
                .bg(row_bg).border_1().border_color(row_border)
                .flex().items_center().gap(10.0).cursor_pointer()
                .child(kui_ui::div(ui).w(14.0).flex().justify_center().flex_none().child(kui_ui::text_el(ui, str(r + 1)).text_size(12.0).text_color(p.faint).whitespace_nowrap()))
                .child(
                    kui_ui::div(ui).w(24.0).h(24.0).rounded(6.0).bg(p.tray).border_1().border_color(p.line)
                        .flex().items_center().justify_center().flex_none()
                        .child(kui::brand_mark_el(ui, st.models[idx].brand, 14.0, p.ink))
                )
                .child(kui_ui::div(ui).w(136.0).flex_none().child(name_el))
                .child(
                    kui_ui::div(ui).flex_1().min_w(36.0).h(6.0).rounded(3.0).bg(p.ink.opacity(0.08))
                        .child(kui_ui::div(ui).w(max(6.0, 96.0 * share)).h(6.0).rounded(3.0).bg(bar_col))
                )
                .child(kui_ui::div(ui).w(82.0).flex().justify_end().flex_none().child(amt_el))
        );
    }

    var panel = kui_ui::div(ui).id("llm-cost-panel")
        .w_full().max_w(470.0).p(22.0).rounded(rad).bg(p.panel).border_1().border_color(p.line)
        .flex().flex_col().gap(16.0)
        .child(header)
        .child(
            kui_ui::div(ui).w_full().flex().flex_col().gap(10.0)
                .child(el_in).child(el_out).child(el_req).child(el_cache)
        )
        .child(controls_row)
        .child(list);

    if sel_cost.valid {
        let breakdown = kui_ui::div(ui).w_full().p(12.0).rounded(rad).bg(p.tray).border_1().border_color(p.line)
            .flex().flex_col().gap(6.0)
            .child(
                kui_ui::div(ui).w_full().flex().items_center().justify_between()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Input tokens", "输入费用")).text_size(12.5).text_color(p.secondary))
                    .child(kui_ui::text_el(ui, format_money(true, sel_cost.input)).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
            )
            .child(
                kui_ui::div(ui).w_full().flex().items_center().justify_between()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Cached input", "缓存输入")).text_size(12.5).text_color(p.secondary))
                    .child(kui_ui::text_el(ui, format_money(true, sel_cost.cached_input)).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
            )
            .child(
                kui_ui::div(ui).w_full().flex().items_center().justify_between()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Output tokens", "输出费用")).text_size(12.5).text_color(p.secondary))
                    .child(kui_ui::text_el(ui, format_money(true, sel_cost.output)).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
            )
            .child(
                kui_ui::div(ui).w_full().pt(6.0).mt(2.0).border_t_1().border_color(p.line)
                    .flex().items_center().justify_between()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Cost per request", "每次请求成本")).text_size(12.5).text_color(p.secondary))
                    .child(kui_ui::text_el(ui, format_per_request(sel_cost.per_request)).text_size(12.5).font_semibold().text_color(p.ink).whitespace_nowrap())
            );
        panel = panel.child(breakdown);
    }

    kui_ui::div(ui).w_full().flex().flex_col().items_center().p(16.0).bg(p.stage).rounded(rad)
        .child(panel)
}

var g_demo: LlmCostCalculator = LlmCostCalculator {};

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    render(g_demo, ui)
}
