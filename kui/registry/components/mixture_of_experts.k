// MixtureOfExperts — Sparse expert routing diagram with live probability bars, S-curve packets, and load balance.
// Source-to-source pure-K port of KUI `registry/src/components/mixture_of_experts.rs` & `extra_story/mixture_of_experts.rs`.

namespace kui_mixture_of_experts;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.style;
import engine.state;
import engine.element;
import foundation.init;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;

struct MoeExpert {
    id: u8[..24] = [],
    name_en: u8[..24] = [],
    name_zh: u8[..24] = [],
    handles_en: u8[..48] = [],
    handles_zh: u8[..48] = [],
}

struct MoeToken {
    text: u8[..24] = [],
    scores: f32[..8] = [],
}

struct MoeChoice {
    expert: i64 = 0,
    weight: f32 = 0.0,
    dropped: bool = false,
}

struct MoeRoute {
    token: i64 = 0,
    choices: MoeChoice[..2] = [],
}

enum MoeEvent {
    Route,
    TopKChanged,
    PlaybackChanged,
}

enum Pin {
    None,
    Token,
    Expert,
}

root struct MixtureOfExperts {
    initialized: bool = false,
    experts: MoeExpert[>..] = [],
    tokens: MoeToken[>..] = [],
    routes: MoeRoute[>..] = [],
    loads: i64[>..] = [],
    has_capacity: bool = true,
    capacity: i64 = 0,
    top_k: i64 = 2,
    capacity_factor: f32 = 1.0,
    index: i64 = 0,
    elapsed: f32 = 0.0,
    last_frame_secs: f64 = 0.0,
    has_last_frame: bool = false,
    visible: bool = true,
    paused: bool = false,
    hovered: bool = false,
    pin_kind: Pin = Pin.None,
    pin_index: i64 = 0,
    simulated: bool = false,
    has_total_parameters: bool = true,
    total_parameters: f64 = 671.0,
    shared_parameters: f64 = 5.0,
    expert_parameters: f64 = 16.0,
}

fn set_u8_24(dst: u8[..24]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 24) { dst.push(s[i]); }
}

fn set_u8_48(dst: u8[..48]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 48) { dst.push(s[i]); }
}

fn make_expert(id: const u8[:], n_en: const u8[:], n_zh: const u8[:], h_en: const u8[:], h_zh: const u8[:]) -> MoeExpert {
    var e = MoeExpert {};
    set_u8_24(e.id, id);
    set_u8_24(e.name_en, n_en);
    set_u8_24(e.name_zh, n_zh);
    set_u8_48(e.handles_en, h_en);
    set_u8_48(e.handles_zh, h_zh);
    e
}

fn make_token_pair(text: const u8[:], first: i64, second: i64) -> MoeToken {
    var t = MoeToken {};
    set_u8_24(t.text, text);
    for i in 0..8 {
        var v: f32 = 0.02;
        if i == first { v = 0.67; }
        else if i == second { v = 0.21; }
        t.scores.push(v);
    }
    t
}

fn make_maya_token() -> MoeToken {
    var t = MoeToken {};
    set_u8_24(t.text, "Maya");
    t.scores.push(0.04);
    t.scores.push(0.07);
    t.scores.push(0.06);
    t.scores.push(0.46);
    t.scores.push(0.08);
    t.scores.push(0.21);
    t.scores.push(0.03);
    t.scores.push(0.05);
    t
}

