// JudgeBracket — LLM-as-a-judge single-elimination tournament bracket with side-by-side rubric comparison.
// Direct pure-K port of upstream KUI `registry/src/components/judge_bracket.rs`
// and `apps/story/src/extra_story/affect_pro.rs` ("judge-bracket").

namespace kui_judge_bracket;

import std;
import math;
import kgpui;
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
import primitives.family;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

let BRACKET_MARK_SVG: const u8[:] = "<path d=\"M3 5.2h5.2v13.6H3M8.2 12h5.2\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\" opacity=\"0.5\"/><rect x=\"14.2\" y=\"8.4\" width=\"7.4\" height=\"7.2\" rx=\"2\" fill=\"currentColor\"/>";
let TROPHY_CUP_SVG: const u8[:] = "<path d=\"M8 4h8v4.5a4 4 0 0 1-8 0V4Z\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linejoin=\"round\"/><path d=\"M8 6H5.5a1.8 1.8 0 0 0 0 3.6H8M16 6h2.5a1.8 1.8 0 0 1 0 3.6H16M12 12.5V17M8.5 20h7\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";
let SVG_CHECK: const u8[:] = "<path d=\"M2.8 7.5 6.0 10.7 12.2 4.2\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
let TAU: f32 = 6.2831853;

struct BracketContender {
    idx: i64,
    id: u8[..24],
    name: u8[..32],
    name_zh: u8[..32],
    brand: u8[..16],
    meta: u8[..64],
    output: u8[..220],
}

struct MatchVerdict {
    winner_idx: i64,
    score_u: f32,
    score_l: f32,
    reason: u8[..180],
}

struct MatchKey {
    round: i64,
    index: i64,
}

enum JudgeBracketEvent {
    MatchSelected,
    StepAdvanced,
    WinnerPicked,
    Reset,
}

struct ResolvedMatch {
    round: i64,
    index: i64,
    upper_idx: i64, // -1 if TBD
    lower_idx: i64, // -1 if TBD
    has_verdict: bool,
    verdict: MatchVerdict,
    judging: bool,
}

enum ArmState {
    Open,
    Won,
    Lost,
    ChampPath,
}

struct JudgeBracket {
    demo_decided: i64,
    live: bool,
    selected_m: i64, // -1 = track active judging, 0..6 = flat match idx
    picked_idx: i64,
}

fn make_contender(
    idx: i64,
    id: const u8[:],
    name: const u8[:],
    name_zh: const u8[:],
    brand: const u8[:],
    meta: const u8[:],
    output: const u8[:],
) -> BracketContender {
    var b_id: u8[..24] = []; b_id.append(id);
    var b_nm: u8[..32] = []; b_nm.append(name);
    var b_nz: u8[..32] = []; b_nz.append(name_zh);
    var b_br: u8[..16] = []; b_br.append(brand);
    var b_mt: u8[..64] = []; b_mt.append(meta);
    var b_op: u8[..220] = []; b_op.append(output);
    BracketContender { idx: idx, id: b_id, name: b_nm, name_zh: b_nz, brand: b_br, meta: b_mt, output: b_op }
}

