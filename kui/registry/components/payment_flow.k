// PaymentFlow — Animated illustration of card authorization, network routing, settlement & merchant payout.
// Direct pure-K port of upstream KUI `registry/src/components/payment_flow.rs`
// and `apps/story/src/extra_story/payment_flow.rs`.

namespace kui_payment_flow;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.path;
import engine.draw;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.pro_icons;
import components.pro_chrome;

// Upstream timing constants (seconds in a 15.3s cycle).
const CYCLE_SECS: f64 = 15.3;
const AUTH_START: f32 = 1.56;
const AUTH_END: f32 = 7.86;
const SETTLEMENT_T: f32 = 9.36;
const FEE_T: f32 = 11.71;
const PAYOUT_T: f32 = 13.4;

enum PaymentFlowStop {
    Terminal,
    Processor,
    Network,
    Issuer,
    Merchant,
}

enum Chip {
    None,
    Amount,
    Approval,
    Settlement,
}

struct PaymentFlowNode {
    label: const u8[:] = "",
    meta: const u8[:] = "",
    detail: const u8[:] = "",
    has_color: bool = false,
    color: kgpui::Hsla = kgpui::Hsla { h: 0.0, s: 0.0, l: 0.0, a: 0.0 },
}

struct PaymentFlowLabels {
    authorization: const u8[:] = "",
    settlement: const u8[:] = "",
    settlement_time: const u8[:] = "",
    approved: const u8[:] = "",
}

struct PaymentFlowOptions {
    amount: f64 = 42.5,
    fee: f64 = 1.53,
    balance: f64 = 1284.1,
    authorization_ms: i64 = 1340,
    hide_steps: bool = false,
    speed: f32 = 1.0,
    paused: bool = false,
    labels: PaymentFlowLabels = PaymentFlowLabels {},
}

struct Frame {
    cycle: f64,
    time: f32,
}

struct Coordinate {
    x: f32,
    y: f32,
}

struct Card {
    x: f32,
    y: f32,
    width: f32,
    height: f32,
}

struct PaymentFlow {
    id_str: const u8[:],
    options: PaymentFlowOptions,
    elapsed: f64 = 2.4,
    paused: bool = false,
    speed: f32 = 1.0,
    selected_stop: i64 = -1,
    caption: const u8[:] = "",
}

fn new(id: const u8[:]) -> PaymentFlow {
    PaymentFlow {
        id_str: id,
        options: PaymentFlowOptions {},
        elapsed: 2.4,
        paused: false,
        speed: 1.0,
        selected_stop: -1,
        caption: "",
    }
}

fn with_options(id: const u8[:], opts: PaymentFlowOptions) -> PaymentFlow {
    PaymentFlow {
        id_str: id,
        options: opts,
        elapsed: 2.4,
        paused: opts.paused,
        speed: opts.speed,
        selected_stop: -1,
        caption: "",
    }
}

fn clamp01(v: f32) -> f32 {
    if v < 0.0 { return 0.0; }
    if v > 1.0 { return 1.0; }
    v
}

fn frame_at(elapsed: f64) -> Frame {
    let e = if elapsed < 0.0 { 0.0 } else { elapsed };
    let cyc = floor(e / CYCLE_SECS);
    let rem = e - cyc * CYCLE_SECS;
    Frame { cycle: cyc, time: rem as f32 }
}

fn frame_between(fr: Frame, start: f32, end: f32) -> f32 {
    if end <= start { return 0.0; }
    clamp01((fr.time - start) / (end - start))
}

fn frame_motion(fr: Frame, start: f32, end: f32) -> f32 {
    let t = frame_between(fr, start, end);
    t * t * (3.0 - 2.0 * t)
}

fn frame_balance(fr: Frame, initial: f64, net: f64) -> f64 {
    let m: f64 = frame_motion(fr, PAYOUT_T, 14.82);
    initial + (fr.cycle + m) * net
}

fn frame_chip_kind(fr: Frame) -> Chip {
    let t = fr.time;
    if t >= AUTH_START && t < 4.72 { return Chip.Amount; }
    if t >= 5.60 && t < 7.86 { return Chip.Approval; }
    if t >= SETTLEMENT_T && t < PAYOUT_T { return Chip.Settlement; }
    Chip.None
}

fn frame_chip_progress(fr: Frame) -> f32 {
    let t = fr.time;
    if t >= AUTH_START && t < 4.72 {
        return (frame_motion(fr, AUTH_START, 2.60)
            + frame_motion(fr, 2.63, 3.85)
            + frame_motion(fr, 3.86, 4.72)) / 3.0;
    }
    if t >= 5.60 && t < 7.86 {
        return 1.0 - frame_motion(fr, 5.60, 7.86);
    }
    0.0
}

fn coord_lerp(a: Coordinate, b: Coordinate, t: f32) -> Coordinate {
    Coordinate { x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t }
}

fn coord_dist(a: Coordinate, b: Coordinate) -> f32 {
    let dx = a.x - b.x;
    let dy = a.y - b.y;
    sqrt(dx * dx + dy * dy)
}

fn card_center(c: Card) -> Coordinate {
    Coordinate { x: c.x + c.width * 0.5, y: c.y + c.height * 0.5 }
}