fn recompute(st: MixtureOfExperts&) {
    let n = st.experts.len;
    if n == 0 {
        st.has_capacity = false;
        st.capacity = 0;
    } else {
        st.has_capacity = true;
        let raw = (st.tokens.len * st.top_k / (n as f32)) * st.capacity_factor;
        st.capacity = ceil(raw) as i64;
    }
    st.loads.resize(0);
    for _ in 0..n { st.loads.push(0); }
    st.routes.resize(0);

    for ti in 0..st.tokens.len {
        var top0_idx: i64 = -1;
        var top0_val: f32 = -1.0;
        var top1_idx: i64 = -1;
        var top1_val: f32 = -1.0;

        for ei in 0..n {
            if ei >= st.tokens[ti].scores.len { continue; }
            let v = st.tokens[ti].scores[ei];
            if v <= 0.0 { continue; }
            if v > top0_val {
                top1_idx = top0_idx;
                top1_val = top0_val;
                top0_idx = ei;
                top0_val = v;
            } else if v > top1_val {
                top1_idx = ei;
                top1_val = v;
            }
        }

        var chosen_idx: i64[..2] = [];
        var chosen_val: f32[..2] = [];
        if top0_idx >= 0 && st.top_k >= 1 {
            chosen_idx.push(top0_idx);
            chosen_val.push(top0_val);
        }
        if top1_idx >= 0 && st.top_k >= 2 {
            chosen_idx.push(top1_idx);
            chosen_val.push(top1_val);
        }

        var sum: f64 = 0.0;
        for ci in 0..chosen_val.len { sum += chosen_val[ci]; }

        var route = MoeRoute { token: ti };
        for ci in 0..chosen_idx.len {
            let ex = chosen_idx[ci];
            let dropped = st.has_capacity && st.loads[ex] >= st.capacity;
            if !dropped { st.loads[ex] += 1; }
            let w: f32 = if sum > 0.0 { (chosen_val[ci] / sum) as f32 } else { 0.0 };
            route.choices.push(MoeChoice { expert: ex, weight: w, dropped: dropped });
        }
        st.routes.push(route);
    }
}

fn init_demo(st: MixtureOfExperts&) {
    if st.initialized { return; }
    st.initialized = true;
    st.experts.resize(0);
    st.experts.push(make_expert("code", "Code", "代码", "Identifiers and syntax", "标识符与语法"));
    st.experts.push(make_expert("numbers", "Numbers", "数字", "Quantities and operators", "数量与运算符"));
    st.experts.push(make_expert("punctuation", "Punctuation", "标点", "Punctuation and delimiters", "标点与分隔符"));
    st.experts.push(make_expert("names", "Names", "名称", "Names and entities", "名称与实体"));
    st.experts.push(make_expert("grammar", "Grammar", "语法", "Sentence structure", "句子结构"));
    st.experts.push(make_expert("verbs", "Verbs", "动词", "Actions and verbs", "动作与动词"));
    st.experts.push(make_expert("dates", "Dates", "日期", "Dates and times", "日期与时间"));
    st.experts.push(make_expert("symbols", "Symbols", "符号", "Operators and symbols", "运算符与符号"));

    st.tokens.resize(0);
    st.tokens.push(make_maya_token());
    st.tokens.push(make_token_pair(" paid", 5, 4));
    st.tokens.push(make_token_pair(" $", 7, 1));
    st.tokens.push(make_token_pair("1", 1, 7));
    st.tokens.push(make_token_pair(",", 2, 1));
    st.tokens.push(make_token_pair("240", 1, 7));
    st.tokens.push(make_token_pair(" on", 4, 6));
    st.tokens.push(make_token_pair(" Oct", 6, 3));
    st.tokens.push(make_token_pair(" 21", 6, 1));
    st.tokens.push(make_token_pair(",", 2, 4));
    st.tokens.push(make_token_pair(" then", 4, 5));
    st.tokens.push(make_token_pair(" ran", 5, 4));
    st.tokens.push(make_token_pair(" npm", 0, 3));
    st.tokens.push(make_token_pair(" test", 0, 5));
    st.tokens.push(make_token_pair(".", 2, 4));

    st.top_k = 2;
    st.capacity_factor = 1.0;
    st.has_total_parameters = true;
    st.total_parameters = 671.0;
    st.shared_parameters = 5.0;
    st.expert_parameters = 16.0;
    st.index = 0;
    st.elapsed = 1.35;
    st.paused = false;
    st.pin_kind = Pin.None;
    st.simulated = true;
    recompute(st);
}

fn tile_mark(id: const u8[:]) -> const u8[:] {
    if id == "code" { return "</>"; }
    if id == "numbers" { return "#"; }
    if id == "punctuation" { return "\"\""; }
    if id == "names" { return "Aa"; }
    if id == "grammar" { return "¶"; }
    if id == "verbs" { return "↗"; }
    if id == "dates" { return "01"; }
    if id == "symbols" { return "Σ"; }
    "E"
}

