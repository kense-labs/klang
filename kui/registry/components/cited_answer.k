// AI answer wired two-way to its sources with unfolding highlighted quote passages.
// 1:1 source-level, layout, motion, and interaction port of KUI registry/src/components/cited_answer.rs.

namespace kui_cited_answer;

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
import primitives.clipboard;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import components.pro_chrome;

const MAX_SOURCES: i64 = 12;
const MAX_SEGMENTS: i64 = 24;
const MAX_CITES: i64 = 6;
const MAX_HIGHLIGHTS: i64 = 8;
const MAX_EVENTS: i64 = 16;

// --- Element ID Helpers ---

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn seg_word_eid(base: u64, seg_idx: i64, word_idx: i64) -> u64 {
    kui_ui::eid_index(kui_ui::eid_index(key(base, "seg"), seg_idx), word_idx)
}

fn marker_eid(base: u64, seg_idx: i64, cite_idx: i64) -> u64 {
    kui_ui::eid_index(kui_ui::eid_index(key(base, "marker"), seg_idx), cite_idx)
}

fn source_pill_eid(base: u64, src_idx: i64) -> u64 {
    kui_ui::eid_index(key(base, "source-row"), src_idx)
}

fn close_quote_eid(base: u64, src_idx: i64) -> u64 {
    kui_ui::eid_index(key(base, "close-quote"), src_idx)
}

fn open_src_eid(base: u64, src_idx: i64) -> u64 {
    kui_ui::eid_index(key(base, "open-src"), src_idx)
}

fn copy_quote_eid(base: u64, src_idx: i64) -> u64 {
    kui_ui::eid_index(key(base, "copy-quote"), src_idx)
}

fn copy_quote_chk_eid(base: u64, src_idx: i64) -> u64 {
    kui_ui::eid_index(key(base, "copy-quote-chk"), src_idx)
}

fn copy_quote_lbl_eid(base: u64, src_idx: i64) -> u64 {
    kui_ui::eid_index(key(base, "copy-quote-lbl"), src_idx)
}

// --- Safe UTF-8 Buffer & String Helpers ---

fn utf8_clip(txt: const u8[:], cap: i64) -> i64 {
    var n = min(txt.len, cap);
    while n > 0 && n < txt.len && (txt[n] & 0xc0) == 0x80 {
        n -= 1;
    }
    n
}

fn buf32(txt: const u8[:]) -> u8[..32] {
    var out: u8[..32] = [];
    let n = utf8_clip(txt, 32);
    if n > 0 { out.append(txt[0..n]); }
    out
}

fn buf48(txt: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    let n = utf8_clip(txt, 48);
    if n > 0 { out.append(txt[0..n]); }
    out
}

fn buf80(txt: const u8[:]) -> u8[..80] {
    var out: u8[..80] = [];
    let n = utf8_clip(txt, 80);
    if n > 0 { out.append(txt[0..n]); }
    out
}

fn buf128(txt: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    let n = utf8_clip(txt, 128);
    if n > 0 { out.append(txt[0..n]); }
    out
}

fn buf256(txt: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    let n = utf8_clip(txt, 256);
    if n > 0 { out.append(txt[0..n]); }
    out
}

fn buf384(txt: const u8[:]) -> u8[..384] {
    var out: u8[..384] = [];
    let n = utf8_clip(txt, 384);
    if n > 0 { out.append(txt[0..n]); }
    out
}

fn is_ascii_ws(b: u8) -> bool {
    b == ' ' || b == '\t' || b == '\n' || b == '\r'
}

fn ascii_lo(b: u8) -> u8 {
    if b >= 'A' && b <= 'Z' { return b + 32; }
    b
}

fn to_ascii_lower_dyn(txt: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    var i: i64 = 0;
    while i < txt.len {
        out.push(ascii_lo(txt[i]));
        i += 1;
    }
    out
}

fn has_prefix(txt: const u8[:], pre: const u8[:]) -> bool {
    if pre.len > txt.len { return false; }
    var i: i64 = 0;
    while i < pre.len {
        if txt[i] != pre[i] { return false; }
        i += 1;
    }
    true
}

fn is_token_cp(cp: u32) -> bool {
    if (cp >= 'a' && cp <= 'z') || (cp >= 'A' && cp <= 'Z') || (cp >= '0' && cp <= '9') || cp == '%' {
        return true;
    }
    if cp >= 0xc0 {
        if cp == 0xd7 || cp == 0xf7 { return false; }
        if cp >= 0x2000 && cp <= 0x206f { return false; }
        if cp >= 0x3000 && cp <= 0x303f { return false; }
        if cp >= 0xff00 && cp <= 0xff0f { return false; }
        if cp >= 0xff1a && cp <= 0xff20 { return false; }
        if cp >= 0xff3b && cp <= 0xff40 { return false; }
        if cp >= 0xff5b && cp <= 0xff65 { return false; }
        return true;
    }
    false
}

fn border_l_2(el: kui_ui::El) -> kui_ui::El {
    el.ui.nodes[el.idx].style.border_widths.left = 2.0;
    el
}

// --- Public Data Model (1:1 Rust Parity) ---

struct HighlightPhrase {
    text: u8[..80] = [],
}

struct CiteId {
    text: u8[..32] = [],
}

// Grounding source entry wired to one or more CitedSegment claims.
struct CitedSource {
    id: u8[..32] = [],
    site: u8[..48] = [],
    title: u8[..128] = [],
    url: u8[..128] = [],
    has_url: bool = false,
    date: u8[..32] = [],
    has_date: bool = false,
    quote: u8[..384] = [],
    highlight: HighlightPhrase[..8] = [],
    icon: u8[..32] = [],
    has_icon: bool = false,
}

fn cited_source(id: const u8[:], site: const u8[:], title: const u8[:]) -> CitedSource {
    CitedSource {
        id: buf32(id),
        site: buf48(site),
        title: buf128(title),
        ..
    }
}

fn with_url(src_in: CitedSource, url: const u8[:]) -> CitedSource {
    var src = src_in;
    src.url = buf128(url);
    src.has_url = src.url.len > 0;
    src
}

fn with_date(src_in: CitedSource, date: const u8[:]) -> CitedSource {
    var src = src_in;
    src.date = buf32(date);
    src.has_date = src.date.len > 0;
    src
}

fn with_quote(src_in: CitedSource, quote: const u8[:]) -> CitedSource {
    var src = src_in;
    src.quote = buf384(quote);
    src
}

fn with_highlights(src_in: CitedSource, phrases: const (const u8[:])[:]) -> CitedSource {
    var src = src_in;
    src.highlight.resize(0);
    var i: i64 = 0;
    while i < phrases.len && src.highlight.len < MAX_HIGHLIGHTS {
        src.highlight.push(HighlightPhrase { text: buf80(phrases[i]) });
        i += 1;
    }
    src
}

fn with_highlight(src_in: CitedSource, phrase: const u8[:]) -> CitedSource {
    var src = src_in;
    if src.highlight.len < MAX_HIGHLIGHTS {
        src.highlight.push(HighlightPhrase { text: buf80(phrase) });
    }
    src
}

fn with_icon(src_in: CitedSource, icon: const u8[:]) -> CitedSource {
    var src = src_in;
    src.icon = buf32(icon);
    src.has_icon = src.icon.len > 0;
    src
}

fn domain_hint(src: const CitedSource&) -> u8[>..] {
    var out: u8[>..] = [];
    if src.has_url && src.url.len > 0 {
        var pos: i64 = 0;
        while pos < src.url.len && has_prefix(src.url[pos..src.url.len], "https://") {
            pos += 8;
        }
        while pos < src.url.len && has_prefix(src.url[pos..src.url.len], "http://") {
            pos += 7;
        }
        while pos < src.url.len && has_prefix(src.url[pos..src.url.len], "www.") {
            pos += 4;
        }
        var end_pos = pos;
        while end_pos < src.url.len && src.url[end_pos] != '/' {
            end_pos += 1;
        }
        if end_pos > pos {
            out.append(src.url[pos..end_pos]);
            return out;
        }
    }
    out.append(src.site);
    out
}

// Ordered sentence or clause in CitedAnswer prose.
struct CitedSegment {
    text: u8[..256] = [],
    cite: CiteId[..6] = [],
    paragraph: bool = false,
}

fn cited_segment(text: const u8[:]) -> CitedSegment {
    CitedSegment {
        text: buf256(text),
        ..
    }
}

fn with_cite(seg_in: CitedSegment, ids: const (const u8[:])[:]) -> CitedSegment {
    var seg = seg_in;
    seg.cite.resize(0);
    var i: i64 = 0;
    while i < ids.len && seg.cite.len < MAX_CITES {
        seg.cite.push(CiteId { text: buf32(ids[i]) });
        i += 1;
    }
    seg
}

fn with_citations(seg_in: CitedSegment, ids: const (const u8[:])[:]) -> CitedSegment {
    with_cite(seg_in, ids)
}

