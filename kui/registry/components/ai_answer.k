// Streamed AI answer card with source previews, version switching, and feedback.
// Exact 1:1 pure-K port of KUI registry/src/components/ai_answer.rs.

namespace kui_ai_answer;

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
import primitives.clipboard;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import components.pro_chrome;

let SVG_SPARK_MARK: const u8[:] = "<path d=\"M6.5 2.2c.2 0 .36.14.4.33.53 2.6 1.4 3.48 4 4.02a.4.4 0 0 1 0 .79c-2.6.53-3.47 1.4-4 4a.4.4 0 0 1-.8 0c-.53-2.6-1.4-3.47-4-4a.4.4 0 0 1 0-.79c2.6-.54 3.47-1.42 4-4.02a.4.4 0 0 1 .4-.33Z\" fill=\"currentColor\"></path><path d=\"M12 9.6c.12 0 .22.08.25.2.28 1.3.72 1.75 2.03 2.03a.25.25 0 0 1 0 .49c-1.31.28-1.75.72-2.03 2.03a.25.25 0 0 1-.5 0c-.28-1.31-.72-1.75-2.03-2.03a.25.25 0 0 1 0-.49c1.31-.28 1.75-.73 2.03-2.03.03-.12.13-.2.25-.2Z\" fill=\"currentColor\"></path>";
let SVG_THUMB_UP: const u8[:] = "<path d=\"M7 11V19C7 19.5523 6.55228 20 6 20H4C3.44772 20 3 19.5523 3 19V12C3 11.4477 3.44772 11 4 11H7ZM7 11L10.6 4.7C11.1 3.8 12.3 3.6 13.1 4.2C13.7 4.7 13.9 5.5 13.7 6.3L12.8 10H18.4C19.8 10 20.8 11.3 20.4 12.7L18.9 18.2C18.6 19.3 17.6 20 16.5 20H9C7.9 20 7 19.1 7 18\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
let SVG_THUMB_DOWN: const u8[:] = "<path d=\"M7 13V5C7 4.44772 6.55228 4 6 4H4C3.44772 4 3 4.44772 3 5V12C3 12.5523 3.44772 13 4 13H7ZM7 13L10.6 19.3C11.1 20.2 12.3 20.4 13.1 19.8C13.7 19.3 13.9 18.5 13.7 17.7L12.8 14H18.4C19.8 14 20.8 12.7 20.4 11.3L18.9 5.8C18.6 4.7 17.6 4 16.5 4H9C7.9 4 7 4.9 7 6\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";

let MAX_SOURCES: i64 = 12;
let MAX_VERSIONS: i64 = 8;
let MAX_FOLLOW_UPS: i64 = 8;
let MAX_REASONS: i64 = 8;
let MAX_EVENTS: i64 = 8;
let MAX_CITES_PER_TOKEN: i64 = 8;
let MAX_TOKENS_PER_BLOCK: i64 = 192;
let MAX_BULLETS_PER_BLOCK: i64 = 24;

// --- Public Data Model (1:1 Rust Parity) ---

enum AiAnswerFeedback {
    Up,
    Down,
}

enum AiAnswerPhase {
    Reading,
    Writing,
    Done,
    Stopped,
}

struct AnswerSource {
    name: u8[..64] = [],
    title: u8[..192] = [],
    has_href: bool = false,
    href: u8[..256] = [],
    has_icon: bool = false,
    icon: u8[..48] = [],
    has_snippet: bool = false,
    snippet: u8[..384] = [],
}

enum AiAnswerEvent {
    FollowUp { question: u8[..256] },
    Regenerate { version: i64 },
    SwitchVersion { version: i64 },
    Stop,
    Replay,
    Feedback { value: AiAnswerFeedback, has_reason: bool, reason: u8[..128] },
    Copy { text: u8[..2048] },
    OpenSource { index: i64, source: AnswerSource },
}

enum AnswerBlockKind {
    Paragraph,
    Bullets,
}

struct AnswerToken {
    is_cite: bool = false,
    bold: bool = false,
    text: u8[..96] = [],
    cites: i64[..8] = [],
}

struct AnswerBlock {
    kind: AnswerBlockKind = AnswerBlockKind.Paragraph,
    tokens: AnswerToken[..192] = [],
    item_starts: i64[..24] = [],
    item_lens: i64[..24] = [],
}

struct AnswerText {
    buf: u8[..2048] = [],
}

struct FollowUpItem {
    question: u8[..192] = [],
    reply: u8[..1024] = [],
}

struct ReasonLabel {
    text: u8[..64] = [],
}

struct AiAnswer {
    id_str: u8[..64] = [],
    base_question: u8[..256] = [],
    active_question: u8[..256] = [],
    sources: AnswerSource[..12] = [],
    versions: AnswerText[..8] = [],
    active_version_idx: i64 = 0,
    has_follow_up_override: bool = false,
    follow_up_override: u8[..2048] = [],
    follow_ups: FollowUpItem[..8] = [],
    feedback_reasons: ReasonLabel[..8] = [],
    phase: AiAnswerPhase = AiAnswerPhase.Done,
    animate: bool = true,
    speed: f32 = 38.0,
    framed: bool = true,
    streaming_active: bool = false,
    stream_started: f64 = -1.0,
    has_stopped_tokens: bool = false,
    stopped_tokens: i64 = 0,
    expand_all_sources: bool = false,
    hovered_source: i64 = 0,
    hovered_follow_up: i64 = -1,
    active_cite_chip: i64 = -1,
    active_cite_pinned: bool = false,
    prev_hovered_cite: i64 = -1,
    active_cite_nums: i64[..8] = [],
    last_cite_nums: i64[..8] = [],
    has_copied: bool = false,
    copied_at: f64 = -10.0,
    has_feedback: bool = false,
    feedback: AiAnswerFeedback = AiAnswerFeedback.Up,
    has_picked_reason: bool = false,
    picked_reason: u8[..64] = [],
    last_picked_reason: u8[..64] = [],
    loading: bool = false,
    empty: bool = false,
    measured_width: f32 = 640.0,
    last_vp_w: f32 = 0.0,
    toast_msg: u8[..256] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    events: AiAnswerEvent[..8] = [],
}

type State = AiAnswer;

// --- Safe Bounded Buffer Helpers ---

fn set_u8_48(dst: u8[..48]&, src: const u8[:]) {
    dst.resize(0);
    var i: i64 = 0;
    let lim = min(src.len, 48);
    while i < lim { dst.push(src[i]); i += 1; }
}

fn set_u8_64(dst: u8[..64]&, src: const u8[:]) {
    dst.resize(0);
    var i: i64 = 0;
    let lim = min(src.len, 64);
    while i < lim { dst.push(src[i]); i += 1; }
}

fn set_u8_96(dst: u8[..96]&, src: const u8[:]) {
    dst.resize(0);
    var i: i64 = 0;
    let lim = min(src.len, 96);
    while i < lim { dst.push(src[i]); i += 1; }
}

fn set_u8_128(dst: u8[..128]&, src: const u8[:]) {
    dst.resize(0);
    var i: i64 = 0;
    let lim = min(src.len, 128);
    while i < lim { dst.push(src[i]); i += 1; }
}

fn set_u8_192(dst: u8[..192]&, src: const u8[:]) {
    dst.resize(0);
    var i: i64 = 0;
    let lim = min(src.len, 192);
    while i < lim { dst.push(src[i]); i += 1; }
}

fn set_u8_256(dst: u8[..256]&, src: const u8[:]) {
    dst.resize(0);
    var i: i64 = 0;
    let lim = min(src.len, 256);
    while i < lim { dst.push(src[i]); i += 1; }
}

fn set_u8_384(dst: u8[..384]&, src: const u8[:]) {
    dst.resize(0);
    var i: i64 = 0;
    let lim = min(src.len, 384);
    while i < lim { dst.push(src[i]); i += 1; }
}

fn set_u8_1024(dst: u8[..1024]&, src: const u8[:]) {
    dst.resize(0);
    var i: i64 = 0;
    let lim = min(src.len, 1024);
    while i < lim { dst.push(src[i]); i += 1; }
}

fn set_u8_2048(dst: u8[..2048]&, src: const u8[:]) {
    dst.resize(0);
    var i: i64 = 0;
    let lim = min(src.len, 2048);
    while i < lim { dst.push(src[i]); i += 1; }
}

fn buf64(src: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    set_u8_64(out, src);
    out
}

fn buf128(src: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    set_u8_128(out, src);
    out
}

fn buf256(src: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    set_u8_256(out, src);
    out
}

fn buf2048(src: const u8[:]) -> u8[..2048] {
    var out: u8[..2048] = [];
    set_u8_2048(out, src);
    out
}

fn make_answer_text(src: const u8[:]) -> AnswerText {
    var out = AnswerText {};
    set_u8_2048(out.buf, src);
    out
}

fn make_reason_label(src: const u8[:]) -> ReasonLabel {
    var out = ReasonLabel {};
    set_u8_64(out.text, src);
    out
}

fn is_ascii_ws(b: u8) -> bool {
    b == ' ' || b == '\t' || b == '\r' || b == '\n'
}

fn trim_slice(s: const u8[:]) -> const u8[:] {
    var start: i64 = 0;
    var stop: i64 = s.len;
    while start < stop && is_ascii_ws(s[start]) { start += 1; }
    while stop > start && is_ascii_ws(s[stop - 1]) { stop -= 1; }
    s[start..stop]
}

fn trim_end_dyn(buf: u8[>..]&) {
    while buf.len > 0 && is_ascii_ws(buf[buf.len - 1]) {
        buf.pop();
    }
}

fn hash_bytes_i64(s: const u8[:]) -> i64 {
    var h: u64 = 14695981039346656037;
    var i: i64 = 0;
    while i < s.len {
        h ^= s[i];
        h *= 1099511628211;
        i += 1;
    }
    (h & 0x000FFFFFFFFFFFFF) as i64
}

// --- AnswerSource Builders & Helpers ---

fn answer_source_new(name: const u8[:], title: const u8[:]) -> AnswerSource {
    var src = AnswerSource {};
    set_u8_64(src.name, name);
    set_u8_192(src.title, title);
    src
}

fn new(name: const u8[:], title: const u8[:]) -> AnswerSource {
    answer_source_new(name, title)
}

fn with_href(src: AnswerSource, href: const u8[:]) -> AnswerSource {
    var out = src;
    out.has_href = true;
    set_u8_256(out.href, href);
    out
}

fn with_icon(src: AnswerSource, icon: const u8[:]) -> AnswerSource {
    var out = src;
    out.has_icon = true;
    set_u8_48(out.icon, icon);
    out
}

fn with_snippet(src: AnswerSource, snippet: const u8[:]) -> AnswerSource {
    var out = src;
    out.has_snippet = true;
    set_u8_384(out.snippet, snippet);
    out
}

fn brand_key(src: const AnswerSource&) -> const u8[:] {
    if src.icon.len > 0 { return src.icon; }
    src.name
}

fn source_href_or_title(src: const AnswerSource&) -> const u8[:] {
    if (src.has_href || src.href.len > 0) && src.href.len > 0 { return src.href; }
    src.title
}

// --- Parser & Plain-Text Bibliography Formatter (1:1 Rust Parity) ---

