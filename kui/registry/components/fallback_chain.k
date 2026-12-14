// FallbackChain — Model failover flow diagram routing a request through prioritized LLM providers until one answers.
// Direct pure-K port of upstream KUI `registry/src/components/fallback_chain.rs`
// and `apps/story/src/extra_story/affect_pro.rs` ("fallback-chain").

namespace kui_fallback_chain;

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

let ROW_H: f32 = 66.0;
let ROW_GAP: f32 = 8.0;
let STAGE_DUR: f32 = 0.95;
let SVG_CHECK: const u8[:] = "<path d=\"M2.8 7.5 6.0 10.7 12.2 4.2\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";

enum AttemptStatus {
    Waiting,
    Trying,
    Failed,
    Answered,
    Skipped,
}

struct ChainEndpoint {
    name: u8[..48],
    app: u8[..24],
    text: u8[..180],
}

struct FallbackAttempt {
    id: u8[..24],
    model: u8[..32],
    brand: u8[..16],
    provider: u8[..24],
    status: AttemptStatus,
    will_fail: bool,
    failure_reason: u8[..32],
    duration_ms: i64,
    cost_usd: f32,
}

enum FocusedNode {
    Request,
    Model,
    Response,
}

enum FallbackChainEvent {
    ModelHealthToggled,
    Settled,
    Retried,
}

struct FallbackChain {
    title: u8[..48],
    route: u8[..24],
    request: ChainEndpoint,
    response: ChainEndpoint,
    fail_mask: i64,
    inspected: FocusedNode,
    inspected_model: i64,
    run_started: f64,
}

fn make_endpoint(name: const u8[:], app: const u8[:], text: const u8[:]) -> ChainEndpoint {
    var n: u8[..48] = [];
    n.append(name);
    var a: u8[..24] = [];
    a.append(app);
    var t: u8[..180] = [];
    t.append(text);
    ChainEndpoint { name: n, app: a, text: t }
}

fn make_attempt(
    id: const u8[:],
    model: const u8[:],
    brand: const u8[:],
    provider: const u8[:],
    will_fail: bool,
    reason: const u8[:],
    duration_ms: i64,
    cost_usd: f32,
) -> FallbackAttempt {
    var id_b: u8[..24] = [];
    id_b.append(id);
    var mod_b: u8[..32] = [];
    mod_b.append(model);
    var br_b: u8[..16] = [];
    br_b.append(brand);
    var pr_b: u8[..24] = [];
    pr_b.append(provider);
    var rs_b: u8[..32] = [];
    rs_b.append(reason);
    FallbackAttempt {
        id: id_b,
        model: mod_b,
        brand: br_b,
        provider: pr_b,
        status: AttemptStatus.Waiting,
        will_fail: will_fail,
        failure_reason: rs_b,
        duration_ms: duration_ms,
        cost_usd: cost_usd,
    }
}

fn default_attempts(fail_mask: i64) -> FallbackAttempt[..4] {
    var out: FallbackAttempt[..4] = [];
    out.push(make_attempt(
        "claude-sonnet", "Claude Sonnet 4.5", "claude", "AWS Bedrock",
        (fail_mask & 1) != 0, "Rate limited · 429", 1620, 0.0,
    ));
    out.push(make_attempt(
        "gpt-5", "GPT-5.4", "gpt", "Azure OpenAI",
        (fail_mask & 2) != 0, "Rate limited · 429", 940, 0.0024,
    ));
    out.push(make_attempt(
        "gemini-pro", "Gemini 2.5 Pro", "gemini", "Google Vertex",
        (fail_mask & 4) != 0, "Timeout · 504", 780, 0.0016,
    ));
    out.push(make_attempt(
        "deepseek-v3", "DeepSeek V3", "deepseek", "Fireworks",
        (fail_mask & 8) != 0, "Upstream reset · 502", 690, 0.0007,
    ));
    out
}

fn localize_reason(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "Rate limited · 429", "触发限流 · 429"); }
    if idx == 1 { return kui::tr(ui, "Rate limited · 429", "触发限流 · 429"); }
    if idx == 2 { return kui::tr(ui, "Timeout · 504", "网关超时 · 504"); }
    kui::tr(ui, "Upstream reset · 502", "上游连接重置 · 502")
}

fn format_ms(ms: i64) -> u8[..16] {
    var out: u8[..16] = [];
    if ms >= 1000 {
        let tenths = (ms + 50) / 100;
        let whole = tenths / 10;
        let frac = tenths % 10;
        format(out, whole, ".", frac, "s");
    } else {
        format(out, ms, "ms");
    }
    out
}

