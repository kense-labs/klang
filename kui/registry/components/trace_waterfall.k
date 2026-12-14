// TraceWaterfall — Live hierarchical execution trace waterfall across orchestrators,
// sub-agents, LLM calls, and tools with shared millisecond axis, folded child mini-marks,
// SLOWEST bottleneck badge, Cost/Tokens toggle, and expandable span inspector.
// Source-level 1:1 port of KUI registry/src/components/trace_waterfall.rs.

namespace kui_trace_waterfall;

import std;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import components.pro_chrome;

let SPARK_SVG: const u8[:] = "<path d=\"M7 1.2c.4 2.9 1.9 4.4 4.8 4.8-2.9.4-4.4 1.9-4.8 4.8C6.6 7.9 5.1 6.4 2.2 6 5.1 5.6 6.6 4.1 7 1.2Z\" fill=\"currentColor\"></path><circle cx=\"11.6\" cy=\"11.4\" r=\"1.1\" fill=\"currentColor\" opacity=\"0.55\"></circle>";

enum TraceSpanKind {
    Agent,
    SubAgent,
    Llm,
    Tool,
}

enum TraceSpanStatus {
    Running,
    Done,
    Failed,
}

struct SpanSpec {
    idx: i64,
    parent_idx: i64, // -1 for root
    level: i64,
    has_children: bool,
    descendant_calls: i64,
    name_en: const u8[:],
    name_zh: const u8[:],
    kind: TraceSpanKind,
    status: TraceSpanStatus,
    start_ms: i64,
    end_ms: i64, // -1 while running (uses live now_ms)
    model: const u8[:],
    detail_en: const u8[:],
    detail_zh: const u8[:],
    artwork: const u8[:],
    tokens_in: i64,
    tokens_out: i64,
    cost_milli_cents: i64, // cost * 10000 (e.g. 520 = $0.052)
    input: const u8[:],
    output: const u8[:],
    error: const u8[:],
}

struct State {
    id_str: const u8[:],
    tokens_mode: bool = false,
    folded_mask: i64 = 0,  // bit i = span i collapsed
    open_span: i64 = -1,   // -1 = none, 0..10 = open inspector
}