fn parse_citation_bracket(inside: const u8[:], max_source: i64) -> bool, i64[..8] {
    var valid_nums: i64[..8] = [];
    if inside.len == 0 { return false, valid_nums; }
    var pos: i64 = 0;
    var part_count: i64 = 0;
    while pos <= inside.len {
        var comma = pos;
        while comma < inside.len && inside[comma] != ',' { comma += 1; }
        let part = trim_slice(inside[pos..comma]);
        if part.len == 0 { return false, valid_nums; }
        var val: i64 = 0;
        var k: i64 = 0;
        while k < part.len {
            let ch = part[k];
            if ch < '0' || ch > '9' { return false, valid_nums; }
            if val < 1000000000 {
                val = val * 10 + (ch - '0');
            }
            k += 1;
        }
        part_count += 1;
        if val >= 1 && (max_source == 0 || val <= max_source) {
            if valid_nums.len < MAX_CITES_PER_TOKEN {
                valid_nums.push(val);
            }
        }
        if comma >= inside.len { break; }
        pos = comma + 1;
    }
    return part_count > 0, valid_nums;
}

fn find_double_star(s: const u8[:], from: i64) -> i64 {
    var i = from;
    while i + 1 < s.len {
        if s[i] == '*' && s[i + 1] == '*' { return i; }
        i += 1;
    }
    -1
}

fn find_byte_from(s: const u8[:], from: i64, target: u8) -> i64 {
    var i = from;
    while i < s.len {
        if s[i] == target { return i; }
        i += 1;
    }
    -1
}

fn append_words_from_chunk(out: AnswerToken[>..]&, chunk: const u8[:], bold: bool) {
    var i: i64 = 0;
    let n = chunk.len;
    while i < n {
        while i < n && is_ascii_ws(chunk[i]) { i += 1; }
        if i >= n { break; }
        let start = i;
        while i < n && !is_ascii_ws(chunk[i]) { i += 1; }
        var tok = AnswerToken { is_cite: false, bold: bold, .. };
        set_u8_96(tok.text, chunk[start..i]);
        out.push(tok);
    }
}

fn parse_inline_tokens(line: const u8[:], max_source: i64) -> AnswerToken[>..] {
    var out: AnswerToken[>..] = [];
    var bold = false;
    let trimmed = trim_slice(line);
    var pos: i64 = 0;
    let n = trimmed.len;

    while pos < n {
        if pos + 1 < n && trimmed[pos] == '*' && trimmed[pos + 1] == '*' {
            bold = !bold;
            pos += 2;
            continue;
        }
        if trimmed[pos] == '[' {
            let close_idx = find_byte_from(trimmed, pos + 1, ']');
            if close_idx > pos {
                let inside = trimmed[(pos + 1)..close_idx];
                let parsed_ok, valid_nums = parse_citation_bracket(inside, max_source);
                if parsed_ok {
                    if valid_nums.len > 0 {
                        var tok = AnswerToken { is_cite: true, bold: false, .. };
                        var ci: i64 = 0;
                        while ci < valid_nums.len {
                            tok.cites.push(valid_nums[ci]);
                            ci += 1;
                        }
                        out.push(tok);
                    }
                    // Consume citation bracket (even if all numbers were out-of-range) and trim leading spaces.
                    pos = close_idx + 1;
                    while pos < n && is_ascii_ws(trimmed[pos]) { pos += 1; }
                    continue;
                }
            }
        }

        var cut = n;
        let star_pos = find_double_star(trimmed, pos);
        if star_pos >= 0 && star_pos < cut { cut = star_pos; }
        let br_pos = find_byte_from(trimmed, pos + 1, '[');
        if br_pos > pos && br_pos < cut { cut = br_pos; }

        if cut <= pos {
            let _, next_pos = kui_ui::utf8_next(trimmed, pos);
            let step_end = if next_pos > pos { next_pos } else { pos + 1 };
            append_words_from_chunk(out, trimmed[pos..step_end], bold);
            pos = step_end;
        } else {
            append_words_from_chunk(out, trimmed[pos..cut], bold);
            pos = cut;
        }
    }
    out
}

fn push_para_block(blocks: AnswerBlock[>..]&, para_buf: u8[>..]&, max_source: i64) {
    if para_buf.len == 0 { return; }
    let toks = parse_inline_tokens(para_buf, max_source);
    if toks.len > 0 {
        var blk = AnswerBlock { kind: AnswerBlockKind.Paragraph, .. };
        var i: i64 = 0;
        let lim = min(toks.len, MAX_TOKENS_PER_BLOCK);
        while i < lim {
            blk.tokens.push(toks[i]);
            i += 1;
        }
        blocks.push(blk);
    }
    para_buf.resize(0);
}

fn flush_bullet_block(blocks: AnswerBlock[>..]&, bullet_blk: AnswerBlock&, has_bullets: bool&) {
    if !has_bullets { return; }
    if bullet_blk.item_starts.len > 0 {
        blocks.push(bullet_blk);
    }
    bullet_blk = AnswerBlock { kind: AnswerBlockKind.Bullets, .. };
    has_bullets = false;
}

fn strip_bullet_prefix(trimmed: const u8[:]) -> bool, const u8[:] {
    if trimmed.len >= 2 && trimmed[0] == '-' && trimmed[1] == ' ' {
        return true, trimmed[2..trimmed.len];
    }
    // UTF-8 '•' (U+2022 = 0xE2 0x80 0xA2) followed by ' ' (0x20)
    if trimmed.len >= 4 && trimmed[0] == 0xE2 && trimmed[1] == 0x80 && trimmed[2] == 0xA2 && trimmed[3] == ' ' {
        return true, trimmed[4..trimmed.len];
    }
    return false, trimmed;
}

fn parse_answer_blocks(raw: const u8[:], max_source: i64) -> AnswerBlock[>..] {
    var blocks: AnswerBlock[>..] = [];
    var para_buf: u8[>..] = [];
    var bullet_blk = AnswerBlock { kind: AnswerBlockKind.Bullets, .. };
    var has_bullets = false;

    var start: i64 = 0;
    let n = raw.len;
    while start <= n {
        var stop = start;
        while stop < n && raw[stop] != '\n' { stop += 1; }
        let trimmed = trim_slice(raw[start..stop]);
        if trimmed.len == 0 {
            push_para_block(blocks, para_buf, max_source);
            flush_bullet_block(blocks, bullet_blk, has_bullets);
        } else {
            let is_bul, item_str = strip_bullet_prefix(trimmed);
            if is_bul {
                push_para_block(blocks, para_buf, max_source);
                let toks = parse_inline_tokens(item_str, max_source);
                if toks.len > 0 {
                    if bullet_blk.item_starts.len >= MAX_BULLETS_PER_BLOCK || bullet_blk.tokens.len + toks.len > MAX_TOKENS_PER_BLOCK {
                        flush_bullet_block(blocks, bullet_blk, has_bullets);
                    }
                    let item_start = bullet_blk.tokens.len;
                    var ti: i64 = 0;
                    while ti < toks.len && bullet_blk.tokens.len < MAX_TOKENS_PER_BLOCK {
                        bullet_blk.tokens.push(toks[ti]);
                        ti += 1;
                    }
                    let added = bullet_blk.tokens.len - item_start;
                    if added > 0 && bullet_blk.item_starts.len < MAX_BULLETS_PER_BLOCK {
                        bullet_blk.item_starts.push(item_start);
                        bullet_blk.item_lens.push(added);
                        has_bullets = true;
                    }
                }
            } else {
                flush_bullet_block(blocks, bullet_blk, has_bullets);
                if para_buf.len > 0 { para_buf.push(' '); }
                para_buf.append(trimmed);
            }
        }
        if stop >= n { break; }
        start = stop + 1;
    }

    push_para_block(blocks, para_buf, max_source);
    flush_bullet_block(blocks, bullet_blk, has_bullets);
    blocks
}

fn block_bullet_count(blk: const AnswerBlock&) -> i64 {
    blk.item_starts.len
}

fn block_bullet_tokens(blk: const AnswerBlock&, idx: i64) -> const AnswerToken[:] {
    let st = blk.item_starts[idx];
    let ln = blk.item_lens[idx];
    blk.tokens[st..(st + ln)]
}

fn count_block_tokens(blocks: const AnswerBlock[:]) -> i64 {
    var total: i64 = 0;
    var i: i64 = 0;
    while i < blocks.len {
        total += blocks[i].tokens.len;
        i += 1;
    }
    total
}

fn is_punct_only(text: const u8[:]) -> bool {
    if text.len == 0 { return false; }
    var i: i64 = 0;
    while i < text.len {
        let ch = text[i];
        let ok = ch == '.' || ch == ',' || ch == ';' || ch == ':' || ch == '!' || ch == '?' || ch == ')';
        if !ok { return false; }
        i += 1;
    }
    true
}

fn join_plain_tokens(tokens: const AnswerToken[:]) -> u8[>..] {
    var out: u8[>..] = [];
    var i: i64 = 0;
    while i < tokens.len {
        if !tokens[i].is_cite {
            let txt: const u8[:] = tokens[i].text;
            if out.len > 0 && !is_punct_only(txt) {
                out.push(' ');
            }
            out.append(txt);
        }
        i += 1;
    }
    out
}

fn format_plain_answer(raw: const u8[:], sources: const AnswerSource[:]) -> u8[>..] {
    let blocks = parse_answer_blocks(raw, sources.len);
    var out: u8[>..] = [];
    var written_blocks: i64 = 0;
    var bi: i64 = 0;
    while bi < blocks.len {
        let blk .= blocks[bi];
        if blk.kind == AnswerBlockKind.Paragraph {
            let txt = join_plain_tokens(blk.tokens);
            if txt.len > 0 {
                if written_blocks > 0 { out.append("\n\n"); }
                out.append(txt);
                written_blocks += 1;
            }
        } else {
            var b_buf: u8[>..] = [];
            var li: i64 = 0;
            let bcnt = blk.item_starts.len;
            while li < bcnt {
                if li > 0 { b_buf.push('\n'); }
                b_buf.append("- ");
                let itxt = join_plain_tokens(block_bullet_tokens(blk, li));
                b_buf.append(itxt);
                li += 1;
            }
            if b_buf.len > 0 {
                if written_blocks > 0 { out.append("\n\n"); }
                out.append(b_buf);
                written_blocks += 1;
            }
        }
        bi += 1;
    }

    if sources.len > 0 {
        out.append("\n\nSources:\n");
        var si: i64 = 0;
        while si < sources.len {
            let src .= sources[si];
            if (src.has_href || src.href.len > 0) && src.href.len > 0 {
                out.append(str("[", si + 1, "] ", src.name, " — ", src.title, " (", src.href, ")\n"));
            } else {
                out.append(str("[", si + 1, "] ", src.name, " — ", src.title, "\n"));
            }
            si += 1;
        }
    }
    trim_end_dyn(out);
    out
}

// --- Default Grounded Sample Data (1:1 Rust Parity) ---