fn format_cost(usd: f32) -> u8[..16] {
    var out: u8[..16] = [];
    if usd <= 0.00001 {
        out.append("$0");
    } else {
        let ten_thou = (usd * 10000.0 + 0.5) as i64;
        let d0 = ten_thou / 10000;
        let rem = ten_thou % 10000;
        let d1 = rem / 1000;
        let d2 = (rem / 100) % 10;
        let d3 = (rem / 10) % 10;
        let d4 = rem % 10;
        format(out, "$", d0, ".", d1, d2, d3, d4);
    }
    out
}

fn spring_val(ui: kui_ui::Ui&, eid: u64, target: f32, dur: f32, rm: bool) -> f32 {
    let st .= ui.state_of(eid);
    if !st.initialized {
        st.initialized = true;
        st.primary_slide = kui_ui::slide_new(target);
    }
    st.primary_slide.duration(target, dur, rm);
    let v, moving = st.primary_slide.value(rm);
    if moving {
        ui.request_animation_frame();
    }
    v
}

struct Pt2 {
    x: f32,
    y: f32,
}

fn paint_bezier_link(
    dl: kui_ui::DrawList&,
    pb: kui_ui::PathBuilder&,
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
    base_color: kgpui::Hsla,
    pulse_color: kgpui::Hsla,
    has_pulse: bool,
    pulse_prog: f32,
    broken_red: bool,
    stroke_w: f32,
) {
    let dx = x1 - x0;
    let c1x = x0 + dx * 0.55;
    let c2x = x0 + dx * 0.45;
    let steps: i64 = 24;
    let steps_f: f32 = 24.0;
    var pts: Pt2[..30] = [];
    for i in 0..(steps + 1) {
        let t = i / steps_f;
        let inv = 1.0 - t;
        let bx = inv * inv * inv * x0 + 3.0 * inv * inv * t * c1x + 3.0 * inv * t * t * c2x + t * t * t * x1;
        let by = inv * inv * inv * y0 + 3.0 * inv * inv * t * y0 + 3.0 * inv * t * t * y1 + t * t * t * y1;
        pts.push(Pt2 { x: bx, y: by });
    }

    if broken_red {
        let split_a: i64 = 15;
        let split_b: i64 = 19;
        pb.reset();
        for i in 0..(split_a + 1) {
            if i == 0 { pb.move_to(kui_ui::point(pts[i].x, pts[i].y)); } else { pb.line_to(kui_ui::point(pts[i].x, pts[i].y)); }
        }
        pb.stroke_into(dl, stroke_w, base_color, false);

        pb.reset();
        for i in split_b..(steps + 1) {
            if i == split_b { pb.move_to(kui_ui::point(pts[i].x, pts[i].y)); } else { pb.line_to(kui_ui::point(pts[i].x, pts[i].y)); }
        }
        pb.stroke_into(dl, stroke_w, base_color.opacity(0.45), false);

        let mid = pts[17];
        pb.reset();
        pb.move_to(kui_ui::point(mid.x - 3.2, mid.y - 3.2));
        pb.line_to(kui_ui::point(mid.x + 3.2, mid.y + 3.2));
        pb.stroke_into(dl, 1.5, base_color, false);
        pb.reset();
        pb.move_to(kui_ui::point(mid.x + 3.2, mid.y - 3.2));
        pb.line_to(kui_ui::point(mid.x - 3.2, mid.y + 3.2));
        pb.stroke_into(dl, 1.5, base_color, false);
        return;
    }

    pb.reset();
    for i in 0..(steps + 1) {
        if i == 0 { pb.move_to(kui_ui::point(pts[i].x, pts[i].y)); } else { pb.line_to(kui_ui::point(pts[i].x, pts[i].y)); }
    }
    pb.stroke_into(dl, stroke_w, base_color, false);

    if has_pulse {
        let prog = min(1.0, max(0.0, pulse_prog));
        let head = prog * steps_f;
        let span: f32 = 6.5;
        for i in 0..steps {
            let mid = i + 0.5;
            let dist = abs(mid - head);
            if dist <= span {
                let falloff = min(1.0, max(0.0, 1.0 - dist / span));
                let alpha = falloff * falloff;
                pb.reset();
                pb.move_to(kui_ui::point(pts[i].x, pts[i].y));
                pb.line_to(kui_ui::point(pts[i + 1].x, pts[i + 1].y));
                pb.stroke_into(dl, stroke_w + 0.9 * alpha, pulse_color.opacity(alpha), false);
            }
        }
    }
}