fn span_spec(i: i64) -> SpanSpec {
    if i == 0 {
        return SpanSpec {
            idx: 0, parent_idx: -1, level: 0, has_children: true, descendant_calls: 10,
            name_en: "Orchestrator", name_zh: "主控编排器",
            kind: TraceSpanKind.Agent, status: TraceSpanStatus.Running,
            start_ms: 0, end_ms: -1, model: "", detail_en: "", detail_zh: "", artwork: "claude",
            tokens_in: 12950, tokens_out: 6290, cost_milli_cents: 1750,
            input: "Launch the new pricing page and verify Stripe checkout",
            output: "Coordinating copy benchmark and live Stripe checkout verification…",
            error: "",
        };
    }
    if i == 1 {
        return SpanSpec {
            idx: 1, parent_idx: 0, level: 1, has_children: false, descendant_calls: 0,
            name_en: "Plan launch sequence", name_zh: "规划上线序列",
            kind: TraceSpanKind.Llm, status: TraceSpanStatus.Done,
            start_ms: 250, end_ms: 2950, model: "Claude Opus 4.6", detail_en: "Claude Opus 4.6", detail_zh: "Claude Opus 4.6", artwork: "claude",
            tokens_in: 3240, tokens_out: 880, cost_milli_cents: 520,
            input: "Break the pricing launch into parallel copy review and Stripe price verification.",
            output: "1. Competitor & copy sub-agent\n2. Stripe sandbox webhook check\n3. Final checkout validation",
            error: "",
        };
    }
    if i == 2 {
        return SpanSpec {
            idx: 2, parent_idx: 0, level: 1, has_children: true, descendant_calls: 3,
            name_en: "Copy & benchmark agent", name_zh: "文案与竞品子智能体",
            kind: TraceSpanKind.SubAgent, status: TraceSpanStatus.Done,
            start_ms: 3100, end_ms: 9650, model: "", detail_en: "3 calls", detail_zh: "3 次调用", artwork: "claude",
            tokens_in: 6330, tokens_out: 3740, cost_milli_cents: 960,
            input: "Compare Pro & Enterprise tier copy against 2026 SaaS benchmarks.",
            output: "Approved 3-tier comparison table and annual toggle copy.",
            error: "",
        };
    }
    if i == 3 {
        return SpanSpec {
            idx: 3, parent_idx: 2, level: 2, has_children: false, descendant_calls: 0,
            name_en: "web_search", name_zh: "web_search",
            kind: TraceSpanKind.Tool, status: TraceSpanStatus.Done,
            start_ms: 3200, end_ms: 4500, model: "", detail_en: "Linear & Vercel pricing", detail_zh: "Linear & Vercel pricing", artwork: "",
            tokens_in: 420, tokens_out: 1180, cost_milli_cents: 90,
            input: "{ \"query\": \"B2B developer tool pricing tiers 2026\" }",
            output: "8 benchmark pricing pages parsed",
            error: "",
        };
    }
    if i == 4 {
        return SpanSpec {
            idx: 4, parent_idx: 2, level: 2, has_children: false, descendant_calls: 0,
            name_en: "read_file", name_zh: "read_file",
            kind: TraceSpanKind.Tool, status: TraceSpanStatus.Done,
            start_ms: 4550, end_ms: 5150, model: "", detail_en: "pricing/tiers.mdx", detail_zh: "pricing/tiers.mdx", artwork: "",
            tokens_in: 310, tokens_out: 620, cost_milli_cents: 30,
            input: "{ \"path\": \"website/pricing/tiers.mdx\" }",
            output: "Loaded current 3-tier MDX table (142 lines)",
            error: "",
        };
    }
    if i == 5 {
        return SpanSpec {
            idx: 5, parent_idx: 2, level: 2, has_children: false, descendant_calls: 0,
            name_en: "Draft tier comparison", name_zh: "撰写套餐对比表",
            kind: TraceSpanKind.Llm, status: TraceSpanStatus.Done,
            start_ms: 5250, end_ms: 9550, model: "Claude Opus 4.6", detail_en: "Claude Opus 4.6", detail_zh: "Claude Opus 4.6", artwork: "claude",
            tokens_in: 5600, tokens_out: 1940, cost_milli_cents: 840,
            input: "Synthesize concise feature bullets for Starter, Pro, and Enterprise plans.",
            output: "Generated bilingual pricing matrix with usage-based seat callouts.",
            error: "",
        };
    }
    if i == 6 {
        return SpanSpec {
            idx: 6, parent_idx: 0, level: 1, has_children: true, descendant_calls: 4,
            name_en: "Checkout verifier", name_zh: "结账核验子智能体",
            kind: TraceSpanKind.SubAgent, status: TraceSpanStatus.Running,
            start_ms: 5800, end_ms: -1, model: "", detail_en: "Stripe", detail_zh: "Stripe", artwork: "openai",
            tokens_in: 3380, tokens_out: 1670, cost_milli_cents: 270,
            input: "Verify live Stripe price IDs and validate webhook signature handling.",
            output: "Retried transient 504; streaming final checkout diff…",
            error: "",
        };
    }
    if i == 7 {
        return SpanSpec {
            idx: 7, parent_idx: 6, level: 2, has_children: false, descendant_calls: 0,
            name_en: "stripe.prices.list", name_zh: "stripe.prices.list",
            kind: TraceSpanKind.Tool, status: TraceSpanStatus.Failed,
            start_ms: 5950, end_ms: 7050, model: "", detail_en: "timeout (retry #1)", detail_zh: "超时（重试 #1）", artwork: "stripe",
            tokens_in: 0, tokens_out: 0, cost_milli_cents: 20,
            input: "{ \"active\": true, \"limit\": 20 }",
            output: "HTTP 504",
            error: "504 Gateway Timeout from api.stripe.com/v1/prices — scheduled automatic retry.",
        };
    }
    if i == 8 {
        return SpanSpec {
            idx: 8, parent_idx: 6, level: 2, has_children: false, descendant_calls: 0,
            name_en: "stripe.prices.list", name_zh: "stripe.prices.list",
            kind: TraceSpanKind.Tool, status: TraceSpanStatus.Done,
            start_ms: 7200, end_ms: 8250, model: "", detail_en: "12 active prices", detail_zh: "12 active prices", artwork: "stripe",
            tokens_in: 310, tokens_out: 790, cost_milli_cents: 40,
            input: "{ \"active\": true, \"limit\": 20 }",
            output: "12 active USD/EUR price objects matched",
            error: "",
        };
    }
    if i == 9 {
        return SpanSpec {
            idx: 9, parent_idx: 6, level: 2, has_children: false, descendant_calls: 0,
            name_en: "stripe.webhooks.verify", name_zh: "stripe.webhooks.verify",
            kind: TraceSpanKind.Tool, status: TraceSpanStatus.Done,
            start_ms: 8300, end_ms: 8850, model: "", detail_en: "checkout.session.completed", detail_zh: "checkout.session.completed", artwork: "stripe",
            tokens_in: 180, tokens_out: 240, cost_milli_cents: 20,
            input: "{ \"event\": \"checkout.session.completed\" }",
            output: "Signing secret & endpoint 200 OK",
            error: "",
        };
    }
    SpanSpec {
        idx: 10, parent_idx: 6, level: 2, has_children: false, descendant_calls: 0,
        name_en: "Validate checkout diff", name_zh: "校验结账配置差异",
        kind: TraceSpanKind.Llm, status: TraceSpanStatus.Running,
        start_ms: 8900, end_ms: -1, model: "GPT-5", detail_en: "GPT-5", detail_zh: "GPT-5", artwork: "openai",
        tokens_in: 2890, tokens_out: 640, cost_milli_cents: 190,
        input: "Confirm every UI plan button maps to a verified Stripe price_id.",
        output: "Checking annual Pro coupon binding (11 of 12 verified)…",
        error: "",
    }
}

fn is_folded(mask: i64, idx: i64) -> bool {
    ((mask >> idx) & 1) != 0
}

fn is_row_visible(mask: i64, idx: i64) -> bool {
    var cur = span_spec(idx).parent_idx;
    while cur >= 0 {
        if is_folded(mask, cur) { return false; }
        cur = span_spec(cur).parent_idx;
    }
    true
}

fn is_descendant_of(idx: i64, anc: i64) -> bool {
    var cur = span_spec(idx).parent_idx;
    while cur >= 0 {
        if cur == anc { return true; }
        cur = span_spec(cur).parent_idx;
    }
    false
}

