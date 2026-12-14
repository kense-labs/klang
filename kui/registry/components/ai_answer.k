// Streamed AI answer card with source previews, version switching, and feedback.
// Pure-K port of KUI registry/src/components/ai_answer.rs.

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
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import components.pro_chrome;

let SVG_SPARK_MARK: const u8[:] = "<path d=\"M6.5 2.2c.2 0 .36.14.4.33.53 2.6 1.4 3.48 4 4.02a.4.4 0 0 1 0 .79c-2.6.53-3.47 1.4-4 4a.4.4 0 0 1-.8 0c-.53-2.6-1.4-3.47-4-4a.4.4 0 0 1 0-.79c2.6-.54 3.47-1.42 4-4.02a.4.4 0 0 1 .4-.33Z\" fill=\"currentColor\"></path><path d=\"M12 9.6c.12 0 .22.08.25.2.28 1.3.72 1.75 2.03 2.03a.25.25 0 0 1 0 .49c-1.31.28-1.75.72-2.03 2.03a.25.25 0 0 1-.5 0c-.28-1.31-.72-1.75-2.03-2.03a.25.25 0 0 1 0-.49c1.31-.28 1.75-.73 2.03-2.03.03-.12.13-.2.25-.2Z\" fill=\"currentColor\"></path>";
let SVG_THUMB_UP: const u8[:] = "<path d=\"M7 11V19C7 19.5523 6.55228 20 6 20H4C3.44772 20 3 19.5523 3 19V12C3 11.4477 3.44772 11 4 11H7ZM7 11L10.6 4.7C11.1 3.8 12.3 3.6 13.1 4.2C13.7 4.7 13.9 5.5 13.7 6.3L12.8 10H18.4C19.8 10 20.8 11.3 20.4 12.7L18.9 18.2C18.6 19.3 17.6 20 16.5 20H9C7.9 20 7 19.1 7 18\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
let SVG_THUMB_DOWN: const u8[:] = "<path d=\"M7 13V5C7 4.44772 6.55228 4 6 4H4C3.44772 4 3 4.44772 3 5V12C3 12.5523 3.44772 13 4 13H7ZM7 13L10.6 19.3C11.1 20.2 12.3 20.4 13.1 19.8C13.7 19.3 13.9 18.5 13.7 17.7L12.8 14H18.4C19.8 14 20.8 12.7 20.4 11.3L18.9 5.8C18.6 4.7 17.6 4 16.5 4H9C7.9 4 7 4.9 7 6\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";

enum AiAnswerFeedback {
    None,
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
    name: u8[..32] = [],
    title: u8[..96] = [],
    href: u8[..96] = [],
    icon: u8[..24] = [],
    snippet: u8[..192] = [],
}

struct AnswerToken {
    is_cite: bool = false,
    bold: bool = false,
    text: u8[..48] = [],
    cite_count: i64 = 0,
    cites: i64[4] = [0, 0, 0, 0],
}

struct AnswerBlock {
    is_bullet: bool = false,
    tokens: AnswerToken[..64] = [],
}

struct FollowUpItem {
    question: u8[..96] = [],
    reply: u8[..512] = [],
}

root struct AiAnswer {
    initialized: bool = false,
    active_version: i64 = 0,
    follow_up_idx: i64 = -1,
    phase: AiAnswerPhase = AiAnswerPhase.Done,
    stream_started: f64 = 0.0,
    stopped_tokens: i64 = 0,
    expand_all_sources: bool = false,
    hovered_source: i64 = 0,
    active_cite_chip: i64 = -1,
    active_cite_count: i64 = 0,
    active_cites: i64[4] = [0, 0, 0, 0],
    copied_at: f64 = -10.0,
    feedback: AiAnswerFeedback = AiAnswerFeedback.None,
    picked_reason: i64 = -1,
    toast_msg: u8[..128] = [],
    toast_at: f64 = -10.0,
    reasons_slide: kui_ui::Slide = kui_ui::Slide {},
    speed: f32 = 38.0,
}

var g_ai_answer: AiAnswer = AiAnswer {};

fn append_str_128(dst: u8[..128]&, s: const u8[:]) {
    for b in s { if dst.len < 128 { dst.push(b); } }
}

fn append_i64_128(dst: u8[..128]&, v_in: i64) {
    var v = v_in;
    if v == 0 {
        if dst.len < 128 { dst.push('0'); }
        return;
    }
    if v < 0 {
        if dst.len < 128 { dst.push('-'); }
        v = -v;
    }
    var tmp: u8[..24] = [];
    while v > 0 && tmp.len < 24 {
        tmp.push(('0' + (v % 10)) as u8);
        v = v / 10;
    }
    var i = tmp.len;
    while i > 0 {
        i -= 1;
        if dst.len < 128 { dst.push(tmp[i]); }
    }
}

fn fmt_num_16(v_in: i64) -> u8[..16] {
    var out: u8[..16] = [];
    var v = v_in;
    if v == 0 { out.push('0'); return out; }
    if v < 0 { out.push('-'); v = -v; }
    var tmp: u8[..16] = [];
    while v > 0 && tmp.len < 16 {
        tmp.push(('0' + (v % 10)) as u8);
        v = v / 10;
    }
    var i = tmp.len;
    while i > 0 { i -= 1; if out.len < 16 { out.push(tmp[i]); } }
    out
}

fn push_str_24(dst: u8[..24]&, s: const u8[:]) { dst.clear(); for b in s { if dst.len < 24 { dst.push(b); } } }
fn push_str_32(dst: u8[..32]&, s: const u8[:]) { dst.clear(); for b in s { if dst.len < 32 { dst.push(b); } } }
fn push_str_96(dst: u8[..96]&, s: const u8[:]) { dst.clear(); for b in s { if dst.len < 96 { dst.push(b); } } }
fn push_str_192(dst: u8[..192]&, s: const u8[:]) { dst.clear(); for b in s { if dst.len < 192 { dst.push(b); } } }
fn push_str_512(dst: u8[..512]&, s: const u8[:]) { dst.clear(); for b in s { if dst.len < 512 { dst.push(b); } } }

