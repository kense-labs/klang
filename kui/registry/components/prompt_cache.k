// PromptCache — Host-supplied prompt-cache outcomes with prefix segment breakdown,
// TTL countdown bar, Cache write/hit/partial simulation, cost & TTFT telemetry, and replay controls.
// Exact 1:1 pure-K source-to-source port of KUI registry/src/components/prompt_cache.rs
// and apps/story/src/extra_story/prompt_cache.rs.

namespace kui_prompt_cache;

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
import primitives.glyph;
import primitives.brand_mark;
import components.pro_chrome;

struct CacheSegment {
    id: u8[..24] = [],
    label_en: u8[..32] = [],
    label_zh: u8[..32] = [],
    tokens: i64 = 0,
    color: kgpui::Hsla = kgpui::Hsla { .. },
}

enum CacheOutcome {
    Write,
    Hit,
    Partial,
    Miss,
}

struct CacheResult {
    outcome: CacheOutcome = CacheOutcome.Write,
    cached_tokens: i64 = 0,
    processed_tokens: i64 = 0,
    written_tokens: i64 = 0,
    has_cost: bool = false,
    cost: f64 = 0.0,
    has_first_token_ms: bool = false,
    first_token_ms: i64 = 0,
}

struct CacheRequest {
    id: u8[..24] = [],
    index: i64 = 1,
    message_tokens: i64 = 0,
    has_result: bool = false,
    result: CacheResult = CacheResult {},
}

enum CacheState {
    Empty,
    Available,
    Expired,
}

struct CacheSnapshot {
    req_count: i64 = 4,
    requests: CacheRequest[4] = [CacheRequest { .. }; 4],
    state: CacheState = CacheState.Empty,
    cached_tokens: i64 = 0,
    has_expires: bool = false,
    expires_in_seconds: i64 = 0,
}

struct PromptCacheAction {
    id: u64 = 0,
    req_idx: i64 = 0,
    changed_segment: bool = false,
}

struct PromptCache {
    initialized: bool = false,
    model: u8[..48] = [],
    seg_count: i64 = 4,
    segments: CacheSegment[4] = [CacheSegment { .. }; 4],
    snapshot: CacheSnapshot = CacheSnapshot { .. },
    simulated: bool = true,
    change_seg_idx: i64 = 1,
    change_armed: bool = false,
    next_id: u64 = 0,
    has_pending: bool = false,
    pending: PromptCacheAction = PromptCacheAction {},
    pending_started_at: f64 = 0.0,
    highlight: kui_ui::Slide = kui_ui::Slide {},
    playing: bool = true,
    last_tick_at: f64 = 0.0,
    ticks: i64 = 0,
}

fn set_u8_24(dst: u8[..24]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 24) { dst.push(s[i]); }
}
fn set_u8_32(dst: u8[..32]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 32) { dst.push(s[i]); }
}
fn set_u8_48(dst: u8[..48]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 48) { dst.push(s[i]); }
}

fn make_seg(id: const u8[:], en: const u8[:], zh: const u8[:], tokens: i64, hex: u32) -> CacheSegment {
    var s = CacheSegment { tokens: tokens, color: kui_ui::rgb(hex), .. };
    set_u8_24(s.id, id);
    set_u8_32(s.label_en, en);
    set_u8_32(s.label_zh, zh);
    s
}

fn reset_snapshot(st: PromptCache&) {
    let msgs: i64[4] = [180, 240, 410, 150];
    st.snapshot.req_count = 4;
    for i in 0..4 {
        set_u8_24(st.snapshot.requests[i].id, str("request-", i + 1));
        st.snapshot.requests[i].index = i + 1;
        st.snapshot.requests[i].message_tokens = msgs[i];
        st.snapshot.requests[i].has_result = false;
    }
    st.snapshot.state = CacheState.Empty;
    st.snapshot.cached_tokens = 0;
    st.snapshot.has_expires = false;
    st.snapshot.expires_in_seconds = 0;
}