fn default_sources() -> AnswerSource[..12] {
    var out: AnswerSource[..12] = [];
    out.push(
        answer_source_new("Notion", "Q4 Offsite plan — Lisbon shortlist & €18k budget")
            .with_icon("notion")
            .with_href("https://notion.so/kense/q4-lisbon-offsite")
            .with_snippet("Shortlisted LX Factory Loft (€4,400 for 3 days, 28 seats, fiber) and Alfama River House (€5,100) within the €18k team cap.")
    );
    out.push(
        answer_source_new("Slack", "#team-offsite — October date availability poll")
            .with_icon("slack")
            .with_href("https://slack.com/archives/C04OFFSITE")
            .with_snippet("21 of 22 engineers confirmed October 14–17; morning workshop blocks from 09:30–13:00 got unanimous votes.")
    );
    out.push(
        answer_source_new("Google Drive", "Lisbon venue quotes & catering matrix.xlsx")
            .with_icon("google drive")
            .with_href("https://drive.google.com/file/d/lisbon-quotes")
            .with_snippet("LX Factory includes two breakout rooms, A/V displays, and €38/person daily lunch; Sintra shuttle adds €420 round-trip.")
    );
    out.push(
        answer_source_new("Linear", "OPS-142 — Offsite travel & hotel room block")
            .with_icon("linear")
            .with_href("https://linear.app/kense/issue/OPS-142")
            .with_snippet("24-room group hold at Locke de Santa Joana expires Friday at 17:00 WET; 12-minute tram ride to Alcântara.")
    );
    out.push(
        answer_source_new("GitHub", "kense-handbook/offsite-playbook.md")
            .with_icon("github")
            .with_href("https://github.com/kense-labs/handbook/blob/main/offsite.md")
            .with_snippet("Standard KUI engineering offsites reserve Day 2 afternoon for live ship demos and one half-day coastal walk.")
    );
    out
}

fn default_versions() -> AnswerText[..8] {
    var out: AnswerText[..8] = [];
    out.push(make_answer_text(
        "Book **LX Factory Loft** in Alcântara as the primary workshop hub for **October 14–17** [1,2]. It fits all 22 teammates with dedicated fiber, dual 4K displays, and two quiet breakout rooms while staying **€1,700 under** the venue budget [1,3].\n\n- **Stay:** Confirm the 24-room hold at **Locke de Santa Joana** before Friday 17:00 WET (12 min by tram) [4].\n- **Schedule:** Run architecture sessions **09:30–13:00**, keep Day 2 afternoon for live KUI demos, and book the **Sintra coastal shuttle** (€420) on Thursday [2,3,5]."
    ));
    out.push(make_answer_text(
        "Choose **Alfama River House** if you prioritize walkable dinners and a single private townhouse for **October 14–17** [1,2]. At **€5,100** for three days it runs €700 higher than LX Factory, but bundles terrace catering and keeps every session under one roof [1,3].\n\n- **Trade-off:** One main salon plus a courtyard tent—best for whole-team plenaries rather than parallel tracks [3].\n- **Action:** Lock the **Locke de Santa Joana** room block today and reserve Day 2 afternoon for live ship demos [4,5]."
    ));
    out
}

fn default_follow_ups() -> FollowUpItem[..8] {
    var out: FollowUpItem[..8] = [];
    var f0 = FollowUpItem {};
    set_u8_192(f0.question, "Compare LX Factory Loft vs Alfama River House costs");
    set_u8_1024(f0.reply, "**LX Factory Loft** totals **€6,910** with lunches and the Sintra shuttle (€4,400 venue + €2,090 catering + €420 transit), leaving **€11,090** for flights and rooms [1,3].\n\n- **Alfama River House** comes to **€7,480** all-in with terrace dining, saving transit time but trimming hotel headroom by €570 [1,3,4].");
    out.push(f0);

    var f1 = FollowUpItem {};
    set_u8_192(f1.question, "Who still needs to confirm October 14–17 travel dates?");
    set_u8_1024(f1.reply, "**21 of 22** teammates confirmed **October 14–17** in `#team-offsite`; only one Berlin flight arrival time is waiting on passport renewal [2].\n\n- **Next step:** Confirm the **24-room hold** on OPS-142 before Friday 17:00 WET so late flight tweaks keep the group rate [2,4].");
    out.push(f1);

    var f2 = FollowUpItem {};
    set_u8_192(f2.question, "Draft the agenda for Day 2 ship demos and Sintra retreat");
    set_u8_1024(f2.reply, "Follow the handbook rhythm: **09:30–12:30** deep-work sprints in two breakout rooms, **14:00–16:30** live 8-minute ship demos, then Thursday's **Sintra coastal walk** [3,5].\n\n- **Logistics:** Pre-book the €420 shuttle for 13:30 departure right after lunch at LX Factory [3,5].");
    out.push(f2);
    out
}

fn default_feedback_reasons() -> ReasonLabel[..8] {
    var out: ReasonLabel[..8] = [];
    out.push(make_reason_label("Not accurate"));
    out.push(make_reason_label("Wrong source"));
    out.push(make_reason_label("Too long"));
    out.push(make_reason_label("Out of date"));
    out
}

// --- ElementId Helpers ---

fn id_slice(s: const AiAnswer&) -> const u8[:] {
    if s.id_str.len > 0 { return s.id_str; }
    "ai-answer"
}

fn src_card_eid(base: u64, idx_1based: i64) -> u64 {
    kui_ui::eid_index(kui_ui::eid_child(base, "src-card"), idx_1based)
}

fn cite_chip_key(bi: i64, li: i64, ti: i64) -> i64 {
    bi * 10000 + li * 500 + ti
}

fn cite_chip_eid(base: u64, bi: i64, li: i64, ti: i64) -> u64 {
    kui_ui::eid_index(kui_ui::eid_child(base, "cite-chip"), cite_chip_key(bi, li, ti))
}

fn follow_up_eid(base: u64, fi: i64) -> u64 {
    kui_ui::eid_index(kui_ui::eid_child(base, "follow"), fi)
}

fn reason_eid(base: u64, ri: i64) -> u64 {
    kui_ui::eid_index(kui_ui::eid_child(base, "reason"), ri)
}

// --- AiAnswer Constructors, Builders, Queries & Domain Mutators ---

fn init_answer(s: AiAnswer&, id: const u8[:]) {
    set_u8_64(s.id_str, id);
    let default_q: const u8[:] = "Where should we hold the team offsite in Lisbon?";
    set_u8_256(s.base_question, default_q);
    set_u8_256(s.active_question, default_q);
    s.sources = default_sources();
    s.versions = default_versions();
    s.active_version_idx = 0;
    s.has_follow_up_override = false;
    s.follow_up_override.resize(0);
    s.follow_ups = default_follow_ups();
    s.feedback_reasons = default_feedback_reasons();
    s.phase = AiAnswerPhase.Done;
    s.animate = true;
    s.speed = 38.0;
    s.framed = true;
    s.streaming_active = false;
    s.stream_started = -1.0;
    s.has_stopped_tokens = false;
    s.stopped_tokens = 0;
    s.expand_all_sources = false;
    s.hovered_source = 0;
    s.hovered_follow_up = -1;
    s.active_cite_chip = -1;
    s.active_cite_pinned = false;
    s.prev_hovered_cite = -1;
    s.active_cite_nums.resize(0);
    s.last_cite_nums.resize(0);
    s.has_copied = false;
    s.copied_at = -10.0;
    s.has_feedback = false;
    s.feedback = AiAnswerFeedback.Up;
    s.has_picked_reason = false;
    s.picked_reason.resize(0);
    s.last_picked_reason.resize(0);
    s.loading = false;
    s.empty = false;
    s.measured_width = 640.0;
    s.last_vp_w = 0.0;
    s.toast_msg.resize(0);
    s.toast_timer = kui::ProToastTimer {};
    s.events.resize(0);
}

fn new(id: const u8[:] = "ai-answer") -> AiAnswer {
    var s = AiAnswer {};
    init_answer(s, id);
    s
}

fn with_question(s: AiAnswer, question: const u8[:]) -> AiAnswer {
    var out = s;
    set_u8_256(out.base_question, question);
    set_u8_256(out.active_question, question);
    out
}

fn with_sources(s: AiAnswer, sources: const AnswerSource[:]) -> AiAnswer {
    var out = s;
    out.sources.resize(0);
    var i: i64 = 0;
    let lim = min(sources.len, MAX_SOURCES);
    while i < lim {
        out.sources.push(sources[i]);
        i += 1;
    }
    out
}

fn with_answer(s: AiAnswer, answer: const u8[:]) -> AiAnswer {
    var out = s;
    out.versions.resize(0);
    out.versions.push(make_answer_text(answer));
    out.active_version_idx = 0;
    out.has_follow_up_override = false;
    out.follow_up_override.resize(0);
    out
}

fn with_versions(s: AiAnswer, versions: const (const u8[:])[:]) -> AiAnswer {
    var out = s;
    if versions.len > 0 {
        out.versions.resize(0);
        var i: i64 = 0;
        let lim = min(versions.len, MAX_VERSIONS);
        while i < lim {
            out.versions.push(make_answer_text(versions[i]));
            i += 1;
        }
        out.active_version_idx = 0;
    }
    out
}

fn with_streaming(s: AiAnswer, streaming: bool) -> AiAnswer {
    var out = s;
    if streaming {
        out.phase = AiAnswerPhase.Reading;
        out.streaming_active = true;
        out.stream_started = kui_ui::now_secs();
        out.has_stopped_tokens = false;
        out.stopped_tokens = 0;
    } else {
        out.phase = AiAnswerPhase.Done;
        out.streaming_active = false;
        out.stream_started = -1.0;
    }
    out
}

fn with_animate(s: AiAnswer, animate: bool) -> AiAnswer {
    var out = s;
    out.animate = animate;
    out
}

fn with_speed(s: AiAnswer, words_per_second: f32) -> AiAnswer {
    var out = s;
    out.speed = max(8.0, min(160.0, words_per_second));
    out
}

fn with_follow_ups(s: AiAnswer, questions: const (const u8[:])[:]) -> AiAnswer {
    var out = s;
    out.follow_ups.resize(0);
    let src_n = max(1, out.sources.len);
    var i: i64 = 0;
    let lim = min(questions.len, MAX_FOLLOW_UPS);
    while i < lim {
        var item = FollowUpItem {};
        set_u8_192(item.question, questions[i]);
        let fallback = str("Based on the **", src_n, "** workspace sources, here is the focused breakdown for **", questions[i], "** [1,2].");
        set_u8_1024(item.reply, fallback);
        out.follow_ups.push(item);
        i += 1;
    }
    out
}

fn with_feedback_reasons(s: AiAnswer, reasons: const (const u8[:])[:]) -> AiAnswer {
    var out = s;
    out.feedback_reasons.resize(0);
    var i: i64 = 0;
    let lim = min(reasons.len, MAX_REASONS);
    while i < lim {
        out.feedback_reasons.push(make_reason_label(reasons[i]));
        i += 1;
    }
    out
}

fn with_framed(s: AiAnswer, framed: bool) -> AiAnswer {
    var out = s;
    out.framed = framed;
    out
}

fn with_loading(s: AiAnswer, loading: bool) -> AiAnswer {
    var out = s;
    out.loading = loading;
    out
}

fn with_empty(s: AiAnswer, empty: bool) -> AiAnswer {
    var out = s;
    out.empty = empty;
    out
}

fn is_streaming(s: const AiAnswer&) -> bool {
    s.phase == AiAnswerPhase.Reading || s.phase == AiAnswerPhase.Writing
}

fn active_version(s: const AiAnswer&) -> i64 {
    s.active_version_idx + 1
}

fn version_count(s: const AiAnswer&) -> i64 {
    max(1, s.versions.len)
}