fn default_contenders() -> BracketContender[..8] {
    var out: BracketContender[..8] = [];
    out.push(make_contender(
        0, "idempotency", "Idempotency key", "幂等键校验", "claude",
        "Sonnet · +18 −4 · 3 files · 42/42 tests",
        "Sends one deterministic idempotency key per checkout so Stripe returns the original PaymentIntent on any retry.\nstripe.paymentIntents.create(params, { idempotencyKey: checkout.id })",
    ));
    out.push(make_contender(
        1, "retry-guard", "Retry guard", "内存重试锁", "gpt",
        "GPT-5 · +9 −1 · 1 file · 41/42 tests",
        "Skips retries in memory while the first request promise is still pending.\nif (inFlight.has(checkout.id)) return inFlight.get(checkout.id);\nFails: cross-instance retries still double-charge",
    ));
    out.push(make_contender(
        2, "row-lock", "Row lock", "数据库行锁", "gemini",
        "Gemini · +24 −6 · 2 files · 42/42 tests",
        "Acquires a Postgres row lock before calling Stripe.\nSELECT id FROM checkouts WHERE id = $1 FOR UPDATE;\nHolds DB connection open across external Stripe latency",
    ));
    out.push(make_contender(
        3, "no-retries", "No retries", "禁用重试", "deepseek",
        "DeepSeek · +3 −8 · 1 file · 38/42 tests",
        "Removes automatic client & gateway retry middleware on /api/checkout.\nfetch('/api/checkout', { retries: 0 });\nFails: 4 transient-network test cases fail",
    ));
    out.push(make_contender(
        4, "webhook-dedupe", "Webhook dedupe", "回调幂等去重", "claude",
        "Sonnet · +31 −7 · 4 files · 42/42 tests",
        "Deduplicates incoming payment_intent.succeeded webhooks via a unique event_id constraint.\nINSERT INTO stripe_events (id) VALUES ($1) ON CONFLICT DO NOTHING;",
    ));
    out.push(make_contender(
        5, "state-machine", "State machine", "状态机流转", "gpt",
        "GPT-5 · +64 −19 · 6 files · 42/42 tests",
        "Adds compare-and-swap checkout status transitions before creating a charge.\nUPDATE checkouts SET status = 'charging' WHERE id = $1 AND status = 'open';",
    ));
    out.push(make_contender(
        6, "debounce", "Button debounce", "按钮防抖", "gemini",
        "Gemini · +7 −2 · 1 file · 39/42 tests",
        "Disables the submit button for 3000ms after click.\nsetDisabled(true); setTimeout(() => setDisabled(false), 3000);\nFails: API-level retries still charge twice",
    ));
    out.push(make_contender(
        7, "refund-later", "Refund later", "定时退款补偿", "mistral",
        "Mistral · +29 −3 · 2 files · 40/42 tests",
        "Runs a cron job every 5 minutes to refund duplicate PaymentIntents.\nawait stripe.refunds.create({ payment_intent: dup.id });\nCustomers still see duplicate holds on their statement",
    ));
    out
}

fn make_verdict(win_idx: i64, su: f32, sl: f32, reason: const u8[:]) -> MatchVerdict {
    var b: u8[..180] = []; b.append(reason);
    MatchVerdict { winner_idx: win_idx, score_u: su, score_l: sl, reason: b }
}

fn script_verdict(flat_idx: i64) -> MatchVerdict {
    if flat_idx == 0 {
        return make_verdict(0, 9.4, 6.8, "Enforces single-charge semantics across server replicas and passes all 42/42 tests, whereas an in-memory map misses multi-worker retries.");
    }
    if flat_idx == 1 {
        return make_verdict(2, 8.5, 5.1, "Prevents concurrent charges without breaking legitimate network retries on flaky mobile connections.");
    }
    if flat_idx == 2 {
        return make_verdict(5, 8.8, 8.1, "Blocks the second Stripe API call before money moves instead of only deduplicating downstream webhook delivery.");
    }
    if flat_idx == 3 {
        return make_verdict(6, 6.4, 4.9, "Prevents accidental double-clicks cleanly without placing temporary duplicate holds on customer cards.");
    }
    if flat_idx == 4 {
        return make_verdict(0, 9.5, 8.3, "Achieves stronger guarantees without holding database row locks open during external Stripe HTTP calls.");
    }
    if flat_idx == 5 {
        return make_verdict(5, 8.9, 5.8, "Guards API and mobile client retries at the persistence boundary, whereas UI debounce only blocks browser clicks.");
    }
    make_verdict(0, 9.6, 8.7, "Solves the root cause in 18 lines across 3 files using Stripe's native idempotency contract rather than a 6-file schema change.")
}

fn build_matches(decided: i64) -> ResolvedMatch[..7] {
    var out: ResolvedMatch[..7] = [];
    // Round 0 (flat 0..3)
    for m in 0..4 {
        let hv = m < decided;
        let jd = m == decided;
        out.push(ResolvedMatch {
            round: 0, index: m, upper_idx: m * 2, lower_idx: m * 2 + 1,
            has_verdict: hv, verdict: script_verdict(m), judging: jd,
        });
    }
    // Round 1 (flat 4..5)
    for m in 0..2 {
        let flat = 4 + m;
        let up = if out[m * 2].has_verdict { out[m * 2].verdict.winner_idx } else { -1 };
        let lo = if out[m * 2 + 1].has_verdict { out[m * 2 + 1].verdict.winner_idx } else { -1 };
        let ready = up >= 0 && lo >= 0;
        let hv = ready && flat < decided;
        let jd = ready && flat == decided;
        out.push(ResolvedMatch {
            round: 1, index: m, upper_idx: up, lower_idx: lo,
            has_verdict: hv, verdict: script_verdict(flat), judging: jd,
        });
    }
    // Round 2 (flat 6: Final)
    let f_up = if out[4].has_verdict { out[4].verdict.winner_idx } else { -1 };
    let f_lo = if out[5].has_verdict { out[5].verdict.winner_idx } else { -1 };
    let f_ready = f_up >= 0 && f_lo >= 0;
    out.push(ResolvedMatch {
        round: 2, index: 0, upper_idx: f_up, lower_idx: f_lo,
        has_verdict: f_ready && decided >= 7, verdict: script_verdict(6), judging: f_ready && decided == 6,
    });
    out
}

