// SpeculativeDecoding — Interactive speculative decoding explainer with seeded draft/target simulation,
// animated verification sweep, rejected strike-through & target replacement, target-only comparison,
// speedup / acceptance / tokens-per-pass stats, and draft-length slider (2..8).
// Exact 1:1 pure-K source-to-source port of KUI registry/src/components/speculative_decoding.rs
// and apps/story/src/extra_story/speculative.rs.

namespace kui_speculative_decoding;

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
import components.pro_chrome;

let STAGGER: f32 = 0.020;
let FLIGHT: f32 = 0.26;

struct DecodeToken {
    text_en: u8[..24] = [],
    text_zh: u8[..24] = [],
    ease: f32 = 0.85,
    has_miss: bool = false,
    miss_en: u8[..24] = [],
    miss_zh: u8[..24] = [],
}

struct DecodeRound {
    draft_count: i64 = 0,
    draft_en: u8[..24][8] = [[]; 8],
    draft_zh: u8[..24][8] = [[]; 8],
    accepted: i64 = 0,
    has_target: bool = false,
    target_en: u8[..24] = [],
    target_zh: u8[..24] = [],
}

enum DecodeStatus {
    Ready,
    Loading,
    Failed,
}

struct DecodeStats {
    passes: i64 = 0,
    drafted: i64 = 0,
    accepted: i64 = 0,
    tokens: i64 = 0,
    acceptance: f32 = 0.0,
    tokens_per_pass: f32 = 0.0,
    speedup: f32 = 0.0,
}

struct Beat {
    start: f32 = 0.0,
    drafted: f32 = 0.0,
    swept: f32 = 0.0,
    end: f32 = 0.0,
    first_token: i64 = 0,
    token_count: i64 = 0,
}

struct OutputToken {
    text_en: u8[..24] = [],
    text_zh: u8[..24] = [],
    draft: bool = false,
    start: f32 = 0.0,
}

struct Plan {
    beats: Beat[..32] = [],
    tokens: OutputToken[..48] = [],
    totals: DecodeStats[..32] = [],
}

struct ModelPaint {
    draft: kgpui::Hsla,
    target: kgpui::Hsla,
    theme: kui::Paint,
}

struct Moment {
    time: f32 = 0.0,
    round: Beat = Beat {},
    reduced: bool = false,
}

root struct SpeculativeDecoding {
    initialized: bool = false,
    tokens: DecodeToken[>..] = [],
    rounds: DecodeRound[>..] = [],
    plan: Plan = Plan { .. },
    status: DecodeStatus = DecodeStatus.Ready,
    compare: bool = false,
    draft_length: i64 = 4,
    seed: u64 = 12,
    elapsed: f32 = 0.0,
    has_last_frame: bool = false,
    last_frame_secs: f64 = 0.0,
    playing: bool = true,
    started: bool = true,
    completed: bool = false,
    draft_cost: f32 = 0.1,
    pass_dur: f32 = 0.64,
    compare_knob: kui_ui::Slide = kui_ui::Slide {},
    compare_height: kui_ui::Slide = kui_ui::Slide {},
}

fn set_u8_24(dst: u8[..24]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 24) { dst.push(s[i]); }
}

fn trim_leading_space(s: const u8[:]) -> const u8[:] {
    if s.len > 0 && s[0] == ' ' { return s[1..s.len]; }
    s
}

fn make_tok(en: const u8[:], zh: const u8[:], has_miss: bool, men: const u8[:], mzh: const u8[:]) -> DecodeToken {
    var t = DecodeToken {
        ease: if has_miss { 0.0 } else { 1.0 },
        has_miss: has_miss,
        ..
    };
    set_u8_24(t.text_en, en);
    set_u8_24(t.text_zh, zh);
    if has_miss {
        set_u8_24(t.miss_en, men);
        set_u8_24(t.miss_zh, mzh);
    }
    t
}