fn layout_card(idx: i64, stage_w: f32, top_pad: f32) -> Card {
    let cw: f32 = 148.0;
    let ch: f32 = 60.0;
    if idx < 4 {
        let stride = (stage_w - cw - 2.0) / 3.0;
        return Card {
            x: 1.0 + idx * stride,
            y: top_pad,
            width: cw,
            height: ch,
        };
    }
    Card {
        x: 1.0,
        y: top_pad + 116.0,
        width: cw,
        height: ch,
    }
}

// Compute settlement polyline point and arc-length distance along Issuer -> corner -> Network -> Processor -> Merchant.
fn settle_point(i: i64, c0: Card, c1: Card, c2: Card, c3: Card, c4: Card) -> Coordinate {
    let issuer = card_center(c3);
    let merchant = card_center(c4);
    let network = card_center(c2);
    let processor = card_center(c1);
    let entry = Coordinate { x: issuer.x, y: merchant.y - 18.0 };
    let corner = Coordinate { x: issuer.x, y: merchant.y };
    let exit = Coordinate { x: issuer.x - 18.0, y: merchant.y };
    if i == 0 { return issuer; }
    if i == 1 { return entry; }
    if i >= 2 && i <= 13 {
        let t = (i - 1) / 12.0;
        let p1 = coord_lerp(entry, corner, t);
        let p2 = coord_lerp(corner, exit, t);
        return coord_lerp(p1, p2, t);
    }
    if i == 14 { return Coordinate { x: network.x, y: merchant.y }; }
    if i == 15 { return Coordinate { x: processor.x, y: merchant.y }; }
    let _ = c0;
    merchant
}

fn settle_cum_dist(target_idx: i64, c0: Card, c1: Card, c2: Card, c3: Card, c4: Card) -> f32 {
    var acc: f32 = 0.0;
    var prev = settle_point(0, c0, c1, c2, c3, c4);
    var i: i64 = 1;
    while i <= target_idx {
        let cur = settle_point(i, c0, c1, c2, c3, c4);
        acc = acc + coord_dist(prev, cur);
        prev = cur;
        i = i + 1;
    }
    acc
}

fn settle_at_dist(dist: f32, c0: Card, c1: Card, c2: Card, c3: Card, c4: Card) -> Coordinate {
    var acc: f32 = 0.0;
    var prev = settle_point(0, c0, c1, c2, c3, c4);
    if dist <= 0.0 { return prev; }
    var i: i64 = 1;
    while i <= 16 {
        let cur = settle_point(i, c0, c1, c2, c3, c4);
        let seg = coord_dist(prev, cur);
        if acc + seg >= dist && seg > 0.0001 {
            let t = clamp01((dist - acc) / seg);
            return coord_lerp(prev, cur, t);
        }
        acc = acc + seg;
        prev = cur;
        i = i + 1;
    }
    prev
}

fn stroke_settle_range(
    dl: kui_ui::DrawList&,
    from_d: f32,
    to_d: f32,
    width: f32,
    color: kgpui::Hsla,
    c0: Card, c1: Card, c2: Card, c3: Card, c4: Card
) {
    if to_d <= from_d + 0.1 { return; }
    var pb = kui_ui::PathBuilder { .. };
    let p_start = settle_at_dist(from_d, c0, c1, c2, c3, c4);
    pb.move_to(kgpui::Point { x: p_start.x, y: p_start.y });
    var acc: f32 = 0.0;
    var prev = settle_point(0, c0, c1, c2, c3, c4);
    var i: i64 = 1;
    while i <= 16 {
        let cur = settle_point(i, c0, c1, c2, c3, c4);
        acc = acc + coord_dist(prev, cur);
        if acc > from_d && acc < to_d {
            pb.line_to(kgpui::Point { x: cur.x, y: cur.y });
        }
        prev = cur;
        i = i + 1;
    }
    let p_end = settle_at_dist(to_d, c0, c1, c2, c3, c4);
    pb.line_to(kgpui::Point { x: p_end.x, y: p_end.y });
    pb.stroke_into(dl, width, color, true);
}

fn is_active_stage(i: i64, t: f32) -> bool {
    if i == 0 { return (t >= 0.60 && t < 2.11) || (t >= 7.10 && t < 8.35); }
    if i == 1 { return (t >= 2.11 && t < 3.32) || (t >= 11.10 && t < 12.35); }
    if i == 2 { return (t >= 3.32 && t < 4.56) || (t >= 10.20 && t < 11.10); }
    if i == 3 { return (t >= 4.56 && t < 6.48) || (t >= SETTLEMENT_T && t < 10.20); }
    if i == 4 { return t >= 12.35 && t < 14.95; }
    false
}

fn fmt_usd(buf: u8[..40]&, val: f64) {
    let cents_total = floor(val * 100.0 + 0.5) as i64;
    let dollars = cents_total / 100;
    let cents = cents_total - dollars * 100;
    buf.push('$');
    if dollars >= 1000 {
        let th = dollars / 1000;
        let rem = dollars - th * 1000;
        if th >= 10 { buf.push('0' + ((th / 10) % 10) as u8); }
        buf.push('0' + (th % 10) as u8);
        buf.push(',');
        buf.push('0' + ((rem / 100) % 10) as u8);
        buf.push('0' + ((rem / 10) % 10) as u8);
        buf.push('0' + (rem % 10) as u8);
    } else if dollars >= 100 {
        buf.push('0' + ((dollars / 100) % 10) as u8);
        buf.push('0' + ((dollars / 10) % 10) as u8);
        buf.push('0' + (dollars % 10) as u8);
    } else if dollars >= 10 {
        buf.push('0' + ((dollars / 10) % 10) as u8);
        buf.push('0' + (dollars % 10) as u8);
    } else {
        buf.push('0' + (dollars % 10) as u8);
    }
    buf.push('.');
    buf.push('0' + ((cents / 10) % 10) as u8);
    buf.push('0' + (cents % 10) as u8);
}