fn round_title(ui: const kui_ui::Ui&, round: i64) -> const u8[:] {
    if round == 2 { return kui::tr(ui, "Final", "决赛"); }
    if round == 1 { return kui::tr(ui, "Semifinal", "半决赛"); }
    kui::tr(ui, "Quarterfinal", "四分之一决赛")
}

fn format_score1(sc: f32) -> u8[..8] {
    let tenths = (sc * 10.0 + 0.5) as i64;
    let whole = tenths / 10;
    let frac = tenths % 10;
    var b: u8[..8] = [];
    format(b, whole, ".", frac);
    b
}

fn render_spinning_ring(ui: kui_ui::Ui&, side: f32, col: kgpui::Hsla, elapsed_s: f32, active: bool) -> kui_ui::El {
    let ang = if active { (elapsed_s / 0.85) * TAU } else { -1.570796 };
    let c = side * 0.5;
    let r = max(2.0, (side - 1.6) * 0.5);
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    pb.add_circle(c, c, r, 16);
    pb.stroke_into(dl, 1.5, col.opacity(0.25), true);
    pb.reset();
    pb.add_arc(c, c, r, ang, ang + 1.570796, 10);
    pb.stroke_into(dl, 1.5, col, false);
    kui_ui::canvas_el(ui, side, side, dl.vertices).flex_none()
}

fn paint_bracket_arm(
    dl: kui_ui::DrawList&,
    pb: kui_ui::PathBuilder&,
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
    state: ArmState,
    rail_col: kgpui::Hsla,
    won_col: kgpui::Hsla,
    path_blue: kgpui::Hsla,
    pulse_t: f32,
    rm: bool,
) {
    let xm = (x0 + x1) * 0.5;
    if state == ArmState.Lost {
        let px_arr: f32[4] = [x0, xm, xm, x1];
        let py_arr: f32[4] = [y0, y0, y1, y1];
        for s in 0..3 {
            let ax = px_arr[s]; let ay = py_arr[s];
            let bx = px_arr[s + 1]; let by = py_arr[s + 1];
            let dx = bx - ax; let dy = by - ay;
            let len = sqrt(dx * dx + dy * dy);
            if len < 1.5 { continue; }
            var d: f32 = 0.0;
            while d < len {
                let d1 = min(len, d + 2.8);
                pb.reset();
                pb.move_to(kui_ui::point(ax + dx * (d / len), ay + dy * (d / len)));
                pb.line_to(kui_ui::point(ax + dx * (d1 / len), ay + dy * (d1 / len)));
                pb.stroke_into(dl, 1.35, rail_col.opacity(0.65), true);
                d += 6.2;
            }
        }
        return;
    }

    let col = match state {
        ChampPath => path_blue,
        Won => won_col,
        _ => rail_col,
    };
    let sw: f32 = if state == ArmState.ChampPath { 1.85 } else if state == ArmState.Won { 1.55 } else { 1.35 };
    pb.reset();
    pb.move_to(kui_ui::point(x0, y0));
    pb.line_to(kui_ui::point(xm, y0));
    pb.line_to(kui_ui::point(xm, y1));
    pb.line_to(kui_ui::point(x1, y1));
    pb.stroke_into(dl, sw, col, true);

    if state == ArmState.ChampPath && !rm {
        let l1 = abs(xm - x0);
        let l2 = abs(y1 - y0);
        let l3 = abs(x1 - xm);
        let tot = max(1.0, l1 + l2 + l3);
        let target = pulse_t * tot;
        var px = x0;
        var py = y0;
        if target <= l1 {
            px = x0 + (xm - x0) * (if l1 > 0.1 { target / l1 } else { 0.0 });
            py = y0;
        } else if target <= l1 + l2 {
            px = xm;
            py = y0 + (y1 - y0) * (if l2 > 0.1 { (target - l1) / l2 } else { 0.0 });
        } else {
            px = xm + (x1 - xm) * (if l3 > 0.1 { (target - l1 - l2) / l3 } else { 0.0 });
            py = y1;
        }
        pb.reset();
        pb.add_circle(px, py, 2.8, 10);
        pb.fill_into(dl, kui_ui::rgb(0xc6e6ff));
    }
}