fn curve_point(ax: f32, ay: f32, bx: f32, by: f32, t_raw: f32) -> kgpui::Point {
    let t = kui_ui::clamp01(t_raw);
    let eased = t * t * (3.0 - 2.0 * t);
    kui_ui::point(ax + (bx - ax) * eased, ay + (by - ay) * t)
}

fn paint_curve(dl: kui_ui::DrawList&, ax: f32, ay: f32, bx: f32, by: f32, width: f32, col: kgpui::Hsla) {
    var pb = kui_ui::PathBuilder { .. };
    pb.move_to(kui_ui::point(ax, ay));
    for i in 1..25 {
        let p = curve_point(ax, ay, bx, by, i / 24.0);
        pb.line_to(p);
    }
    pb.stroke_into(dl, width, col, true);
}

fn paint_packet(dl: kui_ui::DrawList&, pos: kgpui::Point, col: kgpui::Hsla) {
    var halo = kui_ui::PathBuilder { .. };
    halo.add_circle(pos.x, pos.y, 5.5, 16);
    halo.fill_into(dl, col.opacity(0.25));
    var core = kui_ui::PathBuilder { .. };
    core.add_circle(pos.x, pos.y, 3.0, 16);
    core.fill_into(dl, col);
}

fn find_choice_rank(route: const MoeRoute&, expert_idx: i64) -> i64 {
    for r in 0..route.choices.len {
        if route.choices[r].expert == expert_idx { return r; }
    }
    -1
}

fn fmt_one_dec(v: f64) -> u8[..16] {
    let tenths = round(v * 10.0) as i64;
    let whole = tenths / 10;
    let frac = abs(tenths % 10);
    let s = str(whole, ".", frac);
    var out: u8[..16] = [];
    for i in 0..min(s.len, 16) { out.push(s[i]); }
    out
}