fn simulate_rounds(tokens: const DecodeToken[:], length: i64, seed: u64, out: DecodeRound[>..]&) {
    out.resize(0);
    var cursor: i64 = 0;
    var random: u64 = seed;
    while cursor < tokens.len {
        let count = min(length, tokens.len - cursor - 1);
        var r = DecodeRound { draft_count: count, accepted: 0, has_target: false, .. };
        var acc: i64 = 0;
        for offset in 0..count {
            let tok = tokens[cursor + offset];
            random = random * 6364136223846793005 + 1442695040888963407;
            let chance = ((random >> 40) as f32) / 16777216.0;
            if chance < tok.ease {
                set_u8_24(r.draft_en[offset], tok.text_en);
                set_u8_24(r.draft_zh[offset], tok.text_zh);
                if acc == offset { acc += 1; }
            } else {
                if tok.has_miss {
                    set_u8_24(r.draft_en[offset], tok.miss_en);
                    set_u8_24(r.draft_zh[offset], tok.miss_zh);
                } else {
                    set_u8_24(r.draft_en[offset], " …");
                    set_u8_24(r.draft_zh[offset], "…");
                }
            }
        }
        r.accepted = min(acc, count);
        cursor += r.accepted;
        r.has_target = true;
        set_u8_24(r.target_en, tokens[cursor].text_en);
        set_u8_24(r.target_zh, tokens[cursor].text_zh);
        out.push(r);
        cursor += 1;
    }
}

fn build_plan(rounds: const DecodeRound[:], pass_dur: f32, draft_cost: f32, plan: Plan&) {
    plan.beats.resize(0);
    plan.tokens.resize(0);
    plan.totals.resize(0);
    var stats = DecodeStats {};
    plan.totals.push(stats);
    var start: f32 = 0.0;
    for ri in 0..rounds.len {
        let r = rounds[ri];
        let acc = min(r.accepted, r.draft_count);
        let t_add: i64 = if r.has_target { 1 } else { 0 };
        let count = acc + t_add;
        let drafted = start + r.draft_count * pass_dur * draft_cost;
        let swept = drafted + pass_dur * 0.60;
        let end = max(drafted + pass_dur, swept + FLIGHT + max(0, count - 1) * STAGGER);
        let first_tok = plan.tokens.len;
        plan.beats.push(Beat {
            start: start,
            drafted: drafted,
            swept: swept,
            end: end,
            first_token: first_tok,
            token_count: count,
        });
        for slot in 0..acc {
            var ot = OutputToken { draft: true, start: swept + slot * STAGGER, .. };
            set_u8_24(ot.text_en, r.draft_en[slot]);
            set_u8_24(ot.text_zh, r.draft_zh[slot]);
            plan.tokens.push(ot);
        }
        if r.has_target {
            var ot = OutputToken { draft: false, start: swept + acc * STAGGER, .. };
            set_u8_24(ot.text_en, r.target_en);
            set_u8_24(ot.text_zh, r.target_zh);
            plan.tokens.push(ot);
        }
        stats.passes += 1;
        stats.drafted += r.draft_count;
        stats.accepted += acc;
        stats.tokens += count;
        stats.acceptance = stats.accepted / max(1.0, stats.drafted as f32);
        stats.tokens_per_pass = stats.tokens / max(1.0, stats.passes as f32);
        stats.speedup = stats.tokens / max(0.01, stats.passes + stats.drafted * draft_cost);
        plan.totals.push(stats);
        start = end;
    }
}

fn plan_end(plan: const Plan&) -> f32 {
    if plan.beats.len == 0 { return 0.0; }
    plan.beats[plan.beats.len - 1].end
}

fn total_end(st: const SpeculativeDecoding&) -> f32 {
    let pe = plan_end(st.plan);
    if st.compare {
        return max(pe, st.plan.tokens.len * st.pass_dur);
    }
    pe
}

fn plan_passed(plan: const Plan&, time: f32) -> i64 {
    var cnt: i64 = 0;
    for i in 0..plan.beats.len {
        if plan.beats[i].end <= time { cnt += 1; } else { break; }
    }
    cnt
}

fn moment_proposal(m: Moment, idx: i64, draft_len: i64) -> f32 {
    let step = (m.round.drafted - m.round.start) / max(1.0, draft_len as f32);
    let age = m.time - m.round.start - idx * step;
    if m.reduced { return if age >= 0.0 { 1.0 } else { 0.0 }; }
    kui_ui::standard_ease(kui_ui::clamp01(age / max(0.05, step)))
}