fn with_paragraph(seg_in: CitedSegment, paragraph: bool) -> CitedSegment {
    var seg = seg_in;
    seg.paragraph = paragraph;
    seg
}

// Typed events emitted by CitedAnswer (1:1 Rust CitedAnswerEvent).
enum CitedAnswerEvent {
    PreviewChanged { has_source: bool, source_id: u8[..32] },
    OpenSource { source: CitedSource },
    CopyQuote { source_id: u8[..32], quote: u8[..384] },
    ActionClicked { label: u8[..48] },
}

// --- Quote Highlight Run Computation (1:1 Rust compute_quote_runs) ---

struct QuoteRun {
    start: i64 = 0,
    end_pos: i64 = 0,
    highlighted: bool = false,
    text: u8[..384] = [],
}

struct SharedWord {
    text: u8[..64] = [],
}

fn shared_words_contains(words: const SharedWord[:], target: const u8[:]) -> bool {
    var i: i64 = 0;
    while i < words.len {
        if words[i].text == target { return true; }
        i += 1;
    }
    false
}

fn mark_explicit_phrase(lower_quote: const u8[:], phrase: const u8[:], mask: bool[>..]& ) {
    let trimmed = trim(phrase);
    if trimmed.len == 0 || trimmed.len > lower_quote.len { return; }
    let needle = to_ascii_lower_dyn(trimmed);
    var search_from: i64 = 0;
    while search_from + needle.len <= lower_quote.len {
        var found: i64 = -1;
        var pos = search_from;
        let limit = lower_quote.len - needle.len + 1;
        while pos < limit {
            var ok = true;
            var j: i64 = 0;
            while j < needle.len {
                if lower_quote[pos + j] != needle[j] {
                    ok = false;
                    break;
                }
                j += 1;
            }
            if ok {
                found = pos;
                break;
            }
            pos += 1;
        }
        if found < 0 { break; }
        let end_p = min(found + needle.len, mask.len);
        var k = found;
        while k < end_p {
            mask[k] = true;
            k += 1;
        }
        search_from = end_p;
    }
}

fn collect_shared_words_from_text(seg: const u8[:], shared: SharedWord[>..]&) {
    var pos: i64 = 0;
    while pos < seg.len {
        let cp0, nxt0 = kui_ui::utf8_next(seg, pos);
        if !is_token_cp(cp0) {
            pos = nxt0;
            continue;
        }
        let tok_start = pos;
        var cp_count: i64 = 0;
        var has_digit = false;
        while pos < seg.len {
            let cp, nxt = kui_ui::utf8_next(seg, pos);
            if !is_token_cp(cp) { break; }
            if cp >= '0' && cp <= '9' { has_digit = true; }
            cp_count += 1;
            pos = nxt;
        }
        let tok_end = pos;
        let raw_slice = seg[tok_start..tok_end];
        if cp_count >= 5 || (has_digit && raw_slice.len >= 2) {
            var lo: u8[..64] = [];
            let clip_n = utf8_clip(raw_slice, 64);
            var k: i64 = 0;
            while k < clip_n {
                lo.push(ascii_lo(raw_slice[k]));
                k += 1;
            }
            if lo.len > 0 && !shared_words_contains(shared, lo) {
                shared.push(SharedWord { text: lo });
            }
        }
    }
}

fn mark_auto_shared_words(quote: const u8[:], shared: const SharedWord[:], mask: bool[>..]&) {
    var pos: i64 = 0;
    while pos < quote.len {
        let cp0, nxt0 = kui_ui::utf8_next(quote, pos);
        if !is_token_cp(cp0) {
            pos = nxt0;
            continue;
        }
        let tok_start = pos;
        while pos < quote.len {
            let cp, nxt = kui_ui::utf8_next(quote, pos);
            if !is_token_cp(cp) { break; }
            pos = nxt;
        }
        let tok_end = pos;
        let clean = quote[tok_start..tok_end];
        if clean.len > 0 {
            var lo: u8[..64] = [];
            let clip_n = utf8_clip(clean, 64);
            var k: i64 = 0;
            while k < clip_n {
                lo.push(ascii_lo(clean[k]));
                k += 1;
            }
            if shared_words_contains(shared, lo) {
                let end_p = min(tok_end, mask.len);
                var m = tok_start;
                while m < end_p {
                    mask[m] = true;
                    m += 1;
                }
            }
        }
    }
}

fn coalesce_quote_runs(quote: const u8[:], mask: const bool[:]) -> QuoteRun[>..] {
    var runs: QuoteRun[>..] = [];
    if quote.len == 0 { return runs; }
    var pos: i64 = 0;
    var has_cur = false;
    var cur_hl = false;
    var cur_start: i64 = 0;
    while pos < quote.len {
        let _, nxt = kui_ui::utf8_next(quote, pos);
        let hl = if pos < mask.len { mask[pos] } else { false };
        if !has_cur {
            has_cur = true;
            cur_hl = hl;
            cur_start = pos;
        } else if hl != cur_hl {
            runs.push(QuoteRun {
                start: cur_start,
                end_pos: pos,
                highlighted: cur_hl,
                text: buf384(quote[cur_start..pos]),
            });
            cur_hl = hl;
            cur_start = pos;
        }
        pos = nxt;
    }
    if has_cur && quote.len > cur_start {
        runs.push(QuoteRun {
            start: cur_start,
            end_pos: quote.len,
            highlighted: cur_hl,
            text: buf384(quote[cur_start..quote.len]),
        });
    }
    runs
}

// Split `quote` into `(text, highlighted)` runs using explicit phrases or shared >=5-char words / >=2-char numeric tokens.
fn compute_quote_runs(
    quote: const u8[:],
    explicit_phrases: const (const u8[:])[:],
    citing_texts: const (const u8[:])[:],
) -> QuoteRun[>..] {
    var empty_runs: QuoteRun[>..] = [];
    if quote.len == 0 { return empty_runs; }
    var mask: bool[>..] = [];
    mask.resize(quote.len, false);

    if explicit_phrases.len > 0 {
        let lower_quote = to_ascii_lower_dyn(quote);
        var pi: i64 = 0;
        while pi < explicit_phrases.len {
            mark_explicit_phrase(lower_quote, explicit_phrases[pi], mask);
            pi += 1;
        }
    } else {
        var shared: SharedWord[>..] = [];
        var ci: i64 = 0;
        while ci < citing_texts.len {
            collect_shared_words_from_text(citing_texts[ci], shared);
            ci += 1;
        }
        mark_auto_shared_words(quote, shared, mask);
    }

    coalesce_quote_runs(quote, mask)
}

fn compute_quote_runs_for_source(
    src: const CitedSource&,
    segments: const CitedSegment[:],
) -> QuoteRun[>..] {
    var empty_runs: QuoteRun[>..] = [];
    if src.quote.len == 0 { return empty_runs; }
    var mask: bool[>..] = [];
    mask.resize(src.quote.len, false);

    if src.highlight.len > 0 {
        let lower_quote = to_ascii_lower_dyn(src.quote);
        var pi: i64 = 0;
        while pi < src.highlight.len {
            mark_explicit_phrase(lower_quote, src.highlight[pi].text, mask);
            pi += 1;
        }
    } else {
        var shared: SharedWord[>..] = [];
        var si: i64 = 0;
        while si < segments.len {
            if seg_has_cite_id(segments[si].cite, src.id) {
                collect_shared_words_from_text(segments[si].text, shared);
            }
            si += 1;
        }
        mark_auto_shared_words(src.quote, shared, mask);
    }

    coalesce_quote_runs(src.quote, mask)
}

// --- Reference Default Dataset (1:1 Rust Parity) ---

fn default_sources() -> CitedSource[..12] {
    var out: CitedSource[..12] = [];

    let hl0: (const u8[:])[4] = [
        "read directly from KV memory",
        "recomputed on every call",
        "up to 80%",
        "10K tokens",
    ];
    out.push(
        cited_source(
            "caching",
            "Tokenwise",
            "Prompt caching, explained: what gets stored and for how long",
        )
        .with_url("https://tokenwise.dev/blog/prompt-caching")
        .with_date("Sep 18, 2026")
        .with_quote("A cached prefix is read directly from KV memory instead of recomputed on every call, cutting time to first token by up to 80% on prompts over 10K tokens while the prefix stays identical.")
        .with_highlights(hl0),
    );

    let hl1: (const u8[:])[3] = [
        "system prompt, tool schemas",
        "changes per request last",
        "prefix hit rate",
    ];
    out.push(
        cited_source(
            "layout",
            "Latency Notes",
            "Designing cache-friendly prompts for production agents",
        )
        .with_url("https://latencynotes.io/cache-friendly-prompts")
        .with_date("Oct 04, 2026")
        .with_quote("Keep the system prompt, tool schemas, and long reference documents first and append anything that changes per request last so your prefix hit rate stays above 90%.")
        .with_highlights(hl1),
    );

    let hl2: (const u8[:])[3] = [
        "semantic cache",
        "about 40 ms",
        "nearly a third of FAQ-style traffic",
    ];
    out.push(
        cited_source(
            "semantic",
            "Inference Weekly",
            "Semantic caching for LLM apps in production",
        )
        .with_url("https://inferenceweekly.com/semantic-caching")
        .with_date("Oct 29, 2026")
        .with_quote("Placing a vector semantic cache in front of the model returns stored answers for close matches in about 40 ms, covering nearly a third of FAQ-style traffic in production.")
        .with_highlights(hl2),
    );

    out
}

