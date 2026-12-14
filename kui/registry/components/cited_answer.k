// AI answer wired two-way to its sources with unfolding highlighted quote passages.
// Pure-K port of KUI registry/src/components/cited_answer.rs.

namespace kui_cited_answer;

import std;
import math;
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
import primitives.pro_icons;
import components.pro_chrome;

struct CitedSource {
    id: u8[..16] = [],
    site: u8[..32] = [],
    title: u8[..96] = [],
    domain: u8[..48] = [],
    date: u8[..24] = [],
    quote: u8[..256] = [],
    hl_count: i64 = 0,
    hl_0: u8[..48] = [],
    hl_1: u8[..48] = [],
    hl_2: u8[..48] = [],
    hl_3: u8[..48] = [],
}

struct CitedSegment {
    text: u8[..192] = [],
    cite_count: i64 = 0,
    cites: i64[2] = [0, 0],
    paragraph: bool = false,
}

struct QuoteRun {
    text: u8[..96] = [],
    highlighted: bool = false,
}

root struct CitedAnswer {
    initialized: bool = false,
    open_source_idx: i64 = 1, // "layout" / Latency Notes starts unfolded
    copied_quote_idx: i64 = -1,
    copied_quote_at: f64 = -10.0,
    copied_all_at: f64 = -10.0,
    toast_at: f64 = -10.0,
    toast_msg: u8[..96] = [],
    fold_slide: kui_ui::Slide = kui_ui::Slide {},
}

var g_cited_answer: CitedAnswer = CitedAnswer {};

fn c16(dst: u8[..16]&, s: const u8[:]) { dst.clear(); for b in s { if dst.len < 16 { dst.push(b); } } }
fn c24(dst: u8[..24]&, s: const u8[:]) { dst.clear(); for b in s { if dst.len < 24 { dst.push(b); } } }
fn c32(dst: u8[..32]&, s: const u8[:]) { dst.clear(); for b in s { if dst.len < 32 { dst.push(b); } } }
fn c48(dst: u8[..48]&, s: const u8[:]) { dst.clear(); for b in s { if dst.len < 48 { dst.push(b); } } }
fn c96(dst: u8[..96]&, s: const u8[:]) { dst.clear(); for b in s { if dst.len < 96 { dst.push(b); } } }
fn c192(dst: u8[..192]&, s: const u8[:]) { dst.clear(); for b in s { if dst.len < 192 { dst.push(b); } } }
fn c256(dst: u8[..256]&, s: const u8[:]) { dst.clear(); for b in s { if dst.len < 256 { dst.push(b); } } }

fn append_str_96(dst: u8[..96]&, s: const u8[:]) {
    for b in s { if dst.len < 96 { dst.push(b); } }
}

fn append_i64_96(dst: u8[..96]&, v_in: i64) {
    var v = v_in;
    if v == 0 { if dst.len < 96 { dst.push('0'); } return; }
    if v < 0 { if dst.len < 96 { dst.push('-'); } v = -v; }
    var tmp: u8[..24] = [];
    while v > 0 && tmp.len < 24 {
        tmp.push(('0' + (v % 10)) as u8);
        v = v / 10;
    }
    var i = tmp.len;
    while i > 0 { i -= 1; if dst.len < 96 { dst.push(tmp[i]); } }
}

fn fmt_num_16(v_in: i64) -> u8[..16] {
    var out: u8[..16] = [];
    var v = v_in;
    if v == 0 { out.push('0'); return out; }
    var tmp: u8[..16] = [];
    while v > 0 && tmp.len < 16 {
        tmp.push(('0' + (v % 10)) as u8);
        v = v / 10;
    }
    var i = tmp.len;
    while i > 0 { i -= 1; if out.len < 16 { out.push(tmp[i]); } }
    out
}