fn fmt_secs2(buf: u8[..24]&, secs: f64) {
    let h = floor(secs * 100.0 + 0.5) as i64;
    let whole = h / 100;
    let frac = h - whole * 100;
    if whole >= 10 { buf.push('0' + ((whole / 10) % 10) as u8); }
    buf.push('0' + (whole % 10) as u8);
    buf.push('.');
    buf.push('0' + ((frac / 10) % 10) as u8);
    buf.push('0' + (frac % 10) as u8);
    buf.push(' ');
    buf.push('s');
}

fn fmt_fee_status(buf: u8[..48]&, zh: bool, fee: f64) {
    if zh {
        let prefix = "手续费 ";
        var i: i64 = 0;
        while i < prefix.len { buf.push(prefix[i]); i = i + 1; }
    } else {
        let prefix = "Fee ";
        var i: i64 = 0;
        while i < prefix.len { buf.push(prefix[i]); i = i + 1; }
    }
    var m: u8[..40] = [];
    fmt_usd(m, fee);
    var j: i64 = 0;
    while j < m.len { buf.push(m[j]); j = j + 1; }
}

fn stop_label(ui: kui_ui::Ui&, i: i64) -> const u8[:] {
    if i == 0 { return kui::tr(ui, "Checkout", "结账"); }
    if i == 1 { return "Stripe"; }
    if i == 2 { return "Mastercard"; }
    if i == 3 { return kui::tr(ui, "Bank", "银行"); }
    kui::tr(ui, "Your balance", "你的余额")
}

fn stop_detail(ui: kui_ui::Ui&, i: i64) -> const u8[:] {
    if i == 0 { return kui::tr(ui, "Customer taps their card", "顾客感应银行卡"); }
    if i == 1 { return kui::tr(ui, "Checks the payment for risk", "检查付款风险"); }
    if i == 2 { return kui::tr(ui, "Routes to the issuing bank", "将请求转发给发卡行"); }
    if i == 3 { return kui::tr(ui, "Approves and settles the payment", "授权并结算付款"); }
    kui::tr(ui, "Receives the net amount", "收到扣费后的金额")
}

