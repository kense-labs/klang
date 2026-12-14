// AgentLoop — Interactive Gather / Act / Verify agent execution orbit with comet trail,
// live tool & verification result cards, accumulating context panel, and playback controls.
// Exact 1:1 pure-K source-to-source port of KUI registry/src/components/agent_loop.rs
// and apps/story/src/extra_story/agent_loop.rs.

namespace kui_agent_loop;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.brand_mark;
import components.pro_chrome;

struct LoopCall {
    tool: u8[..32] = [],
    action_en: u8[..64] = [],
    action_zh: u8[..64] = [],
    result_en: u8[..80] = [],
    result_zh: u8[..80] = [],
    failed: bool = false,
}

struct LoopIteration {
    context_en: u8[..64] = [],
    context_zh: u8[..64] = [],
    detail_en: u8[..80] = [],
    detail_zh: u8[..80] = [],
    tokens: i64 = 0,
    call_count: i64 = 0,
    calls: LoopCall[3] = [LoopCall { .. }; 3],
    passed: bool = false,
    verification_en: u8[..96] = [],
    verification_zh: u8[..96] = [],
}

enum LoopStation {
    Gather,
    Act,
    Verify,
}

enum AgentLoopEvent {
    None,
    Station,
    Done,
    Speed,
}

enum Cue {
    Gather,
    Call,
    ResolveCall,
    Verify,
    ResolveCheck,
    Finish,
}

struct Beat {
    iteration: i64 = 0,
    cue: Cue = Cue.Gather,
    call_idx: i64 = 0,
}

struct Lanes {
    has_check: bool = false,
    check_idx: i64 = 0,
    check_beat: Beat = Beat {},
    has_tool: bool = false,
    tool_idx: i64 = 0,
    tool_beat: Beat = Beat {},
    gathered: i64 = 0,
}

struct LoopLayout {
    ring_width: f32 = 400.0,
    radius: f32 = 94.0,
    center_y: f32 = 128.0,
    ring_height: f32 = 242.0,
    horizontal: bool = true,
    split: bool = true,
    compact: bool = false,
}

root struct AgentLoop {
    initialized: bool = false,
    model: u8[..48] = [],
    iterations: LoopIteration[>..] = [],
    beats: Beat[>..] = [],
    landed: i64 = 0,
    elapsed: f32 = 0.0,
    playing: bool = false,
    autoplay: bool = true,
    has_step_to: bool = false,
    step_to: i64 = 0,
    speed: f32 = 1.0,
    has_last_frame: bool = false,
    last_frame_secs: f64 = 0.0,
    last_event: AgentLoopEvent = AgentLoopEvent.None,
}

fn set_u8_32(dst: u8[..32]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 32) { dst.push(s[i]); }
}
fn set_u8_48(dst: u8[..48]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 48) { dst.push(s[i]); }
}
fn set_u8_64(dst: u8[..64]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 64) { dst.push(s[i]); }
}
fn set_u8_80(dst: u8[..80]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 80) { dst.push(s[i]); }
}
fn set_u8_96(dst: u8[..96]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 96) { dst.push(s[i]); }
}

fn beat_station(b: Beat) -> LoopStation {
    match b.cue {
        Gather => LoopStation.Gather,
        Finish => LoopStation.Gather,
        Call => LoopStation.Act,
        ResolveCall => LoopStation.Act,
        Verify => LoopStation.Verify,
        ResolveCheck => LoopStation.Verify,
    }
}

fn beat_duration(b: Beat) -> f32 {
    match b.cue {
        Gather => 0.95,
        Call => 0.72,
        ResolveCall => 1.00,
        Verify => 0.72,
        ResolveCheck => 1.12,
        Finish => 0.76,
    }
}

fn beat_step_stop(b: Beat) -> bool {
    b.cue == Cue.Gather || b.cue == Cue.ResolveCall || b.cue == Cue.ResolveCheck || b.cue == Cue.Finish
}

fn ease_smooth(t_in: f32) -> f32 {
    let t = kui_ui::clamp01(t_in);
    t * t * (3.0 - 2.0 * t)
}

fn station_angle(s: LoopStation) -> f32 {
    let pi_f = PI as f32;
    match s {
        Gather => -pi_f * 0.5,
        Act => pi_f / 6.0,
        Verify => 5.0 * pi_f / 6.0,
    }
}

fn rem_tau(a: f32) -> f32 {
    let tau_f = TAU as f32;
    let q = floor(a / tau_f);
    var r = a - q * tau_f;
    if r < 0.0 { r += tau_f; }
    r
}