fn default_segments() -> CitedSegment[..24] {
    var out: CitedSegment[..24] = [];
    let c_cache: (const u8[:])[1] = ["caching"];
    let c_both: (const u8[:])[2] = ["caching", "layout"];
    let c_sem: (const u8[:])[1] = ["semantic"];

    out.push(
        cited_segment("The biggest win is prompt caching: the provider reuses the processed start of your prompt, so a long system prompt isn't recomputed on every call.")
            .with_citations(c_cache),
    );
    out.push(
        cited_segment("On prompts over 10K tokens that can cut time to first token by up to 80%.")
            .with_citations(c_cache),
    );
    out.push(
        cited_segment("It only works while that start stays identical, so put the system prompt, tools and long documents first and anything that changes per request last.")
            .with_citations(c_both),
    );
    out.push(
        cited_segment("For repeated questions, add a semantic cache in front of the model: close matches get a stored answer in about 40 ms,")
            .with_citations(c_sem)
            .with_paragraph(true),
    );
    out.push(
        cited_segment("which covered nearly a third of FAQ-style traffic in one production setup.")
            .with_citations(c_sem),
    );
    out.push(
        cited_segment("Stream the rest, so people see the first words while the answer is still being written."),
    );
    out
}

// --- Lookup Helpers ---

fn find_source_index(sources: const CitedSource[:], source_id: const u8[:]) -> i64 {
    if source_id.len == 0 { return -1; }
    var i: i64 = 0;
    while i < sources.len {
        if sources[i].id == source_id { return i; }
        i += 1;
    }
    -1
}

fn seg_has_cite_id(cites: const CiteId[:], source_id: const u8[:]) -> bool {
    if source_id.len == 0 { return false; }
    var i: i64 = 0;
    while i < cites.len {
        if cites[i].text == source_id { return true; }
        i += 1;
    }
    false
}

fn first_valid_cite_index(cites: const CiteId[:], sources: const CitedSource[:]) -> i64 {
    var i: i64 = 0;
    while i < cites.len {
        let sidx = find_source_index(sources, cites[i].text);
        if sidx >= 0 { return sidx; }
        i += 1;
    }
    -1
}

fn count_valid_cites(cites: const CiteId[:], sources: const CitedSource[:]) -> i64 {
    var cnt: i64 = 0;
    var i: i64 = 0;
    while i < cites.len {
        if find_source_index(sources, cites[i].text) >= 0 { cnt += 1; }
        i += 1;
    }
    cnt
}

fn count_segments_citing(segments: const CitedSegment[:], source_id: const u8[:]) -> i64 {
    var cnt: i64 = 0;
    var i: i64 = 0;
    while i < segments.len {
        if seg_has_cite_id(segments[i].cite, source_id) { cnt += 1; }
        i += 1;
    }
    cnt
}

fn count_words_in_text(txt: const u8[:]) -> i64 {
    var cnt: i64 = 0;
    var pos: i64 = 0;
    while pos < txt.len {
        while pos < txt.len && is_ascii_ws(txt[pos]) { pos += 1; }
        if pos >= txt.len { break; }
        cnt += 1;
        while pos < txt.len && !is_ascii_ws(txt[pos]) { pos += 1; }
    }
    cnt
}

// --- CitedAnswer State & Public API (1:1 Rust Parity) ---

struct CitedAnswer {
    id_str: const u8[:] = "cited-answer",
    sources: CitedSource[..12] = [],
    segments: CitedSegment[..24] = [],
    pages_read: i64 = 12,
    has_pages_read: bool = true,
    open_source_id: u8[..32] = [],
    last_open_idx: i64 = 1,
    hovered_marker_seg: i64 = -1,
    hovered_marker_src: u8[..32] = [],
    last_hovered_marker: u8[..32] = [],
    hovered_source: u8[..32] = [],
    kb_hovered_source: u8[..32] = [],
    hovered_action: bool = false,
    copied_quote_id: u8[..32] = [],
    copied_quote_at: f64 = -10.0,
    copied_all_at: f64 = -10.0,
    action_label: u8[..48] = [],
    loading: bool = false,
    empty: bool = false,
    measured_width: f32 = 560.0,
    last_vp_w: f32 = 0.0,
    anim_start: f64 = 0.0,
    toast_msg: u8[..128] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    events: CitedAnswerEvent[..16] = [],
}

type State = CitedAnswer;

fn init_cited_answer(s: CitedAnswer&, id: const u8[:]) {
    s.id_str = id;
    s.sources = default_sources();
    s.segments = default_segments();
    s.pages_read = 12;
    s.has_pages_read = true;
    s.open_source_id = buf32("layout");
    s.last_open_idx = 1;
    s.hovered_marker_seg = -1;
    s.hovered_marker_src.resize(0);
    s.last_hovered_marker.resize(0);
    s.hovered_source.resize(0);
    s.kb_hovered_source.resize(0);
    s.hovered_action = false;
    s.copied_quote_id.resize(0);
    s.copied_quote_at = -10.0;
    s.copied_all_at = -10.0;
    s.action_label = buf48("Follow up");
    s.loading = false;
    s.empty = false;
    s.measured_width = 560.0;
    s.last_vp_w = 0.0;
    s.anim_start = kui_ui::now_secs();
    s.toast_msg.resize(0);
    s.toast_timer = kui::ProToastTimer {};
    s.events.resize(0);
}

fn new(id: const u8[:] = "cited-answer") -> CitedAnswer {
    var s = CitedAnswer {};
    init_cited_answer(s, id);
    s
}

fn with_segments(s_in: CitedAnswer, segments: const CitedSegment[:]) -> CitedAnswer {
    var s = s_in;
    s.segments.resize(0);
    var i: i64 = 0;
    while i < segments.len && s.segments.len < MAX_SEGMENTS {
        s.segments.push(segments[i]);
        i += 1;
    }
    s
}

fn with_sources(s_in: CitedAnswer, sources: const CitedSource[:]) -> CitedAnswer {
    var s = s_in;
    s.sources.resize(0);
    var i: i64 = 0;
    while i < sources.len && s.sources.len < MAX_SOURCES {
        s.sources.push(sources[i]);
        i += 1;
    }
    let oidx = find_source_index(s.sources, s.open_source_id);
    if oidx >= 0 {
        s.last_open_idx = oidx;
    } else if s.sources.len > 0 {
        s.last_open_idx = 0;
    }
    s
}

fn with_pages_read(s_in: CitedAnswer, pages_read: i64) -> CitedAnswer {
    var s = s_in;
    if pages_read < 0 {
        s.has_pages_read = false;
        s.pages_read = 0;
    } else {
        s.has_pages_read = true;
        s.pages_read = pages_read;
    }
    s
}

fn without_pages_read(s_in: CitedAnswer) -> CitedAnswer {
    var s = s_in;
    s.has_pages_read = false;
    s.pages_read = 0;
    s
}

fn with_default_open(s_in: CitedAnswer, source_id: const u8[:]) -> CitedAnswer {
    var s = s_in;
    s.open_source_id = buf32(source_id);
    let oidx = find_source_index(s.sources, s.open_source_id);
    if oidx >= 0 { s.last_open_idx = oidx; }
    s
}

fn with_action(s_in: CitedAnswer, label: const u8[:]) -> CitedAnswer {
    var s = s_in;
    s.action_label = buf48(label);
    s
}

fn with_loading(s_in: CitedAnswer, loading: bool) -> CitedAnswer {
    var s = s_in;
    s.loading = loading;
    s
}

fn set_loading(s: CitedAnswer&, loading: bool) {
    s.loading = loading;
    s.anim_start = kui_ui::now_secs();
}

fn with_empty(s_in: CitedAnswer, empty: bool) -> CitedAnswer {
    var s = s_in;
    s.empty = empty;
    s
}

fn set_empty(s: CitedAnswer&, empty: bool) {
    s.empty = empty;
}

fn open_source_id(s: const CitedAnswer&) -> const u8[:] {
    s.open_source_id
}

fn backed_sentence_counts(s: const CitedAnswer&) -> i64, i64 {
    var backed: i64 = 0;
    var i: i64 = 0;
    while i < s.segments.len {
        if first_valid_cite_index(s.segments[i].cite, s.sources) >= 0 {
            backed += 1;
        }
        i += 1;
    }
    return backed, s.segments.len;
}