fn stop_mark_el(ui: kui_ui::Ui&, i: i64, color: kgpui::Hsla) -> kui_ui::El {
    if i == 0 {
        // NFC waves (4 strokes matching upstream payment_flow.rs).
        var dl = kui_ui::DrawList { .. };
        var p1 = kui_ui::PathBuilder { .. };
        p1.move_to(kgpui::Point { x: 3.0, y: 6.0 });
        p1.line_to(kgpui::Point { x: 3.7, y: 8.0 });
        p1.line_to(kgpui::Point { x: 3.0, y: 10.0 });
        p1.stroke_into(dl, 1.2, color, true);

        var p2 = kui_ui::PathBuilder { .. };
        p2.move_to(kgpui::Point { x: 5.4, y: 4.7 });
        p2.line_to(kgpui::Point { x: 6.6, y: 8.0 });
        p2.line_to(kgpui::Point { x: 5.4, y: 11.3 });
        p2.stroke_into(dl, 1.2, color, true);

        var p3 = kui_ui::PathBuilder { .. };
        p3.move_to(kgpui::Point { x: 7.8, y: 3.4 });
        p3.line_to(kgpui::Point { x: 9.4, y: 8.0 });
        p3.line_to(kgpui::Point { x: 7.8, y: 12.6 });
        p3.stroke_into(dl, 1.2, color, true);

        var p4 = kui_ui::PathBuilder { .. };
        p4.move_to(kgpui::Point { x: 10.2, y: 2.0 });
        p4.line_to(kgpui::Point { x: 12.2, y: 8.0 });
        p4.line_to(kgpui::Point { x: 10.2, y: 14.0 });
        p4.stroke_into(dl, 1.2, color, true);

        return kui_ui::canvas_el(ui, 16.0, 16.0, dl.vertices);
    }
    if i == 1 {
        // Stripe "S" in #7770ff matching upstream default_mark(1).
        return kui_ui::div(ui)
            .w(16.0).h(16.0)
            .flex().items_center().justify_center()
            .text_size(17.0).font_bold()
            .text_color(kui_ui::rgb(0x7770ff))
            .text("S");
    }
    if i == 2 {
        // Mastercard overlapping #eb001b and #ffa000 circles.
        var dl = kui_ui::DrawList { .. };
        var c1 = kui_ui::PathBuilder { .. };
        c1.add_circle(5.5, 8.0, 4.8, 20);
        c1.fill_into(dl, kui_ui::rgb(0xeb001b));
        var c2 = kui_ui::PathBuilder { .. };
        c2.add_circle(10.5, 8.0, 4.8, 20);
        c2.fill_into(dl, kui_ui::rgb(0xffa000).opacity(0.88));
        return kui_ui::canvas_el(ui, 16.0, 16.0, dl.vertices);
    }
    if i == 3 {
        // Classical Bank roof + 4 pillars + base matching upstream default_mark(3).
        var dl = kui_ui::DrawList { .. };
        var roof = kui_ui::PathBuilder { .. };
        roof.move_to(kgpui::Point { x: 1.7, y: 5.7 });
        roof.line_to(kgpui::Point { x: 8.0, y: 2.4 });
        roof.line_to(kgpui::Point { x: 14.3, y: 5.7 });
        roof.close();
        roof.stroke_into(dl, 1.15, color, true);
        var cx: f32 = 3.5;
        var k: i64 = 0;
        while k < 4 {
            var col = kui_ui::PathBuilder { .. };
            col.move_to(kgpui::Point { x: cx, y: 7.0 });
            col.line_to(kgpui::Point { x: cx, y: 12.0 });
            col.stroke_into(dl, 1.15, color, true);
            cx = cx + 3.0;
            k = k + 1;
        }
        var base = kui_ui::PathBuilder { .. };
        base.move_to(kgpui::Point { x: 1.7, y: 13.5 });
        base.line_to(kgpui::Point { x: 14.3, y: 13.5 });
        base.stroke_into(dl, 1.15, color, true);
        return kui_ui::canvas_el(ui, 16.0, 16.0, dl.vertices);
    }
    // Storefront outline matching upstream default_mark(4).
    var dl = kui_ui::DrawList { .. };
    var awn = kui_ui::PathBuilder { .. };
    awn.move_to(kgpui::Point { x: 2.0, y: 6.0 });
    awn.line_to(kgpui::Point { x: 4.0, y: 2.5 });
    awn.line_to(kgpui::Point { x: 12.0, y: 2.5 });
    awn.line_to(kgpui::Point { x: 14.0, y: 6.0 });
    awn.line_to(kgpui::Point { x: 13.0, y: 8.0 });
    awn.line_to(kgpui::Point { x: 3.0, y: 8.0 });
    awn.close();
    awn.stroke_into(dl, 1.15, color, true);

    var wall = kui_ui::PathBuilder { .. };
    wall.move_to(kgpui::Point { x: 3.0, y: 8.0 });
    wall.line_to(kgpui::Point { x: 3.0, y: 13.5 });
    wall.line_to(kgpui::Point { x: 13.0, y: 13.5 });
    wall.line_to(kgpui::Point { x: 13.0, y: 8.0 });
    wall.stroke_into(dl, 1.15, color, true);

    var door = kui_ui::PathBuilder { .. };
    door.move_to(kgpui::Point { x: 6.5, y: 13.5 });
    door.line_to(kgpui::Point { x: 6.5, y: 10.0 });
    door.line_to(kgpui::Point { x: 9.5, y: 10.0 });
    door.line_to(kgpui::Point { x: 9.5, y: 13.5 });
    door.stroke_into(dl, 1.15, color, true);
    kui_ui::canvas_el(ui, 16.0, 16.0, dl.vertices)
}