fn moment_sweep(m: Moment, idx: i64, draft_len: i64) -> f32 {
    let denom = max(0.001, m.round.swept - m.round.drafted);
    let sw = kui_ui::clamp01((m.time - m.round.drafted) / denom * max(1.0, draft_len as f32) - idx);
    if m.reduced { return if sw >= 1.0 { 1.0 } else { 0.0 }; }
    sw
}

fn moment_landing(m: Moment, start: f32) -> f32 {
    let prog = kui_ui::clamp01((m.time - start) / FLIGHT);
    if m.reduced { return if m.time >= start { 1.0 } else { 0.0 }; }
    prog
}

fn replan(st: SpeculativeDecoding&) {
    simulate_rounds(st.tokens, st.draft_length, st.seed, st.rounds);
    build_plan(st.rounds, st.pass_dur, st.draft_cost, st.plan);
}

fn init_spec(st: SpeculativeDecoding&) {
    if st.initialized { return; }
    st.initialized = true;
    st.tokens.resize(0);
    // Exact 22 bilingual tokens from speculative_decoding.rs `default_tokens`
    st.tokens.push(make_tok("Your", "你的", false, "", ""));
    st.tokens.push(make_tok(" preview", "预览", false, "", ""));
    st.tokens.push(make_tok(" deploy", "部署", true, " build", "构建"));
    st.tokens.push(make_tok(" finished", "完成", false, "", ""));
    st.tokens.push(make_tok(" in", "耗时", false, "", ""));
    st.tokens.push(make_tok(" 42", "42", true, " 38", "38"));
    st.tokens.push(make_tok(" seconds", "秒", false, "", ""));
    st.tokens.push(make_tok(",", "，", false, "", ""));
    st.tokens.push(make_tok(" and", "且", false, "", ""));
    st.tokens.push(make_tok(" all", "全部", false, "", ""));
    st.tokens.push(make_tok(" 318", "318", false, "", ""));
    st.tokens.push(make_tok(" checks", "项检查", false, "", ""));
    st.tokens.push(make_tok(" passed", "已通过", false, "", ""));
    st.tokens.push(make_tok(",", "，", false, "", ""));
    st.tokens.push(make_tok(" so", "所以", false, "", ""));
    st.tokens.push(make_tok(" the", "这个", false, "", ""));
    st.tokens.push(make_tok(" branch", "分支", true, " build", "构建"));
    st.tokens.push(make_tok(" is", "已经", false, "", ""));
    st.tokens.push(make_tok(" ready", "可以", false, "", ""));
    st.tokens.push(make_tok(" to", "进行", false, "", ""));
    st.tokens.push(make_tok(" merge", "合并", false, "", ""));
    st.tokens.push(make_tok(".", "。", false, "", ""));

    st.draft_length = 4;
    st.seed = 12;
    st.draft_cost = 0.1;
    st.pass_dur = 0.64;
    st.compare = false;
    st.compare_knob = kui_ui::slide_new(0.0);
    st.compare_height = kui_ui::slide_new(0.0);
    replan(st);
    // Start mid-way through Round 1 sweep so users immediately see draft tokens, checkmarks,
    // rejection strike-through, target replacement, and live output streaming!
    st.started = true;
    st.playing = true;
    st.elapsed = 1.48;
    st.completed = false;
}

fn format_1dec(val: f32) -> u8[..16] {
    let sc = (max(0.0, val) * 10.0 + 0.5) as i64;
    let w = sc / 10;
    let f = sc % 10;
    var out: u8[..16] = [];
    let s = str(w, ".", f);
    for i in 0..min(s.len, 16) { out.push(s[i]); }
    out
}