fn make_source(name: const u8[:], title: const u8[:], icon: const u8[:], href: const u8[:], snippet: const u8[:]) -> AnswerSource {
    var s = AnswerSource {};
    push_str_32(s.name, name);
    push_str_96(s.title, title);
    push_str_24(s.icon, icon);
    push_str_96(s.href, href);
    push_str_192(s.snippet, snippet);
    s
}

fn default_sources() -> AnswerSource[..6] {
    var out: AnswerSource[..6] = [];
    out.push(make_source(
        "Notion",
        "Q4 Offsite plan — Lisbon shortlist & €18k budget",
        "notion",
        "https://notion.so/kense/q4-lisbon-offsite",
        "Shortlisted LX Factory Loft (€4,400 for 3 days, 28 seats, fiber) and Alfama River House (€5,100) within the €18k team cap."
    ));
    out.push(make_source(
        "Slack",
        "#team-offsite — October date availability poll",
        "slack",
        "https://slack.com/archives/C04OFFSITE",
        "21 of 22 engineers confirmed October 14–17; morning workshop blocks from 09:30–13:00 got unanimous votes."
    ));
    out.push(make_source(
        "Google Drive",
        "Lisbon venue quotes & catering matrix.xlsx",
        "google drive",
        "https://drive.google.com/file/d/lisbon-quotes",
        "LX Factory includes two breakout rooms, A/V displays, and €38/person daily lunch; Sintra shuttle adds €420 round-trip."
    ));
    out.push(make_source(
        "Linear",
        "OPS-142 — Offsite travel & hotel room block",
        "linear",
        "https://linear.app/kense/issue/OPS-142",
        "24-room group hold at Locke de Santa Joana expires Friday at 17:00 WET; 12-minute tram ride to Alcântara."
    ));
    out.push(make_source(
        "GitHub",
        "kense-handbook/offsite-playbook.md",
        "github",
        "https://github.com/kense-labs/handbook/blob/main/offsite.md",
        "Standard KUI engineering offsites reserve Day 2 afternoon for live ship demos and one half-day coastal walk."
    ));
    out
}

fn default_version_raw(idx: i64) -> const u8[:] {
    if idx == 1 {
        return "Choose **Alfama River House** if you prioritize walkable dinners and a single private townhouse for **October 14–17** [1,2]. At **€5,100** for three days it runs €700 higher than LX Factory, but bundles terrace catering and keeps every session under one roof [1,3].\n\n- **Trade-off:** One main salon plus a courtyard tent—best for whole-team plenaries rather than parallel tracks [3].\n- **Action:** Lock the **Locke de Santa Joana** room block today and reserve Day 2 afternoon for live ship demos [4,5].";
    }
    "Book **LX Factory Loft** in Alcântara as the primary workshop hub for **October 14–17** [1,2]. It fits all 22 teammates with dedicated fiber, dual 4K displays, and two quiet breakout rooms while staying **€1,700 under** the venue budget [1,3].\n\n- **Stay:** Confirm the 24-room hold at **Locke de Santa Joana** before Friday 17:00 WET (12 min by tram) [4].\n- **Schedule:** Run architecture sessions **09:30–13:00**, keep Day 2 afternoon for live KUI demos, and book the **Sintra coastal shuttle** (€420) on Thursday [2,3,5]."
}

fn default_follow_ups() -> FollowUpItem[..4] {
    var out: FollowUpItem[..4] = [];
    var f0 = FollowUpItem {};
    push_str_96(f0.question, "Compare LX Factory Loft vs Alfama River House costs");
    push_str_512(f0.reply, "**LX Factory Loft** totals **€6,910** with lunches and the Sintra shuttle (€4,400 venue + €2,090 catering + €420 transit), leaving **€11,090** for flights and rooms [1,3].\n\n- **Alfama River House** comes to **€7,480** all-in with terrace dining, saving transit time but trimming hotel headroom by €570 [1,3,4].");
    out.push(f0);

    var f1 = FollowUpItem {};
    push_str_96(f1.question, "Who still needs to confirm October 14–17 travel dates?");
    push_str_512(f1.reply, "**21 of 22** teammates confirmed **October 14–17** in `#team-offsite`; only one Berlin flight arrival time is waiting on passport renewal [2].\n\n- **Next step:** Confirm the **24-room hold** on OPS-142 before Friday 17:00 WET so late flight tweaks keep the group rate [2,4].");
    out.push(f1);

    var f2 = FollowUpItem {};
    push_str_96(f2.question, "Draft the agenda for Day 2 ship demos and Sintra retreat");
    push_str_512(f2.reply, "Follow the handbook rhythm: **09:30–12:30** deep-work sprints in two breakout rooms, **14:00–16:30** live 8-minute ship demos, then Thursday's **Sintra coastal walk** [3,5].\n\n- **Logistics:** Pre-book the €420 shuttle for 13:30 departure right after lunch at LX Factory [3,5].");
    out.push(f2);
    out
}

fn reason_label(idx: i64) -> const u8[:] {
    match idx {
        0 => "Not accurate",
        1 => "Wrong source",
        2 => "Too long",
        _ => "Out of date",
    }
}