fn emit(s: CitedAnswer&, ev: CitedAnswerEvent) {
    if s.events.len >= MAX_EVENTS {
        var i: i64 = 1;
        while i < s.events.len {
            s.events[i - 1] = s.events[i];
            i += 1;
        }
        s.events[s.events.len - 1] = ev;
        return;
    }
    s.events.push(ev);
}

fn events(s: const CitedAnswer&) -> const CitedAnswerEvent[:] {
    s.events
}

fn clear_events(s: CitedAnswer&) {
    s.events.resize(0);
}

fn show_toast(s: CitedAnswer&, msg: const u8[:]) {
    s.toast_msg = buf128(msg);
    s.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

fn toggle_source_preview(s: CitedAnswer&, source_id: const u8[:]) {
    let sid = buf32(source_id);
    if s.open_source_id == sid {
        s.open_source_id.resize(0);
        s.emit(CitedAnswerEvent.PreviewChanged { has_source: false, source_id: [] });
    } else {
        s.open_source_id = sid;
        let idx = find_source_index(s.sources, sid);
        if idx >= 0 { s.last_open_idx = idx; }
        s.emit(CitedAnswerEvent.PreviewChanged { has_source: true, source_id: sid });
    }
}

fn copy_quote(s: CitedAnswer&, ui: kui_ui::Ui&, source_id: const u8[:]) {
    let idx = find_source_index(s.sources, source_id);
    if idx < 0 { return; }
    let src = s.sources[idx];
    let _ = kui::clipboard_write(ui, src.quote);
    s.copied_quote_id = src.id;
    s.copied_quote_at = kui_ui::now_secs();
    s.emit(CitedAnswerEvent.CopyQuote { source_id: src.id, quote: src.quote });
}

fn copy_all(s: CitedAnswer&, ui: kui_ui::Ui&) {
    var joined: u8[>..] = [];
    var i: i64 = 0;
    while i < s.segments.len {
        if i > 0 { joined.push(' '); }
        joined.append(s.segments[i].text);
        i += 1;
    }
    let _ = kui::clipboard_write(ui, joined);
    s.copied_all_at = kui_ui::now_secs();
}

// --- Focus & Input Detection Helpers (libtcc -O2 safe slice loops) ---

fn is_component_focused(
    ui: const kui_ui::Ui&,
    base: u64,
    sources: const CitedSource[:],
    segments: const CitedSegment[:],
) -> bool {
    let fid = ui.focused_eid;
    if fid == 0 { return false; }
    if fid == base
        || fid == key(base, "tray-copy-btn")
        || fid == key(base, "tray-action")
        || fid == key(base, "restore-cited")
    {
        return true;
    }
    var idx: i64 = 0;
    while idx < sources.len {
        if fid == source_pill_eid(base, idx)
            || fid == close_quote_eid(base, idx)
            || fid == open_src_eid(base, idx)
            || fid == copy_quote_eid(base, idx)
        {
            return true;
        }
        idx += 1;
    }
    var si: i64 = 0;
    while si < segments.len {
        let seg = segments[si];
        var mi: i64 = 0;
        var ci: i64 = 0;
        while ci < seg.cite.len {
            if find_source_index(sources, seg.cite[ci].text) >= 0 {
                if fid == marker_eid(base, si, mi) { return true; }
                mi += 1;
            }
            ci += 1;
        }
        let wcnt = count_words_in_text(seg.text);
        var wi: i64 = 0;
        while wi < wcnt {
            if fid == seg_word_eid(base, si, wi) { return true; }
            wi += 1;
        }
        si += 1;
    }
    false
}

fn scan_prose_interactions(
    s: CitedAnswer&,
    ui: const kui_ui::Ui&,
    base: u64,
    sources: const CitedSource[:],
    segments: const CitedSegment[:],
) {
    var si: i64 = 0;
    while si < segments.len {
        let seg = segments[si];
        let first_src = first_valid_cite_index(seg.cite, sources);
        if first_src >= 0 {
            let first_cid = sources[first_src].id;
            let wcnt = count_words_in_text(seg.text);
            var wi: i64 = 0;
            while wi < wcnt {
                let weid = seg_word_eid(base, si, wi);
                if ui.is_hovered(weid) {
                    s.hovered_marker_seg = si;
                    s.hovered_marker_src = first_cid;
                }
                if ui.was_clicked(weid) {
                    s.kb_hovered_source.resize(0);
                    s.toggle_source_preview(first_cid);
                }
                wi += 1;
            }
        }
        var mi: i64 = 0;
        var ci: i64 = 0;
        while ci < seg.cite.len {
            let sidx = find_source_index(sources, seg.cite[ci].text);
            if sidx >= 0 {
                let cid = sources[sidx].id;
                let meid = marker_eid(base, si, mi);
                if ui.is_hovered(meid) {
                    s.hovered_marker_seg = si;
                    s.hovered_marker_src = cid;
                }
                if ui.was_clicked(meid) {
                    s.kb_hovered_source.resize(0);
                    s.toggle_source_preview(cid);
                }
                mi += 1;
            }
            ci += 1;
        }
        si += 1;
    }
}

fn scan_source_interactions(
    s: CitedAnswer&,
    ui: kui_ui::Ui&,
    base: u64,
    sources: const CitedSource[:],
) -> bool {
    var ptr_hovered_pill = false;
    var idx: i64 = 0;
    while idx < sources.len {
        let sid = sources[idx].id;
        let peid = source_pill_eid(base, idx);
        if ui.is_hovered(peid) {
            s.hovered_source = sid;
            ptr_hovered_pill = true;
        }
        if ui.was_clicked(peid) {
            s.kb_hovered_source.resize(0);
            s.toggle_source_preview(sid);
        }
        if ui.was_clicked(close_quote_eid(base, idx)) {
            s.kb_hovered_source.resize(0);
            s.toggle_source_preview(sid);
        }
        if ui.was_clicked(copy_quote_eid(base, idx)) {
            s.copy_quote(ui, sid);
        }
        if ui.was_clicked(open_src_eid(base, idx)) {
            let src = sources[idx];
            let dom = domain_hint(src);
            s.show_toast(str(src.site, " · ", dom));
            s.emit(CitedAnswerEvent.OpenSource { source: src });
        }
        idx += 1;
    }
    ptr_hovered_pill
}

fn handle_keyboard(s: CitedAnswer&, ui: const kui_ui::Ui&, base: u64) {
    if s.loading || s.empty { return; }
    let active_focus = ui.focused_eid == 0 || is_component_focused(ui, base, s.sources, s.segments);
    if !active_focus { return; }

    var i: i64 = 0;
    while i < ui.events.len {
        let ev = ui.events[i];
        if ev.kind != kui_ui::UiEventKind.KeyDown || ev.ctrl || ev.meta || ev.alt {
            i += 1;
            continue;
        }
        let k = ui.event_key_name(ev);
        if k == "Escape" || k == "escape" {
            if s.open_source_id.len > 0 {
                s.open_source_id.resize(0);
                s.kb_hovered_source.resize(0);
                s.hovered_source.resize(0);
                s.emit(CitedAnswerEvent.PreviewChanged { has_source: false, source_id: [] });
            }
        } else if (k == "Right" || k == "ArrowRight" || k == "right" || k == "Down" || k == "ArrowDown" || k == "down") && s.sources.len > 0 {
            let cur = find_source_index(s.sources, s.open_source_id);
            let next_idx = if cur < 0 { 0 } else { (cur + 1) % s.sources.len };
            let next_id = s.sources[next_idx].id;
            s.open_source_id = next_id;
            s.last_open_idx = next_idx;
            s.kb_hovered_source = next_id;
            s.hovered_source = next_id;
            s.emit(CitedAnswerEvent.PreviewChanged { has_source: true, source_id: next_id });
        } else if (k == "Left" || k == "ArrowLeft" || k == "left" || k == "Up" || k == "ArrowUp" || k == "up") && s.sources.len > 0 {
            let n = s.sources.len;
            let cur = find_source_index(s.sources, s.open_source_id);
            let prev_idx = if cur < 0 { n - 1 } else if cur == 0 { n - 1 } else { cur - 1 };
            let prev_id = s.sources[prev_idx].id;
            s.open_source_id = prev_id;
            s.last_open_idx = prev_idx;
            s.kb_hovered_source = prev_id;
            s.hovered_source = prev_id;
            s.emit(CitedAnswerEvent.PreviewChanged { has_source: true, source_id: prev_id });
        }
        i += 1;
    }
}

fn update(s: CitedAnswer&, ui: kui_ui::Ui&, base: u64) {
    s.events.resize(0);

    if s.empty {
        if ui.was_clicked(key(base, "restore-cited")) {
            s.empty = false;
            if s.sources.len == 0 && s.segments.len == 0 {
                s.sources = default_sources();
                s.segments = default_segments();
                s.open_source_id = buf32("layout");
                s.last_open_idx = 1;
            }
        }
        return;
    }
    if s.loading { return; }

    if ui.has_mouse_move() {
        s.kb_hovered_source.resize(0);
    }

    s.hovered_marker_seg = -1;
    s.hovered_marker_src.resize(0);
    s.hovered_source.resize(0);

    scan_prose_interactions(s, ui, base, s.sources, s.segments);
    let ptr_hovered_pill = scan_source_interactions(s, ui, base, s.sources);

    if !ptr_hovered_pill && s.hovered_marker_src.len == 0 && s.kb_hovered_source.len > 0 {
        s.hovered_source = s.kb_hovered_source;
    }

    if ui.was_clicked(key(base, "tray-copy-btn")) {
        s.copy_all(ui);
    }

    let action_eid = key(base, "tray-action");
    s.hovered_action = ui.is_hovered(action_eid);
    if s.action_label.len > 0 && ui.was_clicked(action_eid) {
        let disp_lbl: const u8[:] = if s.action_label == "Follow up" {
            kui::tr(ui, "Follow up", "继续追问")
        } else {
            s.action_label
        };
        s.show_toast(str(disp_lbl, ": ", s.sources.len));
        s.emit(CitedAnswerEvent.ActionClicked { label: s.action_label });
    }

    handle_keyboard(s, ui, base);
}

// --- Visual Building Blocks (1:1 Rust Parity) ---

fn first_utf8_char(txt: const u8[:]) -> u8[..4] {
    var out: u8[..4] = [];
    if txt.len == 0 {
        out.push('S');
        return out;
    }
    let _, end_p = kui_ui::utf8_next(txt, 0);
    let take_n = min(end_p, 4);
    var i: i64 = 0;
    while i < take_n {
        out.push(txt[i]);
        i += 1;
    }
    out
}

fn render_source_glyph(ui: kui_ui::Ui&, idx: i64, src: const CitedSource&, side: f32, p: kui::ProPalette) -> kui_ui::El {
    if src.has_icon && src.icon.len > 0 {
        return kui::pro_app_tile(ui, src.icon, side);
    }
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
    let inits = kui::person_initials(src.site);
    let glyph_ch = first_utf8_char(inits);
    let rad = max(4.5, min(6.0, side * 0.28));
    let fs = max(9.0, min(11.0, side * 0.58));
    kui_ui::div(ui)
        .size(side)
        .flex_none()
        .rounded(rad)
        .bg(bg)
        .border_1()
        .border_color(bdr)
        .flex_row()
        .items_center()
        .justify_center()
        .child(
            kui_ui::text_el(ui, glyph_ch)
                .text_size(fs)
                .font_semibold()
                .text_color(fg)
                .whitespace_nowrap(),
        )
}

fn cite_tactile(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    h_px: f32,
    radius: f32,
    rest_bg: kgpui::Hsla,
    hov_bg: kgpui::Hsla,
    rest_border: kgpui::Hsla,
    hov_border: kgpui::Hsla,
    is_selected: bool,
    content: kui_ui::El,
    p: kui::ProPalette,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, kui_ui::eid_child(eid, "tact-hov"), ui.is_hovered(eid));
    let down = kui::pro_snappy(ui, kui_ui::eid_child(eid, "tact-prs"), ui.control_pressed(eid));
    let sel_t = kui::pro_phase(ui, kui_ui::eid_child(eid, "tact-sel"), is_selected, 0.20, 0.20);
    let bg_c = kui::pro_mix_color(rest_bg, hov_bg, max(hov, sel_t * 0.65));
    let bdr_c = kui::pro_mix_color(rest_border, hov_border, max(hov, sel_t));
    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .selected(is_selected)
        .tab_index(0)
        .h(h_px)
        .flex_none()
        .relative()
        .flex_row()
        .items_center()
        .justify_center()
        .rounded(radius)
        .bg(bg_c)
        .border_1()
        .border_color(bdr_c)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui_ui::div(ui).relative().top(0.5 * down).flex_row().items_center().child(content))
}