fn render_slot(
    ui: kui_ui::Ui&,
    p: kui::ProPalette,
    contenders: const BracketContender[:],
    c_idx: i64,
    has_score: bool,
    score: f32,
    is_winner: bool,
    is_loser: bool,
    is_judging: bool,
    is_final: bool,
    champ_idx: i64,
    col_w: f32,
    now_t: f64,
) -> kui_ui::El {
    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1f) } else { kui_ui::rgb(0xffffff) };
    let hint_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.015) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.015) };
    let path_blue = if p.dark { kui_ui::rgb(0x4fb0fe) } else { kui_ui::rgb(0x0190fe) };
    let brand_fg = if p.dark { kui_ui::rgb(0x70b8ff) } else { kui_ui::rgb(0x006dcb) };

    if c_idx < 0 || c_idx >= contenders.len {
        return kui_ui::div(ui)
            .w(col_w)
            .h(32.0)
            .px_pad(9.0)
            .rounded(8.5)
            .bg(hint_bg)
            .border_1()
            .border_color(p.line_strong)
            .flex_row()
            .items_center()
            .child(kui_ui::text_el(ui, kui::tr(ui, "To be decided", "待晋级")).text_size(11.0).text_color(p.faint).truncate());
    }

    let c = contenders[c_idx];
    let on_champ = champ_idx == c_idx && (is_winner || is_final);
    let bdr = if on_champ && champ_idx >= 0 { path_blue.opacity(0.58) } else { p.line };
    let cname: const u8[:] = if ui.chinese { c.name_zh } else { c.name };
    let name_c = if is_judging {
        kui::pro_mix_color(p.ink, path_blue, (0.5 + 0.5 * sin(now_t * 5.0)) as f32)
    } else if is_loser {
        p.muted
    } else {
        p.ink
    };

    var row = kui_ui::div(ui)
        .w(col_w)
        .h(32.0)
        .px_pad(8.0)
        .rounded(8.5)
        .bg(if is_loser { kgpui::transparent_black() } else { card_bg })
        .border_1()
        .border_color(bdr)
        .opacity(if is_loser { 0.48 } else { 1.0 })
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(kui::pro_app_tile(ui, c.brand, 18.0))
        .child(
            kui_ui::div(ui).flex_1().min_w_0().overflow_hidden()
                .child(kui_ui::text_el(ui, cname).text_size(11.5).font_medium().text_color(name_c).truncate())
        );

    if is_final && is_winner && champ_idx >= 0 {
        row = row.child(kui::pro_svg(ui, TROPHY_CUP_SVG, 12.0, 24.0, brand_fg));
    } else if is_winner {
        row = row.child(kui::pro_svg(ui, SVG_CHECK, 11.0, 16.0, p.green));
    }
    if has_score {
        row = row.child(
            kui_ui::text_el(ui, format_score1(score))
                .text_size(11.0).font_mono()
                .when(is_winner) { it.font_semibold() }
                .text_color(if is_winner { p.strong } else { p.muted })
                .whitespace_nowrap().flex_none()
        );
    }
    row
}

fn render_answer_card(
    ui: kui_ui::Ui&,
    p: kui::ProPalette,
    contenders: const BracketContender[:],
    c_idx: i64,
    has_score: bool,
    score: f32,
    won: bool,
    lost: bool,
) -> kui_ui::El {
    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1f) } else { kui_ui::rgb(0xffffff) };
    let well_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.035) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.025) };
    let path_blue = if p.dark { kui_ui::rgb(0x4fb0fe) } else { kui_ui::rgb(0x0190fe) };

    if c_idx < 0 || c_idx >= contenders.len {
        return kui_ui::div(ui)
            .flex_1().min_w_0().p(10.0).rounded(9.0).bg(well_bg).border_1().border_color(p.line)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Contender not decided yet", "对阵席位待定")).text_size(11.5).text_color(p.faint));
    }

    let c = contenders[c_idx];
    let cname: const u8[:] = if ui.chinese { c.name_zh } else { c.name };

    var top_row = kui_ui::div(ui).w_full().flex_row().items_center().gap(6.0)
        .child(kui::pro_app_tile(ui, c.brand, 18.0))
        .child(
            kui_ui::div(ui).flex_1().min_w_0().overflow_hidden()
                .child(kui_ui::text_el(ui, cname).text_size(12.0).font_medium().text_color(p.strong).truncate())
        );

    if has_score {
        var pill = kui_ui::div(ui)
            .h(18.0).px_pad(6.0).rounded(4.0).bg(if won { p.green_soft } else { p.chip })
            .flex_none().flex_row().items_center().gap(3.5);
        if won {
            pill = pill.child(kui::pro_svg(ui, SVG_CHECK, 10.5, 16.0, p.green));
        }
        pill = pill.child(kui_ui::text_el(ui, format_score1(score)).text_size(10.5).font_medium().font_mono().text_color(if won { p.green_ink } else { p.muted }));
        top_row = top_row.child(pill);
    }

    var box_el = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .p(9.0)
        .rounded(9.0)
        .bg(well_bg)
        .border_1()
        .border_color(if won { p.green.opacity(0.45) } else { p.line })
        .opacity(if lost { 0.72 } else { 1.0 })
        .flex_col()
        .gap(5.0)
        .child(top_row);

    if has_score {
        box_el = box_el.child(kui::pro_spring_bar(ui, score / 10.0, if won { p.green } else { path_blue.opacity(0.55) }, 3.5));
    }

    box_el = box_el
        .child(kui_ui::text_el(ui, c.meta).text_size(10.5).text_color(p.muted).truncate())
        .child(
            kui_ui::div(ui).w_full().p(7.0).rounded(6.0).bg(card_bg).border_1().border_color(p.line)
                .child(kui_ui::text_el(ui, c.output).font_mono().text_size(10.5).text_color(p.text))
        );
    box_el
}