fn parse_inline_tokens(line: const u8[:], max_source: i64) -> AnswerToken[..64] {
    var out: AnswerToken[..64] = [];
    var bold = false;
    var i: i64 = 0;
    let n = line.len;
    while i < n && out.len < 64 {
        while i < n && (line[i] == ' ' || line[i] == '\t') { i += 1; }
        if i >= n { break; }
        if i + 1 < n && line[i] == '*' && line[i + 1] == '*' {
            bold = !bold;
            i += 2;
            continue;
        }
        if line[i] == '[' {
            var close_idx: i64 = -1;
            var j = i + 1;
            while j < n {
                if line[j] == ']' { close_idx = j; break; }
                j += 1;
            }
            if close_idx > i + 1 {
                var tok = AnswerToken { is_cite: true, .. };
                var valid = true;
                var cur: i64 = 0;
                var has_d = false;
                for k in (i + 1)..close_idx {
                    let ch = line[k];
                    if ch >= '0' && ch <= '9' {
                        cur = cur * 10 + (ch - '0');
                        has_d = true;
                    } else if ch == ',' || ch == ' ' {
                        if has_d {
                            if cur >= 1 && (max_source == 0 || cur <= max_source) && tok.cite_count < 4 {
                                tok.cites[tok.cite_count] = cur;
                                tok.cite_count += 1;
                            }
                            cur = 0;
                            has_d = false;
                        }
                    } else {
                        valid = false;
                        break;
                    }
                }
                if valid && has_d && cur >= 1 && (max_source == 0 || cur <= max_source) && tok.cite_count < 4 {
                    tok.cites[tok.cite_count] = cur;
                    tok.cite_count += 1;
                }
                if valid && tok.cite_count > 0 {
                    out.push(tok);
                    i = close_idx + 1;
                    continue;
                }
            }
        }
        var wbuf: u8[..48] = [];
        while i < n {
            if line[i] == ' ' || line[i] == '\t' { break; }
            if i + 1 < n && line[i] == '*' && line[i + 1] == '*' { break; }
            if line[i] == '[' && wbuf.len > 0 { break; }
            if wbuf.len < 48 { wbuf.push(line[i]); }
            i += 1;
        }
        if wbuf.len > 0 {
            var tok = AnswerToken { is_cite: false, bold: bold, .. };
            for b in wbuf { tok.text.push(b); }
            out.push(tok);
        }
    }
    out
}

fn parse_answer_blocks(raw: const u8[:], max_source: i64) -> AnswerBlock[..8] {
    var blocks: AnswerBlock[..8] = [];
    var start: i64 = 0;
    let n = raw.len;
    while start <= n && blocks.len < 8 {
        var end = start;
        while end < n && raw[end] != '\n' { end += 1; }
        let line = raw[start..end];
        if line.len > 0 {
            if line.len >= 2 && line[0] == '-' && line[1] == ' ' {
                let toks = parse_inline_tokens(line[2..line.len], max_source);
                if toks.len > 0 {
                    blocks.push(AnswerBlock { is_bullet: true, tokens: toks });
                }
            } else {
                let toks = parse_inline_tokens(line, max_source);
                if toks.len > 0 {
                    blocks.push(AnswerBlock { is_bullet: false, tokens: toks });
                }
            }
        }
        if end >= n { break; }
        start = end + 1;
    }
    blocks
}

fn count_tokens(blocks: const AnswerBlock[:]) -> i64 {
    var total: i64 = 0;
    for b in blocks { total += b.tokens.len; }
    total
}

fn is_source_lit(hovered_source: i64, cite_count: i64, cites: i64[4], src_num: i64) -> bool {
    if hovered_source == src_num { return true; }
    for i in 0..cite_count {
        if cites[i] == src_num { return true; }
    }
    false
}