fn build_timeline(iters: const LoopIteration[:], out: Beat[>..]&) {
    out.resize(0);
    for i in 0..iters.len {
        out.push(Beat { iteration: i, cue: Cue.Gather, call_idx: 0 });
        for c in 0..iters[i].call_count {
            out.push(Beat { iteration: i, cue: Cue.Call, call_idx: c });
            out.push(Beat { iteration: i, cue: Cue.ResolveCall, call_idx: c });
        }
        out.push(Beat { iteration: i, cue: Cue.Verify, call_idx: 0 });
        out.push(Beat { iteration: i, cue: Cue.ResolveCheck, call_idx: 0 });
    }
    if iters.len > 0 {
        out.push(Beat { iteration: iters.len - 1, cue: Cue.Finish, call_idx: 0 });
    }
}

fn compute_lanes(beats: const Beat[:], landed: i64) -> Lanes {
    var lanes = Lanes {};
    let n = min(landed, beats.len);
    for i in 0..n {
        let b = beats[i];
        match b.cue {
            Gather => { lanes.gathered = b.iteration + 1; },
            Call => { lanes.has_tool = true; lanes.tool_idx = i; lanes.tool_beat = b; },
            ResolveCall => { lanes.has_tool = true; lanes.tool_idx = i; lanes.tool_beat = b; },
            Verify => { lanes.has_check = true; lanes.check_idx = i; lanes.check_beat = b; },
            ResolveCheck => { lanes.has_check = true; lanes.check_idx = i; lanes.check_beat = b; },
            Finish => {},
        }
    }
    lanes
}

fn compute_layout(width: f32) -> LoopLayout {
    let horizontal = width >= 604.0;
    let ring_width = if horizontal { width - 220.0 } else { width };
    let compact = ring_width < 355.0;
    let radius = if compact { kui_ui::clampf(ring_width * 0.22, 40.0, 76.0) } else { 94.0 };
    let center_y = 34.0 + radius;
    let ring_height = if compact { center_y + radius + 17.0 } else { 242.0 };
    LoopLayout {
        ring_width: ring_width,
        radius: radius,
        center_y: center_y,
        ring_height: ring_height,
        horizontal: horizontal,
        split: horizontal || ring_width >= 440.0,
        compact: compact,
    }
}

fn format_tokens(v: i64) -> u8[..24] {
    var out: u8[..24] = [];
    if v >= 1000 {
        let whole = v / 1000;
        let dec = (v % 1000) / 100;
        let s = if dec == 0 { str(whole, "K") } else { str(whole, ".", dec, "K") };
        for i in 0..min(s.len, 24) { out.push(s[i]); }
        return out;
    }
    let s = str(v);
    for i in 0..min(s.len, 24) { out.push(s[i]); }
    out
}

fn make_call(tool: const u8[:], act_en: const u8[:], act_zh: const u8[:], res_en: const u8[:], res_zh: const u8[:], failed: bool) -> LoopCall {
    var c = LoopCall { failed: failed, .. };
    set_u8_32(c.tool, tool);
    set_u8_64(c.action_en, act_en);
    set_u8_64(c.action_zh, act_zh);
    set_u8_80(c.result_en, res_en);
    set_u8_80(c.result_zh, res_zh);
    c
}

fn init_agent_loop(st: AgentLoop&) {
    if st.initialized { return; }
    st.initialized = true;
    set_u8_48(st.model, "Kense");
    st.iterations.resize(0);

    var it0 = LoopIteration { tokens: 1200, call_count: 1, passed: false, .. };
    set_u8_64(it0.context_en, "Checkout events");
    set_u8_64(it0.context_zh, "结账事件");
    set_u8_80(it0.detail_en, "Recent payment failures");
    set_u8_80(it0.detail_zh, "最近的支付失败记录");
    set_u8_96(it0.verification_en, "Issuer errors lack route IDs");
    set_u8_96(it0.verification_zh, "拒付日志缺少路由编号");
    it0.calls[0] = make_call("GitHub", "Find declines", "查找拒付记录", "41 EU declines found", "找到 41 条欧洲拒付记录", false);
    st.iterations.push(it0);

    var it1 = LoopIteration { tokens: 6400, call_count: 2, passed: false, .. };
    set_u8_64(it1.context_en, "Provider logs");
    set_u8_64(it1.context_zh, "支付服务商日志");
    set_u8_80(it1.detail_en, "Issuer responses and routes");
    set_u8_80(it1.detail_zh, "发卡行响应及支付路由");
    set_u8_96(it1.verification_en, "Alternate route needs a replay");
    set_u8_96(it1.verification_zh, "需重放备用路由请求");
    it1.calls[0] = make_call("PostgreSQL", "Compare regions", "比较地区", "Provider lookup timed out", "服务商查询超时", true);
    it1.calls[1] = make_call("PostgreSQL", "Retry lookup", "重试查询", "Fallback route isolated", "已定位备用路由", false);
    st.iterations.push(it1);

    var it2 = LoopIteration { tokens: 9800, call_count: 2, passed: true, .. };
    set_u8_64(it2.context_en, "Replay results");
    set_u8_64(it2.context_zh, "请求重放结果");
    set_u8_80(it2.detail_en, "Replay before and after the fix");
    set_u8_80(it2.detail_zh, "修复前后的重放对比");
    set_u8_96(it2.verification_en, "All sample payments pass");
    set_u8_96(it2.verification_zh, "样例支付全部通过");
    it2.calls[0] = make_call("GitHub", "Replay checkout", "重放结账", "12 of 12 passed", "12 项检查全部通过", false);
    it2.calls[1] = make_call("Linear", "Summarize results", "整理结果", "Update drafted for the team", "已起草团队更新", false);
    st.iterations.push(it2);

    build_timeline(st.iterations, st.beats);
    st.landed = 0;
    st.elapsed = 0.0;
    st.playing = false;
    st.autoplay = true;
    st.speed = 1.0;
}