fn render(st: SpeculativeDecoding&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let radius = kui::surface_radius();
    let rm = kui::disabled_motion();
    let now = kui_ui::now_secs();
    let colors = ModelPaint {
        draft: if ui.dark_mode { kui_ui::rgb(0xb990f5) } else { kui_ui::rgb(0x7941a5) },
        target: if ui.dark_mode { kui_ui::rgb(0x6dbbff) } else { kui_ui::rgb(0x187bb4) },
        theme: p,
    };
    let base = kui_ui::eid_hash("speculative-decoding");

    // Handle Play/Pause, Restart, Compare switch, Draft length buttons (2..8)
    let play_id = kui_ui::eid_hash("decode-play");
    let restart_id = kui_ui::eid_hash("decode-restart");
    let compare_id = kui_ui::eid_hash("decode-compare");

    if ui.was_clicked(play_id) {
        if !st.playing && st.elapsed >= total_end(st) {
            st.elapsed = 0.0;
            st.completed = false;
        }
        st.playing = !st.playing;
        st.started = true;
        st.has_last_frame = false;
    }
    if ui.was_clicked(restart_id) {
        st.elapsed = 0.0;
        st.completed = false;
        st.started = true;
        st.playing = true;
        st.has_last_frame = false;
    }
    if ui.was_clicked(compare_id) {
        st.compare = !st.compare;
        if st.completed && st.compare && st.elapsed < total_end(st) {
            st.playing = true;
            st.has_last_frame = false;
        }
    }
    for dl in 2..9 {
        let dl_id = kui_ui::eid_index(base, 40 + dl);
        if ui.was_clicked(dl_id) && st.draft_length != dl {
            st.draft_length = dl;
            replan(st);
            st.elapsed = 0.0;
            st.completed = false;
            st.started = true;
            st.playing = true;
            st.has_last_frame = false;
        }
    }

    // Advance simulation clock
    if st.playing && !rm {
        if st.has_last_frame {
            var dt = (now - st.last_frame_secs) as f32;
            if dt < 0.0 { dt = 0.0; }
            if dt > 0.05 { dt = 0.05; }
            st.elapsed = min(total_end(st), st.elapsed + dt);
        }
        st.last_frame_secs = now;
        st.has_last_frame = true;
        if !st.completed && st.elapsed >= plan_end(st.plan) {
            st.completed = true;
        }
        if st.elapsed < total_end(st) {
            ui.request_animation_frame();
        } else {
            st.playing = false;
        }
    } else {
        st.has_last_frame = false;
    }

    let narrow = ui.viewport_w < 580.0;
    let stacked_lanes = ui.viewport_w < 640.0;
    let pad_px: f32 = if narrow { 16.0 } else { 20.0 };
    let time = st.elapsed;
    let done = plan_passed(st.plan, time);
    let finished = st.completed;
    let has_active = done < st.plan.beats.len;
    let totals = st.plan.totals[min(done, st.plan.totals.len - 1)];
    let baseline = min(st.plan.tokens.len, floor(time / st.pass_dur) as i64);

    // Dynamic bilingual status description matching upstream lines 1425-1489
    let is_zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    var status_buf: u8[..96] = [];
    if finished && st.compare && baseline < st.plan.tokens.len {
        let s = if is_zh { str("推测解码已用 ", done, " 次验证完成，仅目标模型仍在写入") }
                else { str("Speculation done in ", done, " passes, target alone still writing") };
        for i in 0..min(s.len, 96) { status_buf.push(s[i]); }
    } else if finished {
        let s = if is_zh { str("完成 · ", done, " 次目标验证") } else { str("Done in ", done, " target passes") };
        for i in 0..min(s.len, 96) { status_buf.push(s[i]); }
    } else if !st.playing {
        let s = kui::tr(ui, "Paused", "已暂停");
        for i in 0..min(s.len, 96) { status_buf.push(s[i]); }
    } else if has_active {
        let r = st.rounds[done];
        let b = st.plan.beats[done];
        let ln = r.draft_count;
        let acc = min(r.accepted, ln);
        let s = if is_zh {
            if time < b.drafted { str("草稿模型提出 ", ln, " 个 token") }
            else if time < b.swept { str("目标模型一次验证 ", ln, " 个 token") }
            else { str("接受 ", acc, " / ", ln, " · 目标模型写入答案") }
        } else {
            if time < b.drafted { str("Draft model proposes ", ln, " tokens") }
            else if time < b.swept { str("Target checks all ", ln, " in one pass") }
            else if acc < ln { str(acc, " of ", ln, " accepted, target replaces the first miss") }
            else { str(acc, " of ", ln, " accepted, target adds the next token") }
        };
        for i in 0..min(s.len, 96) { status_buf.push(s[i]); }
    } else {
        let s = kui::tr(ui, "Ready to replay", "准备回放");
        for i in 0..min(s.len, 96) { status_buf.push(s[i]); }
    }

    // Header actions
    let play_lbl = if st.playing { kui::tr(ui, "Pause", "暂停") } else { kui::tr(ui, "Play", "播放") };
    let actions = kui_ui::div(ui)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .id_u64(play_id)
                .role(kgpui::Role.Button)
                .aria_label(play_lbl)
                .tab_index(0)
                .size(32.0)
                .flex_none()
                .rounded_full()
                .bg(p.panel)
                .border_1()
                .border_color(p.line)
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui::glyph_icon(ui, if st.playing { kui::Glyph.Pause } else { kui::Glyph.Play }, 14.0, p.secondary))
        )
        .child(
            kui_ui::div(ui)
                .id_u64(restart_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Restart", "重新开始"))
                .tab_index(0)
                .size(32.0)
                .flex_none()
                .rounded_full()
                .bg(p.panel)
                .border_1()
                .border_color(p.line)
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui::glyph_icon(ui, kui::Glyph.Undo, 14.0, p.secondary))
        );

    // Lane labels (Draft model / Target model)
    var lane_names = kui_ui::div(ui)
        .flex_none()
        .gap(if stacked_lanes { 18.0 } else { 8.0 });
    if stacked_lanes { lane_names = lane_names.w_full().flex_row().flex_wrap(); }
    else { lane_names = lane_names.w(120.0).flex_col(); }
    lane_names = lane_names
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(8.0)
                .min_h(32.0)
                .child(kui_ui::div(ui).size(7.0).flex_none().rounded_full().bg(colors.draft))
                .child(
                    kui_ui::div(ui).flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Draft model", "草稿模型")).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Small, fast", "小而快")).text_size(11.5).text_color(p.secondary).whitespace_nowrap())
                )
        )
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(8.0)
                .min_h(32.0)
                .child(kui_ui::div(ui).size(7.0).flex_none().rounded_full().bg(colors.target))
                .child(
                    kui_ui::div(ui).flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Target model", "目标模型")).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Large", "大型")).text_size(11.5).text_color(p.secondary).whitespace_nowrap())
                )
        );

    // Active round draft + verification columns
    let cur_beat = if has_active { st.plan.beats[done] } else { Beat { start: 0.0, drafted: 0.0, swept: 0.01, end: 0.01, .. } };
    let moment = Moment { time: time, round: cur_beat, reduced: rm };

    var lane_content = kui_ui::div(ui).flex_1().w_full().min_w(0.0).min_h(72.0);
    if has_active && st.started {
        let r = st.rounds[done];
        let acc = min(r.accepted, r.draft_count);
        let cols = max(r.draft_count, acc + (if r.has_target { 1 } else { 0 }));
        var col_row = kui_ui::div(ui).w_full().flex_row().flex_wrap().items_start().gap(6.0);
        for ci in 0..cols {
            let prop = moment_proposal(moment, ci, r.draft_count);
            let sw = moment_sweep(moment, ci, r.draft_count);
            let vis = if ci > acc { prop * (1.0 - sw * 0.68) } else { prop };
            let discarded = ci > acc && sw >= 1.0;
            let rejected = ci == acc && sw > 0.0 && ci < r.draft_count;
            let has_tgt = ci == acc && r.has_target;
            let sweep_col = if rejected { p.danger } else { colors.target };
            let tgt_rev = if has_tgt && ci == r.draft_count {
                kui_ui::clamp01((time - cur_beat.swept + 0.12) / 0.12)
            } else {
                sw
            };

            // Top draft cell
            var top_cell = kui_ui::div(ui).w_full().h(32.0);
            if ci < r.draft_count {
                let raw_lbl: const u8[:] = if is_zh { r.draft_zh[ci] } else { r.draft_en[ci] };
                let lbl = trim_leading_space(raw_lbl);
                var inner_lbl = kui_ui::div(ui)
                    .relative()
                    .child(kui_ui::text_el(ui, lbl).text_size(13.0).text_color(p.ink).whitespace_nowrap());
                if rejected {
                    inner_lbl = inner_lbl.child(
                        kui_ui::div(ui).absolute().left(0.0).top(10.0).w_pct(sw).h(1.5).bg(p.danger)
                    );
                }
                top_cell = kui_ui::div(ui)
                    .w_full()
                    .h(32.0)
                    .px_pad(10.0)
                    .rounded(radius)
                    .bg(p.stage)
                    .opacity(max(0.08, vis))
                    .overflow_hidden()
                    .flex_row()
                    .items_center()
                    .child(inner_lbl);
            }

            // Bottom target verification cell
            var bot_cell = kui_ui::div(ui)
                .relative()
                .w_full()
                .h(32.0)
                .px_pad(8.0)
                .rounded(radius)
                .bg(p.panel)
                .border_1()
                .border_color(p.line)
                .overflow_hidden()
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(
                    kui_ui::div(ui)
                        .absolute()
                        .top(0.0)
                        .bottom(0.0)
                        .left(0.0)
                        .w_pct(sw)
                        .bg(p.panel.blend(sweep_col.opacity(if discarded { 0.05 } else { 0.14 })))
                );
            if !discarded && rejected {
                bot_cell = bot_cell.child(kui::glyph_icon(ui, kui::Glyph.Close, 12.0, p.danger));
            } else if !discarded && ci < acc && sw > 0.01 {
                bot_cell = bot_cell.child(kui::glyph_icon(ui, kui::Glyph.Check, 12.0, colors.target));
            }
            if has_tgt {
                let raw_t: const u8[:] = if is_zh { r.target_zh } else { r.target_en };
                let t_lbl = trim_leading_space(raw_t);
                bot_cell = bot_cell.child(
                    kui_ui::text_el(ui, t_lbl).text_size(13.0).font_medium().text_color(colors.target).opacity(max(0.05, tgt_rev)).whitespace_nowrap()
                );
            }

            col_row = col_row.child(
                kui_ui::div(ui)
                    .min_w(64.0)
                    .flex_none()
                    .flex_col()
                    .gap(6.0)
                    .child(top_cell)
                    .child(bot_cell)
            );
        }
        lane_content = lane_content.child(col_row);
    } else {
        let l1 = if finished {
            if is_zh { str("草拟 ", totals.drafted, " 个，接受 ", totals.accepted, " 个") }
            else { str(totals.drafted, " tokens drafted, ", totals.accepted, " accepted") }
        } else { str("–") };
        let l2 = if finished {
            if is_zh { str(totals.passes, " 次验证写入 ", totals.tokens, " 个 token") }
            else { str(totals.passes, " passes for ", totals.tokens, " tokens") }
        } else { str("–") };
        lane_content = lane_content.flex_col().gap(8.0)
            .child(kui_ui::div(ui).h(32.0).flex_row().items_center().child(kui_ui::text_el(ui, l1).text_size(13.0).text_color(p.secondary)))
            .child(kui_ui::div(ui).h(32.0).flex_row().items_center().child(kui_ui::text_el(ui, l2).text_size(13.0).text_color(p.secondary)));
    }

    // Speculative output strip (color-coded draft vs target underlines)
    var spec_tokens_row = kui_ui::div(ui).w_full().min_w(0.0).flex_row().flex_wrap().items_center().gap_y(3.0);
    for ti in 0..st.plan.tokens.len {
        let tok = st.plan.tokens[ti];
        let land = moment_landing(moment, tok.start);
        let op = kui_ui::clamp01((land - 0.82) / 0.18);
        let txt: const u8[:] = if is_zh { tok.text_zh } else { tok.text_en };
        let ucol = if tok.draft { colors.draft } else { colors.target };
        spec_tokens_row = spec_tokens_row.child(
            kui_ui::div(ui)
                .flex_none()
                .pb(2.0)
                .border_b_1()
                .border_color(ucol.opacity(0.68 * op))
                .opacity(op)
                .child(kui_ui::text_el(ui, txt).text_size(13.5).line_height(22.0).text_color(p.ink).whitespace_nowrap())
        );
    }

    let out_name = if st.compare { kui::tr(ui, "Speculative", "推测解码") } else { kui::tr(ui, "Output", "输出") };
    let pass_lbl = if is_zh { str(done, " 次验证") } else if done == 1 { str("1 pass") } else { str(done, " passes") };

    var out_block = kui_ui::div(ui)
        .w_full()
        .pt(14.0)
        .border_t_1()
        .border_color(p.line)
        .flex_col()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .when(narrow) { it.flex_col().gap(4.0) }
                .when(!narrow) { it.gap(16.0) }
                .items_start()
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .w(if narrow { 0.0 } else { 120.0 })
                        .when(narrow) { it.w_full().flex_row().justify_between() }
                        .when(!narrow) { it.flex_col().gap(2.0) }
                        .child(kui_ui::text_el(ui, out_name).text_size(13.5).font_medium().text_color(p.ink).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, pass_lbl).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
                )
                .child(kui_ui::div(ui).flex_1().min_w(0.0).child(spec_tokens_row))
        );

    // Optional "Target only" comparison baseline
    st.compare_height.duration(if st.compare { 1.0 } else { 0.0 }, 0.35, rm);
    let cmp_h, cmp_anim = st.compare_height.value(rm);
    if cmp_anim { ui.request_animation_frame(); }
    if cmp_h > 0.01 || st.compare {
        var base_row = kui_ui::div(ui).w_full().min_w(0.0).flex_row().flex_wrap().items_center().gap_y(3.0);
        for ti in 0..st.plan.tokens.len {
            let tok = st.plan.tokens[ti];
            let txt: const u8[:] = if is_zh { tok.text_zh } else { tok.text_en };
            let vis = ti < baseline;
            base_row = base_row.child(
                kui_ui::div(ui)
                    .flex_none()
                    .pb(2.0)
                    .border_b_1()
                    .border_color(colors.target.opacity(if vis { 0.68 } else { 0.0 }))
                    .opacity(if vis { 1.0 } else { 0.0 })
                    .child(kui_ui::text_el(ui, txt).text_size(13.5).line_height(22.0).text_color(p.ink).whitespace_nowrap())
            );
        }
        let b_pass = if is_zh { str(baseline, " 次验证") } else if baseline == 1 { str("1 pass") } else { str(baseline, " passes") };
        out_block = out_block.child(
            kui_ui::div(ui)
                .w_full()
                .max_h(120.0 * kui_ui::clamp01(cmp_h))
                .opacity(kui_ui::clamp01(cmp_h))
                .overflow_hidden()
                .flex_row()
                .when(narrow) { it.flex_col().gap(4.0) }
                .when(!narrow) { it.gap(16.0) }
                .items_start()
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .w(if narrow { 0.0 } else { 120.0 })
                        .when(narrow) { it.w_full().flex_row().justify_between() }
                        .when(!narrow) { it.flex_col().gap(2.0) }
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Target only", "仅目标模型")).text_size(13.5).font_medium().text_color(p.ink).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, b_pass).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
                )
                .child(kui_ui::div(ui).flex_1().min_w(0.0).child(base_row))
        );
    }

    // 3 Stats counters
    let sp_s = if totals.passes > 0 { str(format_1dec(totals.speedup), "×") } else { str("–") };
    let ac_s = if totals.drafted > 0 { str((totals.acceptance * 100.0 + 0.5) as i64, "%") } else { str("–") };
    let tp_s = if totals.passes > 0 { str(format_1dec(totals.tokens_per_pass)) } else { str("–") };
    let stat_fs: f32 = if narrow { 19.0 } else { 22.0 };
    let stats_row = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_start()
        .gap(14.0)
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
                .child(kui_ui::text_el(ui, sp_s).text_size(stat_fs).font_semibold().text_color(p.ink).whitespace_nowrap())
                .child(kui_ui::text_el(ui, kui::tr(ui, "Faster", "加速比")).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
                .child(kui_ui::text_el(ui, ac_s).text_size(stat_fs).font_semibold().text_color(p.ink).whitespace_nowrap())
                .child(kui_ui::text_el(ui, kui::tr(ui, "Drafts accepted", "草稿接受率")).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
                .child(kui_ui::text_el(ui, tp_s).text_size(stat_fs).font_semibold().text_color(p.ink).whitespace_nowrap())
                .child(kui_ui::text_el(ui, kui::tr(ui, "Tokens per pass", "每次验证词元")).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
        );

    // Draft length slider/selector (2..8) + Compare toggle switch
    var dl_pills = kui_ui::div(ui).flex_row().items_center().gap(4.0);
    for dl in 2..9 {
        let sel = st.draft_length == dl;
        let dl_id = kui_ui::eid_index(base, 40 + dl);
        let dtxt = str(dl);
        dl_pills = dl_pills.child(
            kui_ui::div(ui)
                .id_u64(dl_id)
                .role(kgpui::Role.Button)
                .aria_label(str(kui::tr(ui, "Draft length", "草稿长度"), " ", dl))
                .tab_index(0)
                .selected(sel)
                .size(28.0)
                .flex_none()
                .rounded(7.0)
                .bg(if sel { p.bright } else { p.stage })
                .hover_bg(if sel { kui::primary_hover(p, 0.12) } else { p.hover })
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, dtxt).text_size(12.0).font_medium().text_color(if sel { p.inverse } else { p.secondary }).whitespace_nowrap())
        );
    }

    st.compare_knob.duration(if st.compare { 1.0 } else { 0.0 }, 0.30, rm);
    let k_raw, k_anim = st.compare_knob.value(rm);
    if k_anim { ui.request_animation_frame(); }
    let knob = kui_ui::clamp01(k_raw);
    let cmp_lbl = kui::tr(ui, "Compare without speculation", "对照仅目标模型");

    let compare_switch = kui_ui::div(ui)
        .id_u64(compare_id)
        .role(kgpui::Role.Switch)
        .aria_label(cmp_lbl)
        .tab_index(0)
        .checked(st.compare)
        .flex_row()
        .items_center()
        .gap(10.0)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(
            kui_ui::div(ui)
                .relative()
                .w(40.0)
                .h(22.0)
                .flex_none()
                .rounded_full()
                .bg(p.hover.blend(p.bright.opacity(knob)))
                .child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(2.0 + 18.0 * knob)
                        .top(2.0)
                        .size(18.0)
                        .rounded_full()
                        .bg(kgpui::white())
                        .shadow_sm()
                )
        )
        .child(kui_ui::text_el(ui, cmp_lbl).text_size(13.0).text_color(p.ink).whitespace_nowrap());

    let controls_block = kui_ui::div(ui)
        .w_full()
        .pt(14.0)
        .border_t_1()
        .border_color(p.line)
        .flex_col()
        .gap(12.0)
        .child(stats_row)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .flex_wrap()
                .items_center()
                .justify_between()
                .gap(12.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(10.0)
                        .child(kui_ui::text_el(ui, str(kui::tr(ui, "Draft length", "草稿长度"), ": ", st.draft_length, " ", kui::tr(ui, "tokens", "个 token"))).text_size(12.5).text_color(p.secondary).whitespace_nowrap())
                        .child(dl_pills)
                )
                .child(compare_switch)
        );

    var lanes_row = kui_ui::div(ui).w_full().items_start().min_w(0.0);
    if stacked_lanes { lanes_row = lanes_row.flex_col().gap(10.0); } else { lanes_row = lanes_row.flex_row().gap(16.0); }
    lanes_row = lanes_row.child(lane_names).child(lane_content);

    let title_lbl = kui::tr(ui, "Speculative decoding", "推测解码");

    kui_ui::div(ui)
        .w_full()
        .p(12.0)
        .flex_col()
        .items_center()
        .justify_center()
        .child(
            kui_ui::div(ui)
                .id_u64(base)
                .role(kgpui::Role.Group)
                .aria_label(title_lbl)
                .w_full()
                .max_w(720.0)
                .p(pad_px)
                .rounded(radius)
                .border_1()
                .border_color(p.line)
                .bg(p.panel)
                .flex_col()
                .gap(14.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_start()
                        .justify_between()
                        .gap(12.0)
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w(0.0)
                                .flex_col()
                                .gap(3.0)
                                .child(kui_ui::text_el(ui, title_lbl).text_size(16.0).font_medium().text_color(p.ink))
                                .child(kui_ui::text_el(ui, status_buf).text_size(13.0).text_color(p.secondary))
                        )
                        .child(actions)
                )
                .child(lanes_row)
                .child(out_block)
                .child(controls_block)
        )
}

var g_demo: SpeculativeDecoding = SpeculativeDecoding { .. };

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    init_spec(g_demo);
    render(g_demo, ui)
}