fn render_source_card(
    ui: kui_ui::Ui&,
    idx_1based: i64,
    src: const AnswerSource&,
    lit: bool,
    card_eid: u64,
) -> kui_ui::El {
    let p = kui::pro_palette();
    let rest_bg = p.subtle;
    let hover_bg = if p.dark { kui_ui::rgb(0x252529) } else { kui_ui::rgb(0xf4f7fc) };
    let bdr = if lit { p.blue.opacity(0.45) } else { p.line };
    let bg_c = if lit { hover_bg } else { rest_bg };
    let num_s = fmt_num_16(idx_1based);

    kui_ui::div(ui)
        .id_u64(card_eid)
        .role(kgpui::Role.Button)
        .aria_label(src.title)
        .tab_index(0)
        .flex_1()
        .min_w(0.0)
        .p(9.0)
        .rounded(8.0)
        .bg(bg_c)
        .hover_bg(hover_bg)
        .border_1()
        .border_color(bdr)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_col()
        .gap(5.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(6.0)
                .min_w(0.0)
                .child(kui::pro_app_tile(ui, src.icon, 16.0))
                .child(
                    kui_ui::text_el(ui, src.name)
                        .flex_1()
                        .min_w(0.0)
                        .truncate()
                        .text_size(11.5)
                        .text_color(p.text)
                )
                .child(
                    kui_ui::text_el(ui, num_s)
                        .flex_none()
                        .text_size(10.5)
                        .font_medium()
                        .text_color(if lit { p.blue } else { p.faint })
                        .whitespace_nowrap()
                )
        )
        .child(
            kui_ui::text_el(ui, src.title)
                .text_size(12.0)
                .line_height(16.5)
                .font_medium()
                .text_color(p.strong)
        )
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let now = kui_ui::now_secs();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let compact = ui.viewport_w < 540.0;
    let sources = default_sources();
    let follow_ups = default_follow_ups();

    let base_eid = kui_ui::eid_hash("ai_answer_root");
    let src_base_eid = kui_ui::eid_child(base_eid, "src");
    let cite_base_eid = kui_ui::eid_child(base_eid, "cite");
    let follow_base_eid = kui_ui::eid_child(base_eid, "follow");
    let reason_base_eid = kui_ui::eid_child(base_eid, "reason");
    let more_eid = kui_ui::eid_child(base_eid, "more");
    let back_eid = kui_ui::eid_child(base_eid, "back");
    let stop_eid = kui_ui::eid_child(base_eid, "stop");
    let copy_eid = kui_ui::eid_child(base_eid, "copy");
    let regen_eid = kui_ui::eid_child(base_eid, "regen");
    let up_eid = kui_ui::eid_child(base_eid, "up");
    let down_eid = kui_ui::eid_child(base_eid, "down");
    let prev_v_eid = kui_ui::eid_child(base_eid, "ver_prev");
    let next_v_eid = kui_ui::eid_child(base_eid, "ver_next");
    let replay_eid = kui_ui::eid_child(base_eid, "replay");

    if !g_ai_answer.initialized {
        g_ai_answer.initialized = true;
        g_ai_answer.reasons_slide.reset(0.0);
    }

    // 1. Process interactions.
    if ui.was_clicked(more_eid) {
        g_ai_answer.expand_all_sources = true;
    }
    if ui.was_clicked(back_eid) {
        g_ai_answer.follow_up_idx = -1;
        g_ai_answer.phase = AiAnswerPhase.Done;
        g_ai_answer.active_cite_chip = -1;
        g_ai_answer.active_cite_count = 0;
    }
    if ui.was_clicked(replay_eid) {
        g_ai_answer.active_cite_chip = -1;
        g_ai_answer.active_cite_count = 0;
        if rm {
            g_ai_answer.phase = AiAnswerPhase.Done;
        } else {
            g_ai_answer.phase = AiAnswerPhase.Reading;
            g_ai_answer.stream_started = now;
        }
    }
    if ui.was_clicked(regen_eid) {
        g_ai_answer.follow_up_idx = -1;
        g_ai_answer.active_version = (g_ai_answer.active_version + 1) % 2;
        g_ai_answer.feedback = AiAnswerFeedback.None;
        g_ai_answer.picked_reason = -1;
        g_ai_answer.active_cite_chip = -1;
        g_ai_answer.active_cite_count = 0;
        if rm {
            g_ai_answer.phase = AiAnswerPhase.Done;
        } else {
            g_ai_answer.phase = AiAnswerPhase.Reading;
            g_ai_answer.stream_started = now;
        }
    }
    if ui.was_clicked(prev_v_eid) {
        g_ai_answer.follow_up_idx = -1;
        g_ai_answer.active_version = if g_ai_answer.active_version == 0 { 1 } else { 0 };
        g_ai_answer.phase = AiAnswerPhase.Done;
        g_ai_answer.active_cite_chip = -1;
        g_ai_answer.active_cite_count = 0;
    }
    if ui.was_clicked(next_v_eid) {
        g_ai_answer.follow_up_idx = -1;
        g_ai_answer.active_version = (g_ai_answer.active_version + 1) % 2;
        g_ai_answer.phase = AiAnswerPhase.Done;
        g_ai_answer.active_cite_chip = -1;
        g_ai_answer.active_cite_count = 0;
    }
    if ui.was_clicked(copy_eid) {
        g_ai_answer.copied_at = now;
        g_ai_answer.toast_msg.clear();
        append_str_128(g_ai_answer.toast_msg, kui::tr(ui, "Copied answer with sources", "已复制回答与引用来源"));
        g_ai_answer.toast_at = now;
    }
    if ui.was_clicked(up_eid) {
        if g_ai_answer.feedback == AiAnswerFeedback.Up {
            g_ai_answer.feedback = AiAnswerFeedback.None;
        } else {
            g_ai_answer.feedback = AiAnswerFeedback.Up;
            g_ai_answer.picked_reason = -1;
        }
    }
    if ui.was_clicked(down_eid) {
        if g_ai_answer.feedback == AiAnswerFeedback.Down {
            g_ai_answer.feedback = AiAnswerFeedback.None;
            g_ai_answer.picked_reason = -1;
        } else {
            g_ai_answer.feedback = AiAnswerFeedback.Down;
        }
    }
    for ri in 0..4 {
        let reid = kui_ui::eid_index(reason_base_eid, ri);
        if ui.was_clicked(reid) {
            g_ai_answer.feedback = AiAnswerFeedback.Down;
            g_ai_answer.picked_reason = ri;
        }
    }
    for fi in 0..follow_ups.len {
        let feid = kui_ui::eid_index(follow_base_eid, fi);
        if ui.was_clicked(feid) {
            g_ai_answer.follow_up_idx = fi;
            g_ai_answer.feedback = AiAnswerFeedback.None;
            g_ai_answer.picked_reason = -1;
            g_ai_answer.active_cite_chip = -1;
            g_ai_answer.active_cite_count = 0;
            if rm {
                g_ai_answer.phase = AiAnswerPhase.Done;
            } else {
                g_ai_answer.phase = AiAnswerPhase.Reading;
                g_ai_answer.stream_started = now;
            }
        }
    }

    // Source card hovers & clicks.
    g_ai_answer.hovered_source = 0;
    for si in 0..sources.len {
        let seid = kui_ui::eid_index(src_base_eid, si + 1);
        if ui.is_hovered(seid) { g_ai_answer.hovered_source = si + 1; }
        if ui.was_clicked(seid) {
            g_ai_answer.toast_msg.clear();
            append_str_128(g_ai_answer.toast_msg, sources[si].name);
            append_str_128(g_ai_answer.toast_msg, " · ");
            append_str_128(g_ai_answer.toast_msg, sources[si].href);
            g_ai_answer.toast_at = now;
        }
    }

    // Parse current answer text.
    let active_question: const u8[:] = if g_ai_answer.follow_up_idx >= 0 && g_ai_answer.follow_up_idx < follow_ups.len {
        follow_ups[g_ai_answer.follow_up_idx].question
    } else {
        "Where should we hold the team offsite in Lisbon?"
    };
    let raw_answer: const u8[:] = if g_ai_answer.follow_up_idx >= 0 && g_ai_answer.follow_up_idx < follow_ups.len {
        follow_ups[g_ai_answer.follow_up_idx].reply
    } else {
        default_version_raw(g_ai_answer.active_version)
    };
    let blocks = parse_answer_blocks(raw_answer, sources.len);
    let total_tokens = count_tokens(blocks);

    // Check citation chip clicks.
    var chip_idx: i64 = 0;
    for bi in 0..blocks.len {
        for ti in 0..blocks[bi].tokens.len {
            if blocks[bi].tokens[ti].is_cite {
                let ceid = kui_ui::eid_index(cite_base_eid, bi * 100 + ti);
                if ui.was_clicked(ceid) {
                    if g_ai_answer.active_cite_chip == chip_idx {
                        g_ai_answer.active_cite_chip = -1;
                        g_ai_answer.active_cite_count = 0;
                    } else {
                        g_ai_answer.active_cite_chip = chip_idx;
                        g_ai_answer.active_cite_count = blocks[bi].tokens[ti].cite_count;
                        for k in 0..4 { g_ai_answer.active_cites[k] = blocks[bi].tokens[ti].cites[k]; }
                    }
                }
                chip_idx += 1;
            }
        }
    }

    // Advance live streaming phase.
    var visible_tokens = total_tokens;
    var pulse_alpha: f32 = 1.0;
    let streaming_before = g_ai_answer.phase == AiAnswerPhase.Reading || g_ai_answer.phase == AiAnswerPhase.Writing;
    if streaming_before {
        let elapsed = (now - g_ai_answer.stream_started) as f32;
        if rm {
            g_ai_answer.phase = AiAnswerPhase.Done;
            visible_tokens = total_tokens;
        } else if elapsed < 0.55 {
            g_ai_answer.phase = AiAnswerPhase.Reading;
            visible_tokens = 0;
            ui.request_animation_frame();
        } else {
            let write_elapsed = elapsed - 0.55;
            var revealed = (write_elapsed * g_ai_answer.speed) as i64;
            if revealed < 1 { revealed = 1; }
            if revealed >= total_tokens {
                g_ai_answer.phase = AiAnswerPhase.Done;
                visible_tokens = total_tokens;
            } else {
                g_ai_answer.phase = AiAnswerPhase.Writing;
                visible_tokens = revealed;
                pulse_alpha = 0.35 + 0.65 * (sin(elapsed * 6.2831853) * 0.5 + 0.5);
                ui.request_animation_frame();
            }
        }
    } else if g_ai_answer.phase == AiAnswerPhase.Stopped && g_ai_answer.stopped_tokens > 0 {
        visible_tokens = if g_ai_answer.stopped_tokens < total_tokens { g_ai_answer.stopped_tokens } else { total_tokens };
    }

    if ui.was_clicked(stop_eid) && (g_ai_answer.phase == AiAnswerPhase.Reading || g_ai_answer.phase == AiAnswerPhase.Writing) {
        g_ai_answer.phase = AiAnswerPhase.Stopped;
        g_ai_answer.stopped_tokens = if visible_tokens < 1 { 1 } else { visible_tokens };
    }

    let is_streaming = g_ai_answer.phase == AiAnswerPhase.Reading || g_ai_answer.phase == AiAnswerPhase.Writing;
    let just_copied = (now - g_ai_answer.copied_at) < 2.0 && g_ai_answer.copied_at > 0.0;
    if just_copied && !rm { ui.request_animation_frame(); }
    let show_toast = (now - g_ai_answer.toast_at) < 2.4 && g_ai_answer.toast_at > 0.0 && g_ai_answer.toast_msg.len > 0;
    if show_toast && !rm { ui.request_animation_frame(); }

    let reasons_open = g_ai_answer.feedback == AiAnswerFeedback.Down && !is_streaming;
    let r_target: f32 = if reasons_open { 1.0 } else { 0.0 };
    g_ai_answer.reasons_slide.duration(r_target, 0.22, rm);
    let rv, ra = g_ai_answer.reasons_slide.value(rm);
    let reasons_t = kui_ui::clamp01(rv);
    if ra { ui.request_animation_frame(); }

    // 2. Sources strip.
    let max_cards: i64 = if g_ai_answer.expand_all_sources { sources.len } else if compact { 2 } else { 3 };
    let shown_count: i64 = if sources.len < max_cards { sources.len } else { max_cards };
    let hidden_count = sources.len - shown_count;
    var overflow_lit = false;
    for k in shown_count..sources.len {
        if is_source_lit(g_ai_answer.hovered_source, g_ai_answer.active_cite_count, g_ai_answer.active_cites, k + 1) {
            overflow_lit = true;
        }
    }

    var sources_grid = kui_ui::div(ui).w_full().flex_col().gap(8.0);
    if g_ai_answer.expand_all_sources {
        var r1 = kui_ui::div(ui).w_full().flex_row().items_stretch().gap(8.0);
        for i in 0..3 {
            if i < sources.len {
                let seid = kui_ui::eid_index(src_base_eid, i + 1);
                let lit = is_source_lit(g_ai_answer.hovered_source, g_ai_answer.active_cite_count, g_ai_answer.active_cites, i + 1);
                r1 = r1.child(render_source_card(ui, i + 1, sources[i], lit, seid));
            }
        }
        var r2 = kui_ui::div(ui).w_full().flex_row().items_stretch().gap(8.0);
        for i in 3..sources.len {
            let seid = kui_ui::eid_index(src_base_eid, i + 1);
            let lit = is_source_lit(g_ai_answer.hovered_source, g_ai_answer.active_cite_count, g_ai_answer.active_cites, i + 1);
            r2 = r2.child(render_source_card(ui, i + 1, sources[i], lit, seid));
        }
        sources_grid = sources_grid.child(r1).child(r2);
    } else {
        var row = kui_ui::div(ui).w_full().flex_row().items_stretch().gap(8.0);
        for i in 0..shown_count {
            let seid = kui_ui::eid_index(src_base_eid, i + 1);
            let lit = is_source_lit(g_ai_answer.hovered_source, g_ai_answer.active_cite_count, g_ai_answer.active_cites, i + 1);
            row = row.child(render_source_card(ui, i + 1, sources[i], lit, seid));
        }
        if hidden_count > 0 {
            var more_s: u8[..128] = [];
            append_str_128(more_s, "+");
            append_i64_128(more_s, hidden_count);
            row = row.child(
                kui_ui::div(ui)
                    .id_u64(more_eid)
                    .role(kgpui::Role.Button)
                    .aria_label(more_s)
                    .tab_index(0)
                    .w(60.0)
                    .flex_none()
                    .p(9.0)
                    .rounded(8.0)
                    .bg(if overflow_lit { p.accent_soft } else { p.subtle })
                    .hover_bg(p.accent_soft)
                    .border_1()
                    .border_color(if overflow_lit { p.blue.opacity(0.45) } else { p.line })
                    .cursor_pointer()
                    .focus_ring(p.focus)
                    .flex_col()
                    .justify_between()
                    .child(
                        kui_ui::text_el(ui, more_s)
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
                    )
            );
        }
        sources_grid = sources_grid.child(row);
    }

    // 3. Phase status row.
    var status_buf: u8[..128] = [];
    match g_ai_answer.phase {
        .Reading => {
            append_str_128(status_buf, kui::tr(ui, "Reading", "正在阅读"));
            append_str_128(status_buf, " ");
            append_i64_128(status_buf, sources.len);
            append_str_128(status_buf, " ");
            append_str_128(status_buf, kui::tr(ui, "sources", "个来源"));
        },
        .Writing => { append_str_128(status_buf, kui::tr(ui, "Writing", "正在撰写")); },
        .Stopped => { append_str_128(status_buf, kui::tr(ui, "Stopped", "已停止生成")); },
        .Done => {
            let txt: const u8[:] = if g_ai_answer.follow_up_idx >= 0 {
                kui::tr(ui, "Follow-up answer", "追问回答")
            } else {
                kui::tr(ui, "Answer", "回答")
            };
            append_str_128(status_buf, txt);
        },
    }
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
                .child(
                    kui_ui::text_el(ui, status_buf)
                        .text_size(12.0)
                        .font_medium()
                        .text_color(if is_streaming { p.strong } else { p.text })
                        .whitespace_nowrap()
                )
        );
    if g_ai_answer.follow_up_idx >= 0 {
        phase_row = phase_row.child(
            kui_ui::div(ui)
                .id_u64(back_eid)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Back to main answer", "返回原问题"))
                .tab_index(0)
                .h(26.0)
                .px_pad(8.0)
                .rounded(6.0)
                .hover_bg(p.hover)
                .cursor_pointer()
                .flex_none()
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Undo, 12.5, p.text))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Back to main answer", "返回原问题"))
                        .text_size(12.0)
                        .font_medium()
                        .text_color(p.text)
                        .whitespace_nowrap()
                )
        );
    }

    // 4. Inline citation preview popover.
    let has_popover = g_ai_answer.active_cite_chip >= 0 && g_ai_answer.active_cite_count > 0;
    var pop_card = kui_ui::div(ui)
        .mb(8.0)
        .p(8.0)
        .rounded(9.0)
        .bg(if p.dark { kui_ui::rgb(0x222226) } else { kui_ui::rgb(0xffffff) })
        .border_1()
        .border_color(p.line_strong)
        .shadow_md()
        .flex_col()
        .gap(6.0);
    if has_popover {
        for k in 0..g_ai_answer.active_cite_count {
            let src_n = g_ai_answer.active_cites[k];
            if src_n >= 1 && src_n <= sources.len {
                let src = sources[src_n - 1];
                var num_tag: u8[..128] = [];
                append_str_128(num_tag, "[");
                append_i64_128(num_tag, src_n);
                append_str_128(num_tag, "]");
                pop_card = pop_card.child(
                    kui_ui::div(ui)
                        .p(7.0)
                        .rounded(6.0)
                        .bg(p.subtle)
                        .flex_col()
                        .gap(3.0)
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .items_center()
                                .gap(6.0)
                                .child(kui::pro_app_tile(ui, src.icon, 15.0))
                                .child(kui_ui::text_el(ui, src.name).text_size(11.5).font_medium().text_color(p.text).whitespace_nowrap())
                                .child(
                                    kui_ui::div(ui)
                                        .px_pad(4.0)
                                        .rounded(4.0)
                                        .bg(p.chip)
                                        .child(kui_ui::text_el(ui, num_tag).text_size(10.0).font_medium().text_color(p.blue).whitespace_nowrap())
                                )
                        )
                        .child(kui_ui::text_el(ui, src.title).text_size(12.5).font_medium().text_color(p.strong))
                        .child(kui_ui::text_el(ui, src.snippet).text_size(11.5).line_height(16.5).text_color(p.text))
                );
            }
        }
    }

    // 5. Streamed answer prose + inline citation chips.
    var answer_col = kui_ui::div(ui).w_full().flex_col().gap(8.0);
    var token_cursor: i64 = 0;
    var render_chip_idx: i64 = 0;
    for bi in 0..blocks.len {
        if token_cursor >= visible_tokens { break; }
        let blk = blocks[bi];
        var wrap = kui_ui::div(ui)
            .w_full()
            .flex_row()
            .flex_wrap()
            .items_center()
            .gap_x(4.0)
            .gap_y(3.0);
        for ti in 0..blk.tokens.len {
            if token_cursor >= visible_tokens { break; }
            token_cursor += 1;
            let tok = blk.tokens[ti];
            if tok.is_cite {
                let is_chip_act = g_ai_answer.active_cite_chip == render_chip_idx;
                var is_lit = is_chip_act;
                for ck in 0..tok.cite_count {
                    if is_source_lit(g_ai_answer.hovered_source, g_ai_answer.active_cite_count, g_ai_answer.active_cites, tok.cites[ck]) {
                        is_lit = true;
                    }
                }
                let first_n = tok.cites[0];
                let lead_name: const u8[:] = if first_n >= 1 && first_n <= sources.len {
                    sources[first_n - 1].name
                } else {
                    "Source"
                };
                var sfx: u8[..128] = [];
                if tok.cite_count > 1 {
                    append_str_128(sfx, "+");
                    append_i64_128(sfx, tok.cite_count - 1);
                } else {
                    append_str_128(sfx, "[");
                    append_i64_128(sfx, first_n);
                    append_str_128(sfx, "]");
                }
                let pill_bg = if is_lit {
                    p.accent_soft
                } else if p.dark {
                    kui_ui::rgb(0x27272b)
                } else {
                    kui_ui::rgb(0xf2f2f4)
                };
                let ceid = kui_ui::eid_index(cite_base_eid, bi * 100 + ti);
                wrap = wrap.child(
                    kui_ui::div(ui)
                        .id_u64(ceid)
                        .role(kgpui::Role.Button)
                        .aria_label(lead_name)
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
                            kui_ui::text_el(ui, lead_name)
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
                render_chip_idx += 1;
            } else {
                var wt = kui_ui::text_el(ui, tok.text)
                    .text_size(13.5)
                    .line_height(21.0)
                    .text_color(if tok.bold { p.strong } else { p.ink });
                if tok.bold { wt = wt.font_semibold(); }
                wrap = wrap.child(wt);
            }
        }
        if g_ai_answer.phase == AiAnswerPhase.Writing && token_cursor >= visible_tokens {
            wrap = wrap.child(
                kui_ui::div(ui)
                    .ml(2.0)
                    .size(6.0)
                    .flex_none()
                    .rounded(1.5)
                    .bg(p.blue.opacity(pulse_alpha))
            );
        }
        if blk.is_bullet {
            answer_col = answer_col.child(
                kui_ui::div(ui)
                    .w_full()
                    .pl(4.0)
                    .flex_row()
                    .items_start()
                    .gap(8.0)
                    .child(kui_ui::div(ui).mt(8.0).size(4.5).flex_none().rounded_full().bg(p.faint))
                    .child(kui_ui::div(ui).flex_1().min_w(0.0).child(wrap))
            );
        } else {
            answer_col = answer_col.child(wrap);
        }
    }
    if g_ai_answer.phase == AiAnswerPhase.Reading {
        answer_col = answer_col.child(
            kui_ui::div(ui)
                .h(20.0)
                .flex_row()
                .items_center()
                .child(kui_ui::div(ui).size(6.0).rounded(1.5).bg(p.blue))
        );
    }

    // 6. Related follow-ups section.
    let show_follow_ups = !is_streaming;
    var follow_col = kui_ui::div(ui)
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
    for fi in 0..follow_ups.len {
        let feid = kui_ui::eid_index(follow_base_eid, fi);
        let is_hov = ui.is_hovered(feid);
        follow_col = follow_col.child(
            kui_ui::div(ui)
                .w_full()
                .border_t_1()
                .border_color(p.line)
                .pt(2.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(feid)
                        .role(kgpui::Role.Button)
                        .aria_label(follow_ups[fi].question)
                        .tab_index(0)
                        .w_full()
                        .min_h(33.0)
                        .py_pad(6.0)
                        .px_pad(6.0)
                        .rounded(6.0)
                        .hover_bg(p.hover)
                        .cursor_pointer()
                        .focus_ring(p.focus)
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(10.0)
                        .child(
                            kui_ui::text_el(ui, follow_ups[fi].question)
                                .flex_1()
                                .min_w(0.0)
                                .text_size(13.0)
                                .text_color(p.ink)
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_none()
                                .child(kui::pro_icon(ui, kui::ProIcon.ArrowRight, 13.5, if is_hov { p.strong } else { p.text }))
                        )
                )
        );
    }

    // 7. Footer toolbar.
    let footer = if is_streaming {
        var tok_lbl: u8[..128] = [];
        append_i64_128(tok_lbl, visible_tokens);
        append_str_128(tok_lbl, "/");
        append_i64_128(tok_lbl, total_tokens);
        append_str_128(tok_lbl, " tokens");
        kui_ui::div(ui)
            .h(44.0)
            .px_pad(16.0)
            .border_t_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .justify_between()
            .child(
                kui_ui::div(ui)
                    .id_u64(stop_eid)
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Stop generating", "停止生成"))
                    .tab_index(0)
                    .h(28.0)
                    .px_pad(10.0)
                    .rounded(6.0)
                    .bg(p.card)
                    .hover_bg(p.hover)
                    .border_1()
                    .border_color(p.line_strong)
                    .cursor_pointer()
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(kui_ui::div(ui).size(8.0).rounded(2.0).bg(p.ink))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Stop", "停止")).text_size(12.5).font_medium().text_color(p.strong).whitespace_nowrap())
            )
            .child(kui_ui::text_el(ui, tok_lbl).text_size(11.5).text_color(p.muted).whitespace_nowrap())
    } else {
        let is_up = g_ai_answer.feedback == AiAnswerFeedback.Up;
        let is_down = g_ai_answer.feedback == AiAnswerFeedback.Down;
        var ver_lbl: u8[..128] = [];
        append_i64_128(ver_lbl, g_ai_answer.active_version + 1);
        append_str_128(ver_lbl, "/2");

        var left_bar = kui_ui::div(ui).flex_row().items_center().gap(3.0);

        var copy_btn = kui_ui::div(ui)
            .id_u64(copy_eid)
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Copy answer", "复制回答"))
            .tab_index(0)
            .h(28.0)
            .px_pad(if just_copied { 8.0 } else { 7.0 })
            .rounded(6.0)
            .bg(if just_copied { p.green_soft } else { kgpui::transparent_black() })
            .hover_bg(p.hover)
            .cursor_pointer()
            .flex_none()
            .flex_row()
            .items_center()
            .gap(5.0)
            .child(kui::pro_icon(ui, if just_copied { kui::ProIcon.Check } else { kui::ProIcon.Copy }, 14.5, if just_copied { p.green } else { p.text }));
        if just_copied {
            copy_btn = copy_btn.child(kui_ui::text_el(ui, kui::tr(ui, "Copied", "已复制")).text_size(12.0).font_medium().text_color(p.green_ink).whitespace_nowrap());
        }
        left_bar = left_bar.child(copy_btn);

        left_bar = left_bar.child(
            kui_ui::div(ui)
                .id_u64(regen_eid)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Regenerate answer", "重新生成回答"))
                .tab_index(0)
                .size(28.0).flex_none().rounded(6.0).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 14.5, p.text))
        );

        var up_btn = kui_ui::div(ui)
            .id_u64(up_eid)
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Good answer", "回答有帮助"))
            .tab_index(0)
            .h(28.0)
            .px_pad(if is_up { 8.0 } else { 7.0 })
            .rounded(6.0)
            .bg(if is_up { p.green_soft } else { kgpui::transparent_black() })
            .hover_bg(p.hover)
            .cursor_pointer()
            .flex_none()
            .flex_row()
            .items_center()
            .gap(5.0);
        if is_up {
            up_btn = up_btn
                .child(kui::pro_icon(ui, kui::ProIcon.Check, 14.5, p.green))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Helpful", "已赞")).text_size(12.0).font_medium().text_color(p.green_ink).whitespace_nowrap());
        } else {
            up_btn = up_btn.child(kui::pro_svg(ui, SVG_THUMB_UP, 15.0, 24.0, p.text));
        }
        left_bar = left_bar.child(up_btn);

        left_bar = left_bar.child(
            kui_ui::div(ui)
                .id_u64(down_eid)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Poor answer", "回答需改进"))
                .tab_index(0)
                .size(28.0).flex_none().rounded(6.0)
                .bg(if is_down { p.chip } else { kgpui::transparent_black() })
                .hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(kui::pro_svg(ui, SVG_THUMB_DOWN, 15.0, 24.0, if is_down { p.amber_ink } else { p.text }))
        );

        if g_ai_answer.follow_up_idx < 0 {
            left_bar = left_bar.child(
                kui_ui::div(ui)
                    .ml(4.0).h(24.0).px_pad(4.0).flex_none().rounded(6.0).bg(p.chip)
                    .flex_row().items_center().gap(2.0)
                    .child(
                        kui_ui::div(ui)
                            .id_u64(prev_v_eid).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Previous version", "上一版本")).tab_index(0)
                            .size(18.0).rounded(4.0).hover_bg(p.hover).cursor_pointer()
                            .flex_row().items_center().justify_center()
                            .child(kui::pro_icon(ui, kui::ProIcon.ChevronLeft, 12.0, p.text))
                    )
                    .child(kui_ui::text_el(ui, ver_lbl).px_pad(3.0).text_size(11.0).font_medium().text_color(p.text).whitespace_nowrap())
                    .child(
                        kui_ui::div(ui)
                            .id_u64(next_v_eid).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Next version", "下一版本")).tab_index(0)
                            .size(18.0).rounded(4.0).hover_bg(p.hover).cursor_pointer()
                            .flex_row().items_center().justify_center()
                            .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 12.0, p.text))
                    )
            );
        }

        var right_note: u8[..128] = [];
        if g_ai_answer.picked_reason >= 0 && g_ai_answer.picked_reason < 4 {
            append_str_128(right_note, kui::tr(ui, "Feedback noted", "已记录反馈"));
            append_str_128(right_note, ": ");
            append_str_128(right_note, reason_label(g_ai_answer.picked_reason));
        } else {
            append_str_128(right_note, kui::tr(ui, "Answered in 3.4s", "用时 3.4s"));
        }

        kui_ui::div(ui)
            .min_h(44.0)
            .px_pad(16.0)
            .py_pad(6.0)
            .border_t_1()
            .border_color(p.line)
            .flex_row()
            .flex_wrap()
            .items_center()
            .justify_between()
            .gap(8.0)
            .child(left_bar)
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .child(kui_ui::text_el(ui, right_note).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                    .child(
                        kui_ui::div(ui)
                            .id_u64(replay_eid)
                            .role(kgpui::Role.Button)
                            .aria_label(kui::tr(ui, "Replay", "重播"))
                            .tab_index(0)
                            .h(26.0).px_pad(8.0).flex_none().rounded(6.0).hover_bg(p.hover).cursor_pointer()
                            .flex_row().items_center().gap(5.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Play, 12.0, p.text))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Replay", "重播")).text_size(12.0).font_medium().text_color(p.text).whitespace_nowrap())
                    )
            )
    };

    var inner_body = kui_ui::div(ui)
        .p(if compact { 16.0 } else { 20.0 })
        .pb(16.0)
        .flex_col()
        .child(
            kui_ui::text_el(ui, active_question)
                .mb(14.0)
                .text_size(15.0)
                .line_height(22.0)
                .font_medium()
                .text_color(p.strong)
        )
        .child(sources_grid)
        .child(phase_row);
    if has_popover { inner_body = inner_body.child(pop_card); }
    inner_body = inner_body.child(answer_col);
    if show_follow_ups { inner_body = inner_body.child(follow_col); }

    var card_shell = kui_ui::div(ui)
        .w_full()
        .max_w(640.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .shadow_md()
        .flex_col()
        .child(inner_body)
        .child(footer);

    if reasons_t > 0.04 {
        var r_row = kui_ui::div(ui)
            .w_full()
            .px_pad(16.0)
            .pb(12.0)
            .pt(2.0)
            .opacity(reasons_t)
            .flex_row()
            .flex_wrap()
            .gap(6.0);
        for ri in 0..4 {
            let reid = kui_ui::eid_index(reason_base_eid, ri);
            let active = g_ai_answer.picked_reason == ri;
            r_row = r_row.child(
                kui_ui::div(ui)
                    .id_u64(reid)
                    .role(kgpui::Role.Button)
                    .aria_label(reason_label(ri))
                    .tab_index(0)
                    .h(27.0)
                    .px_pad(10.0)
                    .flex_none()
                    .rounded(6.0)
                    .bg(if active { p.accent_soft } else { kgpui::transparent_black() })
                    .hover_bg(p.chip)
                    .border_1()
                    .border_color(if active { p.blue.opacity(0.45) } else { p.line_strong })
                    .cursor_pointer()
                    .flex_row()
                    .items_center()
                    .child(
                        kui_ui::text_el(ui, reason_label(ri))
                            .text_size(12.0)
                            .font_medium()
                            .text_color(if active { p.blue } else { p.text })
                            .whitespace_nowrap()
                    )
            );
        }
        card_shell = card_shell.child(r_row);
    }

    var root = kui_ui::div(ui)
        .id_u64(base_eid)
        .role(kgpui::Role.Region)
        .aria_label(active_question)
        .w_full()
        .min_w(0.0)
        .p(if compact { 12.0 } else { 16.0 })
        .flex_col()
        .items_center()
        .gap(10.0)
        .child(card_shell);

    if show_toast {
        root = root.child(kui::pro_toast_banner(ui, g_ai_answer.toast_msg, p.green));
    }
    root
}