fn is_finished(st: const AgentLoop&) -> bool {
    st.beats.len > 0 && st.landed >= st.beats.len
}

fn advance_beat(st: AgentLoop&) {
    if st.landed >= st.beats.len { return; }
    let b = st.beats[st.landed];
    st.landed += 1;
    st.elapsed = 0.0;
    if b.cue == Cue.Gather || b.cue == Cue.Call || b.cue == Cue.Verify {
        st.last_event = AgentLoopEvent.Station;
    } else if b.cue == Cue.Finish {
        st.last_event = AgentLoopEvent.Done;
    }
    if is_finished(st) || (st.has_step_to && st.step_to == st.landed) {
        st.playing = false;
        st.has_step_to = false;
        st.has_last_frame = false;
    }
}

fn loop_set_playing(st: AgentLoop&, playing: bool) {
    st.autoplay = false;
    st.playing = playing && !is_finished(st) && st.beats.len > 0;
    st.has_step_to = false;
    st.has_last_frame = false;
}

fn loop_restart(st: AgentLoop&) {
    st.landed = 0;
    st.elapsed = 0.0;
    loop_set_playing(st, false);
}

fn loop_step(st: AgentLoop&, rm: bool) {
    var stop: i64 = -1;
    for i in st.landed..st.beats.len {
        if beat_step_stop(st.beats[i]) {
            stop = i + 1;
            break;
        }
    }
    if stop < 0 { return; }
    loop_set_playing(st, true);
    st.has_step_to = true;
    st.step_to = stop;
    if rm {
        while st.landed < stop { advance_beat(st); }
    }
}

fn tick_loop(st: AgentLoop&, ui: kui_ui::Ui&, rm: bool) {
    if st.autoplay && st.beats.len > 0 {
        st.autoplay = false;
        if rm {
            st.landed = st.beats.len;
        } else {
            st.playing = true;
        }
    }
    let rate = if st.has_step_to && st.speed == 0.0 { 1.0 } else { st.speed };
    if !st.playing || rate == 0.0 {
        st.has_last_frame = false;
        return;
    }
    let now = kui_ui::now_secs();
    var dt: f32 = 0.0;
    if st.has_last_frame {
        dt = (now - st.last_frame_secs) as f32;
        if dt < 0.0 { dt = 0.0; }
        if dt > 0.1 { dt = 0.1; }
    }
    st.last_frame_secs = now;
    st.has_last_frame = true;
    if st.landed < st.beats.len {
        st.elapsed += dt * rate;
        if st.elapsed >= beat_duration(st.beats[st.landed]) {
            advance_beat(st);
        }
    }
    if st.playing {
        ui.request_animation_frame();
    }
}