fn fmt_int(n: i64) -> u8[..16] {
    var out: u8[..16] = [];
    if n <= 0 { out.push('0'); return out; }
    var tmp: u8[..16] = [];
    var v = n;
    while v > 0 { tmp.push('0' + ((v % 10) as u8)); v /= 10; }
    var k = tmp.len - 1;
    while k >= 0 { out.push(tmp[k]); k -= 1; }
    out
}

fn fmt_ms(ms: i64) -> u8[..24] {
    var out: u8[..24] = [];
    if ms < 1000 {
        let a = fmt_int(ms);
        for ch in a { out.push(ch); }
        out.push('m');
        out.push('s');
        return out;
    }
    let tenths = (ms + 50) / 100;
    let whole = tenths / 10;
    let frac = tenths % 10;
    let a = fmt_int(whole);
    for ch in a { out.push(ch); }
    out.push('.');
    out.push('0' + (frac as u8));
    out.push('s');
    out
}

fn fmt_usd_mc(mc: i64) -> u8[..24] {
    // mc = dollars * 10000 (e.g. 520 = $0.052, 1750 = $0.175, 20 = $0.002)
    var out: u8[..24] = [];
    out.push('$');
    if mc <= 0 {
        out.push('0');
        return out;
    }
    let dollars = mc / 10000;
    let rem = mc % 10000;
    let d_str = fmt_int(dollars);
    for ch in d_str { out.push(ch); }
    out.push('.');
    let d1 = rem / 1000;
    let d2 = (rem / 100) % 10;
    let d3 = (rem / 10) % 10;
    let d4 = rem % 10;
    out.push('0' + (d1 as u8));
    out.push('0' + (d2 as u8));
    if d3 > 0 || d4 > 0 { out.push('0' + (d3 as u8)); }
    if d4 > 0 { out.push('0' + (d4 as u8)); }
    out
}

fn fmt_tokens(n: i64) -> u8[..24] {
    var out: u8[..24] = [];
    if n < 1000 {
        let a = fmt_int(n);
        for ch in a { out.push(ch); }
        return out;
    }
    let tenths = (n + 50) / 100;
    let whole = tenths / 10;
    let frac = tenths % 10;
    let a = fmt_int(whole);
    for ch in a { out.push(ch); }
    if frac > 0 {
        out.push('.');
        out.push('0' + (frac as u8));
    }
    out.push('k');
    out
}

fn fmt_tag(dur_ms: i64, mc: i64, tot_tok: i64, tok_mode: bool) -> u8[..48] {
    var out: u8[..48] = [];
    let d = fmt_ms(dur_ms);
    for ch in d { out.push(ch); }
    if tok_mode && tot_tok > 0 {
        for ch in " · " { out.push(ch); }
        let tk = fmt_tokens(tot_tok);
        for ch in tk { out.push(ch); }
        for ch in " tok" { out.push(ch); }
    } else if !tok_mode && mc > 0 {
        for ch in " · " { out.push(ch); }
        let u = fmt_usd_mc(mc);
        for ch in u { out.push(ch); }
    }
    out
}

fn fmt_plus_n(n: i64) -> u8[..16] {
    var out: u8[..16] = [];
    out.push('+');
    let a = fmt_int(n);
    for ch in a { out.push(ch); }
    out
}

fn fmt_range(s_ms: i64, e_ms: i64) -> u8[..48] {
    var out: u8[..48] = [];
    let a = fmt_ms(s_ms);
    for ch in a { out.push(ch); }
    for ch in " -> " { out.push(ch); }
    let b = fmt_ms(e_ms);
    for ch in b { out.push(ch); }
    out
}

fn fmt_tok_detail(t_in: i64, t_out: i64) -> u8[..64] {
    var out: u8[..64] = [];
    let tot = t_in + t_out;
    if tot <= 0 {
        for ch in "–" { out.push(ch); }
        return out;
    }
    let a = fmt_tokens(tot);
    for ch in a { out.push(ch); }
    for ch in " (" { out.push(ch); }
    let bi = fmt_tokens(t_in);
    for ch in bi { out.push(ch); }
    for ch in " in / " { out.push(ch); }
    let bo = fmt_tokens(t_out);
    for ch in bo { out.push(ch); }
    for ch in " out)" { out.push(ch); }
    out
}

fn make_eid(base: const u8[:], tag: const u8[:], idx: i64) -> u64 {
    var buf: u8[..96] = [];
    for ch in base { buf.push(ch); }
    buf.push('-');
    for ch in tag { buf.push(ch); }
    buf.push('-');
    let d = fmt_int(idx);
    for ch in d { buf.push(ch); }
    kui_ui::eid_hash(buf)
}

fn running_spinner_el(ui: kui_ui::Ui&, elapsed_s: f32, active: bool, col: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let c: f32 = 6.0;
    let r: f32 = 4.6;
    pb.add_circle(c, c, r, 20);
    pb.stroke_into(dl, 1.5, col.opacity(0.22), true);
    let ang: f32 = if active { (elapsed_s / 0.85) * 6.283185 } else { -1.570796 };
    pb.reset();
    pb.add_arc(c, c, r, ang, ang + 4.2, 16);
    pb.stroke_into(dl, 1.55, col, true);
    kui_ui::canvas_el(ui, 12.0, 12.0, dl.vertices)
}