fn render_links_canvas(
    ui: kui_ui::Ui&,
    is_left: bool,
    attempts: const FallbackAttempt[:],
    vis_arr: const f32[:],
    spt_arr: const f32[:],
    stack_h: f32,
    link_idle: kgpui::Hsla,
    accent_blue: kgpui::Hsla,
    ok_col: kgpui::Hsla,
    fail_col: kgpui::Hsla,
    has_pulse: bool,
    pulse_t: f32,
) -> kui_ui::El {
    let bw: f32 = 40.0;
    let mid_y = stack_h * 0.5;
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let green_glow = kui_ui::rgb(0xd8ffe6);

    for i in 0..attempts.len {
        let st = attempts[i].status;
        let vis = vis_arr[i];
        let spt = spt_arr[i];
        let ry = i * (ROW_H + ROW_GAP) + ROW_H * 0.5;

        if is_left {
            match st {
                Failed => {
                    paint_bezier_link(dl, pb, 0.0, mid_y, bw, ry, fail_col.opacity(vis), fail_col, false, 0.0, true, 1.5 + 0.3 * spt);
                },
                Trying => {
                    paint_bezier_link(dl, pb, 0.0, mid_y, bw, ry, accent_blue.opacity(0.65 * vis), accent_blue, has_pulse, pulse_t, false, 1.75 + 0.3 * spt);
                },
                Answered => {
                    paint_bezier_link(dl, pb, 0.0, mid_y, bw, ry, ok_col.opacity(vis), green_glow, has_pulse, pulse_t, false, 1.75 + 0.3 * spt);
                },
                _ => {
                    paint_bezier_link(dl, pb, 0.0, mid_y, bw, ry, link_idle.opacity(min(1.0, 0.7 * vis + 0.25 * spt)), accent_blue, has_pulse && spt > 0.5, pulse_t, false, 1.3 + 0.35 * spt);
                },
            }
            // Failover cascade step down from failed row i-1 into active row i
            if i > 0 && attempts[i - 1].status == AttemptStatus.Failed && (st == AttemptStatus.Trying || st == AttemptStatus.Answered) {
                let prev_y = (i - 1) * (ROW_H + ROW_GAP) + ROW_H * 0.5 + 9.0;
                let cur_y = ry - 9.0;
                let rail_x = bw - 6.0;
                let cc = if st == AttemptStatus.Trying { accent_blue } else { ok_col };
                pb.reset();
                pb.move_to(kui_ui::point(rail_x, prev_y));
                pb.line_to(kui_ui::point(rail_x, cur_y));
                pb.stroke_into(dl, 1.55, cc.opacity(0.65 * vis), false);
                if has_pulse {
                    let py = prev_y + (cur_y - prev_y) * pulse_t;
                    pb.reset();
                    pb.add_circle(rail_x, py, 2.5, 10);
                    pb.fill_into(dl, cc);
                }
            }
        } else {
            if st == AttemptStatus.Answered {
                paint_bezier_link(dl, pb, 0.0, ry, bw, mid_y, ok_col.opacity(vis), green_glow, has_pulse, pulse_t, false, 1.8 + 0.3 * spt);
            } else {
                paint_bezier_link(dl, pb, 0.0, ry, bw, mid_y, link_idle.opacity(0.55 * vis), link_idle, false, 0.0, false, 1.2);
            }
        }
    }

    kui_ui::canvas_el(ui, bw, stack_h, dl.vertices).flex_none()
}