fn render_glyph_stack(ui: kui_ui::Ui&, sources: const CitedSource[:], p: kui::ProPalette) -> kui_ui::El {
    var stack = kui_ui::div(ui).flex_row().items_center();
    let cap = min(sources.len, 4);
    var idx: i64 = 0;
    while idx < cap {
        var wrap = kui_ui::div(ui)
            .flex_none()
            .rounded(5.0)
            .border_1()
            .border_color(p.card)
            .child(render_source_glyph(ui, idx, sources[idx], 16.0, p));
        if idx > 0 { wrap = wrap.ml(-4.0); }
        stack = stack.child(wrap);
        idx += 1;
    }
    stack
}

fn render_prose_words(
    para_in: kui_ui::El,
    ui: kui_ui::Ui&,
    base: u64,
    seg_idx: i64,
    seg_text: const u8[:],
    has_cite: bool,
    seg_lit: bool,
    seg_dim: bool,
    hl_sentence_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    var para = para_in;
    let col = if seg_lit { p.strong } else if seg_dim { p.faint } else { p.ink };
    var pos: i64 = 0;
    var wi: i64 = 0;
    while pos < seg_text.len {
        while pos < seg_text.len && is_ascii_ws(seg_text[pos]) { pos += 1; }
        if pos >= seg_text.len { break; }
        let ws = pos;
        while pos < seg_text.len && !is_ascii_ws(seg_text[pos]) { pos += 1; }
        let weid = seg_word_eid(base, seg_idx, wi);
        var w_el = kui_ui::div(ui)
            .id_u64(weid)
            .flex_none()
            .pr(3.5)
            .child(
                kui_ui::text_el(ui, seg_text[ws..pos])
                    .text_size(13.5)
                    .line_height(21.6)
                    .text_color(col)
                    .whitespace_nowrap(),
            );
        if seg_lit {
            w_el = w_el.pl(2.0).ml(-2.0).rounded(2.5).bg(hl_sentence_bg);
        }
        if has_cite {
            w_el = w_el.cursor_pointer();
        }
        para = para.child(w_el);
        wi += 1;
    }
    para
}

fn render_segment_markers(
    para_in: kui_ui::El,
    ui: kui_ui::Ui&,
    base: u64,
    seg_idx: i64,
    cites: const CiteId[:],
    sources: const CitedSource[:],
    open_source_id: const u8[:],
    active_spot: const u8[:],
    seg_dim: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var para = para_in;
    let valid_total = count_valid_cites(cites, sources);
    var mi: i64 = 0;
    var ci: i64 = 0;
    while ci < cites.len {
        let sidx = find_source_index(sources, cites[ci].text);
        if sidx >= 0 {
            let src = sources[sidx];
            let num = sidx + 1;
            let marker_lit = (active_spot.len > 0 && active_spot == src.id)
                || (open_source_id.len > 0 && open_source_id == src.id);
            let is_open = open_source_id.len > 0 && open_source_id == src.id;
            let pill_bg = if marker_lit {
                p.accent_soft
            } else if p.dark {
                kui_ui::rgb(0x27272b)
            } else {
                kui_ui::rgb(0xf1f1f3)
            };
            let meid = marker_eid(base, seg_idx, mi);
            let aria = str("Source ", num, ": ", src.site, " — ", src.title);
            var pill = kui_ui::div(ui)
                .id_u64(meid)
                .role(kgpui::Role.Button)
                .aria_label(aria)
                .expanded(is_open)
                .tab_index(0)
                .mr(if mi + 1 == valid_total { 4.5 } else { 3.0 })
                .min_w(17.0)
                .h(17.0)
                .px_pad(4.5)
                .flex_none()
                .rounded(4.5)
                .bg(pill_bg)
                .hover_bg(p.accent_soft)
                .border_1()
                .border_color(if marker_lit { p.blue.opacity(0.45) } else { p.line })
                .cursor_pointer()
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .child(
                    kui_ui::text_el(ui, str(num))
                        .text_size(10.5)
                        .font_semibold()
                        .text_color(if marker_lit { p.blue } else { p.text })
                        .whitespace_nowrap(),
                );
            if seg_dim && !marker_lit {
                pill = pill.opacity(0.45);
            }
            para = para.child(pill);
            mi += 1;
        }
        ci += 1;
    }
    para
}

fn render_paragraph(
    ui: kui_ui::Ui&,
    base: u64,
    segments: const CitedSegment[:],
    sources: const CitedSource[:],
    p_start: i64,
    p_end: i64,
    hovered_marker_seg: i64,
    hovered_source: const u8[:],
    open_source_id: const u8[:],
    active_spot: const u8[:],
    any_spot: bool,
    hl_sentence_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    var para_wrap = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap_y(2.5);
    var si = p_start;
    while si < p_end {
        let seg = segments[si];
        let has_cite = first_valid_cite_index(seg.cite, sources) >= 0;
        let seg_lit = if hovered_marker_seg >= 0 {
            hovered_marker_seg == si
        } else if hovered_source.len > 0 {
            seg_has_cite_id(seg.cite, hovered_source)
        } else if open_source_id.len > 0 {
            seg_has_cite_id(seg.cite, open_source_id)
        } else {
            false
        };
        let seg_dim = any_spot && !seg_lit;
        para_wrap = render_prose_words(para_wrap, ui, base, si, seg.text, has_cite, seg_lit, seg_dim, hl_sentence_bg, p);
        para_wrap = render_segment_markers(para_wrap, ui, base, si, seg.cite, sources, open_source_id, active_spot, seg_dim, p);
        si += 1;
    }
    para_wrap
}