fn render(st: MixtureOfExperts&, ui: kui_ui::Ui&) -> kui_ui::El {
    init_demo(st);

    let p = kui::paint_get();
    let rad = kui::surface_radius();
    let dark = ui.dark_mode;
    let reduced = kui::disabled_motion();
    let count = st.tokens.len;
    let expert_count = st.experts.len;

    let playing = st.visible && !st.paused && !st.hovered && st.pin_kind == Pin.None && !reduced && count > 0;
    let now = kui_ui::now_secs();
    if playing {
        if !st.has_last_frame {
            st.has_last_frame = true;
            st.last_frame_secs = now;
        }
        let dt = min(0.1, max(0.0, now - st.last_frame_secs)) as f32;
        st.last_frame_secs = now;
        st.elapsed += dt;
        if st.elapsed >= 2.2 {
            st.elapsed -= 2.2;
            st.index = (st.index + 1) % count;
        }
        ui.needs_redraw = true;
    } else {
        st.last_frame_secs = now;
        st.has_last_frame = true;
    }

    let cur_idx = if st.pin_kind == Pin.Token {
        min(st.pin_index, max(0, count - 1))
    } else {
        min(st.index, max(0, count - 1))
    };

    let cycle: f32 = 2.2;
    let phase = if reduced { 1.0 } else { kui_ui::clamp01(st.elapsed / cycle) };
    let gate: f32 = 0.5 / cycle;
    let expert_at: f32 = 1.16 / cycle;
    let out_at: f32 = 1.86 / cycle;

    let rank0_col = if dark { kui_ui::rgb(0x60a5fa) } else { kui_ui::rgb(0x2379b9) };
    let rank1_col = if dark { kui_ui::rgb(0xb995ed) } else { kui_ui::rgb(0x7839a5) };

    var shown_loads: i64[..8] = [];
    for _ in 0..expert_count { shown_loads.push(0); }
    let shown_count = if reduced && st.pin_kind == Pin.None {
        st.routes.len
    } else {
        min(st.routes.len, cur_idx + (if phase >= out_at || st.pin_kind != Pin.None { 1 } else { 0 }))
    };
    for ri in 0..shown_count {
        for ci in 0..st.routes[ri].choices.len {
            let ch = st.routes[ri].choices[ci];
            if !ch.dropped && ch.expert >= 0 && ch.expert < shown_loads.len {
                shown_loads[ch.expert] += 1;
            }
        }
    }

    // Header: Top 1 / Top 2 mode switcher + active parameters + Play/Pause
    var modes = kui_ui::div(ui).flex().items_center().gap(4.0).flex_none();
    for k in 1..3 {
        let active_k = st.top_k == k;
        let kid = kui_ui::eid_hash(str("moe-k-", k));
        if ui.was_clicked(kid) {
            if st.top_k != k {
                st.top_k = k;
                st.pin_kind = Pin.None;
                st.index = 0;
                st.elapsed = 0.0;
                recompute(st);
            }
        }
        let kbg = if active_k { p.bright } else { p.stage };
        let kfg = if active_k { p.inverse } else { p.ink };
        modes = modes.child(
            kui_ui::div(ui).id_u64(kid).h(32.0).px_pad(10.0).rounded(rad)
                .bg(kbg).border_1().border_color(if active_k { p.bright } else { p.line })
                .flex().items_center().justify_center().cursor_pointer().flex_none()
                .child(kui_ui::text_el(ui, str("Top ", k)).text_size(12.5).font_medium().text_color(kfg).whitespace_nowrap())
        );
    }

    let play_id = kui_ui::eid_hash("moe-play");
    if ui.was_clicked(play_id) {
        st.paused = !st.paused;
    }
    let active_params = st.shared_parameters + st.top_k * st.expert_parameters;
    let active_str = str(
        fmt_one_dec(active_params), "B / ", fmt_one_dec(st.total_parameters), "B ",
        kui::tr(ui, "parameters active per token", "参数每 token 激活")
    );

    let header = kui_ui::div(ui).w_full().flex().items_center().justify_between().gap(8.0).flex_wrap()
        .child(modes)
        .child(
            kui_ui::div(ui).flex().items_center().gap(8.0).min_w(0.0)
                .child(kui_ui::text_el(ui, active_str).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
                .child(
                    kui_ui::div(ui).id_u64(play_id).w(32.0).h(32.0).rounded(16.0)
                        .bg(p.stage).border_1().border_color(p.line)
                        .flex().items_center().justify_center().cursor_pointer().flex_none()
                        .child(kui::glyph_icon(ui, if st.paused { kui::Glyph.Play } else { kui::Glyph.Pause }, 14.0, p.ink))
                )
        );

    // Stage geometry — clean layered vector diagram + probability bars + expert tiles
    let stage_w: f32 = min(476.0, max(360.0, ui.viewport_w - 88.0));
    let score_y: f32 = 46.0;
    let score_h: f32 = 66.0;
    let expert_top: f32 = 148.0;
    let expert_h: f32 = 48.0;
    let out_mid_y: f32 = 248.0;
    let stage_h: f32 = 268.0;

    // Canvas drawing S-curves and animated traveling packets
    var dl = kui_ui::DrawList { .. };
    let cx = stage_w * 0.5;
    let input_bottom_y: f32 = 34.0;
    let router_top_y: f32 = score_y;
    let router_bottom_y: f32 = score_y + score_h;
    let output_top_y: f32 = out_mid_y - 14.0;

    paint_curve(dl, cx, input_bottom_y, cx, router_top_y, 1.2, p.line);

    let has_route = cur_idx < st.routes.len;
    for ei in 0..expert_count {
        let ex_x = (ei + 0.5) * stage_w / expert_count;
        var rank: i64 = -1;
        var is_dropped = false;
        if has_route {
            rank = find_choice_rank(st.routes[cur_idx], ei);
            if rank >= 0 { is_dropped = st.routes[cur_idx].choices[rank].dropped; }
        }
        let col = if is_dropped {
            p.danger.opacity(0.72)
        } else if rank == 0 {
            rank0_col.opacity(0.80)
        } else if rank == 1 {
            rank1_col.opacity(0.80)
        } else {
            p.line
        };
        let w_up: f32 = if rank >= 0 { 1.6 } else { 1.0 };
        let col_dn = if rank >= 0 { col } else { p.line.opacity(0.48) };
        paint_curve(dl, cx, router_bottom_y, ex_x, expert_top, w_up, col);
        paint_curve(dl, ex_x, expert_top + expert_h, cx, output_top_y, w_up, col_dn);
    }

    if !reduced && phase < out_at && has_route {
        if phase < gate {
            let pt_in = curve_point(cx, input_bottom_y, cx, router_top_y, phase / gate);
            paint_packet(dl, pt_in, p.bright);
        } else {
            for r in 0..st.routes[cur_idx].choices.len {
                let ch = st.routes[cur_idx].choices[r];
                if ch.dropped || ch.expert < 0 || ch.expert >= expert_count { continue; }
                let ex_x = (ch.expert + 0.5) * stage_w / expert_count;
                let pcol = if r == 0 { rank0_col } else { rank1_col };
                let pkt = if phase < expert_at {
                    curve_point(cx, router_bottom_y, ex_x, expert_top, (phase - gate) / (expert_at - gate))
                } else {
                    curve_point(ex_x, expert_top + expert_h, cx, output_top_y, (phase - expert_at) / (out_at - expert_at))
                };
                paint_packet(dl, pkt, pcol);
            }
        }
    }

    let tok_text: const u8[:] = if cur_idx < st.tokens.len { st.tokens[cur_idx].text } else { "—" };
    let out_tok_text: const u8[:] = if phase >= out_at || st.pin_kind != Pin.None { tok_text } else { "—" };

    let input_row = kui_ui::div(ui).absolute().left(0.0).top(6.0).w(stage_w).h(28.0)
        .flex().items_center().justify_center()
        .child(
            kui_ui::div(ui).absolute().left(0.0).top(6.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Input", "输入")).text_size(11.5).text_color(p.secondary).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).w(90.0).h(28.0).rounded(rad).bg(p.panel).border_1().border_color(p.line)
                .flex().items_center().justify_center()
                .child(kui_ui::text_el(ui, tok_text).text_size(13.0).text_color(p.ink).whitespace_nowrap())
        );

    let output_row = kui_ui::div(ui).absolute().left(0.0).top(out_mid_y - 14.0).w(stage_w).h(28.0)
        .flex().items_center().justify_center()
        .child(
            kui_ui::div(ui).absolute().left(0.0).top(6.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Output", "输出")).text_size(11.5).text_color(p.secondary).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).w(90.0).h(28.0).rounded(rad).bg(p.panel).border_1().border_color(p.line)
                .flex().items_center().justify_center()
                .child(kui_ui::text_el(ui, out_tok_text).text_size(13.0).text_color(p.ink).whitespace_nowrap())
        );

    // Router probability bar box
    var score_total: f64 = 0.0;
    if cur_idx < st.tokens.len {
        for ei in 0..expert_count {
            if ei < st.tokens[cur_idx].scores.len && st.tokens[cur_idx].scores[ei] > 0.0 {
                score_total += st.tokens[cur_idx].scores[ei];
            }
        }
    }
    var prob_row = kui_ui::div(ui).absolute().left(0.0).top(score_y).w(stage_w).h(score_h)
        .rounded(rad).border_1().border_color(p.line).bg(p.stage)
        .flex().items_center().py_pad(4.0);
    for ei in 0..expert_count {
        let sc: f32 = if cur_idx < st.tokens.len && ei < st.tokens[cur_idx].scores.len {
            max(0.0, st.tokens[cur_idx].scores[ei])
        } else { 0.0 };
        let w_frac: f32 = if score_total > 0.0 { (sc / score_total) as f32 } else { 0.0 };
        let pct = round(w_frac * 100.0) as i64;
        let rank = if has_route { find_choice_rank(st.routes[cur_idx], ei) } else { -1 };
        let bar_col = if rank == 0 { rank0_col } else if rank == 1 { rank1_col } else { p.faint };
        let bar_h = max(2.0, 32.0 * kui_ui::clamp01(w_frac));
        prob_row = prob_row.child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex().flex_col().items_center().gap(3.0)
                .child(kui_ui::text_el(ui, str(pct, "%")).text_size(10.5).text_color(if rank >= 0 { p.ink } else { p.secondary }).whitespace_nowrap())
                .child(
                    kui_ui::div(ui).w(4.0).h(32.0).rounded(2.0).bg(p.line)
                        .flex().flex_col().justify_end()
                        .child(kui_ui::div(ui).w(4.0).h(bar_h).rounded(2.0).bg(bar_col))
                )
        );
    }

    // Expert tiles row
    var expert_row = kui_ui::div(ui).absolute().left(0.0).top(expert_top).w(stage_w).h(expert_h)
        .flex().items_center().gap(5.0);
    for ei in 0..expert_count {
        let ex_id = kui_ui::eid_hash(str("moe-expert-", ei));
        if ui.was_clicked(ex_id) {
            if st.pin_kind == Pin.Expert && st.pin_index == ei {
                st.pin_kind = Pin.None;
            } else {
                st.pin_kind = Pin.Expert;
                st.pin_index = ei;
            }
        }
        let pinned = st.pin_kind == Pin.Expert && st.pin_index == ei;
        let rank = if has_route { find_choice_rank(st.routes[cur_idx], ei) } else { -1 };
        let dropped = if rank >= 0 { st.routes[cur_idx].choices[rank].dropped } else { false };
        let wt = if rank >= 0 { st.routes[cur_idx].choices[rank].weight } else { 0.0 };
        let rcol = if rank == 0 { rank0_col } else if rank == 1 { rank1_col } else { p.line };
        let bcol = if dropped {
            p.danger.opacity(0.70)
        } else if rank >= 0 {
            rcol.opacity(0.75)
        } else if pinned {
            p.faint
        } else {
            p.line
        };
        let tbg = if pinned {
            p.tray
        } else if rank >= 0 {
            p.panel.blend(rcol.opacity(0.12))
        } else {
            p.panel
        };
        let fill_col = if dropped {
            p.danger.opacity(0.75)
        } else if rank >= 0 {
            rcol.opacity(0.85)
        } else {
            p.secondary.opacity(0.45)
        };
        let bar_w_pct = kui_ui::clamp01(wt) * 34.0;

        expert_row = expert_row.child(
            kui_ui::div(ui).id_u64(ex_id).flex_1().min_w(0.0).h(expert_h).px_pad(4.0).py_pad(4.0)
                .rounded(rad).bg(tbg).border_1().border_color(bcol)
                .flex().flex_col().items_center().justify_between().cursor_pointer()
                .child(kui_ui::text_el(ui, tile_mark(st.experts[ei].id)).text_size(11.5).font_medium().text_color(if rank >= 0 { rcol } else { p.secondary }).whitespace_nowrap())
                .child(kui_ui::text_el(ui, str(shown_loads[ei])).text_size(10.5).text_color(p.ink).whitespace_nowrap())
                .child(
                    kui_ui::div(ui).w(34.0).h(2.5).rounded(1.5).bg(p.faint.opacity(0.30))
                        .child(kui_ui::div(ui).w(bar_w_pct).h(2.5).rounded(1.5).bg(fill_col))
                )
        );
    }

    let stage_id = kui_ui::eid_hash("moe-stage");
    st.hovered = ui.is_hovered(stage_id);
    let stage = kui_ui::div(ui).id_u64(stage_id).w(stage_w).h(stage_h).relative()
        .child(kui_ui::canvas_el(ui, stage_w, stage_h, dl.vertices))
        .child(input_row)
        .child(prob_row)
        .child(expert_row)
        .child(output_row);

    // Token strip
    var tok_strip = kui_ui::div(ui).w_full().flex().items_center().gap(4.0).flex_wrap()
        .pt(14.0).border_t_1().border_color(p.line);
    for ti in 0..count {
        let tid = kui_ui::eid_hash(str("moe-tok-", ti));
        if ui.was_clicked(tid) {
            if st.pin_kind == Pin.Token && st.pin_index == ti {
                st.pin_kind = Pin.None;
            } else {
                st.pin_kind = Pin.Token;
                st.pin_index = ti;
            }
        }
        let selected = cur_idx == ti;
        let done = ti < cur_idx && st.pin_kind == Pin.None;
        let pinned = st.pin_kind == Pin.Token && st.pin_index == ti;
        let bcol = if pinned { p.ink } else if selected { p.ink.opacity(0.40) } else { kui_ui::transparent_black() };
        let tbg = if done && !pinned && !selected { p.tray } else if pinned || selected { p.panel } else { kui_ui::transparent_black() };
        let fg = if pinned || selected || done { p.ink } else { p.faint };
        tok_strip = tok_strip.child(
            kui_ui::div(ui).id_u64(tid).h(28.0).px_pad(8.0).rounded(8.0)
                .bg(tbg).border_1().border_color(bcol)
                .flex().items_center().justify_center().cursor_pointer().flex_none()
                .child(kui_ui::text_el(ui, st.tokens[ti].text).text_size(13.5).text_color(fg).whitespace_nowrap())
        );
    }

    // Route description & detail line
    var route_desc: u8[>..] = [];
    if has_route && st.routes[cur_idx].choices.len > 0 {
        for r in 0..st.routes[cur_idx].choices.len {
            let ch = st.routes[cur_idx].choices[r];
            if r > 0 { route_desc.append("   "); }
            let rlbl = if r == 0 { kui::tr(ui, "First", "首选") } else { kui::tr(ui, "Second", "次选") };
            let ename = kui::tr(ui, st.experts[ch.expert].name_en, st.experts[ch.expert].name_zh);
            let wpct = round(ch.weight * 100.0) as i64;
            format(route_desc, rlbl, " ", ename, " ", wpct, "%");
            if ch.dropped {
                route_desc.append(kui::tr(ui, " · full", " · 已满"));
            }
        }
    } else {
        route_desc.append(kui::tr(ui, "No route", "暂无路由"));
    }

    let detail_line: const u8[:] = if st.pin_kind == Pin.Expert && st.pin_index < expert_count {
        kui::tr(ui, st.experts[st.pin_index].handles_en, st.experts[st.pin_index].handles_zh)
    } else if cur_idx < count {
        st.tokens[cur_idx].text
    } else {
        kui::tr(ui, "No tokens", "暂无 token")
    };

    // Load balance meter
    var total_load: i64 = 0;
    var peak_load: i64 = 0;
    for ei in 0..expert_count {
        total_load += shown_loads[ei];
        if shown_loads[ei] > peak_load { peak_load = shown_loads[ei]; }
    }
    let bal_pct: i64 = if peak_load > 0 && expert_count > 0 {
        round(100.0 * total_load / (peak_load * expert_count)) as i64
    } else { 0 };
    let bal_text = if total_load > 0 {
        str(bal_pct, "%")
    } else {
        str(kui::tr(ui, "No routes yet", "暂无路由"))
    };

    var bal_bar = kui_ui::div(ui).w_full().h(8.0).rounded(4.0).bg(p.line).overflow_hidden().flex().gap(2.0);
    if total_load > 0 {
        for ei in 0..expert_count {
            if shown_loads[ei] <= 0 { continue; }
            let seg_col = (if (ei % 2) == 0 { rank0_col } else { rank1_col })
                .opacity(0.70 + 0.30 * (ei / (expert_count as f32)));
            let seg_w = stage_w * (shown_loads[ei] / (total_load as f32));
            bal_bar = bal_bar.child(kui_ui::div(ui).w(max(4.0, seg_w)).h(8.0).bg(seg_col));
        }
    }

    let load_balance = kui_ui::div(ui).w_full().flex().flex_col().gap(7.0)
        .child(
            kui_ui::div(ui).w_full().flex().items_center().justify_between().gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Load balance", "负载均衡")).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
                .child(kui_ui::text_el(ui, bal_text).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
        )
        .child(bal_bar);

    var card = kui_ui::div(ui).id("moe-card")
        .w_full().max_w(524.0).p(24.0).rounded(rad)
        .bg(p.panel).border_1().border_color(p.line)
        .flex().flex_col().gap(14.0)
        .child(header)
        .child(stage)
        .child(tok_strip)
        .child(
            kui_ui::div(ui).w_full().flex().flex_col().gap(4.0).pt(8.0).border_t_1().border_color(p.line)
                .child(kui_ui::text_el(ui, route_desc).text_size(12.0).text_color(p.ink))
                .child(kui_ui::text_el(ui, detail_line).text_size(12.0).text_color(p.secondary))
        )
        .child(load_balance);

    if st.simulated {
        card = card.child(
            kui_ui::text_el(ui, kui::tr(ui, "Illustrative scores and parameter counts", "模拟分数与参数量"))
                .text_size(11.5).text_color(p.faint)
        );
    }

    kui_ui::div(ui).w_full().flex().flex_col().items_center().p(16.0).bg(p.stage).rounded(rad)
        .child(card)
}

var g_demo: MixtureOfExperts = MixtureOfExperts {};

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    render(g_demo, ui)
}