fn phase_pill_el(
    ui: kui_ui::Ui&,
    active_phase: i64,
    idx: i64,
    pid: u64,
    lbl: const u8[:],
    p: kui::Paint,
    accent: kgpui::Hsla
) -> kui_ui::El {
    let on = active_phase == idx;
    kui_ui::div(ui)
        .id_u64(pid).role(kgpui::Role.Button).cursor_pointer()
        .h(26.0).px_pad(10.0).flex_none()
        .flex().items_center().justify_center()
        .rounded(7.0).border_1()
        .border_color(if on { accent.opacity(0.50) } else { p.line })
        .bg(if on { kui_ui::mix_color(p.panel, accent, 0.10) } else { p.panel })
        .text_size(11.0).whitespace_nowrap()
        .font_weight(if on { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
        .text_color(if on { p.ink } else { p.secondary })
        .text(lbl)
}

fn step_row(
    ui: kui_ui::Ui&,
    title: const u8[:],
    metric: const u8[:],
    progress: f32,
    p: kui::Paint,
    ink: kgpui::Hsla
) -> kui_ui::El {
    let pct = clamp01(progress);
    kui_ui::div(ui)
        .flex_1().min_w(0.0)
        .flex().flex_col().gap(6.0)
        .child(
            kui_ui::div(ui)
                .w_full().flex().items_center().justify_between().gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .min_w(0.0).truncate()
                        .text_size(13.0).font_medium()
                        .text_color(p.ink)
                        .text(title)
                )
                .child(
                    kui_ui::div(ui)
                        .flex_none().whitespace_nowrap()
                        .text_size(12.0).font_mono()
                        .text_color(p.faint)
                        .text(metric)
                )
        )
        .child(
            kui_ui::div(ui)
                .w_full().h(3.0).rounded(999.0)
                .bg(p.line).overflow_hidden()
                .child(
                    kui_ui::div(ui)
                        .h_full().w_pct(pct)
                        .rounded(999.0)
                        .bg(ink)
                )
        )
}

fn render(pf: PaymentFlow&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let accent = p.bright;
    let radius = 10.0;
    let root_id = kui_ui::eid_hash(pf.id_str);
    let now = kui_ui::now_secs();

    // Advance live clock smoothly (slowed slightly when inspecting a stop).
    var elapsed = pf.elapsed;
    var paused = pf.paused;
    var selected_stop = pf.selected_stop;
    {
        let st .= ui.state_of(root_id);
        if !st.initialized {
            st.initialized = true;
            st.float_val = pf.elapsed as f32;
            st.clock.start_secs = now;
            st.bool_val = pf.paused;
            st.int_val = -1;
        } else {
            paused = st.bool_val;
            selected_stop = st.int_val;
            let dt = now - st.clock.start_secs;
            st.clock.start_secs = now;
            if !paused && dt > 0.0 {
                let capped = if dt > 0.12 { 0.12 } else { dt };
                let rate: f64 = if selected_stop >= 0 { 0.65 } else { 1.0 };
                st.float_val = (st.float_val + capped * pf.speed * rate) as f32;
            }
            elapsed = st.float_val;
        }
    }
    pf.elapsed = elapsed;
    pf.paused = paused;
    pf.selected_stop = selected_stop;

    let frame = frame_at(elapsed);
    let t = frame.time;
    let net_amount = pf.options.amount - pf.options.fee;
    let live_bal = frame_balance(frame, pf.options.balance, net_amount);

    var amt_buf: u8[..40] = [];
    fmt_usd(amt_buf, pf.options.amount);
    var net_buf: u8[..40] = [];
    fmt_usd(net_buf, net_amount);
    var bal_buf: u8[..40] = [];
    fmt_usd(bal_buf, live_bal);
    var fee_buf: u8[..48] = [];
    fmt_fee_status(fee_buf, ui.chinese, pf.options.fee);

    // Stage geometry (fits cleanly inside both 800x500 and 1120x680 viewports).
    let stage_w: f32 = 744.0;
    let top_pad: f32 = 24.0;
    let stage_h: f32 = 204.0;
    let c0 = layout_card(0, stage_w, top_pad);
    let c1 = layout_card(1, stage_w, top_pad);
    let c2 = layout_card(2, stage_w, top_pad);
    let c3 = layout_card(3, stage_w, top_pad);
    let c4 = layout_card(4, stage_w, top_pad);

    let p0 = card_center(c0);
    let p3 = card_center(c3);
    let auth_len = p3.x - p0.x;
    let net_dist = settle_cum_dist(14, c0, c1, c2, c3, c4);
    let proc_dist = settle_cum_dist(15, c0, c1, c2, c3, c4);
    let settle_total = settle_cum_dist(16, c0, c1, c2, c3, c4);
    let settle_pos = net_dist * frame_motion(frame, SETTLEMENT_T, 10.71)
        + (proc_dist - net_dist) * frame_motion(frame, 10.98, 11.77)
        + (settle_total - proc_dist) * frame_motion(frame, 12.16, PAYOUT_T);

    // Build GPU vector diagram canvas (auth rail, rounded settlement L-rail, dashed stubs, active overlays).
    var dl = kui_ui::DrawList { .. };
    let base_alpha: f32 = if selected_stop >= 0 { 0.62 } else { 0.36 };
    let base_col = p.faint.opacity(base_alpha);

    // Base auth rail.
    var auth_base = kui_ui::PathBuilder { .. };
    auth_base.move_to(kgpui::Point { x: p0.x, y: p0.y });
    auth_base.line_to(kgpui::Point { x: p3.x, y: p3.y });
    auth_base.stroke_into(dl, 1.4, base_col, true);

    // Base settlement rail.
    stroke_settle_range(dl, 0.0, settle_total, 1.4, base_col, c0, c1, c2, c3, c4);

    // Dashed vertical stubs from Stripe (c1) and Mastercard (c2) down to settlement rail.
    let m_y = card_center(c4).y - 4.0;
    var si: i64 = 0;
    while si < 2 {
        let sc = if si == 0 { c1 } else { c2 };
        let sx = card_center(sc).x;
        let sy0 = sc.y + sc.height;
        var sy = sy0;
        while sy < m_y - 2.0 {
            let sy_end = min(sy + 2.5, m_y);
            var dash = kui_ui::PathBuilder { .. };
            dash.move_to(kgpui::Point { x: sx, y: sy });
            dash.line_to(kgpui::Point { x: sx, y: sy_end });
            dash.stroke_into(dl, 1.25, base_col, false);
            sy = sy + 6.0;
        }
        si = si + 1;
    }

    let chip_kind = frame_chip_kind(frame);
    let chip_prog = frame_chip_progress(frame);

    // Active authorization forward & approval return overlays.
    if t < SETTLEMENT_T {
        let amt_frac = match chip_kind {
            .Amount => chip_prog,
            _ => frame_between(frame, 4.70, 4.72),
        };
        if amt_frac > 0.005 {
            var pb_a = kui_ui::PathBuilder { .. };
            pb_a.move_to(kgpui::Point { x: p0.x, y: p0.y });
            pb_a.line_to(kgpui::Point { x: p0.x + auth_len * amt_frac, y: p0.y });
            pb_a.stroke_into(dl, 1.8, accent.opacity(0.75), true);
        }
        let back_frac = match chip_kind {
            .Approval => chip_prog,
            _ => 1.0 - frame_between(frame, 7.84, 7.86),
        };
        if back_frac < 0.995 {
            var pb_ok = kui_ui::PathBuilder { .. };
            pb_ok.move_to(kgpui::Point { x: p0.x + auth_len * back_frac, y: p0.y });
            pb_ok.line_to(kgpui::Point { x: p3.x, y: p0.y });
            pb_ok.stroke_into(dl, 1.8, p.success.opacity(0.80), true);
        }
    }

    // Active settlement rail progress overlay.
    if settle_pos > 0.5 {
        stroke_settle_range(dl, 0.0, settle_pos, 1.8, accent.opacity(0.78), c0, c1, c2, c3, c4);
        let tip = settle_at_dist(settle_pos, c0, c1, c2, c3, c4);
        var dot_h = kui_ui::PathBuilder { .. };
        dot_h.add_circle(tip.x, tip.y, 4.2, 16);
        dot_h.fill_into(dl, accent.opacity(0.28));
        var dot_c = kui_ui::PathBuilder { .. };
        dot_c.add_circle(tip.x, tip.y, 2.4, 14);
        dot_c.fill_into(dl, accent);
    }

    var graph = kui_ui::div(ui)
        .relative().w(stage_w).h(stage_h).flex_none()
        .child(
            kui_ui::div(ui).absolute().left(0.0).top(0.0)
                .child(kui_ui::canvas_el(ui, stage_w, stage_h, dl.vertices))
        );

    // Animated floating chip (Amount / Approved / Settlement $42.50 -> $40.97).
    match chip_kind {
        .Amount => {
            var hop: i64 = -1;
            var leg_t: f32 = 0.0;
            if t >= AUTH_START && t < 2.60 {
                hop = 0; leg_t = frame_between(frame, AUTH_START, 2.60);
            } else if t >= 2.63 && t < 3.85 {
                hop = 1; leg_t = frame_between(frame, 2.63, 3.85);
            } else if t >= 3.86 && t < 4.72 {
                hop = 2; leg_t = frame_between(frame, 3.86, 4.72);
            }
            if hop >= 0 {
                let ca = layout_card(hop, stage_w, top_pad);
                let cb = layout_card(hop + 1, stage_w, top_pad);
                let gap_l = ca.x + ca.width;
                let gap_r = cb.x;
                let cx_pos = (gap_l + gap_r) * 0.5 + (leg_t * 2.0 - 1.0) * 3.0;
                let cy_pos = ca.y + ca.height + 14.0;
                let env = clamp01(leg_t * 5.0) * clamp01((1.0 - leg_t) * 5.0);
                if env > 0.02 {
                    graph = graph.child(
                        kui_ui::div(ui)
                            .absolute()
                            .left(cx_pos - 29.0).top(cy_pos - 10.0)
                            .w(58.0).h(20.0)
                            .rounded(radius).border_1()
                            .border_color(accent.opacity(0.45 * env))
                            .bg(kui_ui::mix_color(p.panel, accent, 0.09))
                            .flex().items_center().justify_center()
                            .text_size(11.0).font_mono().font_medium()
                            .text_color(p.ink.opacity(env))
                            .text(amt_buf)
                    );
                }
            }
        },
        .Approval => {
            let u = frame_between(frame, 5.60, 7.86);
            let env = clamp01(u * 6.0) * clamp01((1.0 - u) * 6.0);
            if env > 0.02 {
                let raw_x = p0.x + auth_len * chip_prog;
                let pill_w: f32 = if ui.chinese { 68.0 } else { 82.0 };
                let cl_x = max(pill_w * 0.5 + 2.0, min(raw_x, stage_w - pill_w * 0.5 - 2.0));
                let lane_y = c0.y + c0.height + 16.0;
                let ok_lbl: const u8[:] = if pf.options.labels.approved.len > 0 {
                    pf.options.labels.approved
                } else {
                    kui::tr(ui, "Approved", "已授权")
                };
                graph = graph.child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(cl_x - pill_w * 0.5).top(lane_y - 10.0)
                        .w(pill_w).h(20.0)
                        .rounded(radius).border_1()
                        .border_color(p.success.opacity(0.55 * env))
                        .bg(kui_ui::mix_color(p.panel, p.success, 0.12))
                        .flex().items_center().justify_center().gap(4.0)
                        .child(kui::glyph_icon(ui, kui::Glyph.Check, 11.0, p.success.opacity(env)))
                        .child(
                            kui_ui::div(ui)
                                .whitespace_nowrap().text_size(11.0).font_medium()
                                .text_color(p.success.opacity(env))
                                .text(ok_lbl)
                        )
                );
            }
        },
        .Settlement => {
            let center = settle_at_dist(settle_pos, c0, c1, c2, c3, c4);
            let show_net = t >= 12.0;
            let chip_txt: const u8[:] = if show_net { net_buf } else { amt_buf };
            let pill_w: f32 = 58.0;
            if center.x > c4.x + c4.width + 26.0 && center.y > c3.y + c3.height + 10.0 {
                graph = graph.child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(center.x - pill_w * 0.5).top(center.y - 10.0)
                        .w(pill_w).h(20.0)
                        .rounded(radius).border_1()
                        .border_color(accent.opacity(0.45))
                        .bg(kui_ui::mix_color(p.panel, accent, 0.08))
                        .flex().items_center().justify_center()
                        .text_size(11.0).font_mono().font_medium()
                        .text_color(p.ink)
                        .text(chip_txt)
                );
            }
        },
        .None => {}
    }

    // Render all 5 interactive stop cards.
    var clicked_stop: i64 = -1;
    var i: i64 = 0;
    while i < 5 {
        let card = layout_card(i, stage_w, top_pad);
        let active_stage = is_active_stage(i, t);
        let is_sel = selected_stop == i;

        var st_success = false;
        var st_active = false;
        if i == 0 {
            if t >= 7.72 { st_success = true; st_active = true; }
            else if t >= 0.92 { st_active = true; }
        } else if i == 1 {
            if t >= 2.11 { st_active = true; }
        } else if i == 2 {
            if t >= 11.02 { st_success = true; st_active = true; }
            else if t >= 3.32 { st_active = true; }
        } else if i == 3 {
            if t >= 9.83 { st_success = true; st_active = true; }
            else if t >= SETTLEMENT_T { st_active = true; }
            else if t >= 5.60 { st_success = true; st_active = true; }
            else if t >= 4.56 { st_active = true; }
        } else {
            st_success = t >= PAYOUT_T;
            st_active = st_success;
        }

        let status_txt: const u8[:] = if i == 0 {
            if t >= 7.72 { kui::tr(ui, "Approved", "已授权") }
            else if t >= 1.76 { kui::tr(ui, "Authorizing", "正在授权") }
            else if t >= 0.92 { kui::tr(ui, "Card tapped", "已感应卡片") }
            else { kui::tr(ui, "Tap to pay", "感应付款") }
        } else if i == 1 {
            if t >= FEE_T { fee_buf }
            else if t >= 2.76 { kui::tr(ui, "Risk checked", "风控已通过") }
            else if t >= 2.11 { kui::tr(ui, "Checking risk", "正在检查风险") }
            else { kui::tr(ui, "Processor", "支付处理商") }
        } else if i == 2 {
            if t >= 11.02 { kui::tr(ui, "Cleared", "已清算") }
            else if t >= 10.44 { kui::tr(ui, "Clearing", "正在清算") }
            else if t >= 3.97 { kui::tr(ui, "Routed to bank", "已路由到银行") }
            else if t >= 3.32 { kui::tr(ui, "Routing", "正在路由") }
            else { kui::tr(ui, "Card network", "卡组织") }
        } else if i == 3 {
            if t >= 9.83 { kui::tr(ui, "Settled", "已结算") }
            else if t >= SETTLEMENT_T { kui::tr(ui, "Settling", "正在结算") }
            else if t >= 6.48 { kui::tr(ui, "Funds held", "资金已冻结") }
            else if t >= 5.60 { kui::tr(ui, "Approved", "已授权") }
            else if t >= 4.56 { kui::tr(ui, "Checking funds", "正在检查资金") }
            else { kui::tr(ui, "Card issuer", "发卡行") }
        } else {
            bal_buf
        };

        let border_col = if is_sel || active_stage {
            accent.opacity(0.92)
        } else if st_success {
            p.success.opacity(0.60)
        } else {
            p.line
        };
        let bg_col = if is_sel {
            kui_ui::mix_color(p.panel, accent, 0.08)
        } else if active_stage {
            kui_ui::mix_color(p.panel, accent, 0.04)
        } else {
            p.panel
        };
        let dot_col = if st_success {
            p.success
        } else if active_stage {
            accent
        } else if st_active {
            p.secondary
        } else {
            p.faint.opacity(0.55)
        };
        let txt_col = if st_success {
            p.success
        } else if active_stage {
            p.ink
        } else if st_active {
            p.secondary
        } else {
            p.faint
        };

        let node_id = kui_ui::eid_index(kui_ui::eid_child(root_id, "stop"), i);
        if ui.was_clicked(node_id) {
            clicked_stop = i;
        }
        let mark_el = stop_mark_el(ui, i, p.secondary);

        graph = graph.child(
            kui_ui::div(ui)
                .id_u64(node_id).role(kgpui::Role.Button).cursor_pointer()
                .absolute().left(card.x).top(card.y)
                .w(card.width).h(card.height)
                .px_pad(9.0).flex().items_center().gap(7.0)
                .rounded(radius).border_1().border_color(border_col)
                .bg(bg_col)
                .child(kui_ui::div(ui).flex_none().w(16.0).h(16.0).child(mark_el))
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex().flex_col().gap(1.0)
                        .child(
                            kui_ui::div(ui)
                                .min_w(0.0).truncate()
                                .text_size(13.0).line_height(17.0)
                                .font_weight(if active_stage || is_sel { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                                .text_color(p.ink)
                                .text(stop_label(ui, i))
                        )
                        .child(
                            kui_ui::div(ui)
                                .min_w(0.0).flex().items_center().gap(5.0)
                                .child(kui_ui::div(ui).w(6.0).h(6.0).flex_none().rounded(999.0).bg(dot_col))
                                .child(
                                    kui_ui::div(ui)
                                        .min_w(0.0).truncate()
                                        .text_size(11.0).line_height(15.0)
                                        .text_color(txt_col)
                                        .text(status_txt)
                                )
                        )
                )
        );
        i = i + 1;
    }

    // Floating detail tooltip above inspected stop card (matching upstream hovered detail).
    if selected_stop >= 0 && selected_stop < 5 {
        let sc = layout_card(selected_stop, stage_w, top_pad);
        let det_txt = stop_detail(ui, selected_stop);
        let tip_w: f32 = 208.0;
        let tip_x = max(0.0, min(card_center(sc).x - tip_w * 0.5, stage_w - tip_w));
        graph = graph.child(
            kui_ui::div(ui)
                .absolute().left(tip_x).top(sc.y - 22.0)
                .w(tip_w).h(20.0).px_pad(8.0)
                .rounded(radius).border_1().border_color(p.line)
                .bg(p.panel).flex().items_center().justify_center()
                .text_size(11.0).text_color(p.secondary)
                .child(kui_ui::div(ui).truncate().text(det_txt))
        );
    }

    // Playback & stage jump bar for smooth inspection.
    let play_id = kui_ui::eid_child(root_id, "play");
    let play_clicked = ui.was_clicked(play_id);
    var jump_time: f64 = -1.0;
    let st_auth_id = kui_ui::eid_child(root_id, "jump_auth");
    let st_ok_id = kui_ui::eid_child(root_id, "jump_ok");
    let st_settle_id = kui_ui::eid_child(root_id, "jump_settle");
    let st_pay_id = kui_ui::eid_child(root_id, "jump_pay");
    if ui.was_clicked(st_auth_id) { jump_time = 2.4; }
    if ui.was_clicked(st_ok_id) { jump_time = 6.2; }
    if ui.was_clicked(st_settle_id) { jump_time = 10.4; }
    if ui.was_clicked(st_pay_id) { jump_time = 13.7; }

    {
        let st .= ui.state_of(root_id);
        if play_clicked {
            st.bool_val = !st.bool_val;
            st.clock.start_secs = now;
        }
        if jump_time >= 0.0 {
            let cyc = floor(st.float_val / CYCLE_SECS);
            st.float_val = (cyc * CYCLE_SECS + jump_time) as f32;
            st.clock.start_secs = now;
        }
        if clicked_stop >= 0 {
            if st.int_val == clicked_stop {
                st.int_val = -1;
            } else {
                st.int_val = clicked_stop;
            }
        }
    }

    // Bottom 2 progress bars (Authorization & Settlement) matching upstream.
    let auth_prog = frame_between(frame, AUTH_START, AUTH_END);
    let auth_elapsed_s = floor(auth_prog * pf.options.authorization_ms + 0.5) / 1000.0;
    var auth_sec_buf: u8[..24] = [];
    fmt_secs2(auth_sec_buf, auth_elapsed_s);
    let auth_lbl: const u8[:] = if pf.options.labels.authorization.len > 0 {
        pf.options.labels.authorization
    } else {
        kui::tr(ui, "Authorization", "授权")
    };
    let settle_lbl: const u8[:] = if pf.options.labels.settlement.len > 0 {
        pf.options.labels.settlement
    } else {
        kui::tr(ui, "Settlement", "结算")
    };
    let settle_time_lbl: const u8[:] = if pf.options.labels.settlement_time.len > 0 {
        pf.options.labels.settlement_time
    } else {
        kui::tr(ui, "Next business day", "下一个工作日")
    };

    let active_phase: i64 = if t < 5.60 { 0 } else if t < SETTLEMENT_T { 1 } else if t < PAYOUT_T { 2 } else { 3 };

    let controls = kui_ui::div(ui)
        .w_full().flex().items_center().justify_between().gap(8.0)
        .child(
            kui_ui::div(ui).flex().items_center().gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(play_id).role(kgpui::Role.Button).cursor_pointer()
                        .w(28.0).h(26.0).flex_none()
                        .flex().items_center().justify_center()
                        .rounded(7.0).border_1().border_color(p.line).bg(p.panel)
                        .child(kui::glyph_icon(
                            ui,
                            if paused { kui::Glyph.Play } else { kui::Glyph.Pause },
                            12.0,
                            p.secondary
                        ))
                )
                .child(phase_pill_el(ui, active_phase, 0, st_auth_id, kui::tr(ui, "Authorization", "授权"), p, accent))
                .child(phase_pill_el(ui, active_phase, 1, st_ok_id, kui::tr(ui, "Approved", "已授权"), p, accent))
                .child(phase_pill_el(ui, active_phase, 2, st_settle_id, kui::tr(ui, "Settlement", "结算"), p, accent))
                .child(phase_pill_el(ui, active_phase, 3, st_pay_id, kui::tr(ui, "Payout", "入账"), p, accent))
        )
        .child(
            kui_ui::div(ui).flex_none().whitespace_nowrap()
                .text_size(11.0).font_mono().text_color(p.faint)
                .text(kui::tr(ui, "Click any stop to inspect", "点击节点查看说明"))
        );

    var root = kui_ui::div(ui)
        .id_u64(root_id).role(kgpui::Role.Image)
        .w(stage_w).flex_none()
        .flex().flex_col().gap(14.0)
        .child(controls)
        .child(graph);

    if !pf.options.hide_steps {
        root = root.child(
            kui_ui::div(ui)
                .w_full().flex().items_center().gap(24.0)
                .child(step_row(ui, auth_lbl, auth_sec_buf, auth_prog, p, p.secondary))
                .child(step_row(ui, settle_lbl, settle_time_lbl, frame_between(frame, SETTLEMENT_T, PAYOUT_T), p, accent))
        );
    }
    if pf.caption.len > 0 {
        root = root.child(
            kui_ui::div(ui).text_size(12.0).text_color(p.secondary).text(pf.caption)
        );
    }
    root
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    var pf = new("payment_flow_demo");
    kui_ui::div(ui)
        .w_full().py_pad(16.0).px_pad(12.0)
        .flex().items_center().justify_center()
        .child(render(pf, ui))
}