fn render_judge_bracket(ui: kui_ui::Ui&, id_name: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(id_name);
    let eid_state = kui_ui::eid_child(base, "jb-st");
    let eid_step = kui_ui::eid_child(base, "jb-step");
    let eid_live = kui_ui::eid_child(base, "jb-live");
    let eid_pick = kui_ui::eid_child(base, "jb-pick");
    let eid_mbtn_base = kui_ui::eid_child(base, "jb-mbtn");

    let contenders = default_contenders();
    let now_t = kui_ui::now_secs();

    // Retained state: int_val = demo_decided (0..7), bool_val = live, clock.start_secs = step_started, float_val = selected_m (-1..6), float_val2 = picked_idx (-1..7)
    var demo_decided: i64 = 5;
    var live = true;
    var step_started: f64 = now_t;
    var selected_m: i64 = -1;
    var picked_idx: i64 = -1;
    {
        let st .= ui.state_of(eid_state);
        if !st.initialized {
            st.initialized = true;
            st.int_val = 5; // Start near Final so rich progress + judging pulse are immediately visible
            st.bool_val = true;
            st.clock.start_secs = now_t;
            st.float_val = -1.0;
            st.float_val2 = -1.0;
        }
        demo_decided = st.int_val;
        live = st.bool_val;
        step_started = st.clock.start_secs;
        selected_m = st.float_val as i64;
        picked_idx = st.float_val2 as i64;
    }

    // Handle interactions
    if ui.was_clicked(eid_step) {
        live = false;
        selected_m = -1;
        demo_decided = (demo_decided + 1) % 8;
        step_started = now_t;
    }
    if ui.was_clicked(eid_live) {
        live = !live;
        selected_m = -1;
        step_started = now_t;
    }
    for mi in 0..7 {
        if ui.was_clicked(kui_ui::eid_index(eid_mbtn_base, mi)) {
            selected_m = if selected_m == mi { -1 } else { mi };
        }
    }

    // Auto-advance tournament when live and no manual match lock
    if live && !rm && selected_m < 0 {
        let hold: f64 = if demo_decided >= 7 { 4.2 } else { 1.85 };
        if (now_t - step_started) >= hold {
            demo_decided = (demo_decided + 1) % 8;
            step_started = now_t;
        }
        ui.request_animation_frame();
    }

    let matches = build_matches(demo_decided);
    let champ_idx: i64 = if matches[6].has_verdict { matches[6].verdict.winner_idx } else { -1 };
    var active_judging: i64 = -1;
    for mi in 0..7 {
        if matches[mi].judging { active_judging = mi; break; }
    }
    let inspected_m: i64 = if selected_m >= 0 && selected_m < 7 {
        selected_m
    } else if active_judging >= 0 {
        active_judging
    } else {
        6
    };

    let im = matches[inspected_m];
    let match_winner_idx: i64 = if im.has_verdict { im.verdict.winner_idx } else { champ_idx };
    if ui.was_clicked(eid_pick) && match_winner_idx >= 0 {
        picked_idx = match_winner_idx;
    }

    // Save state
    {
        let st .= ui.state_of(eid_state);
        st.int_val = demo_decided;
        st.bool_val = live;
        st.clock.start_secs = step_started;
        st.float_val = selected_m;
        st.float_val2 = picked_idx;
    }

    if !rm && (active_judging >= 0 || champ_idx >= 0) {
        ui.request_animation_frame();
    }

    let pulse_raw = (now_t / 1.40) as f32;
    let pulse_t = pulse_raw - floor(pulse_raw);

    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1f) } else { kui_ui::rgb(0xffffff) };
    let rail_col = if p.dark { kui_ui::rgb(0x333338) } else { kui_ui::rgb(0xe2e2e5) };
    let won_col = if p.dark { kui_ui::rgb(0x5a5a61) } else { kui_ui::rgb(0xb4b4ba) };
    let path_blue = if p.dark { kui_ui::rgb(0x4fb0fe) } else { kui_ui::rgb(0x0190fe) };
    let brand_bg = if p.dark { p.blue.opacity(0.20) } else { p.blue.opacity(0.11) };
    let brand_fg = if p.dark { kui_ui::rgb(0x70b8ff) } else { kui_ui::rgb(0x006dcb) };

    // 1. Header Bar
    let cur_round = if active_judging >= 0 { matches[active_judging].round } else { 2 };
    var prog_buf: u8[..16] = [];
    format(prog_buf, demo_decided, "/7");

    var hdr_right = kui_ui::div(ui).flex_none().flex_row().items_center().gap(8.0);
    if active_judging >= 0 {
        hdr_right = hdr_right.child(
            kui_ui::div(ui).h(19.0).pl(5.0).pr(6.0).rounded(4.5).bg(brand_bg).flex_none().flex_row().items_center().gap(4.0)
                .child(render_spinning_ring(ui, 9.5, brand_fg, now_t as f32, !rm))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Judging", "评审中")).text_size(10.5).font_medium().text_color(brand_fg).whitespace_nowrap())
        );
    } else if champ_idx >= 0 {
        let ch_nm: const u8[:] = if ui.chinese { contenders[champ_idx].name_zh } else { contenders[champ_idx].name };
        hdr_right = hdr_right.child(
            kui_ui::div(ui).h(19.0).px_pad(6.0).rounded(5.0).bg(brand_bg).flex_none().flex_row().items_center().gap(4.0)
                .child(kui::pro_svg(ui, TROPHY_CUP_SVG, 11.0, 24.0, brand_fg))
                .child(kui_ui::text_el(ui, ch_nm).text_size(10.5).font_medium().text_color(brand_fg).whitespace_nowrap())
        );
    }
    hdr_right = hdr_right.child(
        kui_ui::div(ui).flex_none().flex_row().items_center().gap(4.0)
            .child(kui_ui::text_el(ui, round_title(ui, cur_round)).text_size(11.5).text_color(p.muted).whitespace_nowrap())
            .child(kui_ui::text_el(ui, "·").text_size(11.5).text_color(p.faint))
            .child(kui_ui::text_el(ui, prog_buf).text_size(11.5).font_medium().font_mono().text_color(p.muted).whitespace_nowrap())
    );

    let head_bar = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(7.0)
                .child(kui::pro_svg(ui, BRACKET_MARK_SVG, 15.0, 24.0, p.muted))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Judge", "评审对决")).text_size(13.0).font_medium().text_color(p.strong).whitespace_nowrap())
                .child(kui_ui::text_el(ui, kui::tr(ui, "Fix: customers charged twice when a payment is retried", "修复：支付重试导致客户被重复扣款")).text_size(12.5).text_color(p.muted).truncate())
        )
        .child(hdr_right);

    // 2. 3-Column Symmetric Tournament Bracket + PathBuilder Connector Arms
    let col_w: f32 = 214.0;
    let col_gap: f32 = 28.0;
    let actual_w: f32 = col_w * 3.0 + col_gap * 2.0; // 698px
    let stride: f32 = 76.0;
    let bracket_h: f32 = 4.0 * stride - 8.0; // 296px

    // Exact binary-tree slot Y centers for all 7 matches
    var cy_u: f32[7] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0];
    var cy_l: f32[7] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0];
    for m in 0..4 {
        let base_y = m * stride;
        cy_u[m] = base_y + 16.0;
        cy_l[m] = base_y + 52.0;
    }
    cy_u[4] = (cy_u[0] + cy_l[0]) * 0.5;
    cy_l[4] = (cy_u[1] + cy_l[1]) * 0.5;
    cy_u[5] = (cy_u[2] + cy_l[2]) * 0.5;
    cy_l[5] = (cy_u[3] + cy_l[3]) * 0.5;
    cy_u[6] = (cy_u[4] + cy_l[4]) * 0.5;
    cy_l[6] = (cy_u[5] + cy_l[5]) * 0.5;

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    for flat in 0..6 {
        let m = matches[flat];
        let x_right = m.round * (col_w + col_gap) + col_w;
        let x_next_left = (m.round + 1) * (col_w + col_gap);
        let dst_flat: i64 = if m.round == 0 { 4 + m.index / 2 } else { 6 };
        let next_cy = if (m.index % 2) == 0 { cy_u[dst_flat] } else { cy_l[dst_flat] };

        let up_st = if !m.has_verdict {
            ArmState.Open
        } else if m.upper_idx == m.verdict.winner_idx {
            if champ_idx == m.upper_idx { ArmState.ChampPath } else { ArmState.Won }
        } else {
            ArmState.Lost
        };
        let lo_st = if !m.has_verdict {
            ArmState.Open
        } else if m.lower_idx == m.verdict.winner_idx {
            if champ_idx == m.lower_idx { ArmState.ChampPath } else { ArmState.Won }
        } else {
            ArmState.Lost
        };
        paint_bracket_arm(dl, pb, x_right, cy_u[flat], x_next_left, next_cy, up_st, rail_col, won_col, path_blue, pulse_t, rm);
        paint_bracket_arm(dl, pb, x_right, cy_l[flat], x_next_left, next_cy, lo_st, rail_col, won_col, path_blue, pulse_t, rm);
    }

    let col_heads = kui_ui::div(ui)
        .w(actual_w)
        .pb(6.0)
        .flex_row()
        .gap(col_gap)
        .child(kui_ui::div(ui).w(col_w).child(kui_ui::text_el(ui, round_title(ui, 0)).text_size(11.0).font_medium().text_color(p.muted)))
        .child(kui_ui::div(ui).w(col_w).child(kui_ui::text_el(ui, round_title(ui, 1)).text_size(11.0).font_medium().text_color(p.muted)))
        .child(kui_ui::div(ui).w(col_w).child(kui_ui::text_el(ui, round_title(ui, 2)).text_size(11.0).font_medium().text_color(p.muted)));

    var bracket_canvas = kui_ui::div(ui)
        .relative()
        .w(actual_w)
        .h(bracket_h)
        .child(kui_ui::div(ui).absolute().inset_0().child(kui_ui::canvas_el(ui, actual_w, bracket_h, dl.vertices)));

    for flat in 0..7 {
        let m = matches[flat];
        let col_x = m.round * (col_w + col_gap);
        let top_y = cy_u[flat] - 16.0;
        let box_h = (cy_l[flat] + 16.0) - top_y;
        let meid = kui_ui::eid_index(eid_mbtn_base, flat);
        let is_sel = flat == inspected_m;
        let is_fin = m.round == 2;
        let up_won = m.has_verdict && m.upper_idx == m.verdict.winner_idx;
        let lo_won = m.has_verdict && m.lower_idx == m.verdict.winner_idx;

        let match_btn = kui_ui::div(ui)
            .id_u64(meid)
            .cursor_pointer()
            .absolute()
            .left(col_x)
            .top(top_y)
            .w(col_w)
            .h(box_h)
            .rounded(10.0)
            .border_1()
            .border_color(if is_sel { path_blue.opacity(0.65) } else { kgpui::transparent_black() })
            .flex_col()
            .justify_between()
            .child(render_slot(ui, p, contenders, m.upper_idx, m.has_verdict, m.verdict.score_u, up_won, lo_won, m.judging, is_fin, champ_idx, col_w, now_t))
            .child(render_slot(ui, p, contenders, m.lower_idx, m.has_verdict, m.verdict.score_l, lo_won, up_won, m.judging, is_fin, champ_idx, col_w, now_t));

        bracket_canvas = bracket_canvas.child(match_btn);
    }

    // 3. Side-by-Side Match Comparison & Judge Reasoning Panel
    var match_heading: u8[..40] = [];
    if im.round == 2 {
        match_heading.append(round_title(ui, 2));
    } else {
        format(match_heading, round_title(ui, im.round), " ", im.index + 1);
    }

    var meta_right_txt: u8[..64] = [];
    var meta_right_col = p.muted;
    if im.judging {
        meta_right_col = brand_fg;
        if ui.chinese {
            meta_right_txt.append("Claude Opus 4.6 正在对比评分…");
        } else {
            meta_right_txt.append("Claude Opus 4.6 is comparing…");
        }
    } else if im.has_verdict {
        format(meta_right_txt, kui::tr(ui, "Judged by", "裁判模型："), " Claude Opus 4.6");
    } else {
        meta_right_col = p.faint;
        meta_right_txt.append(kui::tr(ui, "Waiting for earlier round", "等待上一轮晋级结果"));
    }

    let up_w = im.has_verdict && im.upper_idx == im.verdict.winner_idx;
    let lo_w = im.has_verdict && im.lower_idx == im.verdict.winner_idx;

    let step_btn = kui_ui::div(ui)
        .id_u64(eid_step).cursor_pointer().h(26.0).px_pad(9.0).rounded(6.5)
        .bg(card_bg).hover_bg(p.hover).border_1().border_color(p.line_strong)
        .flex_none().flex_row().items_center().gap(5.0)
        .child(kui::pro_icon(ui, kui::ProIcon.ArrowRight, 11.5, p.ink))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Next match", "下一场评审")).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap());

    let live_lbl: const u8[:] = if live { kui::tr(ui, "Pause", "暂停") } else { kui::tr(ui, "Auto", "自动演进") };
    let live_btn = kui_ui::div(ui)
        .id_u64(eid_live).cursor_pointer().h(26.0).px_pad(9.0).rounded(6.5)
        .hover_bg(p.hover).flex_none().flex_row().items_center().gap(5.0)
        .child(kui::pro_icon(ui, if live { kui::ProIcon.Pause } else { kui::ProIcon.Play }, 11.5, p.text))
        .child(kui_ui::text_el(ui, live_lbl).text_size(11.5).font_medium().text_color(p.text).whitespace_nowrap());

    var panel_foot = kui_ui::div(ui)
        .w_full()
        .pt(2.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(6.0)
                .child(step_btn)
                .child(live_btn)
        );

    if match_winner_idx >= 0 && match_winner_idx < contenders.len {
        let wc = contenders[match_winner_idx];
        let wname: const u8[:] = if ui.chinese { wc.name_zh } else { wc.name };
        var pick_lbl: u8[..64] = [];
        if champ_idx == match_winner_idx {
            format(pick_lbl, kui::tr(ui, "Use champion:", "选用冠军方案："), " ", wname);
        } else {
            format(pick_lbl, kui::tr(ui, "Use", "选用"), " ", wname);
        }
        panel_foot = panel_foot.child(
            kui_ui::div(ui)
                .id_u64(eid_pick).cursor_pointer().h(26.0).px_pad(10.0).rounded(6.5)
                .bg(p.primary).hover_bg(kui::pro_mix_color(p.primary, p.on_primary, 0.12))
                .flex_none().flex_row().items_center().gap(5.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Check, 11.5, p.on_primary))
                .child(kui_ui::text_el(ui, pick_lbl).text_size(11.5).font_medium().text_color(p.on_primary).whitespace_nowrap())
        );
    }

    var match_panel = kui_ui::div(ui)
        .w_full()
        .p(12.0)
        .rounded(12.0)
        .bg(card_bg)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(8.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                .child(kui_ui::text_el(ui, match_heading).text_size(12.5).font_medium().text_color(p.strong).whitespace_nowrap())
                .child(kui_ui::text_el(ui, meta_right_txt).text_size(11.5).text_color(meta_right_col).truncate())
        );

    if im.has_verdict {
        match_panel = match_panel.child(
            kui_ui::div(ui).w_full().px_pad(10.0).py_pad(6.0).rounded(7.0).bg(brand_bg)
                .child(kui_ui::text_el(ui, im.verdict.reason).text_size(11.5).text_color(p.ink))
        );
    }

    match_panel = match_panel
        .child(
            kui_ui::div(ui).w_full().flex_row().items_stretch().gap(10.0)
                .child(render_answer_card(ui, p, contenders, im.upper_idx, im.has_verdict, im.verdict.score_u, up_w, lo_w))
                .child(render_answer_card(ui, p, contenders, im.lower_idx, im.has_verdict, im.verdict.score_l, lo_w, up_w))
        )
        .child(panel_foot);

    var inner = kui_ui::div(ui)
        .w_full()
        .max_w(716.0)
        .flex_col()
        .gap(10.0)
        .child(head_bar)
        .child(
            kui_ui::div(ui).w_full().flex_col().items_center()
                .child(col_heads)
                .child(bracket_canvas)
        )
        .child(match_panel);

    if picked_idx >= 0 && picked_idx < contenders.len {
        let pc = contenders[picked_idx];
        var toast_msg: u8[..64] = [];
        if ui.chinese {
            format(toast_msg, "已选用方案：", pc.name_zh);
        } else {
            format(toast_msg, "Selected winner: ", pc.name);
        }
        inner = inner.child(kui::pro_toast_banner(ui, toast_msg, p.green));
    }

    kui_ui::div(ui)
        .w_full()
        .max_h(484.0)
        .overflow_y_scroll()
        .flex_row()
        .justify_center()
        .child(inner)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    render_judge_bracket(ui, "story-judge-bracket")
}