fn render_fallback_chain(ui: kui_ui::Ui&, id_name: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(id_name);
    let eid_state = kui_ui::eid_child(base, "fbk-st");
    let eid_replay = kui_ui::eid_child(base, "fbk-replay");
    let eid_req = kui_ui::eid_child(base, "fbk-req");
    let eid_resp = kui_ui::eid_child(base, "fbk-resp");
    let eid_row_base = kui_ui::eid_child(base, "fbk-mrow");

    let now_t = kui_ui::now_secs();
    let req_ep = make_endpoint(
        "HubSpot · Ticket #4821",
        "hubspot",
        "Summarize this ticket for the on-call engineer: what broke, who is affected, and what the customer already tried.",
    );
    let resp_ep = make_endpoint(
        "Slack · #support",
        "slack",
        "SSO callback fails on Safari 18 due to SameSite=Strict cookie drop; 14 enterprise seats affected; customer cleared cache with no change.",
    );

    // State: int_val = fail_mask (default 1 => Claude 429 fails, GPT-5.4 answers),
    // bool_val = false, float_val = run_started, float_val2 = inspected_kind (0=Model, 1=Request, 2=Response)
    var fail_mask: i64 = 1;
    var run_started: f64 = now_t;
    var inspected_kind: i64 = 0;
    {
        let st .= ui.state_of(eid_state);
        if !st.initialized {
            st.initialized = true;
            st.int_val = 1;
            st.clock.start_secs = now_t;
            st.float_val2 = 0.0;
        }
        fail_mask = st.int_val;
        run_started = st.clock.start_secs;
        inspected_kind = st.float_val2 as i64;
    }

    // Handle interactions
    if ui.was_clicked(eid_replay) {
        run_started = now_t;
        ui.request_animation_frame();
    }
    if ui.was_clicked(eid_req) {
        inspected_kind = if inspected_kind == 1 { 0 } else { 1 };
    }
    if ui.was_clicked(eid_resp) {
        inspected_kind = if inspected_kind == 2 { 0 } else { 2 };
    }
    for i in 0..4 {
        let rid = kui_ui::eid_index(eid_row_base, i);
        if ui.was_clicked(rid) {
            let bit: i64 = 1 << i;
            fail_mask = fail_mask ^ bit;
            inspected_kind = 0;
            run_started = now_t;
            ui.request_animation_frame();
        }
    }

    // Persist state
    {
        let st .= ui.state_of(eid_state);
        st.int_val = fail_mask;
        st.clock.start_secs = run_started;
        st.float_val2 = inspected_kind;
    }

    var attempts = default_attempts(fail_mask);
    let run_age: f32 = if rm { 99.0 } else { max(0.0, (now_t - run_started) as f32) };

    // Recompute failover statuses at current run_age
    var cursor_t: f32 = 0.0;
    var winner_found = false;
    var still_animating = false;
    var trying_idx: i64 = -1;
    var answered_idx: i64 = -1;

    for i in 0..attempts.len {
        if winner_found {
            attempts[i].status = AttemptStatus.Skipped;
            continue;
        }
        if run_age < cursor_t {
            attempts[i].status = AttemptStatus.Waiting;
            still_animating = true;
        } else if run_age < cursor_t + STAGE_DUR {
            attempts[i].status = AttemptStatus.Trying;
            trying_idx = i;
            still_animating = true;
            for r in (i + 1)..attempts.len {
                attempts[r].status = AttemptStatus.Waiting;
            }
            break;
        } else if attempts[i].will_fail {
            attempts[i].status = AttemptStatus.Failed;
            cursor_t += STAGE_DUR;
        } else {
            attempts[i].status = AttemptStatus.Answered;
            answered_idx = i;
            winner_found = true;
        }
    }

    var all_failed = attempts.len > 0;
    for i in 0..attempts.len {
        if attempts[i].status != AttemptStatus.Failed {
            all_failed = false;
            break;
        }
    }

    if !rm && (still_animating || trying_idx >= 0 || answered_idx >= 0) {
        ui.request_animation_frame();
    }

    let pulse_raw = (now_t / 1.35) as f32;
    let pulse_t = pulse_raw - floor(pulse_raw);

    var total_ms: i64 = 0;
    var total_cost: f32 = 0.0;
    for i in 0..attempts.len {
        match attempts[i].status {
            Failed => { total_ms += attempts[i].duration_ms; },
            Answered => {
                total_ms += attempts[i].duration_ms;
                total_cost += attempts[i].cost_usd;
            },
            Trying => { total_ms += 380; },
            _ => {},
        }
    }

    let area_bg = if p.dark { kui_ui::rgb(0x19191b) } else { kui_ui::rgb(0xfbfbfb) };
    let card_bg = if p.dark { kui_ui::rgb(0x232327) } else { kui_ui::rgb(0xffffff) };
    let fill_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.05) };
    let link_idle = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.18) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.16) };
    let accent_blue = if p.dark { kui_ui::rgb(0x4fb0fe) } else { kui_ui::rgb(0x0070d6) };
    let dot_idle_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.07) };

    // Determine hovered model row
    var hovered_idx: i64 = -1;
    for i in 0..attempts.len {
        if ui.is_hovered(kui_ui::eid_index(eid_row_base, i)) {
            hovered_idx = i;
            break;
        }
    }

    var vis_arr: f32[..4] = [];
    var spt_arr: f32[..4] = [];
    for i in 0..attempts.len {
        let base_op: f32 = match attempts[i].status {
            Skipped => 0.56,
            Waiting => 0.80,
            _ => 1.0,
        };
        let t_op: f32 = if hovered_idx == i { 1.0 } else if hovered_idx >= 0 { 0.42 } else { base_op };
        let t_sp: f32 = if hovered_idx == i { 1.0 } else { 0.0 };
        let rid = kui_ui::eid_index(eid_row_base, i);
        vis_arr.push(spring_val(ui, kui_ui::eid_child(rid, "op"), t_op, 0.22, rm));
        spt_arr.push(spring_val(ui, kui_ui::eid_child(rid, "sp"), t_sp, 0.20, rm));
    }

    // 1. Top Summary Bar
    var state_txt: u8[..48] = [];
    var dot_col = p.faint;
    var state_fg = p.muted;
    if trying_idx >= 0 {
        dot_col = accent_blue;
        state_fg = p.ink;
        if ui.chinese {
            format(state_txt, "第 ", trying_idx + 1, " / ", attempts.len, " 次尝试");
        } else {
            format(state_txt, "Attempt ", trying_idx + 1, " of ", attempts.len);
        }
    } else if answered_idx >= 0 {
        dot_col = p.green;
        state_fg = p.green_ink;
        let ms_f = format_ms(total_ms);
        if ui.chinese {
            format(state_txt, "已在 ", ms_f, " 内成功响应");
        } else {
            format(state_txt, "Answered in ", ms_f);
        }
    } else if all_failed {
        dot_col = p.red;
        state_fg = p.red_ink;
        if ui.chinese {
            format(state_txt, "全部 ", attempts.len, " 个模型尝试失败");
        } else {
            format(state_txt, "All ", attempts.len, " attempts failed");
        }
    } else {
        state_txt.append(kui::tr(ui, "Queued", "等待请求"));
    }

    let anim_ms = (spring_val(ui, kui_ui::eid_child(base, "tot-ms"), total_ms, 0.26, rm) + 0.5) as i64;
    var ms_lbl: u8[..16] = [];
    format(ms_lbl, anim_ms, "ms");
    let cost_lbl = format_cost(total_cost);

    let replay_lbl: const u8[:] = if all_failed {
        kui::tr(ui, "Retry", "重试请求")
    } else {
        kui::tr(ui, "Replay", "重播转移")
    };
    let replay_btn = kui_ui::div(ui)
        .id_u64(eid_replay)
        .cursor_pointer()
        .h(26.0)
        .px_pad(9.0)
        .rounded(6.5)
        .bg(if all_failed { p.primary } else if ui.is_hovered(eid_replay) { p.hover } else { card_bg })
        .border_1()
        .border_color(if all_failed { p.primary } else { p.line })
        .flex_none()
        .flex_row()
        .items_center()
        .gap(5.0)
        .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 11.5, if all_failed { p.on_primary } else { p.ink }))
        .child(kui_ui::text_el(ui, replay_lbl).text_size(11.5).font_medium().text_color(if all_failed { p.on_primary } else { p.ink }).whitespace_nowrap());

    var state_badge = kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0);
    if answered_idx >= 0 {
        state_badge = state_badge.child(kui::pro_svg(ui, SVG_CHECK, 12.5, 16.0, p.green_ink));
    } else {
        state_badge = state_badge.child(kui_ui::div(ui).w(6.0).h(6.0).rounded(99.0).bg(dot_col).flex_none());
    }
    state_badge = state_badge.child(
        kui_ui::text_el(ui, state_txt).text_size(12.0).font_medium().text_color(state_fg).whitespace_nowrap()
    );

    let top_bar = kui_ui::div(ui)
        .w_full()
        .min_h(28.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(10.0)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Summarize support ticket", "汇总客服工单故障详情"))
                .text_size(13.0).font_medium().text_color(p.strong).truncate()
        )
        .child(
            kui_ui::div(ui).flex_none().flex_row().items_center().gap(10.0)
                .child(state_badge)
                .child(
                    kui_ui::div(ui).pl(9.0).border_l_1().border_color(p.line_strong).flex_none().flex_row().items_center().gap(4.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Clock, 12.0, p.faint))
                        .child(kui_ui::text_el(ui, ms_lbl).text_size(11.5).font_mono().text_color(p.ink).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui).pl(9.0).border_l_1().border_color(p.line_strong).flex_none().flex_row().items_center()
                        .child(kui_ui::text_el(ui, cost_lbl).text_size(11.5).font_mono().text_color(p.ink).whitespace_nowrap())
                )
                .child(replay_btn)
        );

    // 2. Request & Response Endpoint Nodes
    let ep_w: f32 = 122.0;
    let req_sel = inspected_kind == 1;
    let req_sq_bg = accent_blue.opacity(if p.dark { 0.14 } else { 0.10 });
    let req_node = kui_ui::div(ui)
        .id_u64(eid_req)
        .cursor_pointer()
        .w(ep_w)
        .h(50.0)
        .px_pad(8.0)
        .rounded(10.0)
        .bg(if ui.is_hovered(eid_req) { kui::pro_mix_color(card_bg, accent_blue, 0.05) } else { card_bg })
        .border_1()
        .border_color(if req_sel { accent_blue.opacity(0.65) } else { p.line })
        .flex_none()
        .flex_row()
        .items_center()
        .gap(7.0)
        .child(
            kui_ui::div(ui).w(26.0).h(26.0).flex_none().rounded(7.0).bg(req_sq_bg).border_1().border_color(accent_blue.opacity(0.24))
                .flex_row().items_center().justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 13.0, accent_blue))
        )
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Request", "入站请求")).text_size(12.0).font_medium().text_color(p.strong).truncate())
                .child(kui_ui::text_el(ui, "kense/auto").text_size(10.5).font_mono().text_color(p.muted).truncate())
        );

    let resp_sel = inspected_kind == 2;
    let resp_sub: const u8[:] = if answered_idx >= 0 {
        kui::tr(ui, "200 OK", "已返回")
    } else if all_failed {
        kui::tr(ui, "No answer", "未获得响应")
    } else {
        kui::tr(ui, "Waiting…", "等待中…")
    };
    let resp_bdr = if resp_sel {
        accent_blue.opacity(0.65)
    } else if answered_idx >= 0 {
        p.green.opacity(0.55)
    } else if all_failed {
        p.red.opacity(0.45)
    } else {
        p.line
    };
    let resp_sq_bg = if answered_idx >= 0 {
        p.green.opacity(0.14)
    } else if all_failed {
        p.red.opacity(0.14)
    } else {
        fill_bg
    };
    let resp_ic_fg = if answered_idx >= 0 {
        p.green_ink
    } else if all_failed {
        p.red_ink
    } else {
        p.muted
    };
    let resp_node = kui_ui::div(ui)
        .id_u64(eid_resp)
        .cursor_pointer()
        .w(ep_w)
        .h(50.0)
        .px_pad(8.0)
        .rounded(10.0)
        .bg(if ui.is_hovered(eid_resp) { kui::pro_mix_color(card_bg, p.green, 0.05) } else { card_bg })
        .border_1()
        .border_color(resp_bdr)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(7.0)
        .child(
            kui_ui::div(ui).w(26.0).h(26.0).flex_none().rounded(7.0).bg(resp_sq_bg).border_1().border_color(resp_bdr)
                .flex_row().items_center().justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.Thread, 13.0, resp_ic_fg))
        )
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Response", "返回结果")).text_size(12.0).font_medium().text_color(p.strong).truncate())
                .child(kui_ui::text_el(ui, resp_sub).text_size(10.5).text_color(resp_ic_fg).truncate())
        );

    // 3. Ordered Priority Model Cards with 20-dot segmented status bar
    let stack_h = attempts.len * ROW_H + (attempts.len - 1) * ROW_GAP;
    var models_col = kui_ui::div(ui).flex_1().min_w(260.0).flex_col().gap(ROW_GAP);

    for i in 0..attempts.len {
        let att = attempts[i];
        let rid = kui_ui::eid_index(eid_row_base, i);
        let is_hov = hovered_idx == i;
        let row_op = vis_arr[i];

        let badge_bg = match att.status {
            Trying => accent_blue,
            Failed => p.red,
            Answered => p.green,
            _ => card_bg,
        };
        let badge_fg = match att.status {
            Trying => kui_ui::rgb(0xffffff),
            Failed => kui_ui::rgb(0xffffff),
            Answered => kui_ui::rgb(0xffffff),
            _ => p.muted,
        };
        let row_border = match att.status {
            Trying => accent_blue.opacity(0.62),
            Answered => p.green.opacity(0.55),
            Failed => p.red.opacity(0.38),
            _ => p.line,
        };

        var failed_before: i64 = 0;
        for j in 0..i {
            if attempts[j].status == AttemptStatus.Failed { failed_before += 1; }
        }
        let stage_frac: f32 = if rm {
            0.62
        } else {
            let t0 = failed_before * STAGE_DUR;
            min(0.96, max(0.18, (run_age - t0) / STAGE_DUR))
        };

        var status_row = kui_ui::div(ui).flex_row().items_center().gap(4.5);
        match att.status {
            Trying => {
                let sh_col = kui::pro_mix_color(accent_blue, p.strong, (0.5 + 0.5 * sin(now_t * 5.0)) as f32);
                status_row = status_row.child(
                    kui_ui::text_el(ui, kui::tr(ui, "Trying…", "正在尝试请求…")).text_size(11.0).font_medium().text_color(sh_col).whitespace_nowrap()
                );
            },
            Failed => {
                status_row = status_row.child(
                    kui_ui::text_el(ui, localize_reason(ui, i)).text_size(11.0).text_color(p.red_ink).whitespace_nowrap()
                );
            },
            Answered => {
                status_row = status_row
                    .child(kui::pro_svg(ui, SVG_CHECK, 11.5, 16.0, p.green_ink))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Answered · 200 OK", "成功响应 · 200 OK")).text_size(11.0).font_medium().text_color(p.green_ink).whitespace_nowrap());
            },
            Skipped => {
                status_row = status_row.child(
                    kui_ui::text_el(ui, kui::tr(ui, "Waiting", "排队待命")).text_size(11.0).text_color(p.muted).whitespace_nowrap()
                );
            },
            Waiting => {
                let wait_lbl: const u8[:] = if trying_idx >= 0 && trying_idx + 1 == i {
                    kui::tr(ui, "Up next", "下一顺位备选")
                } else {
                    kui::tr(ui, "Waiting", "排队待命")
                };
                status_row = status_row.child(
                    kui_ui::text_el(ui, wait_lbl).text_size(11.0).text_color(p.muted).whitespace_nowrap()
                );
            },
        }

        // 20-dot segmented status progress bar
        var seg_bar = kui_ui::div(ui).mt(3.0).flex_row().items_center().gap(2.5);
        let lit_dots: i64 = max(3, min(19, (stage_frac * 20.0 + 0.99) as i64));
        for d_i in 0..20 {
            let dot_fill = match att.status {
                Failed => if d_i < 9 { p.red.opacity(0.82) } else { dot_idle_bg },
                Trying => if d_i + 1 == lit_dots { accent_blue } else if d_i < lit_dots { accent_blue.opacity(0.78) } else { dot_idle_bg },
                Answered => p.green.opacity(0.82),
                _ => dot_idle_bg,
            };
            seg_bar = seg_bar.child(kui_ui::div(ui).w(4.5).h(3.5).rounded(1.5).bg(dot_fill));
        }

        var num_buf: u8[..8] = [];
        format(num_buf, i + 1);

        let left_tile = kui_ui::div(ui)
            .w(28.0)
            .h(28.0)
            .flex_none()
            .flex_col()
            .items_center()
            .justify_center()
            .child(kui::pro_app_tile(ui, att.brand, 26.0));

        let prio_pill = kui_ui::div(ui)
            .w(15.0)
            .h(15.0)
            .rounded(99.0)
            .bg(badge_bg)
            .border_1()
            .border_color(p.line)
            .flex_none()
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui_ui::text_el(ui, num_buf).text_size(9.0).font_semibold().text_color(badge_fg));

        var right_box = kui_ui::div(ui).flex_none().flex_col().items_end().gap(1.0);
        match att.status {
            Failed => {
                right_box = right_box
                    .child(kui_ui::text_el(ui, format_ms(att.duration_ms)).text_size(11.0).font_mono().text_color(p.ink).whitespace_nowrap())
                    .child(kui_ui::text_el(ui, "$0").text_size(10.5).font_mono().text_color(p.muted).whitespace_nowrap());
            },
            Answered => {
                right_box = right_box
                    .child(kui_ui::text_el(ui, format_ms(att.duration_ms)).text_size(11.0).font_mono().text_color(p.ink).whitespace_nowrap())
                    .child(kui_ui::text_el(ui, format_cost(att.cost_usd)).text_size(10.5).font_mono().text_color(p.muted).whitespace_nowrap());
            },
            Trying => {
                let est_ms: i64 = max(380, (stage_frac * att.duration_ms) as i64);
                right_box = right_box
                    .child(kui_ui::text_el(ui, format_ms(est_ms)).text_size(11.0).font_mono().text_color(p.ink).whitespace_nowrap())
                    .child(kui_ui::text_el(ui, format_cost(att.cost_usd * 0.5)).text_size(10.5).font_mono().text_color(p.muted).whitespace_nowrap());
            },
            _ => {
                right_box = right_box.child(kui_ui::text_el(ui, "–").text_size(11.5).text_color(p.faint));
            },
        }

        let card_bg_cur = if is_hov {
            kui::pro_mix_color(card_bg, if att.status == AttemptStatus.Answered { p.green } else { accent_blue }, 0.05)
        } else {
            card_bg
        };

        var row_card = kui_ui::div(ui)
            .id_u64(rid)
            .cursor_pointer()
            .w_full()
            .h(ROW_H)
            .px_pad(10.0)
            .rounded(10.0)
            .bg(card_bg_cur)
            .border_1()
            .border_color(if is_hov { p.line_strong } else { row_border })
            .opacity(row_op)
            .flex_row()
            .items_center()
            .gap(8.0)
            .child(prio_pill)
            .child(left_tile)
            .child(
                kui_ui::div(ui).flex_1().min_w(0.0).flex_col().justify_center().gap(1.0)
                    .child(
                        kui_ui::div(ui).w_full().flex_row().items_center().gap(6.0)
                            .child(kui_ui::text_el(ui, att.model).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap().flex_none())
                            .child(kui_ui::text_el(ui, att.provider).text_size(10.5).text_color(p.faint).truncate())
                    )
                    .child(status_row)
                    .child(seg_bar)
            );

        if is_hov {
            let chip_bg = if att.will_fail { p.red_soft } else { p.chip };
            let chip_fg = if att.will_fail { p.red_ink } else { p.text };
            let chip_lbl: const u8[:] = if att.will_fail {
                kui::tr(ui, "Restore", "恢复正常")
            } else {
                kui::tr(ui, "Fail 429", "模拟限流")
            };
            row_card = row_card.child(
                kui_ui::div(ui).h(19.0).px_pad(6.0).rounded(5.0).bg(chip_bg).border_1().border_color(chip_fg.opacity(0.24))
                    .flex_none().flex_row().items_center()
                    .child(kui_ui::text_el(ui, chip_lbl).text_size(10.0).font_medium().text_color(chip_fg).whitespace_nowrap())
            );
        }

        row_card = row_card.child(right_box);
        models_col = models_col.child(row_card);
    }

    // 4. Left & Right Bezier connector canvases
    let left_links = render_links_canvas(
        ui, true, attempts, vis_arr, spt_arr, stack_h,
        link_idle, accent_blue, p.green, p.red, !rm, pulse_t,
    );
    let right_links = render_links_canvas(
        ui, false, attempts, vis_arr, spt_arr, stack_h,
        link_idle, accent_blue, p.green, p.red, !rm, pulse_t,
    );

    let flow_stage = kui_ui::div(ui)
        .w_full()
        .py_pad(16.0)
        .px_pad(14.0)
        .rounded(12.0)
        .bg(area_bg)
        .border_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .child(req_node)
        .child(left_links)
        .child(models_col)
        .child(right_links)
        .child(resp_node);

    var root = kui_ui::div(ui)
        .w_full()
        .max_w(756.0)
        .flex_col()
        .gap(10.0)
        .child(top_bar)
        .child(flow_stage);

    // 5. Optional endpoint inspector strip when Request or Response is clicked
    if inspected_kind == 1 {
        root = root.child(
            kui_ui::div(ui)
                .w_full()
                .px_pad(12.0)
                .py_pad(9.0)
                .rounded(10.0)
                .bg(card_bg)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_start()
                .gap(9.0)
                .child(
                    kui_ui::div(ui).w(22.0).h(22.0).flex_none().rounded(6.0).bg(req_sq_bg)
                        .flex_row().items_center().justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 12.0, accent_blue))
                )
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
                        .child(
                            kui_ui::div(ui).flex_row().items_center().gap(6.0)
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Incoming prompt", "入站提示词")).text_size(11.5).font_medium().text_color(p.strong).whitespace_nowrap())
                                .child(kui_ui::text_el(ui, req_ep.name).text_size(11.0).text_color(p.muted).truncate())
                        )
                        .child(kui_ui::text_el(ui, req_ep.text).text_size(11.5).text_color(p.text))
                )
        );
    } else if inspected_kind == 2 {
        var ans_hdr: u8[..64] = [];
        if answered_idx >= 0 {
            format(ans_hdr, kui::tr(ui, "Answered by", "响应模型："), " ", attempts[answered_idx].model);
        } else {
            ans_hdr.append(kui::tr(ui, "Awaiting completion", "等待模型完成响应"));
        }
        let resp_body: const u8[:] = if answered_idx >= 0 {
            resp_ep.text
        } else if all_failed {
            kui::tr(
                ui,
                "Every configured provider failed — click a model row to restore it or press Retry.",
                "所有候选模型均返回错误——点击任一模型行恢复正常或点击重试。",
            )
        } else {
            kui::tr(ui, "Routing request across fallback chain…", "正在沿备用链路由请求…")
        };

        root = root.child(
            kui_ui::div(ui)
                .w_full()
                .px_pad(12.0)
                .py_pad(9.0)
                .rounded(10.0)
                .bg(card_bg)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_start()
                .gap(9.0)
                .child(
                    kui_ui::div(ui).w(22.0).h(22.0).flex_none().rounded(6.0).bg(resp_sq_bg)
                        .flex_row().items_center().justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.Thread, 12.0, resp_ic_fg))
                )
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
                        .child(
                            kui_ui::div(ui).flex_row().items_center().gap(6.0)
                                .child(kui_ui::text_el(ui, ans_hdr).text_size(11.5).font_medium().text_color(p.strong).whitespace_nowrap())
                                .child(kui_ui::text_el(ui, resp_ep.name).text_size(11.0).text_color(p.muted).truncate())
                        )
                        .child(kui_ui::text_el(ui, resp_body).text_size(11.5).text_color(if answered_idx >= 0 { p.text } else { p.muted }))
                )
        );
    }

    kui_ui::div(ui)
        .w_full()
        .flex_row()
        .justify_center()
        .child(root)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    render_fallback_chain(ui, "story-fallback-chain")
}