fn render_ring(
    st: const AgentLoop&,
    ui: kui_ui::Ui&,
    layout: LoopLayout,
    lanes: Lanes,
    p: kui::Paint,
    blue: kgpui::Hsla,
    rm: bool,
) -> kui_ui::El {
    let has_last = st.landed > 0 && st.landed - 1 < st.beats.len;
    let has_next = st.landed < st.beats.len;
    let station = if has_last { beat_station(st.beats[st.landed - 1]) } else { LoopStation.Gather };
    let from = station_angle(station);
    let target = if has_next { beat_station(st.beats[st.landed]) } else { station };
    let progress = if has_next { st.elapsed / beat_duration(st.beats[st.landed]) } else { 0.0 };
    let travel = if rm { 0.0 } else { ease_smooth(progress / 0.88) };
    let finishing = has_next && st.beats[st.landed].cue == Cue.Finish;
    let angle = if finishing {
        from
    } else {
        from + rem_tau(station_angle(target) - from) * travel
    };
    let trail = if st.playing && !finishing && target != station && !rm {
        sin(PI * travel) * 0.85
    } else {
        0.0
    };
    let done = is_finished(st);
    let active = (st.landed > 0 || st.elapsed > 0.0) && !done && !finishing;
    let complete = if done {
        1.0
    } else if finishing && !rm {
        ease_smooth(progress)
    } else {
        0.0
    };
    let passed = st.iterations.len > 0 && st.iterations[st.iterations.len - 1].passed;
    let completion_ink = if passed { blue } else { p.danger };

    let cw = layout.ring_width;
    let ch = layout.ring_height;
    let cx = cw * 0.5;
    let cy = layout.center_y;
    let rad = layout.radius;

    // Pin growth for drop lines
    var check_pin_active = false;
    var check_pin: f32 = 0.0;
    if lanes.has_check {
        check_pin_active = true;
        let app = lanes.check_idx + 1 == st.landed && lanes.check_beat.cue == Cue.Verify;
        check_pin = if rm || !app { 1.0 } else { ease_smooth(st.elapsed / 0.19) };
    }
    var tool_pin_active = false;
    var tool_pin: f32 = 0.0;
    if lanes.has_tool {
        tool_pin_active = true;
        let app = lanes.tool_idx + 1 == st.landed && lanes.tool_beat.cue == Cue.Call;
        tool_pin = if rm || !app { 1.0 } else { ease_smooth(st.elapsed / 0.19) };
    }
    if !layout.split && check_pin_active && tool_pin_active {
        if lanes.check_idx > lanes.tool_idx { tool_pin_active = false; }
        else { check_pin_active = false; }
    }

    // Paint vector orbit ring, arrows, connectors, stations, comet trail & dot
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let pi_f = PI as f32;
    let tau_f = TAU as f32;

    // Base ring
    pb.add_circle(cx, cy, rad, 48);
    pb.stroke_into(dl, 1.5, p.line, true);

    // Completion arc
    if complete > 0.005 {
        pb.reset();
        pb.add_arc(cx, cy, rad, -pi_f * 0.5, -pi_f * 0.5 + complete * tau_f, 40);
        pb.stroke_into(dl, 1.75, completion_ink, true);
    }

    // Vertical drop connectors from Verify & Act to result slots
    for k in 0..2 {
        let stn = if k == 0 { LoopStation.Verify } else { LoopStation.Act };
        let has_g = if k == 0 { check_pin_active } else { tool_pin_active };
        let g = if k == 0 { check_pin } else { tool_pin };
        if !layout.split && !has_g { continue; }
        let a = station_angle(stn);
        let px_s = cx + cos(a) * rad;
        let py_s = cy + sin(a) * rad;
        let ln = max(0.0, ch - py_s - 6.0);
        pb.reset();
        pb.add_rect(px_s - 0.5, py_s + 5.0, 1.0, ln + 1.0);
        pb.fill_into(dl, p.line);
        if has_g {
            pb.reset();
            pb.add_rect(px_s - 0.5, py_s + 5.0, 1.0, (ln + 1.0) * g);
            pb.fill_into(dl, blue.opacity(0.45));
        }
    }

    // Directional tangent arrows along the ring
    let arrow_angles: f32[3] = [-pi_f / 6.0, pi_f * 0.5, 7.0 * pi_f / 6.0];
    let arr_col = if done { completion_ink } else { p.faint };
    for ai in 0..3 {
        let a = arrow_angles[ai];
        let rx = cos(a);
        let ry = sin(a);
        let tx = -ry;
        let ty = rx;
        let ax = cx + rx * rad;
        let ay = cy + ry * rad;
        pb.reset();
        pb.move_to(kui_ui::point(ax - tx * 3.0 + rx * 3.0, ay - ty * 3.0 + ry * 3.0));
        pb.line_to(kui_ui::point(ax + tx * 3.0, ay + ty * 3.0));
        pb.line_to(kui_ui::point(ax - tx * 3.0 - rx * 3.0, ay - ty * 3.0 - ry * 3.0));
        pb.stroke_into(dl, 1.35, arr_col, true);
    }

    // Three station nodes (hollow circles)
    let stn_angles: f32[3] = [station_angle(LoopStation.Gather), station_angle(LoopStation.Act), station_angle(LoopStation.Verify)];
    let stn_ring_col = if done { completion_ink } else { p.faint };
    for si in 0..3 {
        let sx = cx + cos(stn_angles[si]) * rad;
        let sy = cy + sin(stn_angles[si]) * rad;
        pb.reset();
        pb.add_circle(sx, sy, 5.5, 16);
        pb.fill_into(dl, stn_ring_col);
        pb.reset();
        pb.add_circle(sx, sy, 4.0, 16);
        pb.fill_into(dl, p.panel);
    }

    // Active orbiting dot + 14-segment fading comet trail
    if active {
        if trail > 0.005 {
            var n: i64 = 13;
            while n >= 0 {
                let a0 = angle - trail * (n + 1) / 14.0;
                let a1 = angle - trail * n / 14.0;
                let alpha = 0.77 * (1.0 - n / 14.0);
                pb.reset();
                pb.add_arc(cx, cy, rad, a0, a1 + 0.004, 4);
                pb.stroke_into(dl, 2.6, blue.opacity(alpha), true);
                n -= 1;
            }
        }
        let dx = cx + cos(angle) * rad;
        let dy = cy + sin(angle) * rad;
        pb.reset();
        pb.add_circle(dx, dy, 9.5, 18);
        pb.fill_into(dl, blue.opacity(if trail <= 0.001 { 0.18 } else { 0.10 }));
        pb.reset();
        pb.add_circle(dx, dy, 5.0, 16);
        pb.fill_into(dl, blue);
    }

    let labels_below = cw < 236.0;
    let lower_y = cy + rad * 0.5;
    let verify_x = cx + rad * cos(station_angle(LoopStation.Verify));
    let act_x = cx + rad * cos(station_angle(LoopStation.Act));
    let lbl_fs: f32 = if layout.compact { 12.0 } else { 13.0 };

    let center_status = if done {
        str(kui::tr(ui, "Loops:", "轮次："), " ", st.iterations.len)
    } else if has_last {
        str(kui::tr(ui, "Loop", "轮次"), " ", st.beats[st.landed - 1].iteration + 1)
    } else {
        str(kui::tr(ui, "Ready", "准备就绪"))
    };

    let bm, has_bm = kui::infer_app_brand(st.model);
    let mark_el = if has_bm {
        kui::brand_mark_el(ui, bm, 22.0, p.ink)
    } else {
        kui::glyph_icon(ui, kui::Glyph.Curious, 22.0, blue)
    };

    var center_status_row = kui_ui::div(ui).flex_row().items_center().gap(4.0);
    if done {
        center_status_row = center_status_row.child(kui::glyph_icon(
            ui,
            if passed { kui::Glyph.Check } else { kui::Glyph.Alert },
            12.0,
            if passed { p.success } else { p.danger },
        ));
    }
    center_status_row = center_status_row.child(
        kui_ui::text_el(ui, center_status).text_size(12.0).text_color(p.secondary).whitespace_nowrap()
    );

    kui_ui::div(ui)
        .relative()
        .w(cw)
        .h(ch)
        .flex_none()
        .child(kui_ui::canvas_el(ui, cw, ch, dl.vertices))
        .child(
            kui_ui::div(ui)
                .absolute()
                .top(0.0)
                .left(0.0)
                .w(cw)
                .flex_row()
                .items_center()
                .justify_center()
                .gap(4.0)
                .child(kui::glyph_icon(ui, kui::Glyph.Folder, 13.0, p.secondary))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Gather context", "收集上下文")).text_size(lbl_fs).text_color(p.secondary).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .top(if labels_below { lower_y + 12.0 } else { lower_y - 8.0 })
                .left(0.0)
                .w(if labels_below { verify_x + 27.0 } else { max(40.0, verify_x - 10.0) })
                .flex_row()
                .items_center()
                .justify_end()
                .gap(4.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Verify", "验证")).text_size(lbl_fs).text_color(p.secondary).whitespace_nowrap())
                .when(!layout.compact) { it.child(kui::glyph_icon(ui, kui::Glyph.Check, 13.0, p.secondary)) }
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .top(if labels_below { lower_y + 12.0 } else { lower_y - 8.0 })
                .right(0.0)
                .w(if labels_below { cw - act_x + 27.0 } else { max(40.0, cw - act_x - 10.0) })
                .flex_row()
                .items_center()
                .gap(4.0)
                .when(!layout.compact) { it.child(kui::glyph_icon(ui, kui::Glyph.Settings, 13.0, p.secondary)) }
                .child(kui_ui::text_el(ui, kui::tr(ui, "Take action", "执行操作")).text_size(lbl_fs).text_color(p.secondary).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .top(cy - 34.0)
                .left(0.0)
                .w(cw)
                .flex_col()
                .items_center()
                .gap(3.0)
                .child(mark_el)
                .child(kui_ui::text_el(ui, st.model).text_size(13.5).font_medium().text_color(p.ink).whitespace_nowrap())
                .child(center_status_row)
        )
}

fn render_result_card(
    st: const AgentLoop&,
    ui: kui_ui::Ui&,
    has_lane: bool,
    lane_idx: i64,
    beat: Beat,
    empty_lbl: const u8[:],
    p: kui::Paint,
    radius: f32,
    rm: bool,
) -> kui_ui::El {
    if !has_lane {
        return kui_ui::div(ui)
            .w_full()
            .h(56.0)
            .min_w(0.0)
            .px_pad(12.0)
            .rounded(radius)
            .border_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui_ui::text_el(ui, empty_lbl).text_size(12.0).text_color(p.faint).truncate());
    }
    let item = st.iterations[beat.iteration];
    let pending = beat.cue == Cue.Call || beat.cue == Cue.Verify;
    let is_tool = beat.cue == Cue.Call || beat.cue == Cue.ResolveCall;
    var title_buf: u8[..96] = [];
    var detail_buf: u8[..96] = [];
    var failed = false;
    var icon_el = kui::glyph_icon(ui, kui::Glyph.Check, 14.0, p.secondary);

    if is_tool {
        let call = item.calls[beat.call_idx];
        let act = kui::tr(ui, call.action_en, call.action_zh);
        set_u8_96(title_buf, str(call.tool, " · ", act));
        if pending {
            set_u8_96(detail_buf, kui::tr(ui, "Running tool…", "正在运行工具…"));
        } else {
            set_u8_96(detail_buf, kui::tr(ui, call.result_en, call.result_zh));
        }
        failed = call.failed;
        let bm, has_bm = kui::infer_app_brand(call.tool);
        if has_bm {
            icon_el = kui::brand_mark_el(ui, bm, 14.0, p.secondary);
        } else {
            icon_el = kui::glyph_icon(ui, kui::Glyph.Settings, 14.0, p.secondary);
        }
    } else {
        let lbl = if pending {
            kui::tr(ui, "Checking", "正在验证")
        } else if item.passed {
            kui::tr(ui, "Check passed", "检查通过")
        } else {
            kui::tr(ui, "Needs another pass", "需要再次检查")
        };
        set_u8_96(title_buf, lbl);
        if pending {
            set_u8_96(detail_buf, kui::tr(ui, "Reviewing the result…", "正在核对结果…"));
        } else {
            set_u8_96(detail_buf, kui::tr(ui, item.verification_en, item.verification_zh));
        }
        failed = !item.passed;
    }

    let entering = if rm || lane_idx + 1 != st.landed || !pending {
        1.0
    } else {
        ease_smooth(st.elapsed / 0.19)
    };
    let right_badge = if pending {
        kui::glyph_spinner(ui, 15.0, if rm { 0.0 } else { st.elapsed * 1.25 }, p.secondary)
    } else {
        kui::glyph_icon(
            ui,
            if failed { kui::Glyph.Alert } else { kui::Glyph.Check },
            15.0,
            if failed { p.danger } else { p.success },
        )
    };

    kui_ui::div(ui)
        .w_full()
        .h(56.0)
        .min_w(0.0)
        .px_pad(12.0)
        .rounded(radius)
        .border_1()
        .border_color(p.line)
        .opacity(0.28 + entering * 0.72)
        .overflow_hidden()
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(icon_el)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .flex_col()
                .gap(1.0)
                .child(kui_ui::text_el(ui, title_buf).text_size(12.0).font_medium().text_color(p.ink).truncate())
                .child(kui_ui::text_el(ui, detail_buf).text_size(11.5).text_color(p.secondary).truncate())
        )
        .child(right_badge)
}