fn current_raw_answer(s: const AiAnswer&) -> const u8[:] {
    if s.has_follow_up_override { return s.follow_up_override; }
    if s.active_version_idx >= 0 && s.active_version_idx < s.versions.len {
        return s.versions[s.active_version_idx].buf;
    }
    ""
}

fn plain_copy_text(s: const AiAnswer&) -> u8[>..] {
    format_plain_answer(s.current_raw_answer(), s.sources)
}

fn events(s: const AiAnswer&) -> const AiAnswerEvent[:] {
    s.events
}

fn emit(s: AiAnswer&, ev: AiAnswerEvent) {
    if s.events.len < MAX_EVENTS {
        s.events.push(ev);
    }
}

fn show_toast(s: AiAnswer&, msg: const u8[:]) {
    set_u8_256(s.toast_msg, msg);
    s.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

fn clear_active_citation(s: AiAnswer&) {
    s.active_cite_chip = -1;
    s.active_cite_pinned = false;
    s.active_cite_nums.resize(0);
}

fn replay_with_motion(s: AiAnswer&, rm: bool) {
    s.has_stopped_tokens = false;
    s.stopped_tokens = 0;
    s.clear_active_citation();
    if !s.animate || rm {
        s.phase = AiAnswerPhase.Done;
        s.streaming_active = false;
        s.stream_started = -1.0;
    } else {
        s.phase = AiAnswerPhase.Reading;
        s.streaming_active = true;
        s.stream_started = kui_ui::now_secs();
    }
    s.emit(AiAnswerEvent.Replay);
}

fn replay(s: AiAnswer&, ui: const kui_ui::Ui&) {
    let rm = kui::disabled_motion() || ui.reduced_motion;
    s.replay_with_motion(rm);
}

fn replay(s: AiAnswer&) {
    s.replay_with_motion(kui::disabled_motion());
}

fn stop(s: AiAnswer&, visible_tokens: i64) {
    if s.is_streaming() {
        s.phase = AiAnswerPhase.Stopped;
        s.streaming_active = false;
        s.stream_started = -1.0;
        s.has_stopped_tokens = true;
        s.stopped_tokens = max(1, visible_tokens);
        s.emit(AiAnswerEvent.Stop);
    }
}

fn regenerate_with_motion(s: AiAnswer&, rm: bool) {
    s.has_follow_up_override = false;
    s.follow_up_override.resize(0);
    set_u8_256(s.active_question, s.base_question);
    if s.versions.len == 0 {
        s.versions.push(make_answer_text(""));
    }
    if s.versions.len < 2 {
        let alt = str(
            s.current_raw_answer(),
            "\n\n- **Updated pass:** Verified against all ",
            max(1, s.sources.len),
            " connected sources [1]."
        );
        s.versions.push(make_answer_text(alt));
    }
    s.active_version_idx = (s.active_version_idx + 1) % s.versions.len;
    s.has_feedback = false;
    s.has_picked_reason = false;
    s.picked_reason.resize(0);
    s.has_stopped_tokens = false;
    s.stopped_tokens = 0;
    s.clear_active_citation();
    if !s.animate || rm {
        s.phase = AiAnswerPhase.Done;
        s.streaming_active = false;
        s.stream_started = -1.0;
    } else {
        s.phase = AiAnswerPhase.Reading;
        s.streaming_active = true;
        s.stream_started = kui_ui::now_secs();
    }
    s.emit(AiAnswerEvent.Regenerate { version: s.active_version_idx + 1 });
}

fn regenerate(s: AiAnswer&, ui: const kui_ui::Ui&) {
    let rm = kui::disabled_motion() || ui.reduced_motion;
    s.regenerate_with_motion(rm);
}

fn regenerate(s: AiAnswer&) {
    s.regenerate_with_motion(kui::disabled_motion());
}

fn switch_version(s: AiAnswer&, idx: i64) {
    if idx >= 0 && idx < s.versions.len && (idx != s.active_version_idx || s.has_follow_up_override) {
        s.has_follow_up_override = false;
        s.follow_up_override.resize(0);
        set_u8_256(s.active_question, s.base_question);
        s.active_version_idx = idx;
        s.phase = AiAnswerPhase.Done;
        s.streaming_active = false;
        s.stream_started = -1.0;
        s.has_stopped_tokens = false;
        s.stopped_tokens = 0;
        s.clear_active_citation();
        s.emit(AiAnswerEvent.SwitchVersion { version: idx + 1 });
    }
}

fn copy_answer(s: AiAnswer&, ui: kui_ui::Ui&) {
    let payload = s.plain_copy_text();
    let _ = kui::clipboard_write(ui, payload);
    s.has_copied = true;
    s.copied_at = kui_ui::now_secs();
    s.show_toast(kui::tr(ui, "Copied answer with sources", "已复制回答与引用来源"));
    s.emit(AiAnswerEvent.Copy { text: buf2048(payload) });
}

fn set_feedback(s: AiAnswer&, value: AiAnswerFeedback) {
    if s.has_feedback && s.feedback == value {
        s.has_feedback = false;
        s.has_picked_reason = false;
        s.picked_reason.resize(0);
    } else {
        s.has_feedback = true;
        s.feedback = value;
        if value == AiAnswerFeedback.Up {
            s.has_picked_reason = false;
            s.picked_reason.resize(0);
        }
        s.emit(AiAnswerEvent.Feedback {
            value: value,
            has_reason: false,
            reason: [],
        });
    }
}

fn pick_feedback_reason(s: AiAnswer&, reason: const u8[:]) {
    s.has_feedback = true;
    s.feedback = AiAnswerFeedback.Down;
    s.has_picked_reason = true;
    set_u8_64(s.picked_reason, reason);
    set_u8_64(s.last_picked_reason, reason);
    s.emit(AiAnswerEvent.Feedback {
        value: AiAnswerFeedback.Down,
        has_reason: true,
        reason: buf128(reason),
    });
}

fn ask_follow_up(s: AiAnswer&, question: const u8[:], reply: const u8[:], rm: bool) {
    set_u8_256(s.active_question, question);
    s.has_follow_up_override = true;
    set_u8_2048(s.follow_up_override, reply);
    s.has_feedback = false;
    s.has_picked_reason = false;
    s.picked_reason.resize(0);
    s.has_stopped_tokens = false;
    s.stopped_tokens = 0;
    s.clear_active_citation();
    if !s.animate || rm {
        s.phase = AiAnswerPhase.Done;
        s.streaming_active = false;
        s.stream_started = -1.0;
    } else {
        s.phase = AiAnswerPhase.Reading;
        s.streaming_active = true;
        s.stream_started = kui_ui::now_secs();
    }
    s.emit(AiAnswerEvent.FollowUp { question: buf256(question) });
}

// --- Motion & Tactile Micro-Control Helpers ---

fn tactile_box(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    radius: f32,
    rest_bg: kgpui::Hsla,
    hover_bg: kgpui::Hsla,
    rest_border: kgpui::Hsla,
    hover_border: kgpui::Hsla,
    selected: bool,
    content: kui_ui::El,
    fill_w: bool = false,
    fill_h: bool = false,
) -> kui_ui::El {
    let p = kui::pro_palette();
    let hov = kui::pro_snappy(ui, kui_ui::eid_child(eid, "t-hov"), ui.is_hovered(eid));
    let down = kui::pro_snappy(ui, kui_ui::eid_child(eid, "t-down"), ui.control_pressed(eid));
    let sel_t = kui::pro_phase(ui, kui_ui::eid_child(eid, "t-sel"), selected, 0.20, 0.20);
    let bg_t = max(hov, sel_t * 0.65);
    let bdr_t = max(hov, sel_t);
    let bg_c = kui::pro_mix_color(rest_bg, hover_bg, bg_t);
    let bdr_c = kui::pro_mix_color(rest_border, hover_border, bdr_t);
    var box = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .selected(selected)
        .tab_index(0)
        .relative()
        .rounded(radius)
        .bg(bg_c)
        .cursor_pointer()
        .focus_ring(p.focus);
    if fill_h { box = box.flex_col(); }
    if bdr_c.a > 0.001 {
        box = box.border_1().border_color(bdr_c);
    }
    var inner = kui_ui::div(ui).relative().top(0.5 * down);
    if fill_w { inner = inner.w_full(); }
    if fill_h { inner = inner.flex_1().flex_col(); }
    box.child(inner.child(content))
}

fn ghost_action_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    label: const u8[:],
    icon: kui::ProIcon,
) -> kui_ui::El {
    let p = kui::pro_palette();
    let hov = kui::pro_snappy(ui, kui_ui::eid_child(eid, "gb-hov"), ui.is_hovered(eid));
    let down = kui::pro_snappy(ui, kui_ui::eid_child(eid, "gb-down"), ui.control_pressed(eid));
    let bg_c = kui::pro_mix_color(kgpui::transparent_black(), p.hover, hov);
    let fg_c = kui::pro_mix_color(p.text, p.ink, hov * 0.85);
    let isz = 13.0 * (1.0 - 0.05 * down);
    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(0)
        .h(28.0)
        .px_pad(9.0)
        .flex_none()
        .rounded(7.0)
        .bg(bg_c)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .child(
            kui_ui::div(ui)
                .relative()
                .top(0.5 * down)
                .flex_row()
                .items_center()
                .justify_center()
                .gap(5.0)
                .child(kui::pro_icon(ui, icon, isz, fg_c))
                .child(kui_ui::text_el(ui, label).text_size(12.5).font_medium().text_color(fg_c).whitespace_nowrap())
        )
}

fn secondary_cta_btn(ui: kui_ui::Ui&, eid: u64, label: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    let hov = kui::pro_snappy(ui, kui_ui::eid_child(eid, "sb-hov"), ui.is_hovered(eid));
    let down = kui::pro_snappy(ui, kui_ui::eid_child(eid, "sb-down"), ui.control_pressed(eid));
    let bg_c = kui::pro_mix_color(p.card, p.chip_hover, hov);
    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(0)
        .h(28.0)
        .px_pad(9.0)
        .flex_none()
        .rounded(7.0)
        .bg(bg_c)
        .border_1()
        .border_color(p.line_strong)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .child(
            kui_ui::div(ui)
                .relative()
                .top(0.5 * down)
                .flex_row()
                .items_center()
                .child(kui_ui::text_el(ui, label).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
        )
}

fn tactile_icon_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    icon: kui::ProIcon,
    side: f32,
) -> kui_ui::El {
    let p = kui::pro_palette();
    let hov = kui::pro_snappy(ui, kui_ui::eid_child(eid, "ib-hov"), ui.is_hovered(eid));
    let down = kui::pro_snappy(ui, kui_ui::eid_child(eid, "ib-down"), ui.control_pressed(eid));
    let bg_c = kui::pro_mix_color(kgpui::transparent_black(), p.hover, hov);
    let fg_c = kui::pro_mix_color(p.muted, p.ink, hov * 0.75);
    let icon_px = min(16.0, max(12.0, round(side * 0.56))) * (1.0 - 0.10 * down);
    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .tab_index(0)
        .size(side)
        .flex_none()
        .rounded(7.0)
        .bg(bg_c)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui::pro_icon(ui, icon, icon_px, fg_c))
}

fn slice_contains_i64(hay: const i64[:], needle: i64) -> bool {
    var i: i64 = 0;
    while i < hay.len {
        if hay[i] == needle { return true; }
        i += 1;
    }
    false
}