fn render_prose_col(
    ui: kui_ui::Ui&,
    base: u64,
    segments: const CitedSegment[:],
    sources: const CitedSource[:],
    hovered_marker_seg: i64,
    hovered_source: const u8[:],
    open_source_id: const u8[:],
    active_spot: const u8[:],
    any_spot: bool,
    hl_sentence_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    var prose_col = kui_ui::div(ui)
        .id_u64(key(base, "prose-col"))
        .mt(12.0)
        .w_full()
        .flex_col()
        .gap(12.0);
    var pos: i64 = 0;
    while pos < segments.len {
        let p_start = pos;
        pos += 1;
        while pos < segments.len && !segments[pos].paragraph {
            pos += 1;
        }
        prose_col = prose_col.child(render_paragraph(
            ui, base, segments, sources, p_start, pos,
            hovered_marker_seg, hovered_source, open_source_id,
            active_spot, any_spot, hl_sentence_bg, p,
        ));
    }
    prose_col
}

fn render_pill_row(
    ui: kui_ui::Ui&,
    base: u64,
    sources: const CitedSource[:],
    open_source_id: const u8[:],
    active_spot: const u8[:],
    any_spot: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var pill_row = kui_ui::div(ui)
        .mt(16.0)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(6.0);
    var idx: i64 = 0;
    while idx < sources.len {
        let src = sources[idx];
        let num = idx + 1;
        let is_open = open_source_id.len > 0 && open_source_id == src.id;
        let is_spotlit = active_spot.len > 0 && active_spot == src.id;
        let is_dim = any_spot && !is_spotlit && !is_open;

        let pill_rest_bg = if is_open || is_spotlit {
            if p.dark { kui_ui::rgb(0x27272b) } else { kui_ui::rgb(0xf4f4f6) }
        } else {
            p.subtle
        };
        let rest_bdr = if is_open { p.line_strong } else { p.line };

        var site_lbl = kui_ui::text_el(ui, src.site)
            .text_size(12.0)
            .text_color(if is_spotlit || is_open { p.strong } else { p.text })
            .whitespace_nowrap();
        if is_spotlit || is_open {
            site_lbl = site_lbl.font_semibold();
        } else {
            site_lbl = site_lbl.font_medium();
        }

        let pill_inner = kui_ui::div(ui)
            .px_pad(8.0)
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(render_source_glyph(ui, idx, src, 15.0, p))
            .child(site_lbl)
            .child(
                kui_ui::text_el(ui, str(num))
                    .text_size(11.0)
                    .font_medium()
                    .text_color(if is_spotlit || is_open { p.blue } else { p.muted })
                    .whitespace_nowrap(),
            );

        let peid = source_pill_eid(base, idx);
        let aria = str("Source ", num, ": ", src.site, " — ", src.title);
        let btn = cite_tactile(
            ui, peid, aria, 28.0, 7.0,
            pill_rest_bg, p.hover,
            rest_bdr, p.blue.opacity(0.45),
            is_spotlit, pill_inner, p,
        ).expanded(is_open);

        var wrap = kui_ui::div(ui).flex_none().child(btn);
        if is_dim { wrap = wrap.opacity(0.55); }
        pill_row = pill_row.child(wrap);
        idx += 1;
    }
    pill_row
}

fn render_quote_words(
    wrap_in: kui_ui::El,
    ui: kui_ui::Ui&,
    span_txt: const u8[:],
    highlighted: bool,
    mark_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    var wrap = wrap_in;
    var pos: i64 = 0;
    while pos < span_txt.len {
        while pos < span_txt.len && is_ascii_ws(span_txt[pos]) { pos += 1; }
        if pos >= span_txt.len { break; }
        let ws = pos;
        while pos < span_txt.len && !is_ascii_ws(span_txt[pos]) { pos += 1; }
        var t_el = kui_ui::text_el(ui, span_txt[ws..pos])
            .text_size(12.5)
            .line_height(20.0)
            .text_color(if highlighted { p.strong } else { p.text })
            .whitespace_nowrap();
        if highlighted { t_el = t_el.font_medium(); }
        var w_box = kui_ui::div(ui).flex_none().pr(3.5).child(t_el);
        if highlighted {
            w_box = w_box.pl(2.5).ml(-2.5).rounded(3.0).bg(mark_bg);
        }
        wrap = wrap.child(w_box);
    }
    wrap
}

fn render_quote_runs_block(
    ui: kui_ui::Ui&,
    quote: const u8[:],
    runs: const QuoteRun[:],
    mark_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    var quote_wrap = kui_ui::div(ui)
        .w_full()
        .pl(12.0)
        .border_color(if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.16) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.14) })
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap_y(2.5);
    quote_wrap = border_l_2(quote_wrap);

    var ri: i64 = 0;
    while ri < runs.len {
        let run = runs[ri];
        let slice_txt: const u8[:] = if run.end_pos > run.start && run.end_pos <= quote.len {
            quote[run.start..run.end_pos]
        } else {
            run.text
        };
        quote_wrap = render_quote_words(quote_wrap, ui, slice_txt, run.highlighted, mark_bg, p);
        ri += 1;
    }
    quote_wrap
}