fn resolve_pending(st: PromptCache&, rm: bool) {
    if !st.has_pending { return; }
    let act = st.pending;
    st.has_pending = false;
    let idx = act.req_idx;
    let prefix: i64 = 48400;
    let message = st.snapshot.requests[idx].message_tokens;
    var kind = CacheOutcome.Hit;
    var cached: i64 = prefix;
    if idx == 0 {
        kind = CacheOutcome.Write;
        cached = 0;
    } else if act.changed_segment {
        kind = CacheOutcome.Partial;
        cached = 3800;
    }
    let written = prefix - cached;
    let processed = written + message;
    let cost = (cached * 0.20 + written * 2.50 + message * 2.00) / 1000000.0;
    let ttft = 420 + processed / 40 + cached / 500;

    st.snapshot.requests[idx].has_result = true;
    st.snapshot.requests[idx].result = CacheResult {
        outcome: kind,
        cached_tokens: cached,
        processed_tokens: processed,
        written_tokens: written,
        has_cost: true,
        cost: cost,
        has_first_token_ms: true,
        first_token_ms: ttft,
    };
    st.snapshot.state = CacheState.Available;
    st.snapshot.cached_tokens = prefix;
    st.snapshot.has_expires = true;
    st.snapshot.expires_in_seconds = 300;
    st.change_armed = false;
    st.highlight.reset(0.0);
    st.highlight.duration(1.0, 0.52, rm);
}

fn request_next(st: PromptCache&, now: f64, immediate: bool, rm: bool) {
    if st.has_pending { return; }
    var target: i64 = -1;
    for i in 0..st.snapshot.req_count {
        if !st.snapshot.requests[i].has_result { target = i; break; }
    }
    if target < 0 { return; }
    st.next_id += 1;
    st.pending = PromptCacheAction {
        id: st.next_id,
        req_idx: target,
        changed_segment: st.change_armed,
    };
    st.has_pending = true;
    st.pending_started_at = now;
    if immediate {
        resolve_pending(st, rm);
    }
}

fn init_prompt_cache(st: PromptCache&, now: f64, rm: bool) {
    if st.initialized { return; }
    st.initialized = true;
    set_u8_48(st.model, "Claude Sonnet 5.5");
    st.seg_count = 4;
    st.segments[0] = make_seg("tools", "Tools", "工具", 3800, 0xcf8a1b);
    st.segments[1] = make_seg("system", "System prompt", "系统提示", 2400, 0x743d9d);
    st.segments[2] = make_seg("docs", "Documents", "文档", 36200, 0x008b74);
    st.segments[3] = make_seg("conversation", "Conversation", "对话", 6000, 0x2877be);
    reset_snapshot(st);
    st.change_seg_idx = 1;
    st.highlight = kui_ui::slide_new(0.0);
    st.playing = !rm;
    st.last_tick_at = now;
    // Seed Request 1 (Write) and Request 2 (Hit) so initial render is immediately rich & informative,
    // while Requests 3 & 4 remain ready for live playback or interactive stepping!
    request_next(st, now, true, true);
    request_next(st, now, true, true);
}

fn outcome_label(ui: const kui_ui::Ui&, o: CacheOutcome) -> const u8[:] {
    match o {
        Write => kui::tr(ui, "Cache write", "写入缓存"),
        Hit => kui::tr(ui, "Cache hit", "命中缓存"),
        Partial => kui::tr(ui, "Partial hit", "部分命中"),
        Miss => kui::tr(ui, "Cache miss", "未命中"),
    }
}

fn format_usd4(v: f64) -> u8[..20] {
    let scaled = (v * 10000.0 + 0.5) as i64;
    let whole = scaled / 10000;
    let frac = scaled % 10000;
    var out: u8[..20] = [];
    let zpad = if frac < 10 { "000" } else if frac < 100 { "00" } else if frac < 1000 { "0" } else { "" };
    let s = str("$", whole, ".", zpad, frac);
    for i in 0..min(s.len, 20) { out.push(s[i]); }
    out
}

fn format_mmss(secs: i64) -> u8[..12] {
    let m = secs / 60;
    let s = secs % 60;
    var out: u8[..12] = [];
    let txt = if s < 10 { str(m, ":0", s) } else { str(m, ":", s) };
    for i in 0..min(txt.len, 12) { out.push(txt[i]); }
    out
}