fn any_cite_lit(cites: const i64[:], lit_sources: const i64[:]) -> bool {
    var i: i64 = 0;
    while i < cites.len {
        if slice_contains_i64(lit_sources, cites[i]) { return true; }
        i += 1;
    }
    false
}

// --- Loop-Bearing UI Builder Helpers (Dynamic Slices + `while` for libtcc -O2 Safety) ---

fn render_source_card(
    ui: kui_ui::Ui&,
    base_eid: u64,
    idx_1based: i64,
    src: const AnswerSource&,
    lit: bool,
    framed: bool,
) -> kui_ui::El {
    let p = kui::pro_palette();
    let rest_bg = if framed { p.subtle } else { p.card };
    let hover_bg = if p.dark { kui_ui::rgb(0x252529) } else { kui_ui::rgb(0xf4f7fc) };
    let card_eid = src_card_eid(base_eid, idx_1based);
    let aria = str(idx_1based, ": ", src.name, " — ", src.title);

    let content = kui_ui::div(ui)
        .w_full()
        .p(9.0)
        .flex_col()
        .gap(5.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(6.0)
                .min_w_0()
                .child(kui::pro_app_tile(ui, src.brand_key(), 15.0))
                .child(
                    kui_ui::text_el(ui, src.name)
                        .flex_1()
                        .min_w_0()
                        .truncate()
                        .text_size(11.5)
                        .text_color(p.text)
                )
                .child(
                    kui_ui::text_el(ui, str(idx_1based))
                        .flex_none()
                        .text_size(10.5)
                        .font_medium()
                        .text_color(if lit { p.blue } else { p.faint })
                        .whitespace_nowrap()
                )
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .max_h(36.0)
                .overflow_hidden()
                .child(
                    kui_ui::text_el(ui, src.title)
                        .w_full()
                        .text_size(12.5)
                        .line_height(17.5)
                        .font_medium()
                        .text_color(p.strong)
                )
        );

    tactile_box(
        ui,
        card_eid,
        aria,
        8.0,
        rest_bg,
        hover_bg,
        p.line,
        p.blue.opacity(0.45),
        lit,
        content,
        true,
        false,
    )
    .flex_1()
    .min_w_0()
}

fn build_sources_grid(
    ui: kui_ui::Ui&,
    base_eid: u64,
    sources: const AnswerSource[:],
    lit_sources: const i64[:],
    framed: bool,
    compact: bool,
    expand_all: bool,
) -> kui_ui::El {
    let p = kui::pro_palette();
    let max_cards: i64 = if expand_all { sources.len } else if compact { 2 } else { 3 };
    let shown_count = min(sources.len, max_cards);
    let hidden_count = max(0, sources.len - shown_count);

    var overflow_lit = false;
    if hidden_count > 0 {
        var li: i64 = 0;
        while li < lit_sources.len {
            if lit_sources[li] > shown_count {
                overflow_lit = true;
                break;
            }
            li += 1;
        }
    }

    var grid = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(8.0);
    if expand_all {
        let tile_w: f32 = if compact { 160.0 } else { 182.0 };
        var i: i64 = 0;
        while i < sources.len {
            let n = i + 1;
            let lit = slice_contains_i64(lit_sources, n);
            grid = grid.child(
                kui_ui::div(ui)
                    .w(tile_w)
                    .flex_none()
                    .flex_row()
                    .child(render_source_card(ui, base_eid, n, sources[i], lit, framed))
            );
            i += 1;
        }
        return grid;
    }

    var row = kui_ui::div(ui).w_full().flex_row().items_stretch().gap(8.0);
    var i: i64 = 0;
    while i < shown_count {
        let n = i + 1;
        let lit = slice_contains_i64(lit_sources, n);
        row = row.child(render_source_card(ui, base_eid, n, sources[i], lit, framed));
        i += 1;
    }

    if hidden_count > 0 {
        let more_eid = kui_ui::eid_child(base_eid, "src-more-tile");
        let more_body = kui_ui::div(ui)
            .flex_1()
            .p(9.0)
            .flex_col()
            .justify_between()
            .child(
                kui_ui::text_el(ui, str("+", hidden_count))
                    .text_size(13.0)
                    .font_semibold()
                    .text_color(if overflow_lit { p.blue } else { p.strong })
                    .whitespace_nowrap()
            )
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "more", "更多"))
                    .text_size(11.0)
                    .text_color(p.muted)
                    .whitespace_nowrap()
            );
        row = row.child(
            tactile_box(
                ui,
                more_eid,
                str("+", hidden_count, " more sources"),
                8.0,
                if framed { p.subtle } else { p.card },
                p.accent_soft,
                p.line,
                p.blue.opacity(0.45),
                overflow_lit,
                more_body,
                true,
                true,
            )
            .w(58.0)
            .flex_none()
        );
    }

    grid.child(row)
}

fn build_cite_popover(
    ui: kui_ui::Ui&,
    sources: const AnswerSource[:],
    shown_nums: const i64[:],
    amt: f32,
) -> kui_ui::El {
    let p = kui::pro_palette();
    var pop = kui_ui::div(ui)
        .w_full()
        .mb(8.0)
        .p(8.0)
        .rounded(9.0)
        .bg(if p.dark { kui_ui::rgb(0x222226) } else { kui_ui::rgb(0xffffff) })
        .border_1()
        .border_color(p.line_strong)
        .shadow_md()
        .flex_col()
        .gap(6.0);

    var i: i64 = 0;
    while i < shown_nums.len {
        let n = shown_nums[i];
        if n >= 1 && n <= sources.len {
            let src .= sources[n - 1];
            var item = kui_ui::div(ui)
                .w_full()
                .p(6.0)
                .rounded(6.0)
                .bg(p.subtle)
                .flex_col()
                .gap(3.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(kui::pro_app_tile(ui, src.brand_key(), 14.0))
                        .child(
                            kui_ui::text_el(ui, src.name)
                                .text_size(11.5)
                                .font_medium()
                                .text_color(p.text)
                                .whitespace_nowrap()
                        )
                        .child(
                            kui_ui::div(ui)
                                .px_pad(4.0)
                                .rounded(4.0)
                                .bg(p.chip)
                                .child(
                                    kui_ui::text_el(ui, str("[", n, "]"))
                                        .text_size(10.0)
                                        .font_medium()
                                        .text_color(p.blue)
                                        .whitespace_nowrap()
                                )
                        )
                )
                .child(
                    kui_ui::text_el(ui, src.title)
                        .text_size(12.5)
                        .font_medium()
                        .text_color(p.strong)
                );
            if src.snippet.len > 0 {
                item = item.child(
                    kui_ui::text_el(ui, src.snippet)
                        .text_size(11.5)
                        .line_height(16.5)
                        .text_color(p.text)
                );
            }
            pop = pop.child(item);
        }
        i += 1;
    }

    kui_ui::div(ui)
        .relative()
        .w_full()
        .top(5.0 * (1.0 - amt))
        .opacity(amt)
        .child(pop)
}

fn build_token_stream(
    ui: kui_ui::Ui&,
    base_eid: u64,
    sources: const AnswerSource[:],
    tokens: const AnswerToken[:],
    start_offset: i64,
    visible_limit: i64,
    lit_sources: const i64[:],
    active_cite_chip: i64,
    block_idx: i64,
    item_idx: i64,
) -> kui_ui::El, i64 {
    let p = kui::pro_palette();
    var wrap = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap_x(3.5)
        .gap_y(2.0);
    var cursor = start_offset;
    var ti: i64 = 0;

    while ti < tokens.len {
        if cursor >= visible_limit { break; }
        cursor += 1;
        let tok .= tokens[ti];
        if tok.is_cite && tok.cites.len > 0 {
            let ckey = cite_chip_key(block_idx, item_idx, ti);
            let ceid = cite_chip_eid(base_eid, block_idx, item_idx, ti);
            let is_chip_active = active_cite_chip == ckey;
            let is_lit = is_chip_active || any_cite_lit(tok.cites, lit_sources);
            let first_n = tok.cites[0];
            var lead_buf: u8[..64] = [];
            if first_n >= 1 && first_n <= sources.len {
                set_u8_64(lead_buf, sources[first_n - 1].name);
            } else {
                set_u8_64(lead_buf, str(first_n));
            }
            let sfx = if tok.cites.len > 1 {
                str("+", tok.cites.len - 1)
            } else {
                str("[", first_n, "]")
            };
            let aria = str("Citation ", lead_buf, " ", sfx);
            let pill_bg = if is_lit {
                p.accent_soft
            } else if p.dark {
                kui_ui::rgb(0x27272b)
            } else {
                kui_ui::rgb(0xf2f2f4)
            };
            wrap = wrap.child(
                kui_ui::div(ui)
                    .id_u64(ceid)
                    .role(kgpui::Role.Button)
                    .aria_label(aria)
                    .tab_index(0)
                    .h(19.0)
                    .px_pad(6.0)
                    .flex_none()
                    .rounded(5.0)
                    .bg(pill_bg)
                    .hover_bg(p.accent_soft)
                    .border_1()
                    .border_color(if is_lit { p.blue.opacity(0.42) } else { p.line })
                    .cursor_pointer()
                    .focus_ring(p.focus)
                    .flex_row()
                    .items_center()
                    .gap(3.5)
                    .child(
                        kui_ui::text_el(ui, lead_buf)
                            .text_size(11.0)
                            .font_medium()
                            .text_color(if is_lit { p.blue } else { p.text })
                            .whitespace_nowrap()
                    )
                    .child(
                        kui_ui::text_el(ui, sfx)
                            .text_size(10.0)
                            .text_color(if is_lit { p.blue } else { p.muted })
                            .whitespace_nowrap()
                    )
            );
        } else {
            var wt = kui_ui::text_el(ui, tok.text)
                .text_size(13.5)
                .line_height(21.6)
                .text_color(if tok.bold { p.strong } else { p.ink });
            if tok.bold { wt = wt.font_semibold(); }
            wrap = wrap.child(wt);
        }
        ti += 1;
    }

    return wrap, cursor;
}