fn render_context_cards(
    st: const AgentLoop&,
    ui: kui_ui::Ui&,
    lanes: Lanes,
    layout: LoopLayout,
    p: kui::Paint,
    radius: f32,
    rm: bool,
) -> kui_ui::El {
    var total: i64 = 0;
    for i in 0..min(lanes.gathered, st.iterations.len) {
        total += st.iterations[i].tokens;
    }
    var count = total;
    if !rm && st.playing && st.landed > 0 && st.beats[st.landed - 1].cue == Cue.Gather && lanes.gathered > 0 {
        let recent = st.iterations[lanes.gathered - 1].tokens;
        let part = (recent * ease_smooth(st.elapsed / 0.24) + 0.5) as i64;
        count = max(0, total - recent) + part;
    }

    var section = kui_ui::div(ui)
        .min_w(0.0)
        .flex_col()
        .gap(8.0);
    if layout.horizontal {
        section = section.w(204.0).flex_none().pl(12.0).border_l_1().border_color(p.line);
    } else {
        section = section.w_full().pt(12.0).border_t_1().border_color(p.line);
    }

    let tok_s = format_tokens(count);
    section = section.child(
        kui_ui::div(ui)
            .w_full()
            .flex_row()
            .items_center()
            .justify_between()
            .gap(8.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Context", "上下文")).text_size(12.0).font_medium().text_color(p.ink))
            .child(kui_ui::text_el(ui, str(tok_s, " tokens")).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
    );

    for i in 0..st.iterations.len {
        let item = st.iterations[i];
        let received = i < lanes.gathered;
        if received {
            let ctx_lbl = kui::tr(ui, item.context_en, item.context_zh);
            let det_lbl = kui::tr(ui, item.detail_en, item.detail_zh);
            let it_tok = format_tokens(item.tokens);
            section = section.child(
                kui_ui::div(ui)
                    .w_full()
                    .h(54.0)
                    .px_pad(8.0)
                    .rounded(radius)
                    .border_1()
                    .border_color(p.line)
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .child(kui::glyph_icon(ui, kui::Glyph.FileText, 14.0, p.secondary))
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w(0.0)
                            .flex_col()
                            .gap(2.0)
                            .child(
                                kui_ui::div(ui)
                                    .w_full()
                                    .flex_row()
                                    .items_center()
                                    .justify_between()
                                    .gap(4.0)
                                    .child(kui_ui::text_el(ui, ctx_lbl).text_size(12.0).font_medium().text_color(p.ink).truncate())
                                    .child(kui_ui::text_el(ui, it_tok).text_size(11.5).text_color(p.secondary).whitespace_nowrap())
                            )
                            .child(kui_ui::text_el(ui, det_lbl).text_size(11.5).text_color(p.faint).truncate())
                    )
            );
        } else {
            section = section.child(
                kui_ui::div(ui)
                    .w_full()
                    .h(54.0)
                    .px_pad(8.0)
                    .rounded(radius)
                    .border_1()
                    .border_color(p.line)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Waiting for context", "等待收集上下文")).text_size(12.0).text_color(p.faint).whitespace_nowrap())
            );
        }
    }
    section
}

fn render(st: AgentLoop&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let radius = kui::surface_radius();
    let rm = kui::disabled_motion();
    let blue = if ui.dark_mode { kui_ui::rgb(0x72a5ff) } else { kui_ui::rgb(0x3569d6) };

    // Handle transport clicks
    let play_id = kui_ui::eid_hash("loop-play");
    let step_id = kui_ui::eid_hash("loop-step");
    let restart_id = kui_ui::eid_hash("loop-restart");
    let base = kui_ui::eid_hash("agent-loop");

    if ui.was_clicked(play_id) {
        if is_finished(st) { loop_restart(st); }
        loop_set_playing(st, !st.playing);
    }
    if ui.was_clicked(step_id) && !is_finished(st) {
        loop_step(st, rm);
    }
    if ui.was_clicked(restart_id) {
        loop_restart(st);
        loop_set_playing(st, true);
    }
    let speeds: f32[3] = [0.5, 1.0, 2.0];
    for si in 0..3 {
        let sp_id = kui_ui::eid_index(base, 50 + si);
        if ui.was_clicked(sp_id) {
            st.speed = speeds[si];
            st.has_last_frame = false;
            st.last_event = AgentLoopEvent.Speed;
        }
    }

    tick_loop(st, ui, rm);

    let done = is_finished(st);
    let passed = st.iterations.len > 0 && st.iterations[st.iterations.len - 1].passed;
    let status_lbl = if done {
        if passed { kui::tr(ui, "Done", "已完成") } else { kui::tr(ui, "Stopped", "已停止") }
    } else if st.playing {
        kui::tr(ui, "Running", "运行中")
    } else if st.landed > 0 || st.elapsed > 0.0 {
        kui::tr(ui, "Paused", "已暂停")
    } else {
        kui::tr(ui, "Ready", "准备就绪")
    };
    let status_glyph = if done {
        if passed { kui::Glyph.Check } else { kui::Glyph.Alert }
    } else if st.playing {
        kui::Glyph.Play
    } else if st.landed > 0 || st.elapsed > 0.0 {
        kui::Glyph.Pause
    } else {
        kui::Glyph.Clock
    };
    let status_col = if done {
        if passed { p.success } else { p.danger }
    } else if st.playing {
        blue
    } else {
        p.secondary
    };

    let available = min(710.0, max(320.0, ui.viewport_w - 88.0));
    let layout = compute_layout(available);
    let lanes = compute_lanes(st.beats, st.landed);
    let inset: f32 = if ui.viewport_w < 500.0 { 14.0 } else { 20.0 };

    let title = kui::tr(ui, "Agent loop", "智能体循环");
    let task_txt = kui::tr(
        ui,
        "Find why EU cards fail at checkout, verify the fix, and summarize it for the team.",
        "查明欧洲银行卡结账失败的原因，验证修复并向团队汇报。",
    );
    let summary_txt = kui::tr(
        ui,
        "Isolated the fallback route and verified the fix against 12 sample payments.",
        "已定位备用路由，并用 12 笔样例支付验证了修复。",
    );

    var results = kui_ui::div(ui).w_full().flex_row().gap(8.0);
    if layout.split {
        results = results
            .child(kui_ui::div(ui).flex_1().min_w(0.0).child(
                render_result_card(st, ui, lanes.has_check, lanes.check_idx, lanes.check_beat, kui::tr(ui, "Check results", "检查结果"), p, radius, rm)
            ))
            .child(kui_ui::div(ui).flex_1().min_w(0.0).child(
                render_result_card(st, ui, lanes.has_tool, lanes.tool_idx, lanes.tool_beat, kui::tr(ui, "Tool results", "工具结果"), p, radius, rm)
            ));
    } else {
        let pick_check = lanes.has_check && (!lanes.has_tool || lanes.check_idx >= lanes.tool_idx);
        let has_any = lanes.has_check || lanes.has_tool;
        let idx = if pick_check { lanes.check_idx } else { lanes.tool_idx };
        let b = if pick_check { lanes.check_beat } else { lanes.tool_beat };
        results = results.child(render_result_card(st, ui, has_any, idx, b, kui::tr(ui, "Tool and check results", "工具与检查结果"), p, radius, rm));
    }

    var body = kui_ui::div(ui).w_full().min_w(0.0).gap(14.0);
    if layout.horizontal {
        body = body.flex_row();
    } else {
        body = body.flex_col();
    }
    body = body
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .flex_col()
                .items_center()
                .gap(4.0)
                .child(render_ring(st, ui, layout, lanes, p, blue, rm))
                .child(results)
        )
        .child(render_context_cards(st, ui, lanes, layout, p, radius, rm));

    // Footer transport + speed selector
    let play_lbl = if st.playing {
        kui::tr(ui, "Pause", "暂停")
    } else if done {
        kui::tr(ui, "Play again", "重播")
    } else {
        kui::tr(ui, "Play", "播放")
    };

    var speed_box = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(3.0)
        .p(3.0)
        .rounded(radius)
        .bg(p.stage);
    let sp_labels: const u8[:][3] = ["0.5×", "1×", "2×"];
    for si in 0..3 {
        let sel = abs(st.speed - speeds[si]) < 0.01;
        let sp_id = kui_ui::eid_index(base, 50 + si);
        speed_box = speed_box.child(
            kui_ui::div(ui)
                .id_u64(sp_id)
                .role(kgpui::Role.Button)
                .aria_label(sp_labels[si])
                .tab_index(0)
                .selected(sel)
                .h(27.0)
                .min_w(30.0)
                .px_pad(6.0)
                .rounded(max(4.0, radius - 2.0))
                .bg(if sel { p.panel } else { kgpui::transparent_black() })
                .hover_bg(if sel { p.panel } else { p.hover })
                .when(sel) { it.shadow_sm() }
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, sp_labels[si]).text_size(12.0).text_color(if sel { p.ink } else { p.secondary }).whitespace_nowrap())
        );
    }

    let step_btn = kui_ui::div(ui)
        .id_u64(step_id)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Next step", "下一步"))
        .tab_index(if done { -1 } else { 0 })
        .disabled(done)
        .size(34.0)
        .flex_none()
        .rounded_full()
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .hover_bg(if done { p.panel } else { p.hover })
        .opacity(if done { 0.38 } else { 1.0 })
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui::glyph_icon(ui, kui::Glyph.Arrow, 15.0, p.ink));

    let footer = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .justify_between()
        .flex_wrap()
        .gap(8.0)
        .pt(12.0)
        .border_t_1()
        .border_color(p.line)
        .child(
            kui_ui::div(ui)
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
                        .child(kui::glyph_icon(ui, if st.playing { kui::Glyph.Pause } else { kui::Glyph.Play }, 15.0, p.ink))
                )
                .child(step_btn)
                .child(
                    kui_ui::div(ui)
                        .id_u64(restart_id)
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Restart", "重新开始"))
                        .tab_index(0)
                        .size(34.0)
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
                        .child(kui::glyph_icon(ui, kui::Glyph.Undo, 15.0, p.ink))
                )
        )
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Speed", "速度")).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
                .child(speed_box)
        );

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .aria_label(title)
        .w_full()
        .max_w(760.0)
        .rounded(radius)
        .border_1()
        .border_color(p.line)
        .bg(p.panel)
        .p(inset)
        .flex_col()
        .gap(14.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(kui_ui::text_el(ui, title).text_size(16.0).font_medium().text_color(p.ink))
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .child(kui::glyph_icon(ui, status_glyph, 13.0, status_col))
                        .child(kui_ui::text_el(ui, status_lbl).text_size(13.0).text_color(status_col).whitespace_nowrap())
                )
        )
        .child(kui_ui::text_el(ui, if done { summary_txt } else { task_txt }).text_size(13.5).line_height(20.0).text_color(p.secondary))
        .child(body)
        .child(footer)
}

var g_demo: AgentLoop = AgentLoop { .. };

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    init_agent_loop(g_demo);
    kui_ui::div(ui)
        .w_full()
        .p(14.0)
        .flex_col()
        .items_center()
        .child(render(g_demo, ui))
}