fn default_sources() -> CitedSource[..4] {
    var out: CitedSource[..4] = [];

    var s0 = CitedSource { hl_count: 4, .. };
    c16(s0.id, "caching");
    c32(s0.site, "Tokenwise");
    c96(s0.title, "Prompt caching, explained: what gets stored and for how long");
    c48(s0.domain, "tokenwise.dev");
    c24(s0.date, "Sep 18, 2026");
    c256(s0.quote, "A cached prefix is read directly from KV memory instead of recomputed on every call, cutting time to first token by up to 80% on prompts over 10K tokens while the prefix stays identical.");
    c48(s0.hl_0, "read directly from KV memory");
    c48(s0.hl_1, "recomputed on every call");
    c48(s0.hl_2, "up to 80%");
    c48(s0.hl_3, "10K tokens");
    out.push(s0);

    var s1 = CitedSource { hl_count: 3, .. };
    c16(s1.id, "layout");
    c32(s1.site, "Latency Notes");
    c96(s1.title, "Designing cache-friendly prompts for production agents");
    c48(s1.domain, "latencynotes.io");
    c24(s1.date, "Oct 04, 2026");
    c256(s1.quote, "Keep the system prompt, tool schemas, and long reference documents first and append anything that changes per request last so your prefix hit rate stays above 90%.");
    c48(s1.hl_0, "system prompt, tool schemas");
    c48(s1.hl_1, "changes per request last");
    c48(s1.hl_2, "prefix hit rate");
    out.push(s1);

    var s2 = CitedSource { hl_count: 3, .. };
    c16(s2.id, "semantic");
    c32(s2.site, "Inference Weekly");
    c96(s2.title, "Semantic caching for LLM apps in production");
    c48(s2.domain, "inferenceweekly.com");
    c24(s2.date, "Oct 29, 2026");
    c256(s2.quote, "Placing a vector semantic cache in front of the model returns stored answers for close matches in about 40 ms, covering nearly a third of FAQ-style traffic in production.");
    c48(s2.hl_0, "semantic cache");
    c48(s2.hl_1, "about 40 ms");
    c48(s2.hl_2, "nearly a third of FAQ-style traffic");
    out.push(s2);

    out
}

fn default_segments() -> CitedSegment[..8] {
    var out: CitedSegment[..8] = [];
    var g0 = CitedSegment { cite_count: 1, cites: [0, 0], paragraph: false, .. };
    c192(g0.text, "The biggest win is prompt caching: the provider reuses the processed start of your prompt, so a long system prompt isn't recomputed on every call.");
    out.push(g0);

    var g1 = CitedSegment { cite_count: 1, cites: [0, 0], paragraph: false, .. };
    c192(g1.text, "On prompts over 10K tokens that can cut time to first token by up to 80%.");
    out.push(g1);

    var g2 = CitedSegment { cite_count: 2, cites: [0, 1], paragraph: false, .. };
    c192(g2.text, "It only works while that start stays identical, so put the system prompt, tools and long documents first and anything that changes per request last.");
    out.push(g2);

    var g3 = CitedSegment { cite_count: 1, cites: [2, 0], paragraph: true, .. };
    c192(g3.text, "For repeated questions, add a semantic cache in front of the model: close matches get a stored answer in about 40 ms,");
    out.push(g3);

    var g4 = CitedSegment { cite_count: 1, cites: [2, 0], paragraph: false, .. };
    c192(g4.text, "which covered nearly a third of FAQ-style traffic in one production setup.");
    out.push(g4);

    var g5 = CitedSegment { cite_count: 0, cites: [0, 0], paragraph: false, .. };
    c192(g5.text, "Stream the rest, so people see the first words while the answer is still being written.");
    out.push(g5);
    out
}

fn ascii_lo(b: u8) -> u8 {
    if b >= 'A' && b <= 'Z' { return b + 32; }
    b
}

fn mark_phrase(quote: const u8[:], phrase: const u8[:], mask: bool[256]&) {
    if phrase.len == 0 || phrase.len > quote.len { return; }
    let limit = quote.len - phrase.len + 1;
    for i in 0..limit {
        var ok = true;
        for j in 0..phrase.len {
            if ascii_lo(quote[i + j]) != ascii_lo(phrase[j]) { ok = false; break; }
        }
        if ok {
            for j in 0..phrase.len {
                if i + j < 256 { mask[i + j] = true; }
            }
        }
    }
}