fn build_answer_blocks(
    ui: kui_ui::Ui&,
    base_eid: u64,
    sources: const AnswerSource[:],
    blocks: const AnswerBlock[:],
    visible_tokens: i64,
    lit_sources: const i64[:],
    active_cite_chip: i64,
    phase: AiAnswerPhase,
    pulse_alpha: f32,
) -> kui_ui::El {
    let p = kui::pro_palette();
    var answer_col = kui_ui::div(ui).w_full().flex_col().gap(8.0);
    var token_cursor: i64 = 0;
    var bi: i64 = 0;

    while bi < blocks.len {
        if token_cursor >= visible_tokens { break; }
        let blk .= blocks[bi];
        if blk.kind == AnswerBlockKind.Paragraph {
            let row_init, next_c = build_token_stream(
                ui,
                base_eid,
                sources,
                blk.tokens,
                token_cursor,
                visible_tokens,
                lit_sources,
                active_cite_chip,
                bi,
                0,
            );
            var row = row_init;
            if phase == AiAnswerPhase.Writing && next_c >= visible_tokens {
                row = row.child(
                    kui_ui::div(ui)
                        .ml(3.0)
                        .size(6.0)
                        .flex_none()
                        .rounded(1.5)
                        .bg(p.blue.opacity(pulse_alpha))
                );
            }
            token_cursor = next_c;
            answer_col = answer_col.child(row);
        } else {
            var list = kui_ui::div(ui).w_full().flex_col().gap(5.0).pl(4.0);
            var li: i64 = 0;
            let bcnt = blk.item_starts.len;
            while li < bcnt {
                if token_cursor >= visible_tokens { break; }
                let row_init, next_c = build_token_stream(
                    ui,
                    base_eid,
                    sources,
                    block_bullet_tokens(blk, li),
                    token_cursor,
                    visible_tokens,
                    lit_sources,
                    active_cite_chip,
                    bi,
                    li,
                );
                var row = row_init;
                if phase == AiAnswerPhase.Writing && next_c >= visible_tokens {
                    row = row.child(
                        kui_ui::div(ui)
                            .ml(3.0)
                            .size(6.0)
                            .flex_none()
                            .rounded(1.5)
                            .bg(p.blue.opacity(pulse_alpha))
                    );
                }
                token_cursor = next_c;
                list = list.child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_start()
                        .gap(8.0)
                        .child(
                            kui_ui::div(ui)
                                .mt(7.0)
                                .size(4.5)
                                .rounded_full()
                                .flex_none()
                                .bg(p.faint)
                        )
                        .child(kui_ui::div(ui).flex_1().min_w_0().child(row))
                );
                li += 1;
            }
            answer_col = answer_col.child(list);
        }
        bi += 1;
    }

    if phase == AiAnswerPhase.Reading {
        answer_col = answer_col.child(
            kui_ui::div(ui)
                .h(20.0)
                .flex_row()
                .items_center()
                .child(kui_ui::div(ui).size(6.0).rounded(1.5).bg(p.blue))
        );
    }

    answer_col
}

fn build_follow_ups(
    ui: kui_ui::Ui&,
    base_eid: u64,
    follow_ups: const FollowUpItem[:],
    hovered_follow_up: i64,
) -> kui_ui::El {
    let p = kui::pro_palette();
    let arr_base = kui_ui::eid_child(base_eid, "follow-arr");
    var col = kui_ui::div(ui)
        .mt(14.0)
        .w_full()
        .flex_col()
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "RELATED", "相关追问"))
                .pb(4.0)
                .text_size(10.5)
                .font_semibold()
                .text_color(p.muted)
        );

    var fi: i64 = 0;
    while fi < follow_ups.len {
        let feid = follow_up_eid(base_eid, fi);
        let is_hov = hovered_follow_up == fi || ui.is_hovered(feid);
        let arr_t = kui::pro_snappy(ui, kui_ui::eid_index(arr_base, fi), is_hov);
        let arr_col = kui::pro_mix_color(p.text, p.strong, arr_t);
        let glide_arrow = kui_ui::div(ui)
            .relative()
            .left(2.0 * arr_t)
            .flex_none()
            .child(kui::pro_icon(ui, kui::ProIcon.ArrowRight, 13.5, arr_col));

        let row_inner = kui_ui::div(ui)
            .w_full()
            .min_h(33.0)
            .py_pad(6.0)
            .px_pad(6.0)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(10.0)
            .child(
                kui_ui::text_el(ui, follow_ups[fi].question)
                    .flex_1()
                    .min_w_0()
                    .text_size(13.0)
                    .text_color(p.ink)
            )
            .child(glide_arrow);

        col = col.child(
            kui_ui::div(ui)
                .w_full()
                .border_t_1()
                .border_color(p.line)
                .pt(2.0)
                .child(
                    tactile_box(
                        ui,
                        feid,
                        follow_ups[fi].question,
                        6.0,
                        kgpui::transparent_black(),
                        p.hover,
                        kgpui::transparent_black(),
                        kgpui::transparent_black(),
                        false,
                        row_inner,
                        true,
                        false,
                    )
                    .w_full()
                )
        );
        fi += 1;
    }

    col
}

fn build_feedback_reasons(
    ui: kui_ui::Ui&,
    base_eid: u64,
    reasons: const ReasonLabel[:],
    has_picked: bool,
    picked_reason: const u8[:],
    framed: bool,
) -> kui_ui::El {
    let p = kui::pro_palette();
    var wrap = kui_ui::div(ui)
        .w_full()
        .px_pad(if framed { 16.0 } else { 0.0 })
        .pb(if framed { 12.0 } else { 4.0 })
        .pt(2.0)
        .flex_row()
        .flex_wrap()
        .gap(6.0);

    var ri: i64 = 0;
    while ri < reasons.len {
        let r: const u8[:] = reasons[ri].text;
        let active = has_picked && picked_reason == r;
        let reid = reason_eid(base_eid, ri);
        let chip_body = kui_ui::div(ui)
            .h(27.0)
            .px_pad(10.0)
            .flex_row()
            .items_center()
            .child(
                kui_ui::text_el(ui, r)
                    .text_size(12.0)
                    .font_medium()
                    .text_color(if active { p.blue } else { p.text })
                    .whitespace_nowrap()
            );
        wrap = wrap.child(
            tactile_box(
                ui,
                reid,
                r,
                6.0,
                if active { p.accent_soft } else { kgpui::transparent_black() },
                p.chip,
                p.line_strong,
                p.blue.opacity(0.45),
                active,
                chip_body,
                false,
                false,
            )
            .flex_none()
        );
        ri += 1;
    }

    wrap
}

// --- Interaction Polling Helpers (Executed Before Dependent UI Render) ---

fn poll_citation_interactions(
    s: AiAnswer&,
    ui: const kui_ui::Ui&,
    base_eid: u64,
    blocks: const AnswerBlock[:],
) {
    var cur_hovered_key: i64 = -1;
    var cur_hovered_nums: i64[..8] = [];
    var clicked_key: i64 = -1;
    var clicked_nums: i64[..8] = [];

    var bi: i64 = 0;
    while bi < blocks.len {
        let blk .= blocks[bi];
        if blk.kind == AnswerBlockKind.Paragraph {
            var ti: i64 = 0;
            while ti < blk.tokens.len {
                let tok .= blk.tokens[ti];
                if tok.is_cite && tok.cites.len > 0 {
                    let ckey = cite_chip_key(bi, 0, ti);
                    let ceid = cite_chip_eid(base_eid, bi, 0, ti);
                    if ui.is_hovered(ceid) {
                        cur_hovered_key = ckey;
                        cur_hovered_nums = tok.cites;
                    }
                    if ui.was_clicked(ceid) {
                        clicked_key = ckey;
                        clicked_nums = tok.cites;
                    }
                }
                ti += 1;
            }
        } else {
            var li: i64 = 0;
            let bcnt = blk.item_starts.len;
            while li < bcnt {
                let item_toks = block_bullet_tokens(blk, li);
                var ti: i64 = 0;
                while ti < item_toks.len {
                    let tok .= item_toks[ti];
                    if tok.is_cite && tok.cites.len > 0 {
                        let ckey = cite_chip_key(bi, li, ti);
                        let ceid = cite_chip_eid(base_eid, bi, li, ti);
                        if ui.is_hovered(ceid) {
                            cur_hovered_key = ckey;
                            cur_hovered_nums = tok.cites;
                        }
                        if ui.was_clicked(ceid) {
                            clicked_key = ckey;
                            clicked_nums = tok.cites;
                        }
                    }
                    ti += 1;
                }
                li += 1;
            }
        }
        bi += 1;
    }

    if ui.key_pressed_named("Escape") && s.active_cite_chip >= 0 {
        s.clear_active_citation();
        s.prev_hovered_cite = cur_hovered_key;
        return;
    }

    if clicked_key >= 0 {
        if s.active_cite_chip == clicked_key {
            s.clear_active_citation();
        } else {
            s.active_cite_chip = clicked_key;
            s.active_cite_nums = clicked_nums;
            s.active_cite_pinned = true;
        }
        s.prev_hovered_cite = cur_hovered_key;
        return;
    }

    if cur_hovered_key != s.prev_hovered_cite {
        if cur_hovered_key >= 0 {
            s.active_cite_chip = cur_hovered_key;
            s.active_cite_nums = cur_hovered_nums;
            s.active_cite_pinned = false;
        } else if !s.active_cite_pinned && s.active_cite_chip == s.prev_hovered_cite {
            s.clear_active_citation();
        }
        s.prev_hovered_cite = cur_hovered_key;
    }
}

fn poll_sources_and_lists(
    s: AiAnswer&,
    ui: const kui_ui::Ui&,
    base_eid: u64,
    rm: bool,
) -> bool {
    var content_switched = false;

    // Feedback reason chips (dynamic)
    var ri: i64 = 0;
    while ri < s.feedback_reasons.len {
        let reid = reason_eid(base_eid, ri);
        if ui.was_clicked(reid) {
            let reason_txt = s.feedback_reasons[ri].text;
            s.pick_feedback_reason(reason_txt);
        }
        ri += 1;
    }

    // Related follow-up rows (dynamic)
    s.hovered_follow_up = -1;
    var fi: i64 = 0;
    while fi < s.follow_ups.len {
        let feid = follow_up_eid(base_eid, fi);
        if ui.is_hovered(feid) { s.hovered_follow_up = fi; }
        if ui.was_clicked(feid) {
            let fq = s.follow_ups[fi].question;
            let fr = s.follow_ups[fi].reply;
            s.ask_follow_up(fq, fr, rm);
            content_switched = true;
        }
        fi += 1;
    }

    // Source cards hover & click (dynamic)
    s.hovered_source = 0;
    var si: i64 = 0;
    while si < s.sources.len {
        let idx_1 = si + 1;
        let seid = src_card_eid(base_eid, idx_1);
        if ui.is_hovered(seid) { s.hovered_source = idx_1; }
        if ui.was_clicked(seid) {
            let src = s.sources[si];
            let dest = source_href_or_title(src);
            s.show_toast(str(src.name, " · ", dest));
            s.emit(AiAnswerEvent.OpenSource { index: idx_1, source: src });
        }
        si += 1;
    }

    content_switched
}

// --- Loading & Empty States (1:1 Rust Parity) ---

fn render_loading_view(ui: kui_ui::Ui&, base_eid: u64) -> kui_ui::El {
    let p = kui::pro_palette();
    let phase: f32 = 0.35;
    kui_ui::div(ui)
        .id_u64(base_eid)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Loading answer", "正在加载回答"))
        .w_full()
        .flex_row()
        .justify_center()
        .p(16.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .max_w(640.0)
                .p(20.0)
                .rounded(10.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .overflow_hidden()
                .flex_col()
                .gap(12.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 320.0, 18.0, 5.0, phase))
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .gap(8.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, 170.0, 66.0, 8.0, phase))
                        .child(kui::pro_skeleton_bar_shimmer(ui, 170.0, 66.0, 8.0, phase))
                        .child(kui::pro_skeleton_bar_shimmer(ui, 170.0, 66.0, 8.0, phase))
                )
                .child(kui::pro_skeleton_bar_shimmer(ui, 520.0, 14.0, 4.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, 460.0, 14.0, 4.0, phase))
        )
}