fn render_copy_icon_slot(
    ui: kui_ui::Ui&,
    chk_eid: u64,
    copied: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var slot = kui_ui::div(ui)
        .relative()
        .size(13.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center();
    if !copied {
        slot = slot.child(kui::pro_icon(ui, kui::ProIcon.Copy, 13.0, p.muted));
    }
    var chk_wrap = kui_ui::div(ui).child(kui::pro_check_draw(ui, chk_eid, copied, 13.0, false, p.green));
    if !copied {
        chk_wrap = chk_wrap.absolute().inset_0().opacity(0.0);
    }
    slot.child(chk_wrap)
}

fn render_hover_popover(
    ui: kui_ui::Ui&,
    base: u64,
    src_idx: i64,
    src: const CitedSource&,
    pop_amt: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let dom = domain_hint(src);
    let pop_card = kui_ui::div(ui)
        .w_full()
        .mt(10.0)
        .p(10.0)
        .rounded(8.0)
        .bg(if p.dark { kui_ui::rgb(0x222226) } else { kui_ui::rgb(0xffffff) })
        .border_1()
        .border_color(p.line_strong)
        .shadow_md()
        .flex_col()
        .gap(4.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(render_source_glyph(ui, src_idx, src, 15.0, p))
                .child(
                    kui_ui::text_el(ui, src.site)
                        .text_size(11.5)
                        .font_semibold()
                        .text_color(p.strong)
                        .whitespace_nowrap(),
                )
                .child(
                    kui_ui::div(ui)
                        .px_pad(4.5)
                        .rounded(4.0)
                        .bg(p.accent_soft)
                        .flex_none()
                        .child(
                            kui_ui::text_el(ui, str("[", src_idx + 1, "]"))
                                .text_size(10.0)
                                .font_semibold()
                                .text_color(p.blue)
                                .whitespace_nowrap(),
                        ),
                )
                .child(
                    kui_ui::text_el(ui, dom)
                        .flex_1()
                        .min_w_0()
                        .truncate()
                        .text_size(11.0)
                        .text_color(p.muted),
                ),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .max_h(35.0)
                .overflow_hidden()
                .child(
                    kui_ui::text_el(ui, src.quote)
                        .text_size(12.0)
                        .line_height(17.5)
                        .text_color(p.text),
                ),
        );

    kui_ui::div(ui)
        .id_u64(key(base, "hover-cite-pop-box"))
        .relative()
        .w_full()
        .top(5.0 * (1.0 - pop_amt))
        .opacity(pop_amt)
        .child(pop_card)
}

fn render_quote_card(
    ui: kui_ui::Ui&,
    base: u64,
    idx: i64,
    src: const CitedSource&,
    segments: const CitedSegment[:],
    just_copied_this: bool,
    mark_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let num = idx + 1;
    let dom = domain_hint(src);
    let runs = compute_quote_runs_for_source(src, segments);
    let quote_wrap = render_quote_runs_block(ui, src.quote, runs, mark_bg, p);

    let open_txt = kui::tr(ui, "Open source", "打开原文");
    let copy_txt = if just_copied_this {
        kui::tr(ui, "Quote copied", "已复制引文")
    } else {
        kui::tr(ui, "Copy quote", "复制引文")
    };

    var meta_left = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .flex_row()
        .items_center()
        .gap(7.0)
        .child(render_source_glyph(ui, idx, src, 16.0, p))
        .child(
            kui_ui::text_el(ui, dom)
                .text_size(12.0)
                .font_medium()
                .text_color(p.ink)
                .whitespace_nowrap(),
        );
    if src.has_date && src.date.len > 0 {
        meta_left = meta_left.child(
            kui_ui::text_el(ui, src.date)
                .text_size(11.5)
                .text_color(p.muted)
                .whitespace_nowrap(),
        );
    }

    let close_btn = kui_ui::div(ui)
        .id_u64(close_quote_eid(base, idx))
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Close quote preview", "关闭引文预览"))
        .tab_index(0)
        .size(20.0)
        .rounded(5.0)
        .hover_bg(p.hover)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui::pro_icon(ui, kui::ProIcon.Close, 12.0, p.muted));

    let open_btn_inner = kui_ui::div(ui)
        .px_pad(10.0)
        .flex_row()
        .items_center()
        .gap(5.0)
        .child(kui::pro_icon(ui, kui::ProIcon.ExternalArrow, 12.5, p.muted))
        .child(
            kui_ui::text_el(ui, open_txt)
                .text_size(12.0)
                .font_medium()
                .text_color(p.strong)
                .whitespace_nowrap(),
        );

    let copy_btn_inner = kui_ui::div(ui)
        .px_pad(9.0)
        .flex_row()
        .items_center()
        .gap(5.0)
        .child(render_copy_icon_slot(ui, copy_quote_chk_eid(base, idx), just_copied_this, p))
        .child(kui::pro_swap_label(
            ui,
            copy_quote_lbl_eid(base, idx),
            copy_txt,
            12.0,
            if just_copied_this { p.green_ink } else { p.text },
            true,
        ));

    let open_btn = cite_tactile(
        ui, open_src_eid(base, idx), open_txt, 27.0, 6.0,
        p.card, p.hover,
        p.line_strong, p.line_strong,
        false, open_btn_inner, p,
    );
    let copy_btn = cite_tactile(
        ui, copy_quote_eid(base, idx), copy_txt, 27.0, 6.0,
        if just_copied_this { p.green_soft } else { kgpui::transparent_black() },
        p.hover,
        kgpui::transparent_black(),
        if just_copied_this { p.green.opacity(0.35) } else { kgpui::transparent_black() },
        just_copied_this, copy_btn_inner, p,
    );

    let card_inner = kui_ui::div(ui)
        .w_full()
        .p(14.0)
        .rounded(10.0)
        .bg(p.subtle)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(meta_left)
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .child(
                            kui_ui::div(ui)
                                .min_w(18.0)
                                .h(18.0)
                                .px_pad(5.0)
                                .rounded(4.5)
                                .bg(if p.dark { kui_ui::rgb(0x27272b) } else { kui_ui::rgb(0xededf0) })
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .child(
                                    kui_ui::text_el(ui, str(num))
                                        .text_size(10.5)
                                        .font_semibold()
                                        .text_color(p.text)
                                        .whitespace_nowrap(),
                                ),
                        )
                        .child(close_btn),
                ),
        )
        .child(
            kui_ui::text_el(ui, src.title)
                .text_size(13.0)
                .font_semibold()
                .text_color(p.strong),
        )
        .child(quote_wrap)
        .child(
            kui_ui::div(ui)
                .pt(2.0)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(open_btn)
                .child(copy_btn),
        );

    let vtx_key = (kui_ui::eid_hash(src.id)) as i64;
    kui_ui::div(ui)
        .w_full()
        .pt(8.0)
        .child(kui::pro_view_transition(ui, key(base, "quote-src-vtx"), vtx_key, card_inner))
}

fn render_loading_state(ui: kui_ui::Ui&, base: u64, phase: f32, avail_w: f32, p: kui::ProPalette) -> kui_ui::El {
    let inner_w = max(120.0, min(500.0, avail_w - 72.0));
    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Answer with sources", "带来源引用的回答"))
        .w_full()
        .flex_row()
        .justify_center()
        .p(16.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .max_w(540.0)
                .p(20.0)
                .rounded(10.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .flex_col()
                .gap(10.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, min(180.0, inner_w), 16.0, 4.0, phase + 0.25))
                .child(kui::pro_skeleton_bar_shimmer(ui, min(480.0, inner_w), 15.0, 4.0, phase + 0.45))
                .child(kui::pro_skeleton_bar_shimmer(ui, min(440.0, inner_w), 15.0, 4.0, phase + 0.65))
                .child(kui::pro_skeleton_bar_shimmer(ui, min(360.0, inner_w), 36.0, 7.0, phase + 0.85)),
        )
}

fn render_empty_state(ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El {
    let cta_lbl = kui::tr(ui, "Load sample answer", "加载示例回答");
    let cta_inner = kui_ui::div(ui)
        .px_pad(9.0)
        .flex_row()
        .items_center()
        .justify_center()
        .child(
            kui_ui::text_el(ui, cta_lbl)
                .text_size(12.5)
                .font_medium()
                .text_color(p.ink)
                .whitespace_nowrap(),
        );
    let cta_btn = cite_tactile(
        ui, key(base, "restore-cited"), cta_lbl, 28.0, 7.0,
        p.card, p.chip_hover,
        p.line_strong, p.line_strong,
        false, cta_inner, p,
    );

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Answer with sources", "带来源引用的回答"))
        .w_full()
        .flex_row()
        .justify_center()
        .p(16.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .max_w(540.0)
                .rounded(10.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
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
                        .child(kui::pro_icon(ui, kui::ProIcon.PageDoc, 18.0, p.muted)),
                )
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "No cited claims to inspect", "暂无可核验的引用回答"))
                        .text_size(14.0)
                        .font_medium()
                        .text_color(p.ink),
                )
                .child(
                    kui_ui::text_el(
                        ui,
                        kui::tr(
                            ui,
                            "Pass retrieved sources and cited sentence segments to wire two-way highlights.",
                            "传入检索到的来源与分句片段即可启用双向句子高亮与原文展开。",
                        ),
                    )
                    .max_w(320.0)
                    .text_size(13.0)
                    .line_height(19.0)
                    .text_color(p.muted)
                    .text_center(),
                )
                .child(kui_ui::div(ui).pt(4.0).child(cta_btn)),
        )
}

// --- Main Component Renderer ---