fn render(st: PromptCache&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let now = kui_ui::now_secs();
    let base = kui_ui::eid_hash("prompt-cache");

    // Resolve pending request after 420ms simulated roundtrip
    if st.has_pending {
        if now - st.pending_started_at >= 0.42 || rm {
            resolve_pending(st, rm);
        } else {
            ui.request_animation_frame();
        }
    }

    // Handle control clicks
    let play_id = kui_ui::eid_index(base, 1);
    let next_id = kui_ui::eid_index(base, 2);
    let reset_id = kui_ui::eid_index(base, 3);
    let change_id = kui_ui::eid_hash("cache-change");

    if ui.was_clicked(play_id) {
        st.playing = !st.playing;
        st.last_tick_at = now;
    }
    if ui.was_clicked(next_id) {
        st.playing = false;
        request_next(st, now, false, rm);
    }
    if ui.was_clicked(reset_id) {
        st.has_pending = false;
        st.change_armed = false;
        st.playing = false;
        st.ticks = 0;
        reset_snapshot(st);
        st.highlight.reset(0.0);
    }
    if ui.was_clicked(change_id) && !st.has_pending {
        st.change_armed = !st.change_armed;
    }

    // Automatic sample playback timer (250ms ticks, matching prompt_cache.rs `advance_sample`)
    if st.playing && !st.has_pending && !rm {
        if now - st.last_tick_at >= 0.25 {
            st.last_tick_at = now;
            st.ticks += 1;
            if st.snapshot.state == CacheState.Available && (st.ticks % 4) == 0 && st.snapshot.has_expires {
                st.snapshot.expires_in_seconds = max(0, st.snapshot.expires_in_seconds - 3);
                if st.snapshot.expires_in_seconds == 0 {
                    st.snapshot.state = CacheState.Expired;
                    st.snapshot.cached_tokens = 0;
                }
            }
            var has_unsent = false;
            for i in 0..st.snapshot.req_count {
                if !st.snapshot.requests[i].has_result { has_unsent = true; break; }
            }
            if st.ticks >= 7 && has_unsent {
                st.ticks = 0;
                request_next(st, now, false, rm);
            }
            if st.snapshot.state == CacheState.Expired && !has_unsent {
                st.playing = false;
            }
        }
        ui.request_animation_frame();
    }

    let raw_prog, h_anim = st.highlight.value(rm);
    if h_anim { ui.request_animation_frame(); }
    let progress = kui_ui::clamp01(raw_prog);

    let compact = ui.viewport_w < 540.0;
    let side_by_side = ui.viewport_w >= 730.0;

    var total_sqrt: f32 = 0.0;
    for i in 0..st.seg_count {
        total_sqrt += sqrt(st.segments[i].tokens as f32);
    }
    if total_sqrt < 1.0 { total_sqrt = 1.0; }

    // Legend row
    var legend = kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().gap(14.0);
    for i in 0..st.seg_count {
        let seg = st.segments[i];
        let lbl = kui::tr(ui, seg.label_en, seg.label_zh);
        legend = legend.child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui_ui::div(ui).size(10.0).flex_none().rounded(3.0).bg(seg.color))
                .child(kui_ui::text_el(ui, str(lbl, " ", seg.tokens)).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
        );
    }

    // Cache status box
    let state_lbl = match st.snapshot.state {
        Empty => kui::tr(ui, "Empty", "空"),
        Available => kui::tr(ui, "Available", "可用"),
        Expired => kui::tr(ui, "Expired", "已过期"),
    };
    var cache_seg_bar = kui_ui::div(ui).w_full().h(10.0).flex_row().gap(3.0);
    for i in 0..st.seg_count {
        let seg = st.segments[i];
        let frac = sqrt(seg.tokens as f32) / total_sqrt;
        cache_seg_bar = cache_seg_bar.child(
            kui_ui::div(ui)
                .h_full()
                .w_pct(frac)
                .min_w(0.0)
                .rounded(3.0)
                .border_1()
                .border_color(seg.color.opacity(0.46))
                .bg(seg.color.opacity(if st.snapshot.state == CacheState.Available { 0.42 } else { 0.16 }))
        );
    }

    var cache_box = kui_ui::div(ui)
        .flex_none()
        .w(if side_by_side { 164.0 } else { 0.0 })
        .when(!side_by_side) { it.w_full() }
        .flex_col()
        .gap(8.0)
        .p(12.0)
        .border_1()
        .border_color(p.line)
        .rounded(r)
        .bg(p.stage)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Cache", "缓存")).text_size(13.0).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, state_lbl).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
        )
        .child(cache_seg_bar)
        .child(kui_ui::text_el(ui, str(st.snapshot.cached_tokens, " ", kui::tr(ui, "tokens cached", "个 token 已缓存"))).text_size(12.0).text_color(p.secondary));

    if st.snapshot.has_expires {
        let filled = kui_ui::clamp01(st.snapshot.expires_in_seconds / 300.0);
        let mmss = format_mmss(st.snapshot.expires_in_seconds);
        cache_box = cache_box
            .child(kui_ui::text_el(ui, str(kui::tr(ui, "Expires in", "有效期剩余"), " ", mmss)).text_size(12.0).text_color(p.secondary))
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .h(3.0)
                    .rounded_full()
                    .bg(p.line)
                    .overflow_hidden()
                    .child(kui_ui::div(ui).h_full().w_pct(filled).rounded_full().bg(p.bright))
            );
    }

    // Request rows
    var tot_cached: i64 = 0;
    var tot_processed: i64 = 0;
    var tot_cost: f64 = 0.0;
    var tot_done: i64 = 0;

    var reqs_col = kui_ui::div(ui).w_full().flex_col().gap(14.0);
    for ri in 0..st.snapshot.req_count {
        let req = st.snapshot.requests[ri];
        let req_lbl = str(kui::tr(ui, "Request", "请求"), " ", req.index);
        var summary_buf: u8[..96] = [];
        var cost_buf: u8[..20] = [];
        var lat_buf: u8[..20] = [];
        var cached_rem: i64 = 0;

        if req.has_result {
            let res = req.result;
            tot_cached += res.cached_tokens;
            tot_processed += res.processed_tokens;
            if res.has_cost { tot_cost += res.cost; }
            tot_done += 1;
            cached_rem = res.cached_tokens;
            let s = str(
                outcome_label(ui, res.outcome), " · ",
                res.cached_tokens, " ", kui::tr(ui, "cached", "缓存"), " · ",
                res.processed_tokens, " ", kui::tr(ui, "processed", "处理"),
            );
            for k in 0..min(s.len, 96) { summary_buf.push(s[k]); }
            if res.has_cost { cost_buf = format_usd4(res.cost); }
            else { let d = "—"; for k in 0..d.len { cost_buf.push(d[k]); } }
            if res.has_first_token_ms {
                let ls = str(res.first_token_ms, " ms");
                for k in 0..min(ls.len, 20) { lat_buf.push(ls[k]); }
            } else { let d = "—"; for k in 0..d.len { lat_buf.push(d[k]); } }
        } else {
            let s = kui::tr(ui, "Not sent", "尚未发送");
            for k in 0..min(s.len, 96) { summary_buf.push(s[k]); }
            let d = "—";
            for k in 0..d.len { cost_buf.push(d[k]); lat_buf.push(d[k]); }
        }

        var bars = kui_ui::div(ui).w_full().h(12.0).flex_row().gap(2.0);
        for si in 0..st.seg_count {
            let seg = st.segments[si];
            let hit = min(cached_rem, seg.tokens);
            cached_rem -= hit;
            let hit_frac = kui_ui::clamp01(hit / max(1.0, seg.tokens as f32));
            let seg_w = sqrt(seg.tokens as f32) / total_sqrt * 0.85;
            var seg_bar = kui_ui::div(ui)
                .h_full()
                .w_pct(seg_w)
                .rounded(4.0)
                .overflow_hidden()
                .bg(seg.color.opacity(if req.has_result { 0.53 + progress * 0.25 } else { 0.18 }));
            if hit_frac > 0.005 {
                seg_bar = seg_bar.child(
                    kui_ui::div(ui)
                        .h_full()
                        .w_pct(hit_frac)
                        .bg(p.panel)
                        .border_1()
                        .border_color(seg.color.opacity(0.80))
                        .rounded(4.0)
                );
            }
            bars = bars.child(seg_bar);
        }
        bars = bars.child(
            kui_ui::div(ui).h_full().flex_1().rounded(4.0).bg(p.secondary.opacity(if req.has_result { 0.65 } else { 0.20 }))
        );

        reqs_col = reqs_col.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(base, 20 + ri))
                .role(kgpui::Role.ListItem)
                .w_full()
                .flex_col()
                .gap(5.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(8.0)
                        .child(kui_ui::text_el(ui, req_lbl).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, summary_buf).text_size(12.0).text_color(p.secondary).truncate())
                )
                .child(bars)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .justify_between()
                        .gap(8.0)
                        .child(kui_ui::text_el(ui, str(kui::tr(ui, "Cost", "费用"), " ", cost_buf)).text_size(11.5).text_color(p.faint).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, str(kui::tr(ui, "First token", "首 token"), " ", lat_buf)).text_size(11.5).text_color(p.faint).whitespace_nowrap())
                )
        );
    }

    // Header + controls
    let play_lbl = if st.playing { kui::tr(ui, "Pause", "暂停") } else { kui::tr(ui, "Play", "播放") };
    let controls = kui_ui::div(ui)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(
            kui_ui::div(ui)
                .id_u64(play_id)
                .role(kgpui::Role.Button)
                .aria_label(play_lbl)
                .tab_index(0)
                .size(34.0)
                .flex_none()
                .rounded(r)
                .bg(p.panel)
                .border_1()
                .border_color(p.line)
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui::glyph_icon(ui, if st.playing { kui::Glyph.Pause } else { kui::Glyph.Play }, 15.0, p.ink))
        )
        .child(
            kui_ui::div(ui)
                .id_u64(next_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Next request", "下一次请求"))
                .tab_index(0)
                .size(34.0)
                .flex_none()
                .rounded(r)
                .bg(p.panel)
                .border_1()
                .border_color(p.line)
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui::glyph_icon(ui, kui::Glyph.Arrow, 15.0, p.ink))
        )
        .child(
            kui_ui::div(ui)
                .id_u64(reset_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Reset", "重置"))
                .tab_index(0)
                .size(34.0)
                .flex_none()
                .rounded(r)
                .bg(p.panel)
                .border_1()
                .border_color(p.line)
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui::glyph_icon(ui, kui::Glyph.Undo, 15.0, p.ink))
        );

    let bm, has_bm = kui::infer_app_brand(st.model);
    var model_row = kui_ui::div(ui).flex_row().items_center().gap(6.0);
    if has_bm { model_row = model_row.child(kui::brand_mark_el(ui, bm, 14.0, p.ink)); }
    model_row = model_row.child(kui_ui::text_el(ui, st.model).text_size(12.0).text_color(p.secondary).whitespace_nowrap());

    var main_split = kui_ui::div(ui).w_full().items_start().gap(14.0);
    if side_by_side { main_split = main_split.flex_row(); } else { main_split = main_split.flex_col(); }
    main_split = main_split
        .child(cache_box)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .w_full()
                .min_w(0.0)
                .flex_col()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .flex_wrap()
                        .gap(12.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "■ Processed", "■ 已处理")).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, kui::tr(ui, "□ From cache", "□ 来自缓存")).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
                )
                .child(reqs_col)
        );

    let ch_seg = st.segments[st.change_seg_idx];
    let ch_lbl = str(kui::tr(ui, "Change", "修改"), " ", kui::tr(ui, ch_seg.label_en, ch_seg.label_zh));

    var card = kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .max_w(760.0)
        .p(if compact { 14.0 } else { 20.0 })
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(16.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .flex_wrap()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(3.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Prompt cache", "提示缓存")).text_size(15.0).font_medium().text_color(p.ink))
                        .child(model_row)
                )
                .child(controls)
        )
        .child(legend)
        .child(main_split)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(change_id)
                        .role(kgpui::Role.Button)
                        .aria_label(ch_lbl)
                        .tab_index(0)
                        .selected(st.change_armed)
                        .h(34.0)
                        .px_pad(12.0)
                        .flex_none()
                        .rounded(r)
                        .bg(if st.change_armed { p.bright } else { p.panel })
                        .border_1()
                        .border_color(if st.change_armed { p.bright } else { p.line })
                        .hover_bg(if st.change_armed { kui::primary_hover(p, 0.12) } else { p.hover })
                        .opacity(if st.has_pending { 0.45 } else { 1.0 })
                        .flex_row()
                        .items_center()
                        .cursor_pointer()
                        .focus_ring(p.focus)
                        .child(kui_ui::text_el(ui, ch_lbl).text_size(12.5).font_medium().text_color(if st.change_armed { p.inverse } else { p.ink }).whitespace_nowrap())
                )
        );

    if tot_done > 0 {
        let tot_usd = format_usd4(tot_cost);
        card = card.child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .flex_wrap()
                .justify_between()
                .gap(8.0)
                .pt(12.0)
                .border_t_1()
                .border_color(p.line)
                .child(kui_ui::text_el(ui, str(kui::tr(ui, "From cache", "来自缓存"), " ", tot_cached)).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
                .child(kui_ui::text_el(ui, str(kui::tr(ui, "Processed", "已处理"), " ", tot_processed)).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
                .child(kui_ui::text_el(ui, str(kui::tr(ui, "Total cost", "累计成本"), " ", tot_usd)).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
        );
    }

    if st.has_pending {
        card = card.child(
            kui_ui::text_el(ui, kui::tr(ui, "Waiting for host confirmation…", "等待宿主确认…")).text_size(12.0).text_color(p.secondary)
        );
    }

    kui_ui::div(ui)
        .w_full()
        .p(14.0)
        .flex_col()
        .items_center()
        .justify_center()
        .gap(10.0)
        .child(card)
        .child(
            kui_ui::text_el(ui, kui::tr(
                ui,
                "Simulated cache outcomes and sample prices",
                "模拟缓存结果与示例价格",
            )).text_size(12.0).text_color(p.secondary)
        )
}

var preview_states: PromptCache[24] = [PromptCache { .. }; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let g_demo .= preview_states[ui.preview_slot];
    if kui_ui::begin_demo(ui, "demo:prompt_cache:session") {
        g_demo = PromptCache { .. };
    }
    init_prompt_cache(g_demo, kui_ui::now_secs(), kui::disabled_motion());
    render(g_demo, ui)
}