fn render_empty_view(ui: kui_ui::Ui&, base_eid: u64) -> kui_ui::El {
    let p = kui::pro_palette();
    let gen_eid = kui_ui::eid_child(base_eid, "empty-generate");
    let cta = kui_ui::div(ui)
        .pt(4.0)
        .child(secondary_cta_btn(ui, gen_eid, kui::tr(ui, "Generate sample answer", "生成示例回答")));

    kui_ui::div(ui)
        .id_u64(base_eid)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "No answer generated yet", "尚未生成回答"))
        .w_full()
        .flex_row()
        .justify_center()
        .p(16.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .max_w(640.0)
                .rounded(10.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .overflow_hidden()
                .child(
                    kui::pro_empty_state(
                        ui,
                        kui::ProIcon.Sparkles,
                        kui::tr(ui, "No answer generated yet", "尚未生成回答"),
                        kui::tr(
                            ui,
                            "Ask a grounded question to search connected workspace sources.",
                            "输入问题以检索已连接的工作区知识源并生成带引用的回答。",
                        ),
                    )
                    .border(0.0)
                    .bg(kgpui::transparent_black())
                    .py_pad(48.0)
                    .px_pad(24.0)
                    .child(cta)
                )
        )
}

// --- Footer Builder ---

fn build_footer(
    s: const AiAnswer&,
    ui: kui_ui::Ui&,
    base_eid: u64,
    visible_tokens: i64,
    total_tokens: i64,
    just_copied: bool,
) -> kui_ui::El {
    let p = kui::pro_palette();

    if s.is_streaming() {
        let stop_eid = kui_ui::eid_child(base_eid, "stop-stream-btn");
        let stop_body = kui_ui::div(ui)
            .h(28.0)
            .px_pad(10.0)
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(kui_ui::div(ui).size(8.0).rounded(2.0).bg(p.ink))
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Stop", "停止"))
                    .text_size(12.5)
                    .font_medium()
                    .text_color(p.strong)
                    .whitespace_nowrap()
            );

        var row = kui_ui::div(ui)
            .h(44.0)
            .px_pad(if s.framed { 14.0 } else { 0.0 })
            .flex_row()
            .items_center()
            .justify_between()
            .child(
                tactile_box(
                    ui,
                    stop_eid,
                    kui::tr(ui, "Stop generating", "停止生成"),
                    6.0,
                    p.card,
                    p.hover,
                    p.line_strong,
                    p.line_strong,
                    false,
                    stop_body,
                    false,
                    false,
                )
                .flex_none()
            )
            .child(
                kui_ui::text_el(ui, str(visible_tokens, "/", total_tokens, " tokens"))
                    .text_size(11.5)
                    .text_color(p.muted)
                    .whitespace_nowrap()
            );
        if s.framed { row = row.border_t_1().border_color(p.line); }
        return row;
    }

    let is_up = s.has_feedback && s.feedback == AiAnswerFeedback.Up;
    let is_down = s.has_feedback && s.feedback == AiAnswerFeedback.Down;
    let copy_eid = kui_ui::eid_child(base_eid, "act-copy");
    let regen_eid = kui_ui::eid_child(base_eid, "act-regen");
    let up_eid = kui_ui::eid_child(base_eid, "act-thumb-up");
    let down_eid = kui_ui::eid_child(base_eid, "act-thumb-down");
    let prev_v_eid = kui_ui::eid_child(base_eid, "ver-prev");
    let next_v_eid = kui_ui::eid_child(base_eid, "ver-next");
    let replay_eid = kui_ui::eid_child(base_eid, "act-replay");

    // Copy button with pro_check_draw + pro_swap_label + active green border
    var copy_icon_slot = kui_ui::div(ui)
        .relative()
        .size(15.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center();
    if !just_copied {
        copy_icon_slot = copy_icon_slot.child(kui::pro_icon(ui, kui::ProIcon.Copy, 15.0, p.text));
    }
    var copy_chk = kui_ui::div(ui).child(
        kui::pro_check_draw(ui, kui_ui::eid_child(base_eid, "act-copy-chk"), just_copied, 15.0, false, p.green)
    );
    if !just_copied { copy_chk = copy_chk.absolute().inset_0().opacity(0.0); }
    copy_icon_slot = copy_icon_slot.child(copy_chk);

    var copy_content = kui_ui::div(ui)
        .h(28.0)
        .px_pad(if just_copied { 8.0 } else { 7.0 })
        .flex_row()
        .items_center()
        .gap(5.0)
        .child(copy_icon_slot);
    if just_copied {
        copy_content = copy_content.child(
            kui::pro_swap_label(
                ui,
                kui_ui::eid_child(base_eid, "act-copy-lbl"),
                kui::tr(ui, "Copied", "已复制"),
                12.0,
                p.green_ink,
                true,
            )
        );
    }

    // Thumbs-up / Helpful button with pro_check_draw + pro_swap_label + active green border
    var up_icon_slot = kui_ui::div(ui)
        .relative()
        .size(15.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center();
    if !is_up {
        up_icon_slot = up_icon_slot.child(kui::pro_svg(ui, SVG_THUMB_UP, 15.0, 24.0, p.text));
    }
    var up_chk = kui_ui::div(ui).child(
        kui::pro_check_draw(ui, kui_ui::eid_child(base_eid, "act-up-chk"), is_up, 15.0, false, p.green)
    );
    if !is_up { up_chk = up_chk.absolute().inset_0().opacity(0.0); }
    up_icon_slot = up_icon_slot.child(up_chk);

    var helpful_content = kui_ui::div(ui)
        .h(28.0)
        .px_pad(if is_up { 8.0 } else { 7.0 })
        .flex_row()
        .items_center()
        .gap(5.0)
        .child(up_icon_slot);
    if is_up {
        helpful_content = helpful_content.child(
            kui::pro_swap_label(
                ui,
                kui_ui::eid_child(base_eid, "act-up-lbl"),
                kui::tr(ui, "Helpful", "已赞"),
                12.0,
                p.green_ink,
                true,
            )
        );
    }

    let down_content = kui_ui::div(ui)
        .size(28.0)
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui::pro_svg(ui, SVG_THUMB_DOWN, 15.0, 24.0, if is_down { p.amber_ink } else { p.text }));

    var left_bar = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(
            tactile_box(
                ui,
                copy_eid,
                kui::tr(ui, "Copy answer", "复制回答"),
                6.0,
                if just_copied { p.green_soft } else { kgpui::transparent_black() },
                p.hover,
                kgpui::transparent_black(),
                if just_copied { p.green.opacity(0.35) } else { kgpui::transparent_black() },
                just_copied,
                copy_content,
                false,
                false,
            )
            .flex_none()
        )
        .child(
            tactile_icon_btn(
                ui,
                regen_eid,
                kui::tr(ui, "Regenerate answer", "重新生成回答"),
                kui::ProIcon.Refresh,
                28.0,
            )
        )
        .child(
            tactile_box(
                ui,
                up_eid,
                kui::tr(ui, "Good answer", "回答有帮助"),
                6.0,
                if is_up { p.green_soft } else { kgpui::transparent_black() },
                p.hover,
                kgpui::transparent_black(),
                if is_up { p.green.opacity(0.35) } else { kgpui::transparent_black() },
                is_up,
                helpful_content,
                false,
                false,
            )
            .flex_none()
        )
        .child(
            tactile_box(
                ui,
                down_eid,
                kui::tr(ui, "Poor answer", "回答需改进"),
                6.0,
                if is_down { p.chip } else { kgpui::transparent_black() },
                p.hover,
                kgpui::transparent_black(),
                kgpui::transparent_black(),
                is_down,
                down_content,
                false,
                false,
            )
            .flex_none()
        );

    // Dynamic `1/N` version switcher
    let version_total = s.versions.len;
    if version_total > 1 && !s.has_follow_up_override {
        let ver_str = str(s.active_version_idx + 1, "/", version_total);
        left_bar = left_bar.child(
            kui_ui::div(ui)
                .ml(4.0)
                .h(24.0)
                .px_pad(4.0)
                .flex_none()
                .rounded(6.0)
                .bg(p.chip)
                .flex_row()
                .items_center()
                .gap(2.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(prev_v_eid)
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Previous version", "上一版本"))
                        .tab_index(0)
                        .size(18.0)
                        .rounded(4.0)
                        .hover_bg(p.hover)
                        .cursor_pointer()
                        .focus_ring(p.focus)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.ChevronLeft, 12.0, p.text))
                )
                .child(
                    kui_ui::div(ui)
                        .px_pad(3.0)
                        .child(kui::pro_swap_label(ui, kui_ui::eid_child(base_eid, "ver-lbl"), ver_str, 11.0, p.text, true))
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(next_v_eid)
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Next version", "下一版本"))
                        .tab_index(0)
                        .size(18.0)
                        .rounded(4.0)
                        .hover_bg(p.hover)
                        .cursor_pointer()
                        .focus_ring(p.focus)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 12.0, p.text))
                )
        );
    }

    // Right bar: `Answered in 3.4s` / `Feedback noted: {reason}` (`pro_presence` + `pro_swap_label`) + Replay (`13px` Play)
    let has_note = s.has_picked_reason && s.picked_reason.len > 0;
    let note_amt = kui::pro_phase(ui, kui_ui::eid_child(base_eid, "status-note-pres"), has_note, 0.18, 0.14);
    var right_bar = kui_ui::div(ui).flex_row().items_center().gap(8.0);
    if !has_note {
        right_bar = right_bar.child(
            kui_ui::text_el(ui, kui::tr(ui, "Answered in 3.4s", "用时 3.4s"))
                .text_size(11.5)
                .text_color(p.muted)
                .whitespace_nowrap()
        );
    }
    if (has_note || note_amt > 0.003) && (s.picked_reason.len > 0 || s.last_picked_reason.len > 0) {
        let shown_r: const u8[:] = if has_note { s.picked_reason } else { s.last_picked_reason };
        let note_txt = str(kui::tr(ui, "Feedback noted", "已记录反馈"), ": ", shown_r);
        right_bar = right_bar.child(
            kui_ui::div(ui)
                .opacity(note_amt)
                .child(kui::pro_swap_label(ui, kui_ui::eid_child(base_eid, "status-note-lbl"), note_txt, 11.5, p.muted, false))
        );
    }
    right_bar = right_bar.child(
        ghost_action_btn(ui, replay_eid, kui::tr(ui, "Replay", "重播"), kui::ProIcon.Play)
    );

    var footer = kui_ui::div(ui)
        .min_h(44.0)
        .px_pad(if s.framed { 16.0 } else { 0.0 })
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(left_bar)
        .child(right_bar);
    if s.framed { footer = footer.border_t_1().border_color(p.line); }
    footer
}

// --- Main Render Entry Point ---