fn compute_quote_runs(src: const CitedSource&) -> QuoteRun[..24] {
    var mask: bool[256] = [false; 256];
    if src.hl_count > 0 { mark_phrase(src.quote, src.hl_0, mask); }
    if src.hl_count > 1 { mark_phrase(src.quote, src.hl_1, mask); }
    if src.hl_count > 2 { mark_phrase(src.quote, src.hl_2, mask); }
    if src.hl_count > 3 { mark_phrase(src.quote, src.hl_3, mask); }

    var runs: QuoteRun[..24] = [];
    var i: i64 = 0;
    let n = src.quote.len;
    while i < n && runs.len < 24 {
        let hl = mask[i];
        var run = QuoteRun { highlighted: hl, .. };
        while i < n && mask[i] == hl {
            if run.text.len < 96 { run.text.push(src.quote[i]); }
            i += 1;
            if run.text.len >= 96 { break; }
        }
        if run.text.len > 0 { runs.push(run); }
    }
    runs
}

fn seg_cites_source(seg: const CitedSegment&, src_idx: i64) -> bool {
    for k in 0..seg.cite_count {
        if seg.cites[k] == src_idx { return true; }
    }
    false
}

fn render_source_glyph(ui: kui_ui::Ui&, idx: i64, src: const CitedSource&, side: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let fg = match idx % 4 {
        0 => p.blue,
        1 => if p.dark { p.green } else { p.green_ink },
        2 => p.purple,
        _ => if p.dark { p.amber } else { p.amber_ink },
    };
    let bg = if p.dark {
        kui_ui::rgb(0x27272b)
    } else {
        match idx % 4 {
            0 => p.accent_soft,
            1 => p.green_soft,
            2 => p.purple.opacity(0.12),
            _ => p.amber_soft,
        }
    };
    let bdr = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.06) };
    var ch: u8[..2] = [];
    if src.site.len > 0 { ch.push(src.site[0]); } else { ch.push('S'); }
    let rad = max(4.5, min(6.0, side * 0.28));
    let fs = max(9.0, min(11.0, side * 0.58));
    kui_ui::div(ui)
        .size(side).flex_none().rounded(rad).bg(bg).border_1().border_color(bdr)
        .flex_row().items_center().justify_center()
        .child(kui_ui::text_el(ui, ch).text_size(fs).font_semibold().text_color(fg).whitespace_nowrap())
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let now = kui_ui::now_secs();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let compact = ui.viewport_w < 500.0;
    let sources = default_sources();
    let segments = default_segments();

    let base_eid = kui_ui::eid_hash("cited_answer_root");
    let marker_base = kui_ui::eid_child(base_eid, "marker");
    let pill_base = kui_ui::eid_child(base_eid, "pill");
    let open_src_eid = kui_ui::eid_child(base_eid, "open_src");
    let copy_quote_eid = kui_ui::eid_child(base_eid, "copy_quote");
    let close_quote_eid = kui_ui::eid_child(base_eid, "close_quote");
    let copy_all_eid = kui_ui::eid_child(base_eid, "copy_all");
    let action_eid = kui_ui::eid_child(base_eid, "action");

    if !g_cited_answer.initialized {
        g_cited_answer.initialized = true;
        g_cited_answer.open_source_idx = 1; // Latency Notes starts unfolded
        g_cited_answer.fold_slide.reset(1.0);
    }

    // 1. Detect hovers & clicks.
    var hovered_marker_seg: i64 = -1;
    var hovered_marker_src: i64 = -1;
    var hovered_source: i64 = -1;

    for si in 0..segments.len {
        for mi in 0..segments[si].cite_count {
            let meid = kui_ui::eid_index(marker_base, si * 10 + mi);
            let sid = segments[si].cites[mi];
            if ui.is_hovered(meid) {
                hovered_marker_seg = si;
                hovered_marker_src = sid;
            }
            if ui.was_clicked(meid) {
                g_cited_answer.open_source_idx = if g_cited_answer.open_source_idx == sid { -1 } else { sid };
            }
        }
    }
    for idx in 0..sources.len {
        let peid = kui_ui::eid_index(pill_base, idx);
        if ui.is_hovered(peid) { hovered_source = idx; }
        if ui.was_clicked(peid) {
            g_cited_answer.open_source_idx = if g_cited_answer.open_source_idx == idx { -1 } else { idx };
        }
    }
    if ui.was_clicked(close_quote_eid) {
        g_cited_answer.open_source_idx = -1;
    }
    if ui.was_clicked(copy_quote_eid) && g_cited_answer.open_source_idx >= 0 {
        g_cited_answer.copied_quote_idx = g_cited_answer.open_source_idx;
        g_cited_answer.copied_quote_at = now;
    }
    if ui.was_clicked(open_src_eid) && g_cited_answer.open_source_idx >= 0 && g_cited_answer.open_source_idx < sources.len {
        g_cited_answer.toast_msg.clear();
        append_str_96(g_cited_answer.toast_msg, sources[g_cited_answer.open_source_idx].site);
        append_str_96(g_cited_answer.toast_msg, " · ");
        append_str_96(g_cited_answer.toast_msg, sources[g_cited_answer.open_source_idx].domain);
        g_cited_answer.toast_at = now;
    }
    if ui.was_clicked(copy_all_eid) {
        g_cited_answer.copied_all_at = now;
    }
    if ui.was_clicked(action_eid) {
        g_cited_answer.toast_msg.clear();
        append_str_96(g_cited_answer.toast_msg, kui::tr(ui, "Follow up", "继续追问"));
        append_str_96(g_cited_answer.toast_msg, ": ");
        append_i64_96(g_cited_answer.toast_msg, sources.len);
        g_cited_answer.toast_at = now;
    }

    let any_quote_copied = (now - g_cited_answer.copied_quote_at) < 2.0 && g_cited_answer.copied_quote_at > 0.0;
    let all_just_copied = (now - g_cited_answer.copied_all_at) < 2.0 && g_cited_answer.copied_all_at > 0.0;
    let show_toast = (now - g_cited_answer.toast_at) < 2.4 && g_cited_answer.toast_at > 0.0 && g_cited_answer.toast_msg.len > 0;
    if (any_quote_copied || all_just_copied || show_toast) && !rm { ui.request_animation_frame(); }

    let fold_target: f32 = if g_cited_answer.open_source_idx >= 0 { 1.0 } else { 0.0 };
    g_cited_answer.fold_slide.duration(fold_target, 0.22, rm);
    let fv, fa = g_cited_answer.fold_slide.value(rm);
    let fold_t = kui_ui::clamp01(fv);
    if fa { ui.request_animation_frame(); }

    // 2. Header row: source glyphs + `"3 sources · 12 pages read"`.
    var glyph_stack = kui_ui::div(ui).flex_row().items_center().gap(3.0);
    for idx in 0..sources.len {
        glyph_stack = glyph_stack.child(render_source_glyph(ui, idx, sources[idx], 16.0));
    }
    var header_meta: u8[..96] = [];
    append_i64_96(header_meta, sources.len);
    append_str_96(header_meta, " ");
    append_str_96(header_meta, kui::tr(ui, "sources", "个来源"));
    append_str_96(header_meta, " · 12 ");
    append_str_96(header_meta, kui::tr(ui, "pages read", "页已读"));

    let head_row = kui_ui::div(ui)
        .flex_row().items_center().gap(8.0)
        .child(glyph_stack)
        .child(kui_ui::text_el(ui, header_meta).text_size(12.0).text_color(p.muted).whitespace_nowrap());

    // 3. Two-way spotlight & prose paragraphs.
    let any_pointer_spotlight = hovered_marker_src >= 0 || hovered_source >= 0;
    let active_source_spotlight = if hovered_source >= 0 { hovered_source } else { hovered_marker_src };

    let hl_sentence_bg = if p.dark {
        kgpui::hsla(214.0 / 360.0, 0.95, 0.65, 0.16)
    } else {
        kgpui::hsla(212.0 / 360.0, 1.0, 0.45, 0.085)
    };
    let mark_bg = if p.dark {
        kgpui::hsla(214.0 / 360.0, 0.95, 0.65, 0.28)
    } else {
        kgpui::hsla(212.0 / 360.0, 1.0, 0.45, 0.14)
    };

    var prose_col = kui_ui::div(ui).mt(12.0).w_full().flex_col().gap(12.0);
    for para_i in 0..2 {
        let s_start: i64 = if para_i == 0 { 0 } else { 3 };
        let s_end: i64 = if para_i == 0 { 3 } else { segments.len };
        var para_wrap = kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().gap_x(4.0).gap_y(3.0);
        for si in s_start..s_end {
            let seg = segments[si];
            let seg_lit = if hovered_marker_seg >= 0 {
                hovered_marker_seg == si
            } else if hovered_source >= 0 {
                seg_cites_source(seg, hovered_source)
            } else if g_cited_answer.open_source_idx >= 0 {
                seg_cites_source(seg, g_cited_answer.open_source_idx)
            } else {
                false
            };
            let seg_dim = any_pointer_spotlight && !seg_lit;

            var wi: i64 = 0;
            while wi < seg.text.len {
                while wi < seg.text.len && seg.text[wi] == ' ' { wi += 1; }
                if wi >= seg.text.len { break; }
                let ws = wi;
                while wi < seg.text.len && seg.text[wi] != ' ' { wi += 1; }
                var w_el = kui_ui::div(ui).child(
                    kui_ui::text_el(ui, seg.text[ws..wi])
                        .text_size(13.5).line_height(21.0)
                        .text_color(if seg_lit { p.strong } else if seg_dim { p.faint } else { p.ink })
                );
                if seg_lit { w_el = w_el.px_pad(2.0).rounded(3.0).bg(hl_sentence_bg); }
                para_wrap = para_wrap.child(w_el);
            }

            for mi in 0..seg.cite_count {
                let sid = seg.cites[mi];
                let marker_lit = active_source_spotlight == sid || g_cited_answer.open_source_idx == sid;
                let pill_bg = if marker_lit {
                    p.accent_soft
                } else if p.dark {
                    kui_ui::rgb(0x27272b)
                } else {
                    kui_ui::rgb(0xf1f1f3)
                };
                let meid = kui_ui::eid_index(marker_base, si * 10 + mi);
                let num_s = fmt_num_16(sid + 1);
                var pill = kui_ui::div(ui)
                    .id_u64(meid).role(kgpui::Role.Button).aria_label(sources[sid].site).tab_index(0)
                    .min_w(17.0).h(17.0).px_pad(4.5).flex_none().rounded(4.5)
                    .bg(pill_bg).hover_bg(p.accent_soft)
                    .border_1().border_color(if marker_lit { p.blue.opacity(0.45) } else { p.line })
                    .cursor_pointer().focus_ring(p.focus)
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, num_s).text_size(10.5).font_semibold().text_color(if marker_lit { p.blue } else { p.text }).whitespace_nowrap());
                if seg_dim && !marker_lit { pill = pill.opacity(0.45); }
                para_wrap = para_wrap.child(pill);
            }
        }
        prose_col = prose_col.child(para_wrap);
    }

    // 4. Hovered marker preview popover.
    let show_hover_pop = hovered_marker_src >= 0 && hovered_marker_src != g_cited_answer.open_source_idx && hovered_marker_src < sources.len;
    var hover_pop = kui_ui::div(ui)
        .mt(10.0).p(10.0).rounded(8.0)
        .bg(if p.dark { kui_ui::rgb(0x222226) } else { kui_ui::rgb(0xffffff) })
        .border_1().border_color(p.line_strong).shadow_md().flex_col().gap(4.0);
    if show_hover_pop {
        let hs = sources[hovered_marker_src];
        var tag: u8[..96] = [];
        append_str_96(tag, "[");
        append_i64_96(tag, hovered_marker_src + 1);
        append_str_96(tag, "]");
        hover_pop = hover_pop
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(6.0)
                    .child(render_source_glyph(ui, hovered_marker_src, hs, 15.0))
                    .child(kui_ui::text_el(ui, hs.site).text_size(11.5).font_semibold().text_color(p.strong).whitespace_nowrap())
                    .child(
                        kui_ui::div(ui).px_pad(4.5).rounded(4.0).bg(p.accent_soft)
                            .child(kui_ui::text_el(ui, tag).text_size(10.0).font_semibold().text_color(p.blue).whitespace_nowrap())
                    )
                    .child(kui_ui::text_el(ui, hs.domain).flex_1().min_w(0.0).truncate().text_size(11.0).text_color(p.muted))
            )
            .child(kui_ui::text_el(ui, hs.quote).text_size(12.0).line_height(17.5).text_color(p.text));
    }

    // 5. Source selector pill bar.
    var pill_row = kui_ui::div(ui).mt(16.0).w_full().flex_row().flex_wrap().items_center().gap(6.0);
    for idx in 0..sources.len {
        let src = sources[idx];
        let is_open = g_cited_answer.open_source_idx == idx;
        let is_spotlit = active_source_spotlight == idx;
        let is_dim = any_pointer_spotlight && !is_spotlit && !is_open;
        let pill_bg = if is_open || is_spotlit {
            if p.dark { kui_ui::rgb(0x27272b) } else { kui_ui::rgb(0xf4f4f6) }
        } else {
            p.subtle
        };
        let peid = kui_ui::eid_index(pill_base, idx);
        let num_s = fmt_num_16(idx + 1);
        var pill = kui_ui::div(ui)
            .id_u64(peid).role(kgpui::Role.Button).aria_label(src.site).tab_index(0)
            .h(28.0).px_pad(8.0).flex_none().rounded(7.0)
            .bg(pill_bg).hover_bg(p.hover)
            .border_1().border_color(if is_spotlit { p.blue.opacity(0.45) } else if is_open { p.line_strong } else { p.line })
            .cursor_pointer().focus_ring(p.focus)
            .flex_row().items_center().gap(6.0)
            .child(render_source_glyph(ui, idx, src, 15.0))
            .child(kui_ui::text_el(ui, src.site).text_size(12.0).font_medium().text_color(if is_spotlit || is_open { p.strong } else { p.text }).whitespace_nowrap())
            .child(kui_ui::text_el(ui, num_s).text_size(11.0).font_medium().text_color(if is_spotlit || is_open { p.blue } else { p.muted }).whitespace_nowrap());
        if is_dim { pill = pill.opacity(0.55); }
        pill_row = pill_row.child(pill);
    }

    // 6. Unfolded quote card with highlighted runs.
    let has_quote_card = g_cited_answer.open_source_idx >= 0 && g_cited_answer.open_source_idx < sources.len && fold_t > 0.04;
    var quote_card = kui_ui::div(ui)
        .mt(8.0).p(14.0).rounded(10.0).bg(p.subtle).border_1().border_color(p.line)
        .opacity(fold_t).flex_col().gap(8.0);
    if has_quote_card {
        let oid = g_cited_answer.open_source_idx;
        let src = sources[oid];
        let num_s = fmt_num_16(oid + 1);
        let just_copied_this = g_cited_answer.copied_quote_idx == oid && any_quote_copied;
        let runs = compute_quote_runs(src);

        var quote_wrap = kui_ui::div(ui)
            .pl(12.0).border_l_1()
            .border_color(if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.16) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.14) })
            .flex_row().flex_wrap().items_center().gap_x(3.5).gap_y(3.0);
        for ri in 0..runs.len {
            let run = runs[ri];
            var wi: i64 = 0;
            while wi < run.text.len {
                while wi < run.text.len && run.text[wi] == ' ' { wi += 1; }
                if wi >= run.text.len { break; }
                let ws = wi;
                while wi < run.text.len && run.text[wi] != ' ' { wi += 1; }
                var t_el = kui_ui::text_el(ui, run.text[ws..wi])
                    .text_size(12.5).line_height(19.5)
                    .text_color(if run.highlighted { p.strong } else { p.text });
                if run.highlighted { t_el = t_el.font_medium(); }
                var wbox = kui_ui::div(ui).child(t_el);
                if run.highlighted { wbox = wbox.px_pad(2.5).rounded(3.0).bg(mark_bg); }
                quote_wrap = quote_wrap.child(wbox);
            }
        }

        let copy_lbl: const u8[:] = if just_copied_this {
            kui::tr(ui, "Quote copied", "已复制引文")
        } else {
            kui::tr(ui, "Copy quote", "复制引文")
        };

        quote_card = quote_card
            .child(
                kui_ui::div(ui).flex_row().items_center().justify_between().gap(8.0)
                    .child(
                        kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(7.0)
                            .child(render_source_glyph(ui, oid, src, 16.0))
                            .child(kui_ui::text_el(ui, src.domain).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                            .child(kui_ui::text_el(ui, src.date).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                    )
                    .child(
                        kui_ui::div(ui).flex_none().flex_row().items_center().gap(5.0)
                            .child(
                                kui_ui::div(ui)
                                    .min_w(18.0).h(18.0).px_pad(5.0).rounded(4.5)
                                    .bg(if p.dark { kui_ui::rgb(0x27272b) } else { kui_ui::rgb(0xededf0) })
                                    .flex_row().items_center().justify_center()
                                    .child(kui_ui::text_el(ui, num_s).text_size(10.5).font_semibold().text_color(p.text).whitespace_nowrap())
                            )
                            .child(
                                kui_ui::div(ui)
                                    .id_u64(close_quote_eid).role(kgpui::Role.Button)
                                    .aria_label(kui::tr(ui, "Close quote preview", "关闭引文预览")).tab_index(0)
                                    .size(20.0).rounded(5.0).hover_bg(p.hover).cursor_pointer()
                                    .flex_row().items_center().justify_center()
                                    .child(kui::pro_icon(ui, kui::ProIcon.Close, 12.0, p.muted))
                            )
                    )
            )
            .child(kui_ui::text_el(ui, src.title).text_size(13.0).font_semibold().text_color(p.strong))
            .child(quote_wrap)
            .child(
                kui_ui::div(ui).pt(2.0).flex_row().items_center().gap(6.0)
                    .child(
                        kui_ui::div(ui)
                            .id_u64(open_src_eid).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Open source", "打开原文")).tab_index(0)
                            .h(27.0).px_pad(10.0).flex_none().rounded(6.0)
                            .bg(p.card).hover_bg(p.hover).border_1().border_color(p.line_strong).cursor_pointer()
                            .flex_row().items_center().gap(5.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.ExternalArrow, 12.5, p.muted))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Open source", "打开原文")).text_size(12.0).font_medium().text_color(p.strong).whitespace_nowrap())
                    )
                    .child(
                        kui_ui::div(ui)
                            .id_u64(copy_quote_eid).role(kgpui::Role.Button).aria_label(copy_lbl).tab_index(0)
                            .h(27.0).px_pad(9.0).flex_none().rounded(6.0)
                            .bg(if just_copied_this { p.green_soft } else { kgpui::transparent_black() })
                            .hover_bg(p.hover).cursor_pointer()
                            .flex_row().items_center().gap(5.0)
                            .child(kui::pro_icon(ui, if just_copied_this { kui::ProIcon.Check } else { kui::ProIcon.Copy }, 13.0, if just_copied_this { p.green } else { p.muted }))
                            .child(kui_ui::text_el(ui, copy_lbl).text_size(12.0).font_medium().text_color(if just_copied_this { p.green_ink } else { p.text }).whitespace_nowrap())
                    )
            );
    }

    // 7. Dynamic Footer Tray.
    var tray_caption: u8[..96] = [];
    var tray_ok = false;
    if any_quote_copied || all_just_copied {
        tray_ok = true;
        let txt: const u8[:] = if all_just_copied {
            kui::tr(ui, "Copied answer & citations", "已复制全文与引用")
        } else {
            kui::tr(ui, "Quote copied to clipboard", "引文已复制到剪贴板")
        };
        append_str_96(tray_caption, txt);
    } else if active_source_spotlight >= 0 && active_source_spotlight < sources.len {
        var cnt: i64 = 0;
        for seg in segments {
            if seg_cites_source(seg, active_source_spotlight) { cnt += 1; }
        }
        append_str_96(tray_caption, "[");
        append_i64_96(tray_caption, active_source_spotlight + 1);
        append_str_96(tray_caption, "] ");
        append_str_96(tray_caption, sources[active_source_spotlight].site);
        append_str_96(tray_caption, " · ");
        append_i64_96(tray_caption, cnt);
        append_str_96(tray_caption, " ");
        append_str_96(tray_caption, kui::tr(ui, "sentences cited", "处句子引用"));
    } else if g_cited_answer.open_source_idx >= 0 && g_cited_answer.open_source_idx < sources.len {
        append_str_96(tray_caption, kui::tr(ui, "Quote from", "引自"));
        append_str_96(tray_caption, " ");
        append_str_96(tray_caption, sources[g_cited_answer.open_source_idx].site);
    } else {
        append_str_96(tray_caption, "5 ");
        append_str_96(tray_caption, kui::tr(ui, "of", "/"));
        append_str_96(tray_caption, " 6 ");
        append_str_96(tray_caption, kui::tr(ui, "sentences backed by a source", "句回答有来源支撑"));
    }

    let copy_all_lbl: const u8[:] = if all_just_copied {
        kui::tr(ui, "Copied", "已复制")
    } else {
        kui::tr(ui, "Copy", "复制")
    };
    let act_hov = ui.is_hovered(action_eid);

    let footer_tray = kui_ui::div(ui)
        .h(44.0).px_pad(if compact { 14.0 } else { 20.0 })
        .border_t_1().border_color(p.line)
        .flex_row().items_center().justify_between().gap(8.0)
        .child(
            kui_ui::text_el(ui, tray_caption)
                .flex_1().min_w(0.0).truncate().text_size(12.0)
                .text_color(if tray_ok { p.green_ink } else { p.muted })
        )
        .child(
            kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(copy_all_eid).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Copy answer", "复制全文")).tab_index(0)
                        .h(28.0).px_pad(8.0).flex_none().rounded(6.0)
                        .bg(if all_just_copied { p.green_soft } else { kgpui::transparent_black() })
                        .hover_bg(p.hover).cursor_pointer()
                        .flex_row().items_center().gap(5.0)
                        .child(kui::pro_icon(ui, if all_just_copied { kui::ProIcon.Check } else { kui::ProIcon.Copy }, 13.0, if all_just_copied { p.green } else { p.muted }))
                        .child(kui_ui::text_el(ui, copy_all_lbl).text_size(12.0).font_medium().text_color(if all_just_copied { p.green_ink } else { p.text }).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(action_eid).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Follow up", "继续追问")).tab_index(0)
                        .h(28.0).px_pad(10.0).flex_none().rounded(6.0)
                        .bg(p.card).hover_bg(p.hover).border_1().border_color(p.line_strong).cursor_pointer()
                        .flex_row().items_center().gap(5.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Follow up", "继续追问")).text_size(12.5).font_medium().text_color(p.strong).whitespace_nowrap())
                        .child(kui::pro_icon(ui, kui::ProIcon.ArrowRight, 13.0, if act_hov { p.strong } else { p.muted }))
                )
        );

    var card_body = kui_ui::div(ui)
        .p(if compact { 16.0 } else { 20.0 }).pb(16.0).flex_col()
        .child(head_row)
        .child(prose_col);
    if show_hover_pop { card_body = card_body.child(hover_pop); }
    card_body = card_body.child(pill_row);
    if has_quote_card { card_body = card_body.child(quote_card); }

    let card = kui_ui::div(ui)
        .w_full().max_w(540.0).rounded(12.0).bg(p.card).border_1().border_color(p.line).shadow_md().flex_col()
        .child(card_body)
        .child(footer_tray);

    var root = kui_ui::div(ui)
        .id_u64(base_eid).role(kgpui::Role.Region).aria_label(kui::tr(ui, "Answer with sources", "带来源引用的回答"))
        .w_full().min_w(0.0).p(if compact { 12.0 } else { 16.0 })
        .flex_col().items_center().gap(10.0)
        .child(card);

    if show_toast { root = root.child(kui::pro_toast_banner(ui, g_cited_answer.toast_msg, p.blue)); }
    root
}