fn span_bar_canvas(
    ui: kui_ui::Ui&,
    sp: SpanSpec,
    now_ms: i64,
    axis_ms: f32,
    folded: bool,
    elapsed_s: f32,
    rm: bool,
    p: kui::ProPalette,
    card_bg: kgpui::Hsla,
) -> kui_ui::El {
    let tw: f32 = 420.0;
    let th: f32 = 28.0;
    let bar_h: f32 = 14.0;
    let by: f32 = (th - bar_h) * 0.5;
    let resolved_end = if sp.end_ms >= 0 { sp.end_ms } else { now_ms };
    let dur_ms = if resolved_end > sp.start_ms { resolved_end - sp.start_ms } else { 50 };
    let s_f: f32 = sp.start_ms;
    let d_f: f32 = dur_ms;
    let bx = kui_ui::clamp01(s_f / axis_ms) * tw;
    var bw = (d_f / axis_ms) * tw;
    if bw < 4.0 { bw = 4.0; }
    if bx + bw > tw { bw = tw - bx; }

    var bar_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.05) };
    var bar_bdr = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.16) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.12) };
    var tip_c = p.blue;
    if sp.status == TraceSpanStatus.Failed {
        bar_bg = p.red.opacity(if p.dark { 0.18 } else { 0.11 });
        bar_bdr = p.red.opacity(0.42);
        tip_c = p.red;
    } else if sp.kind == TraceSpanKind.Llm {
        bar_bg = p.purple.opacity(if p.dark { 0.18 } else { 0.11 });
        bar_bdr = p.purple.opacity(0.42);
        tip_c = p.purple;
    } else if sp.kind == TraceSpanKind.Tool {
        bar_bg = p.cyan.opacity(if p.dark { 0.16 } else { 0.10 });
        bar_bdr = p.cyan.opacity(0.38);
        tip_c = p.cyan;
    }

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    // 5 vertical axis guide lines
    for ti in 0..5 {
        let tf: f32 = ti;
        let gx = (tf / 5.0) * tw;
        pb.reset();
        pb.move_to(kui_ui::point(gx, 0.0));
        pb.line_to(kui_ui::point(gx, th));
        pb.stroke_into(dl, 1.0, if ti == 0 { p.line_strong } else { p.line_soft }, false);
    }

    // Main span bar
    pb.reset();
    pb.add_rounded_rect(bx, by, bw, bar_h, 3.5, 3.5);
    pb.fill_into(dl, bar_bg);
    pb.stroke_into(dl, 1.0, bar_bdr, true);

    // Folded child mini-marks inside parent bar
    if folded && sp.has_children {
        let mh: f32 = 5.0;
        let my: f32 = (th - mh) * 0.5;
        for ci in 0..11 {
            let cs = span_spec(ci);
            if cs.has_children || !is_descendant_of(ci, sp.idx) { continue; }
            let cs_end = if cs.end_ms >= 0 { cs.end_ms } else { now_ms };
            let c_start_f: f32 = cs.start_ms;
            let c_dur_f: f32 = if cs_end > cs.start_ms { cs_end - cs.start_ms } else { 80 };
            var mx = (c_start_f / axis_ms) * tw;
            if mx < bx + 1.5 { mx = bx + 1.5; }
            var mw = (c_dur_f / axis_ms) * tw;
            if mw < 3.0 { mw = 3.0; }
            if mx + mw > bx + bw - 1.5 { mw = max(2.0, bx + bw - 1.5 - mx); }
            let mc = if cs.status == TraceSpanStatus.Failed {
                p.red.opacity(0.85)
            } else if cs.kind == TraceSpanKind.Llm {
                p.purple.opacity(0.82)
            } else {
                p.cyan.opacity(0.78)
            };
            pb.reset();
            pb.add_rounded_rect(mx, my, mw, mh, 1.5, 1.5);
            pb.fill_into(dl, mc);
        }
    }

    // Live sweep sheen & glowing tip on Running spans
    if sp.status == TraceSpanStatus.Running && !rm {
        let sweep_phase: f32 = (elapsed_s / 1.5) % 1.0;
        let sw = max(12.0, min(52.0, bw * 0.42));
        let sx = -sw + sweep_phase * (bw + sw * 2.0);
        let sl = max(0.0, sx);
        let sr = min(bw, sx + sw);
        if sr > sl + 1.0 {
            pb.reset();
            pb.add_rect(bx + sl, by + 1.0, sr - sl, bar_h - 2.0);
            pb.fill_into(dl, card_bg.opacity(0.40));
        }
        let glow: f32 = 0.45 + 0.55 * (0.5 + 0.5 * sin(elapsed_s * 5.2));
        let tip_w = min(6.0, bw);
        pb.reset();
        pb.add_rounded_rect(bx + bw - tip_w, by, tip_w, bar_h, 2.0, 2.0);
        pb.fill_into(dl, tip_c.opacity(0.55 * glow));
    }

    // Live "now" vertical cursor line
    let now_f: f32 = now_ms;
    let now_x = kui_ui::clamp01(now_f / axis_ms) * tw;
    pb.reset();
    pb.move_to(kui_ui::point(now_x, 0.0));
    pb.line_to(kui_ui::point(now_x, th));
    pb.stroke_into(dl, 1.1, p.blue.opacity(0.55), false);

    kui_ui::canvas_el(ui, tw, th, dl.vertices)
}