fn render(s: AiAnswer&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let now = kui_ui::now_secs();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let base_eid = kui_ui::eid_hash(s.id_slice());

    s.events.resize(0);

    // Measure container width (breakpoint < 480.0 matching Rust).
    let measured = ui.bounds_of(base_eid).size.width;
    let vp_changed = abs(ui.viewport_w - s.last_vp_w) > 0.5;
    s.last_vp_w = ui.viewport_w;
    if measured <= 10.0 {
        ui.request_animation_frame();
    }
    let width = if measured > 10.0 && !vp_changed { measured } else { ui.viewport_w };
    s.measured_width = width;
    let compact = width < 480.0;

    if s.loading {
        return render_loading_view(ui, base_eid);
    }

    if s.empty {
        if ui.was_clicked(kui_ui::eid_child(base_eid, "empty-generate")) {
            s.empty = false;
            s.replay(ui);
        } else {
            return render_empty_view(ui, base_eid);
        }
    }

    // 1. Handle interactions BEFORE rendering dependent UI.
    let more_eid = kui_ui::eid_child(base_eid, "src-more-tile");
    let back_eid = kui_ui::eid_child(base_eid, "back-main-q");
    let stop_eid = kui_ui::eid_child(base_eid, "stop-stream-btn");
    let copy_eid = kui_ui::eid_child(base_eid, "act-copy");
    let regen_eid = kui_ui::eid_child(base_eid, "act-regen");
    let up_eid = kui_ui::eid_child(base_eid, "act-thumb-up");
    let down_eid = kui_ui::eid_child(base_eid, "act-thumb-down");
    let prev_v_eid = kui_ui::eid_child(base_eid, "ver-prev");
    let next_v_eid = kui_ui::eid_child(base_eid, "ver-next");
    let replay_eid = kui_ui::eid_child(base_eid, "act-replay");

    var content_switched = false;
    if ui.was_clicked(more_eid) {
        s.expand_all_sources = true;
    }
    if ui.was_clicked(back_eid) {
        s.switch_version(s.active_version_idx);
        content_switched = true;
    }
    if ui.was_clicked(replay_eid) {
        s.replay(ui);
        content_switched = true;
    }
    if ui.was_clicked(regen_eid) {
        s.regenerate(ui);
        content_switched = true;
    }
    if ui.was_clicked(prev_v_eid) && s.versions.len > 1 {
        let prev_idx = if s.active_version_idx == 0 { s.versions.len - 1 } else { s.active_version_idx - 1 };
        s.switch_version(prev_idx);
        content_switched = true;
    }
    if ui.was_clicked(next_v_eid) && s.versions.len > 1 {
        let next_idx = (s.active_version_idx + 1) % s.versions.len;
        s.switch_version(next_idx);
        content_switched = true;
    }
    if ui.was_clicked(copy_eid) {
        s.copy_answer(ui);
    }
    if ui.was_clicked(up_eid) {
        s.set_feedback(AiAnswerFeedback.Up);
    }
    if ui.was_clicked(down_eid) {
        s.set_feedback(AiAnswerFeedback.Down);
    }

    if s.poll_sources_and_lists(ui, base_eid, rm) {
        content_switched = true;
    }

    // 2. Parse active answer & poll citation chip hover / click / Escape.
    let blocks = parse_answer_blocks(s.current_raw_answer(), s.sources.len);
    let total_tokens = count_block_tokens(blocks);

    if !content_switched {
        s.poll_citation_interactions(ui, base_eid, blocks);
    }

    // 3. Advance live streaming state machine and check Stop button.
    var visible_tokens = total_tokens;
    var pulse_alpha: f32 = 1.0;
    if s.streaming_active {
        if rm || !s.animate {
            s.phase = AiAnswerPhase.Done;
            s.streaming_active = false;
            s.stream_started = -1.0;
            visible_tokens = total_tokens;
        } else {
            let elapsed = (now - s.stream_started) as f32;
            let read_dur: f32 = 0.55;
            if elapsed < read_dur {
                s.phase = AiAnswerPhase.Reading;
                visible_tokens = 0;
                ui.request_animation_frame();
            } else {
                let write_elapsed = elapsed - read_dur;
                let revealed = max(1, (floor(write_elapsed * s.speed) as i64));
                if revealed >= total_tokens {
                    s.phase = AiAnswerPhase.Done;
                    s.streaming_active = false;
                    s.stream_started = -1.0;
                    visible_tokens = total_tokens;
                } else {
                    s.phase = AiAnswerPhase.Writing;
                    visible_tokens = revealed;
                    pulse_alpha = 0.35 + 0.65 * (sin(elapsed * 6.2831853) * 0.5 + 0.5);
                    ui.request_animation_frame();
                }
            }
        }
    } else if s.phase == AiAnswerPhase.Stopped && s.has_stopped_tokens {
        visible_tokens = min(s.stopped_tokens, total_tokens);
    }

    if ui.was_clicked(stop_eid) && s.is_streaming() {
        s.stop(visible_tokens);
        visible_tokens = min(s.stopped_tokens, total_tokens);
    }

    // Keep Copy button animation ticking for 2.1s after copy.
    if s.has_copied && (now - s.copied_at) < 2.1 && !rm {
        ui.request_animation_frame();
    }
    let just_copied = s.has_copied && (now - s.copied_at) < 2.0;

    // 4. Two-way cross-lit source indices (1-based).
    var lit_sources: i64[..12] = [];
    if s.hovered_source >= 1 {
        lit_sources.push(s.hovered_source);
    }
    var ci: i64 = 0;
    while ci < s.active_cite_nums.len {
        let cn = s.active_cite_nums[ci];
        if !slice_contains_i64(lit_sources, cn) && lit_sources.len < 12 {
            lit_sources.push(cn);
        }
        ci += 1;
    }

    // 5. Sources strip / expanded wrap grid.
    let sources_grid = build_sources_grid(
        ui,
        base_eid,
        s.sources,
        lit_sources,
        s.framed,
        compact,
        s.expand_all_sources,
    );

    // 6. Phase label row with twin-sparkle mark + pro_shimmer_text.
    let status_label = match s.phase {
        Reading => str(kui::tr(ui, "Reading", "正在阅读"), " ", s.sources.len, " ", kui::tr(ui, "sources", "个来源")),
        Writing => str(kui::tr(ui, "Writing", "正在撰写")),
        Stopped => str(kui::tr(ui, "Stopped", "已停止生成")),
        Done => if s.has_follow_up_override {
            str(kui::tr(ui, "Follow-up answer", "追问回答"))
        } else {
            str(kui::tr(ui, "Answer", "回答"))
        },
    };
    let phase_text_el = if s.is_streaming() {
        kui::pro_shimmer_text(
            ui,
            kui_ui::eid_child(base_eid, "phase-shimmer"),
            status_label,
            p.text,
            p.strong,
            12.0,
            16.8,
        )
    } else {
        kui_ui::text_el(ui, status_label)
            .text_size(12.0)
            .line_height(16.8)
            .font_medium()
            .text_color(p.text)
            .whitespace_nowrap()
    };

    var phase_row = kui_ui::div(ui)
        .mt(14.0)
        .mb(6.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui::pro_svg(ui, SVG_SPARK_MARK, 15.0, 16.0, p.blue))
                .child(phase_text_el)
        );
    if s.has_follow_up_override {
        phase_row = phase_row.child(
            ghost_action_btn(ui, back_eid, kui::tr(ui, "Back to main answer", "返回原问题"), kui::ProIcon.Undo)
        );
    }

    // 7. Animated citation preview popover (`pro_popover_presence` 0.20s / 0.15s + 5px settle).
    let preview_open = s.active_cite_chip >= 0 && s.active_cite_nums.len > 0;
    if preview_open {
        s.last_cite_nums = s.active_cite_nums;
    }
    let pop_amt = kui::pro_phase(ui, kui_ui::eid_child(base_eid, "cite-popover"), preview_open, 0.20, 0.15);
    let show_popover = (preview_open || pop_amt > 0.003) && (s.active_cite_nums.len > 0 || s.last_cite_nums.len > 0);

    // 8. Streamed answer blocks wrapped in `pro_view_transition`.
    let answer_col = build_answer_blocks(
        ui,
        base_eid,
        s.sources,
        blocks,
        visible_tokens,
        lit_sources,
        s.active_cite_chip,
        s.phase,
        pulse_alpha,
    );
    let view_key: i64 = if s.has_follow_up_override {
        100000 + hash_bytes_i64(s.active_question)
    } else {
        s.active_version_idx
    };
    let answer_vtx = kui::pro_view_transition(ui, kui_ui::eid_child(base_eid, "answer-vtx"), view_key, answer_col);

    // 9. Related follow-ups section (`pro_fold` 132px + GlideArrow).
    let show_follow_ups = (s.phase == AiAnswerPhase.Done || s.phase == AiAnswerPhase.Stopped) && s.follow_ups.len > 0;
    let follow_amt = kui::pro_phase(ui, kui_ui::eid_child(base_eid, "follow-fold-phase"), show_follow_ups, 0.24, 0.24);
    let mount_follow = (show_follow_ups || follow_amt > 0.002) && s.follow_ups.len > 0;

    // 10. Footer bar.
    let footer = build_footer(s, ui, base_eid, visible_tokens, total_tokens, just_copied);

    // 11. Unfolding thumbs-down reason tags (`pro_fold` 44px).
    let is_down = s.has_feedback && s.feedback == AiAnswerFeedback.Down;
    let reasons_open = is_down && !s.is_streaming() && s.feedback_reasons.len > 0;
    let reasons_amt = kui::pro_phase(ui, kui_ui::eid_child(base_eid, "reasons-fold-phase"), reasons_open, 0.24, 0.24);
    let mount_reasons = (reasons_open || reasons_amt > 0.002) && s.feedback_reasons.len > 0;

    // 12. Compose card shell (`framed: true / false`).
    var inner_body = kui_ui::div(ui)
        .w_full()
        .p(if s.framed { if compact { 16.0 } else { 20.0 } } else { 0.0 })
        .pb(if s.framed { 16.0 } else { 8.0 })
        .flex_col()
        .child(
            kui_ui::text_el(ui, s.active_question)
                .mb(14.0)
                .text_size(15.0)
                .line_height(22.0)
                .font_medium()
                .text_color(p.strong)
        )
        .child(sources_grid)
        .child(phase_row);

    if show_popover {
        let shown_nums: const i64[:] = if preview_open { s.active_cite_nums } else { s.last_cite_nums };
        inner_body = inner_body.child(build_cite_popover(ui, s.sources, shown_nums, pop_amt));
    }
    inner_body = inner_body.child(answer_vtx);

    if mount_follow {
        let f_body = build_follow_ups(ui, base_eid, s.follow_ups, s.hovered_follow_up);
        inner_body = inner_body.child(kui::pro_fold(ui, kui_ui::eid_child(base_eid, "follow-fold"), follow_amt, 132.0, f_body));
    }

    var card_shell = kui_ui::div(ui)
        .w_full()
        .max_w(640.0)
        .flex_col();
    if s.framed {
        card_shell = card_shell
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .shadow_md();
    }
    card_shell = card_shell.child(inner_body).child(footer);

    if mount_reasons {
        let r_body = build_feedback_reasons(
            ui,
            base_eid,
            s.feedback_reasons,
            s.has_picked_reason,
            s.picked_reason,
            s.framed,
        );
        card_shell = card_shell.child(kui::pro_fold(ui, kui_ui::eid_child(base_eid, "reasons-fold"), reasons_amt, 44.0, r_body));
    }

    var root = kui_ui::div(ui)
        .id_u64(base_eid)
        .role(kgpui::Role.Region)
        .aria_label(s.active_question)
        .relative()
        .w_full()
        .min_w_0()
        .p(if compact { 12.0 } else { 20.0 })
        .flex_col()
        .items_center()
        .child(card_shell);

    if s.toast_msg.len > 0 {
        root = root.child(kui::pro_timed_toast(ui, kui_ui::eid_child(base_eid, "toast"), s.toast_timer, s.toast_msg));
    }

    root
}

// --- Session-Isolated Preview Demo (NO leaked global singleton) ---

var previews: AiAnswer[16] = [AiAnswer {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if kui_ui::begin_demo(ui, "demo:ai-answer:session") {
        init_answer(s, "ai-answer");
    }
    s.render(ui)
}