fn render(s: CitedAnswer&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(s.id_str);
    let now = kui_ui::now_secs();
    let rm = kui::disabled_motion() || ui.reduced_motion;

    // 1. Update interactions, clicks, hovers, keyboard navigation.
    s.update(ui, base);

    // 2. Container-measured responsive width (Rust breakpoint `< 420.0`).
    let measured = ui.bounds_of(base).size.width;
    let vp_changed = abs(ui.viewport_w - s.last_vp_w) > 0.5;
    s.last_vp_w = ui.viewport_w;
    if measured <= 10.0 { ui.request_animation_frame(); }
    let width = if measured > 10.0 && !vp_changed { measured } else { max(1.0, ui.viewport_w) };
    s.measured_width = width;
    let compact = width < 420.0;

    // 3. Keep 2.0s copy-feedback clocks alive until reset (Rust `< 2.2s` window).
    if s.copied_quote_at >= 0.0 && (now - s.copied_quote_at) < 2.2 && !rm {
        ui.request_animation_frame();
    }
    if s.copied_all_at >= 0.0 && (now - s.copied_all_at) < 2.2 && !rm {
        ui.request_animation_frame();
    }

    // 4. Loading & empty states.
    if s.loading {
        let skel_phase: f32 = if !rm {
            ui.request_animation_frame();
            let elapsed = max(0.0, (now - s.anim_start) as f32);
            let cyc = elapsed * 0.9;
            cyc - (floor(cyc as f64) as f32)
        } else {
            0.0
        };
        return render_loading_state(ui, base, skel_phase, width, p);
    }
    if s.empty {
        return render_empty_state(ui, base, p);
    }

    // 5. Header row: stacked overlapping source glyphs + real `N sources · M pages read`.
    let glyph_stack = render_glyph_stack(ui, s.sources, p);
    let header_meta: u8[>..] = if s.has_pages_read {
        str(
            s.sources.len, " ", kui::tr(ui, "sources", "个来源"),
            " · ", s.pages_read, " ", kui::tr(ui, "pages read", "页已读"),
        )
    } else {
        str(s.sources.len, " ", kui::tr(ui, "sources", "个来源"))
    };
    let head_row = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(glyph_stack)
        .child(kui_ui::text_el(ui, header_meta).text_size(12.0).text_color(p.muted).whitespace_nowrap());

    // 6. Two-way spotlight state & dynamic paragraphs with interactive prose.
    let any_spot = s.hovered_marker_src.len > 0 || s.hovered_source.len > 0;
    let active_spot: const u8[:] = if s.hovered_source.len > 0 { s.hovered_source } else { s.hovered_marker_src };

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

    let prose_col = render_prose_col(
        ui, base, s.segments, s.sources,
        s.hovered_marker_seg, s.hovered_source, s.open_source_id,
        active_spot, any_spot, hl_sentence_bg, p,
    );

    // 7. Animated hover citation preview popover (`pro_popover_presence` preserving `last_hovered_marker`).
    let hover_pop_open = s.hovered_marker_src.len > 0
        && !(s.open_source_id.len > 0 && s.open_source_id == s.hovered_marker_src);
    if hover_pop_open {
        s.last_hovered_marker = s.hovered_marker_src;
    }
    let shown_pop_cid: const u8[:] = if hover_pop_open { s.hovered_marker_src } else { s.last_hovered_marker };
    let pop_src_idx = find_source_index(s.sources, shown_pop_cid);
    let pop_amt = kui::pro_phase(ui, key(base, "hover-cite-pop"), hover_pop_open, 0.20, 0.15);
    let show_hover_pop = (hover_pop_open || pop_amt > 0.005) && pop_src_idx >= 0;

    // 8. Source selector pill bar + unfolding quote card (`pro_fold` 165px + `pro_view_transition`).
    let pill_row = render_pill_row(ui, base, s.sources, s.open_source_id, active_spot, any_spot, p);

    let open_idx = find_source_index(s.sources, s.open_source_id);
    let quote_card_open = open_idx >= 0;
    if quote_card_open { s.last_open_idx = open_idx; }
    let fold_amt = kui::pro_phase(ui, key(base, "quote-fold-phase"), quote_card_open, 0.24, 0.24);
    let show_quote_fold = (quote_card_open || fold_amt > 0.002) && s.sources.len > 0;

    let any_just_copied = s.copied_quote_id.len > 0 && s.copied_quote_at >= 0.0 && (now - s.copied_quote_at) < 2.0;
    let all_just_copied = s.copied_all_at >= 0.0 && (now - s.copied_all_at) < 2.0;

    var sources_list = kui_ui::div(ui).w_full().flex_col().child(pill_row);
    if show_quote_fold {
        let display_idx = if quote_card_open {
            open_idx
        } else if s.last_open_idx >= 0 && s.last_open_idx < s.sources.len {
            s.last_open_idx
        } else {
            0
        };
        let disp_src = s.sources[display_idx];
        let just_copied_this = any_just_copied && s.copied_quote_id == disp_src.id;
        let q_body = render_quote_card(ui, base, display_idx, disp_src, s.segments, just_copied_this, mark_bg, p);
        sources_list = sources_list.child(kui::pro_fold(ui, key(base, "quote-fold-active"), fold_amt, 165.0, q_body));
    }

    // 9. Dynamic Footer Tray with real backed sentence counts & `pro_view_transition`.
    let backed_n, total_n = s.backed_sentence_counts();
    let spot_idx = find_source_index(s.sources, active_spot);

    var tray_key: u8[..64] = [];
    var tray_caption: u8[>..] = [];
    var tray_ok = false;

    if any_just_copied || all_just_copied {
        tray_ok = true;
        tray_key.append("copied");
        if all_just_copied {
            tray_caption.append(kui::tr(ui, "Copied answer & citations", "已复制全文与引用"));
        } else {
            tray_caption.append(kui::tr(ui, "Quote copied to clipboard", "引文已复制到剪贴板"));
        }
    } else if spot_idx >= 0 {
        let spot_src = s.sources[spot_idx];
        let cnt = count_segments_citing(s.segments, spot_src.id);
        tray_key.append("spot-");
        let clip_id = utf8_clip(spot_src.id, 56);
        if clip_id > 0 { tray_key.append(spot_src.id[0..clip_id]); }
        tray_caption = str("[", spot_idx + 1, "] ", spot_src.site, " · ", cnt, " ", kui::tr(ui, "sentences cited", "处句子引用"));
    } else if open_idx >= 0 {
        let open_src = s.sources[open_idx];
        tray_key.append("open-");
        let clip_id = utf8_clip(open_src.id, 56);
        if clip_id > 0 { tray_key.append(open_src.id[0..clip_id]); }
        tray_caption = str(kui::tr(ui, "Quote from", "引自"), " ", open_src.site);
    } else {
        tray_key.append("rest");
        tray_caption = str(backed_n, " ", kui::tr(ui, "of", "/"), " ", total_n, " ", kui::tr(ui, "sentences backed by a source", "句回答有来源支撑"));
    }

    var tray_lbl_el = kui_ui::text_el(ui, tray_caption)
        .truncate()
        .text_size(12.0)
        .text_color(if tray_ok { p.green_ink } else { p.muted });
    if tray_ok { tray_lbl_el = tray_lbl_el.font_medium(); }

    let copy_all_lbl = if all_just_copied {
        kui::tr(ui, "Copied", "已复制")
    } else {
        kui::tr(ui, "Copy", "复制")
    };
    let copy_all_inner = kui_ui::div(ui)
        .px_pad(8.0)
        .flex_row()
        .items_center()
        .gap(5.0)
        .child(render_copy_icon_slot(ui, key(base, "tray-copy-chk"), all_just_copied, p))
        .child(kui::pro_swap_label(
            ui,
            key(base, "tray-copy-lbl"),
            copy_all_lbl,
            12.0,
            if all_just_copied { p.green_ink } else { p.text },
            true,
        ));
    let copy_all_btn = cite_tactile(
        ui, key(base, "tray-copy-btn"), kui::tr(ui, "Copy answer", "复制全文"), 28.0, 6.0,
        if all_just_copied { p.green_soft } else { kgpui::transparent_black() },
        p.hover,
        kgpui::transparent_black(),
        if all_just_copied { p.green.opacity(0.35) } else { kgpui::transparent_black() },
        all_just_copied, copy_all_inner, p,
    );

    var tray_right = kui_ui::div(ui)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(copy_all_btn);

    if s.action_label.len > 0 {
        let disp_act: const u8[:] = if s.action_label == "Follow up" {
            kui::tr(ui, "Follow up", "继续追问")
        } else {
            s.action_label
        };
        let arr_t = kui::pro_snappy(ui, key(base, "tray-act-arr"), s.hovered_action);
        let arr_col = kui::pro_mix_color(p.muted, p.strong, arr_t);
        let arr_el = kui_ui::div(ui)
            .relative()
            .left(2.0 * arr_t)
            .flex_none()
            .child(kui::pro_icon(ui, kui::ProIcon.ArrowRight, 13.0, arr_col));
        let act_inner = kui_ui::div(ui)
            .px_pad(10.0)
            .flex_row()
            .items_center()
            .gap(5.0)
            .child(
                kui_ui::text_el(ui, disp_act)
                    .text_size(12.5)
                    .font_medium()
                    .text_color(p.strong)
                    .whitespace_nowrap(),
            )
            .child(arr_el);
        tray_right = tray_right.child(cite_tactile(
            ui, key(base, "tray-action"), disp_act, 28.0, 6.0,
            p.card, p.hover,
            p.line_strong, p.line_strong,
            false, act_inner, p,
        ));
    }

    let footer_tray = kui_ui::div(ui)
        .w_full()
        .h(44.0)
        .px_pad(if compact { 14.0 } else { 20.0 })
        .border_t_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .child(kui::pro_view_transition(ui, key(base, "tray-vtx"), (kui_ui::eid_hash(tray_key)) as i64, tray_lbl_el)),
        )
        .child(tray_right);

    // 10. Assemble Card & Root with Floating Timed Toast.
    var card_body = kui_ui::div(ui)
        .w_full()
        .p(if compact { 15.0 } else { 20.0 })
        .pb(16.0)
        .flex_col()
        .child(head_row)
        .child(prose_col);
    if show_hover_pop {
        card_body = card_body.child(render_hover_popover(ui, base, pop_src_idx, s.sources[pop_src_idx], pop_amt, p));
    }
    card_body = card_body.child(sources_list);

    let card = kui_ui::div(ui)
        .id_u64(key(base, "card"))
        .w_full()
        .max_w(540.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .shadow_md()
        .flex_col()
        .child(card_body)
        .child(footer_tray);

    var root = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Answer with sources", "带来源引用的回答"))
        .relative()
        .w_full()
        .min_w_0()
        .p(if compact { 12.0 } else { 20.0 })
        .flex_col()
        .items_center()
        .child(card);

    if s.toast_msg.len > 0 {
        root = root.child(
            kui::pro_timed_toast(ui, key(base, "toast"), s.toast_timer, s.toast_msg)
                .overlay()
                .z_index(28),
        );
    }

    root
}

// --- Session-Isolated Preview Demo (Preserved `mod.k` Export Signature) ---

var previews: CitedAnswer[16] = [CitedAnswer {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if ui.begin_demo("cited_answer:preview") {
        init_cited_answer(s, "cited-answer");
    }
    s.render(ui)
}