fn span_icon_tile(ui: kui_ui::Ui&, sp: SpanSpec, p: kui::ProPalette) -> kui_ui::El {
    if sp.artwork.len > 0 {
        return kui::pro_app_tile(ui, sp.artwork, 20.0);
    }
    let ic = if sp.name_en == "web_search" {
        kui::ProIcon.Search
    } else if sp.name_en == "read_file" {
        kui::ProIcon.PageDoc
    } else if sp.kind == TraceSpanKind.Tool {
        kui::ProIcon.Terminal
    } else {
        kui::ProIcon.Sparkles
    };
    let bg = if sp.kind == TraceSpanKind.Tool {
        if p.dark { kui_ui::rgb(0x1d2a30) } else { kui_ui::rgb(0xeef6fa) }
    } else {
        if p.dark { kui_ui::rgb(0x262030) } else { kui_ui::rgb(0xf5f0fc) }
    };
    let fg = if sp.kind == TraceSpanKind.Tool { p.cyan } else { p.purple };
    kui_ui::div(ui)
        .size(20.0)
        .flex_none()
        .rounded(6.0)
        .bg(bg)
        .border_1()
        .border_color(fg.opacity(0.24))
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui::pro_icon(ui, ic, 11.5, fg))
}

fn new(id: const u8[:] = "trace-waterfall") -> State {
    State {
        id_str: id,
        tokens_mode: false,
        folded_mask: 0,
        open_span: -1,
    }
}

fn render(m: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let now = kui_ui::now_secs();
    let elapsed_s: f32 = (now as f32) % 3600.0;
    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1f) } else { kui_ui::rgb(0xffffff) };

    if !rm {
        ui.request_animation_frame();
    }

    // Live breathing now_ms across 10.4s..12.0s
    let cycle_ms: i64 = if rm { 0 } else { (((elapsed_s * 420.0) % 1600.0) as i64) };
    let now_ms: i64 = 10400 + cycle_ms;
    let axis_ms: f32 = 12000.0;

    // Handle clicks
    let mode_cost_eid = make_eid(m.id_str, "mode", 0);
    let mode_tok_eid = make_eid(m.id_str, "mode", 1);
    let close_insp_eid = make_eid(m.id_str, "close", 0);

    if ui.was_clicked(mode_cost_eid) { m.tokens_mode = false; }
    if ui.was_clicked(mode_tok_eid) { m.tokens_mode = true; }
    if ui.was_clicked(close_insp_eid) { m.open_span = -1; }

    for i in 0..11 {
        let chev_eid = make_eid(m.id_str, "chev", i);
        let row_eid = make_eid(m.id_str, "row", i);
        if ui.was_clicked(chev_eid) {
            m.folded_mask = m.folded_mask ^ (1 << i);
            if m.open_span >= 0 && !is_row_visible(m.folded_mask, m.open_span) {
                m.open_span = -1;
            }
        } else if ui.was_clicked(row_eid) {
            if m.open_span == i { m.open_span = -1; } else { m.open_span = i; }
        }
    }

    // Header bar
    let pulse_a: f32 = if rm { 1.0 } else { 0.40 + 0.60 * (0.5 + 0.5 * cos(elapsed_s * 4.5)) };
    let metric_switch = kui_ui::div(ui)
        .p(2.0)
        .flex_none()
        .rounded(7.0)
        .bg(p.chip)
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(
            kui_ui::div(ui)
                .id_u64(mode_cost_eid)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .h(22.0)
                .px_pad(9.0)
                .rounded(5.0)
                .bg(if !m.tokens_mode { card_bg } else { kgpui::transparent_black() })
                .when(!m.tokens_mode) { it.border_1().border_color(p.line) }
                .flex_row()
                .items_center()
                .cursor_pointer()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Cost", "费用")).text_size(11.5).font_medium().text_color(if !m.tokens_mode { p.ink } else { p.text }).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .id_u64(mode_tok_eid)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .h(22.0)
                .px_pad(9.0)
                .rounded(5.0)
                .bg(if m.tokens_mode { card_bg } else { kgpui::transparent_black() })
                .when(m.tokens_mode) { it.border_1().border_color(p.line) }
                .flex_row()
                .items_center()
                .cursor_pointer()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Tokens", "Token")).text_size(11.5).font_medium().text_color(if m.tokens_mode { p.ink } else { p.text }).whitespace_nowrap())
        );

    let head_bar = kui_ui::div(ui)
        .w_full()
        .px_pad(16.0)
        .py_pad(12.0)
        .border_b_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(kui::pro_svg(ui, SPARK_SVG, 14.0, 14.0, p.blue))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Trace", "调用链路追踪")).text_size(13.0).font_medium().text_color(p.strong).whitespace_nowrap())
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Launch the new pricing page and verify Stripe checkout", "上线新版定价页并核验 Stripe 结账链路")).text_size(12.5).text_color(p.muted).truncate())
        )
        .child(metric_switch)
        .child(
            kui_ui::div(ui)
                .h(20.0)
                .px_pad(7.0)
                .flex_none()
                .rounded(5.0)
                .bg(p.accent_soft)
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(kui_ui::div(ui).size(6.0).rounded_full().bg(p.blue.opacity(pulse_a)))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Live", "实时")).text_size(11.5).font_medium().text_color(p.blue).whitespace_nowrap())
        );

    // 6-column stats strip
    let dur_val = fmt_ms(now_ms);
    let cost_val = fmt_usd_mc(1750);
    let tok_val = fmt_tokens(19240);
    var stats_strip = kui_ui::div(ui)
        .w_full()
        .py_pad(11.0)
        .border_b_1()
        .border_color(p.line)
        .flex_row()
        .items_center();

    for si in 0..6 {
        let lbl: const u8[:] = if si == 0 { kui::tr(ui, "DURATION", "总耗时") }
            else if si == 1 { kui::tr(ui, "COST", "总费用") }
            else if si == 2 { kui::tr(ui, "TOKENS", "TOKEN") }
            else if si == 3 { kui::tr(ui, "LLM CALLS", "模型调用") }
            else if si == 4 { kui::tr(ui, "TOOL CALLS", "工具调用") }
            else { kui::tr(ui, "ERRORS", "错误数") };
        let val: const u8[:] = if si == 0 { dur_val }
            else if si == 1 { cost_val }
            else if si == 2 { tok_val }
            else if si == 3 { "3" }
            else if si == 4 { "5" }
            else { "1" };
        let vc = if si == 5 { p.red_ink } else { p.ink };
        var cell = kui_ui::div(ui)
            .flex_1()
            .min_w_0()
            .pl(if si == 0 { 16.0 } else { 12.0 })
            .pr(10.0)
            .flex_col()
            .gap(2.0);
        if si > 0 {
            cell = cell.border_l_1().border_color(p.line);
        }
        cell = cell
            .child(kui_ui::text_el(ui, lbl).text_size(10.0).font_medium().text_color(p.muted).whitespace_nowrap())
            .child(kui_ui::text_el(ui, val).text_size(14.5).font_medium().text_color(vc).whitespace_nowrap());
        stats_strip = stats_strip.child(cell);
    }

    // Axis header
    let axis_hdr = kui_ui::div(ui)
        .w_full()
        .h(28.0)
        .px_pad(12.0)
        .border_b_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(12.0)
        .child(kui_ui::div(ui).w(276.0).flex_none().child(kui_ui::text_el(ui, kui::tr(ui, "SPAN", "调用阶段")).text_size(10.5).font_medium().text_color(p.muted)))
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_row()
                .items_center()
                .justify_between()
                .child(kui_ui::text_el(ui, "0s").text_size(11.0).text_color(p.muted))
                .child(kui_ui::text_el(ui, "2.4s").text_size(11.0).text_color(p.muted))
                .child(kui_ui::text_el(ui, "4.8s").text_size(11.0).text_color(p.muted))
                .child(kui_ui::text_el(ui, "7.2s").text_size(11.0).text_color(p.muted))
                .child(kui_ui::text_el(ui, "9.6s").text_size(11.0).text_color(p.muted))
                .child(kui_ui::text_el(ui, "12s").text_size(11.0).text_color(p.faint))
        );

    // Span rows
    var rows_col = kui_ui::div(ui).w_full().py_pad(4.0).flex_col();
    for i in 0..11 {
        if !is_row_visible(m.folded_mask, i) { continue; }
        let sp = span_spec(i);
        let folded = is_folded(m.folded_mask, i);
        let is_open = m.open_span == i;
        let is_slowest = i == 5; // Draft tier comparison = 4.3s
        let res_end = if sp.end_ms >= 0 { sp.end_ms } else { now_ms };
        let dur_ms = if res_end > sp.start_ms { res_end - sp.start_ms } else { 0 };

        // Tree indent guides
        var indent_el = kui_ui::div(ui).flex_none().flex_row().items_center();
        for _ in 0..sp.level {
            indent_el = indent_el.child(
                kui_ui::div(ui)
                    .w(12.0)
                    .h(28.0)
                    .flex_row()
                    .justify_center()
                    .child(kui_ui::div(ui).w(1.0).h_full().bg(p.line))
            );
        }

        // Chevron toggle (sibling of row click!)
        let chev_el = if sp.has_children {
            kui_ui::div(ui)
                .id_u64(make_eid(m.id_str, "chev", i))
                .role(kgpui::Role.Button)
                .aria_label(if folded { kui::tr(ui, "Expand span branch", "展开调用分支") } else { kui::tr(ui, "Fold span branch", "折叠调用分支") })
                .tab_index(0)
                .size(18.0)
                .flex_none()
                .rounded(4.0)
                .hover_bg(p.chip_hover)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui::pro_icon(ui, if folded { kui::ProIcon.ChevronRight } else { kui::ProIcon.ChevronDown }, 11.5, p.muted))
        } else {
            kui_ui::div(ui).w(18.0).flex_none()
        };

        // Main row clickable body
        var title_box = kui_ui::div(ui)
            .flex_1()
            .min_w_0()
            .overflow_hidden()
            .flex_row()
            .items_center()
            .gap(6.0);
        if sp.kind == TraceSpanKind.Llm && sp.detail_en.len > 0 {
            title_box = title_box
                .child(kui_ui::text_el(ui, kui::tr(ui, sp.name_en, sp.name_zh)).flex_1().min_w_0().text_size(12.5).font_medium().text_color(if sp.has_children { p.strong } else { p.ink }).truncate())
                .child(kui_ui::text_el(ui, kui::tr(ui, sp.detail_en, sp.detail_zh)).flex_none().text_size(11.0).text_color(p.muted).whitespace_nowrap());
        } else if sp.detail_en.len > 0 {
            title_box = title_box
                .child(kui_ui::text_el(ui, kui::tr(ui, sp.name_en, sp.name_zh)).min_w_0().text_size(12.5).font_medium().text_color(if sp.has_children { p.strong } else { p.ink }).truncate())
                .child(kui_ui::text_el(ui, kui::tr(ui, sp.detail_en, sp.detail_zh)).flex_1().min_w_0().text_size(11.0).text_color(p.muted).truncate());
        } else {
            title_box = title_box
                .child(kui_ui::text_el(ui, kui::tr(ui, sp.name_en, sp.name_zh)).flex_1().min_w_0().text_size(12.5).font_medium().text_color(if sp.has_children { p.strong } else { p.ink }).truncate());
        }
        var name_inner = kui_ui::div(ui)
            .w(256.0 - (sp.level * 12.0))
            .flex_none()
            .overflow_hidden()
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(span_icon_tile(ui, sp, p))
            .child(title_box);
        if sp.has_children && folded {
            let pn = fmt_plus_n(sp.descendant_calls);
            name_inner = name_inner.child(
                kui_ui::div(ui)
                    .h(17.0)
                    .px_pad(5.0)
                    .flex_none()
                    .rounded(4.0)
                    .bg(p.chip)
                    .flex_row()
                    .items_center()
                    .child(kui_ui::text_el(ui, pn).text_size(10.5).font_medium().text_color(p.text).whitespace_nowrap())
            );
        }
        if sp.status == TraceSpanStatus.Running {
            name_inner = name_inner.child(running_spinner_el(ui, elapsed_s, !rm, p.blue));
        } else if sp.status == TraceSpanStatus.Failed {
            name_inner = name_inner.child(kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 12.0, p.red_ink));
        }

        let tag_buf = fmt_tag(dur_ms, sp.cost_milli_cents, sp.tokens_in + sp.tokens_out, m.tokens_mode);
        var meta_right = kui_ui::div(ui)
            .flex_none()
            .flex_row()
            .items_center()
            .gap(5.0)
            .child(kui_ui::text_el(ui, tag_buf).text_size(11.0).text_color(if sp.status == TraceSpanStatus.Failed { p.red_ink } else { p.text }).whitespace_nowrap());
        if is_slowest {
            meta_right = meta_right.child(kui::pro_badge(ui, kui::tr(ui, "SLOWEST", "最慢"), kui::ProTone.Amber, false));
        }

        let row_body = kui_ui::div(ui)
            .id_u64(make_eid(m.id_str, "row", i))
            .role(kgpui::Role.ListBoxOption)
            .tab_index(0)
            .flex_1()
            .min_w_0()
            .h(30.0)
            .pr(10.0)
            .rounded(6.0)
            .overflow_hidden()
            .bg(if is_open { p.accent_soft.opacity(0.45) } else { kgpui::transparent_black() })
            .hover_bg(p.hover)
            .flex_row()
            .items_center()
            .gap(10.0)
            .cursor_pointer()
            .child(name_inner)
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w_0()
                    .h(28.0)
                    .overflow_hidden()
                    .flex_row()
                    .items_center()
                    .child(span_bar_canvas(ui, sp, now_ms, axis_ms, folded, elapsed_s, rm, p, card_bg))
            )
            .child(meta_right);

        rows_col = rows_col.child(
            kui_ui::div(ui)
                .w_full()
                .pl(10.0)
                .pr(4.0)
                .flex_row()
                .items_center()
                .gap(2.0)
                .child(indent_el)
                .child(chev_el)
                .child(row_body)
        );

        // Expandable inline span inspector card beneath selected row
        if is_open {
            let kind_lbl: const u8[:] = match sp.kind {
                Agent => kui::tr(ui, "Agent run", "主智能体"),
                SubAgent => kui::tr(ui, "Sub-agent", "子智能体"),
                Llm => kui::tr(ui, "LLM call", "模型调用"),
                Tool => kui::tr(ui, "Tool call", "工具调用"),
            };
            let st_lbl: const u8[:] = match sp.status {
                Running => kui::tr(ui, "Running", "运行中"),
                Done => kui::tr(ui, "Done", "已完成"),
                Failed => kui::tr(ui, "Failed", "失败"),
            };
            let st_tone = match sp.status {
                Running => kui::ProTone.Blue,
                Done => kui::ProTone.Green,
                Failed => kui::ProTone.Red,
            };
            let in_lbl: const u8[:] = match sp.kind {
                Llm => kui::tr(ui, "PROMPT", "提示词"),
                Tool => kui::tr(ui, "INPUT", "输入参数"),
                _ => kui::tr(ui, "TASK", "任务目标"),
            };
            let out_lbl: const u8[:] = match sp.kind {
                Llm => kui::tr(ui, "RESPONSE", "模型回复"),
                Tool => kui::tr(ui, "OUTPUT", "返回结果"),
                _ => kui::tr(ui, "SUMMARY", "阶段汇总"),
            };

            let r_dur = fmt_ms(dur_ms);
            let r_rng = fmt_range(sp.start_ms, res_end);
            let r_cost = fmt_usd_mc(sp.cost_milli_cents);
            let r_tok = fmt_tok_detail(sp.tokens_in, sp.tokens_out);
            let wash_bg = kui::pro_mix_color(card_bg, p.ink, if p.dark { 0.035 } else { 0.025 });

            var card = kui_ui::div(ui)
                .w_full()
                .p(12.0)
                .rounded(10.0)
                .bg(card_bg)
                .border_1()
                .border_color(p.line_strong)
                .flex_col()
                .gap(9.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w_0()
                                .flex_col()
                                .child(kui_ui::text_el(ui, kui::tr(ui, sp.name_en, sp.name_zh)).text_size(13.0).font_medium().text_color(p.strong))
                                .child(
                                    kui_ui::div(ui)
                                        .flex_row()
                                        .items_center()
                                        .gap(5.0)
                                        .child(kui_ui::text_el(ui, kind_lbl).text_size(11.0).text_color(p.muted))
                                        .child(kui_ui::text_el(ui, "·").text_size(11.0).text_color(p.faint))
                                        .child(kui_ui::text_el(ui, r_rng).text_size(11.0).text_color(p.muted))
                                )
                        )
                        .child(kui::pro_badge(ui, st_lbl, st_tone, false))
                        .child(
                            kui_ui::div(ui)
                                .id_u64(close_insp_eid)
                                .role(kgpui::Role.Button)
                                .aria_label(kui::tr(ui, "Close span inspector", "关闭跨度详情"))
                                .tab_index(0)
                                .size(22.0)
                                .flex_none()
                                .rounded(5.0)
                                .hover_bg(p.hover)
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .cursor_pointer()
                                .child(kui::pro_icon(ui, kui::ProIcon.Close, 12.0, p.muted))
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .px_pad(10.0)
                        .py_pad(7.0)
                        .rounded(8.0)
                        .bg(wash_bg)
                        .border_1()
                        .border_color(p.line)
                        .flex_row()
                        .gap(14.0)
                        .child(
                            kui_ui::div(ui).flex_1().min_w_0().flex_col()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "DURATION", "耗时")).text_size(10.0).font_medium().text_color(p.muted))
                                .child(kui_ui::text_el(ui, r_dur).text_size(12.5).font_medium().text_color(p.ink))
                        )
                        .child(
                            kui_ui::div(ui).flex_1().min_w_0().flex_col()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "COST", "费用")).text_size(10.0).font_medium().text_color(p.muted))
                                .child(kui_ui::text_el(ui, r_cost).text_size(12.5).font_medium().text_color(p.ink))
                        )
                        .child(
                            kui_ui::div(ui).flex_1().min_w_0().flex_col()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "TOKENS", "TOKEN")).text_size(10.0).font_medium().text_color(p.muted))
                                .child(kui_ui::text_el(ui, r_tok).text_size(12.5).font_medium().text_color(p.ink))
                        )
                );

            if sp.error.len > 0 {
                card = card.child(
                    kui_ui::div(ui)
                        .w_full()
                        .p(8.0)
                        .rounded(7.0)
                        .bg(p.red_soft)
                        .flex_row()
                        .items_center()
                        .gap(7.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 13.5, p.red_ink))
                        .child(kui_ui::div(ui).flex_1().min_w_0().child(kui_ui::text_el(ui, sp.error).text_size(11.5).text_color(p.red_ink)))
                );
            }

            card = card.child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_start()
                    .gap(12.0)
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0)
                            .child(kui_ui::text_el(ui, in_lbl).text_size(10.0).font_medium().text_color(p.muted))
                            .child(kui_ui::text_el(ui, sp.input).text_size(11.5).text_color(p.text))
                    )
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0)
                            .child(kui_ui::text_el(ui, out_lbl).text_size(10.0).font_medium().text_color(p.muted))
                            .child(kui_ui::text_el(ui, sp.output).text_size(11.5).text_color(p.text))
                    )
            );

            let pad_l: f32 = 24.0 + sp.level * 12.0;
            rows_col = rows_col.child(
                kui_ui::div(ui)
                    .w_full()
                    .pl(pad_l)
                    .pr(14.0)
                    .py_pad(6.0)
                    .child(card)
            );
        }
    }

    var outer = kui_ui::div(ui)
        .w_full()
        .max_w(820.0)
        .rounded(12.0)
        .bg(card_bg)
        .border_1()
        .border_color(p.line)
        .overflow_hidden()
        .flex_col()
        .child(head_bar)
        .child(stats_strip)
        .child(axis_hdr)
        .child(rows_col);
    if !p.dark {
        outer = outer.shadow_sm();
    }
    outer
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let eid = kui_ui::eid_hash("trace-waterfall-demo-root");
    var st = new("trace-waterfall-demo");
    {
        let s .= ui.state_of(eid);
        if !s.initialized {
            s.initialized = true;
            s.bool_val = false; // tokens_mode
            // pack: folded_mask (12 bits) | ((open_span + 2) << 12)
            s.int_val = 0 | (1 << 12);
        }
        st.tokens_mode = s.bool_val;
        st.folded_mask = s.int_val & 4095;
        st.open_span = ((s.int_val >> 12) & 31) - 2;
    }
    let el = render(st, ui);
    {
        let s .= ui.state_of(eid);
        s.bool_val = st.tokens_mode;
        s.int_val = (st.folded_mask & 4095) | (((st.open_span + 2) & 31) << 12);
    }
    el
}
