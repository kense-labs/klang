// A simulated charge session with a direct-manipulation limit and power curve.
// Direct pure-K port of upstream KUI `registry/src/components/charge_session.rs`
// and `apps/story/src/extra_story/charge_session.rs`.

namespace kui_charge_session;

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
import primitives.currency;

let BATTERY_LEFT: f32 = 244.0;
let BATTERY_WIDTH: f32 = 728.0;
let BASELINE: f32 = 0.96;
let PACKETS: i64 = 18;

enum ChargeSessionState {
    Charging,
    Stopped,
    Complete,
}

struct ChargeSessionOptions {
    title: u8[..96],
    location: u8[..128],
    capacity: f64,
    max_power: f64,
    start_charge: f64,
    default_limit: f64,
    min_limit: f64,
    taper_at: f64,
    rate: f64,
    currency: u8[..8],
    locale: u8[..16],
    speed: f64,
}

fn default_options(title: const u8[:], location: const u8[:]) -> ChargeSessionOptions {
    var t: u8[..96] = [];
    t.append(title);
    var l: u8[..128] = [];
    l.append(location);
    var cur: u8[..8] = [];
    cur.append("USD");
    var loc: u8[..16] = [];
    loc.append("en-US");
    return ChargeSessionOptions {
        title: t,
        location: l,
        capacity: 77.0,
        max_power: 150.0,
        start_charge: 34.0,
        default_limit: 80.0,
        min_limit: 50.0,
        taper_at: 50.0,
        rate: 0.42,
        currency: cur,
        locale: loc,
        speed: 1.0,
    };
}

fn taper_sample(idx: i64) -> f64 {
    let tbl: f64[11] = [1.0, 0.8877, 0.7316, 0.5795, 0.4471, 0.3398, 0.2566, 0.1947, 0.1504, 0.1193, 0.0984];
    var i = idx;
    if i < 0 { i = 0; }
    if i > 10 { i = 10; }
    return tbl[i];
}

fn taper_tangent(i: i64) -> f64 {
    let l = taper_sample(i) - taper_sample(i - 1);
    let r = taper_sample(i + 1) - taper_sample(i);
    if abs(l + r) < 0.0000001 { return 0.0; }
    return 2.0 * l * r / (l + r);
}

fn power_at(opt: const ChargeSessionOptions&, charge: f64) -> f64 {
    let knee = opt.taper_at;
    let denom = max(0.0001, min(10.0, knee));
    let ramp = max(0.0, min(1.0, charge / denom));
    var frac: f64 = 1.0;
    if charge < knee {
        frac = 0.62 + 0.38 * ramp * ramp * (3.0 - 2.0 * ramp);
    } else if knee >= 100.0 {
        frac = 1.0;
    } else {
        let index = max(0.0, min(10.0, (charge - knee) * 10.0 / (100.0 - knee)));
        let i: i64 = min(9, floor(index) as i64);
        let t = index - i;
        let a = taper_sample(i);
        let b = taper_sample(i + 1);
        let d = b - a;
        let from_t: f64 = if i == 0 { 0.0 } else { taper_tangent(i) };
        let to_t: f64 = if i == 9 { d } else { taper_tangent(i + 1) };
        frac = a + t * (from_t + t * (3.0 * d - 2.0 * from_t - to_t + t * (from_t + to_t - 2.0 * d)));
    }
    return opt.max_power * frac;
}

fn eta_seconds(opt: const ChargeSessionOptions&, charge: f64, limit: f64) -> f64 {
    let step = max(0.0, limit - charge) / 48.0;
    if step <= 0.0 { return 0.0; }
    var hours: f64 = 0.0;
    for i in 0..48 {
        let pw = max(0.1, power_at(opt, charge + (i + 0.5) * step));
        hours = hours + 1.0 / pw;
    }
    return hours * step * opt.capacity * 36.0;
}

fn cable_pt(t: f32) -> f32, f32 {
    let u = 1.0 - t;
    let a = u * u * u;
    let b = 3.0 * t * u * u;
    let c = 3.0 * t * t * u;
    let d = t * t * t;
    return 84.0 * a + 140.0 * b + 168.0 * c + 212.0 * d, 176.0 * a + 238.0 * b + 120.0 * c + 120.0 * d;
}

fn fmt_1dp(v: f64) -> u8[>..] {
    var out: u8[>..] = [];
    let tenths: i64 = (max(0.0, v) * 10.0 + 0.5) as i64;
    format(out, tenths / 10, ".", tenths % 10);
    return out;
}

fn fmt_time_label(ui: const kui_ui::Ui&, seconds: f64) -> u8[>..] {
    var out: u8[>..] = [];
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let mins: i64 = if seconds > 0.0 { max(1, (seconds / 60.0 + 0.5) as i64) } else { 0 };
    if mins == 0 {
        out.append(kui::tr(ui, "Done", "已完成"));
    } else if mins < 60 {
        format(out, mins, " ", kui::tr(ui, "min", "分钟"));
    } else {
        let hrs = mins / 60;
        let rem = mins % 60;
        if zh {
            if rem < 10 {
                format(out, hrs, " 小时 0", rem, " 分钟");
            } else {
                format(out, hrs, " 小时 ", rem, " 分钟");
            }
        } else {
            if rem < 10 {
                format(out, hrs, " h 0", rem, " min");
            } else {
                format(out, hrs, " h ", rem, " min");
            }
        }
    }
    return out;
}

fn paint_bolt_mark(ui: kui_ui::Ui&, ink: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    pb.move_to(kgpui::Point { x: 9.0, y: 1.0 });
    pb.line_to(kgpui::Point { x: 3.0, y: 8.5 });
    pb.line_to(kgpui::Point { x: 7.0, y: 8.5 });
    pb.line_to(kgpui::Point { x: 6.5, y: 14.5 });
    pb.line_to(kgpui::Point { x: 13.0, y: 6.0 });
    pb.line_to(kgpui::Point { x: 9.0, y: 6.0 });
    pb.line_to(kgpui::Point { x: 9.0, y: 1.0 });
    pb.stroke_into(dl, 1.25, ink, true);
    return kui_ui::canvas_el(ui, 16.0, 16.0, dl.vertices);
}

fn paint_pack_canvas(
    ui: kui_ui::Ui&,
    w_px: f32,
    h_px: f32,
    p: kui::Paint,
    accent: kgpui::Hsla,
    charge_frac: f32,
    limit_frac: f32,
    avail: f32,
    travel: f32,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let sx = w_px / 1000.0;
    let sy = h_px / 240.0;

    // Charger pillar on left (12, 28, 72, 184)
    pb.reset();
    pb.add_rounded_rect(12.0 * sx, 28.0 * sy, 72.0 * sx, 184.0 * sy, 16.0 * sx, 16.0 * sx);
    pb.fill_into(dl, p.hover);
    pb.stroke_into(dl, 1.0, p.line, true);

    // Pillar screen (28, 46, 40, 24)
    pb.reset();
    pb.add_rounded_rect(28.0 * sx, 46.0 * sy, 40.0 * sx, 24.0 * sy, 6.0 * sx, 6.0 * sx);
    pb.fill_into(dl, p.panel);

    // Pillar LED strip (44, 96, 8, 56)
    pb.reset();
    pb.add_rounded_rect(44.0 * sx, 96.0 * sy, 8.0 * sx, 56.0 * sy, 4.0 * sx, 4.0 * sx);
    pb.fill_into(dl, accent.opacity(0.25 + 0.65 * avail));

    // Cubic bezier charging cable (outer + inner stroke)
    var cable_xs: f32[33] = [0.0; 33];
    var cable_ys: f32[33] = [0.0; 33];
    var cable_lens: f32[33] = [0.0; 33];
    for i in 0..33 {
        let cx0, cy0 = cable_pt(i / 32.0);
        cable_xs[i] = cx0;
        cable_ys[i] = cy0;
        if i > 0 {
            let dx = cx0 - cable_xs[i - 1];
            let dy = cy0 - cable_ys[i - 1];
            cable_lens[i] = cable_lens[i - 1] + sqrt(dx * dx + dy * dy);
        }
    }
    pb.reset();
    for i in 0..33 {
        let pt = kgpui::Point { x: cable_xs[i] * sx, y: cable_ys[i] * sy };
        if i == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
    }
    pb.stroke_into(dl, max(2.0, 13.0 * sx), p.line, false);
    pb.stroke_into(dl, max(1.0, 6.0 * sx), p.faint.opacity(0.24 + 0.26 * avail), false);

    // Cable boots (72, 166, 18, 20) & (210, 96, 42, 48)
    pb.reset();
    pb.add_rounded_rect(72.0 * sx, 166.0 * sy, 18.0 * sx, 20.0 * sy, 6.0 * sx, 6.0 * sx);
    pb.fill_into(dl, p.panel);
    pb.stroke_into(dl, 1.0, p.line, true);

    pb.reset();
    pb.add_rounded_rect(210.0 * sx, 96.0 * sy, 42.0 * sx, 48.0 * sy, 8.0 * sx, 8.0 * sx);
    pb.fill_into(dl, p.panel);
    pb.stroke_into(dl, 1.0, p.line, true);

    // Battery outer shell (232, 20, 752, 200)
    pb.reset();
    pb.add_rounded_rect(232.0 * sx, 20.0 * sy, 752.0 * sx, 200.0 * sy, 40.0 * sx, 40.0 * sx);
    pb.fill_into(dl, p.stage);
    pb.stroke_into(dl, 1.0, p.faint.opacity(0.36), true);

    // Battery inner well (244, 32, 728, 176)
    pb.reset();
    pb.add_rounded_rect(BATTERY_LEFT * sx, 32.0 * sy, BATTERY_WIDTH * sx, 176.0 * sy, 30.0 * sx, 30.0 * sx);
    pb.fill_into(dl, p.tray.blend(p.faint.opacity(0.15)));

    // Charge fill bar
    let cf = kui_ui::clamp01(charge_frac);
    if cf > 0.005 {
        let fill_w = BATTERY_WIDTH * cf * sx;
        let rad = min(30.0 * sx, fill_w * 0.45);
        pb.reset();
        pb.add_rounded_rect(BATTERY_LEFT * sx, 32.0 * sy, fill_w, 176.0 * sy, rad, rad);
        pb.fill_into(dl, accent.opacity(0.84));
    }

    // 10% cell divider ticks
    for ti in 1..10 {
        let tx = (BATTERY_LEFT + BATTERY_WIDTH * (ti * 0.1)) * sx;
        pb.reset();
        pb.move_to(kgpui::Point { x: tx, y: 36.0 * sy });
        pb.line_to(kgpui::Point { x: tx, y: 204.0 * sy });
        pb.stroke_into(dl, 1.0, p.line.opacity(0.34), false);
    }

    // Energy packets flowing along cable into battery front
    if avail > 0.01 {
        let front = BATTERY_LEFT + BATTERY_WIDTH * cf;
        let total_cable = cable_lens[32];
        let total_len = total_cable + max(0.0, front - 212.0);
        let alpha = sqrt(avail);
        let r_pkt = kui_ui::clampf(4.6 * sx, 1.6, 4.5);

        for i in 0..PACKETS {
            let raw_ph = travel * 0.57 + (i as f32) / PACKETS;
            let ph = raw_ph - floor(raw_ph);
            let base_p: f32 = 1.0 - ph;
            let exp_p: f32 = 1.28;
            let dist = (1.0 - pow(base_p, exp_p)) * total_len;
            var px_n: f32 = 212.0;
            var py_n: f32 = 120.0;
            if dist < total_cable {
                var seg: i64 = 1;
                while seg < 32 && cable_lens[seg] < dist { seg = seg + 1; }
                let l0 = cable_lens[seg - 1];
                let l1 = cable_lens[seg];
                let u: f32 = if l1 > l0 { (dist - l0) / (l1 - l0) } else { 0.0 };
                px_n = cable_xs[seg - 1] + (cable_xs[seg] - cable_xs[seg - 1]) * u;
                py_n = cable_ys[seg - 1] + (cable_ys[seg] - cable_ys[seg - 1]) * u;
            } else {
                px_n = 212.0 + dist - total_cable;
                py_n = 120.0;
            }
            let fade = min(1.0, ph * 12.0) * min(1.0, (1.0 - ph) * 11.0);
            let col = if px_n > BATTERY_LEFT { p.panel } else { accent };
            pb.reset();
            pb.add_circle(px_n * sx, py_n * sy, r_pkt, 10);
            pb.fill_into(dl, col.opacity(alpha * fade));
        }
    }

    // Limit line (solid stem above + dashed line through pack)
    let lim_x = (BATTERY_LEFT + BATTERY_WIDTH * kui_ui::clamp01(limit_frac)) * sx;
    pb.reset();
    pb.move_to(kgpui::Point { x: lim_x, y: 0.0 });
    pb.line_to(kgpui::Point { x: lim_x, y: 20.0 * sy });
    pb.stroke_into(dl, 1.0, p.secondary.opacity(0.65), false);

    var yy: f32 = 26.0;
    while yy < 220.0 {
        pb.reset();
        pb.move_to(kgpui::Point { x: lim_x, y: yy * sy });
        pb.line_to(kgpui::Point { x: lim_x, y: (yy + 5.0) * sy });
        pb.stroke_into(dl, 1.0, p.secondary.opacity(0.70), false);
        yy = yy + 10.0;
    }

    return kui_ui::canvas_el(ui, w_px, h_px, dl.vertices);
}

fn paint_curve_canvas(
    ui: kui_ui::Ui&,
    w_px: f32,
    h_px: f32,
    opt: const ChargeSessionOptions&,
    p: kui::Paint,
    accent: kgpui::Hsla,
    charge_frac: f32,
    limit_frac: f32,
    avail: f32,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    // Grid lines
    let y_mid_val = (BASELINE - (244.0 / 300.0) * (power_at(opt, 50.0) / opt.max_power) as f32);
    let ys: f32[3] = [min(0.55, y_mid_val), 0.55, BASELINE];
    for yi in 0..3 {
        pb.reset();
        pb.move_to(kgpui::Point { x: 0.0, y: ys[yi] * h_px });
        pb.line_to(kgpui::Point { x: w_px, y: ys[yi] * h_px });
        pb.stroke_into(dl, 1.0, p.line, false);
    }

    // Beyond-limit shaded area
    let lx = kui_ui::clamp01(limit_frac) * w_px;
    if lx < w_px {
        pb.reset();
        pb.add_rect(lx, 0.0, w_px - lx, h_px * BASELINE);
        pb.fill_into(dl, p.faint.opacity(0.065));
    }

    // Full power curve outline
    pb.reset();
    for i in 0..65 {
        let u: f32 = i / 64.0;
        let cy = BASELINE - (244.0 / 300.0) * (power_at(opt, u * 100.0) / opt.max_power) as f32;
        let pt = kgpui::Point { x: u * w_px, y: cy * h_px };
        if i == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
    }
    pb.stroke_into(dl, 1.0, p.faint.opacity(0.46), false);

    // Traveled area fill & highlighted stroke
    let start_f: f32 = (opt.start_charge / 100.0) as f32;
    let cf = kui_ui::clamp01(charge_frac);
    if cf > start_f + 0.002 {
        pb.reset();
        pb.move_to(kgpui::Point { x: start_f * w_px, y: BASELINE * h_px });
        for i in 0..49 {
            let u: f32 = start_f + (cf - start_f) * (i / 48.0);
            let cy = BASELINE - (244.0 / 300.0) * (power_at(opt, u * 100.0) / opt.max_power) as f32;
            pb.line_to(kgpui::Point { x: u * w_px, y: cy * h_px });
        }
        pb.line_to(kgpui::Point { x: cf * w_px, y: BASELINE * h_px });
        pb.close();
        pb.fill_into(dl, accent.opacity(0.14));

        pb.reset();
        for i in 0..49 {
            let u: f32 = start_f + (cf - start_f) * (i / 48.0);
            let cy = BASELINE - (244.0 / 300.0) * (power_at(opt, u * 100.0) / opt.max_power) as f32;
            let pt = kgpui::Point { x: u * w_px, y: cy * h_px };
            if i == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
        }
        pb.stroke_into(dl, 1.65, accent.opacity(0.85), false);
    }

    // Dashed vertical limit marker
    var dy: f32 = 0.0;
    let max_y = h_px * BASELINE;
    while dy < max_y {
        pb.reset();
        pb.move_to(kgpui::Point { x: lx, y: dy });
        pb.line_to(kgpui::Point { x: lx, y: min(max_y, dy + 4.0) });
        pb.stroke_into(dl, 1.0, p.faint.opacity(0.70), false);
        dy = dy + 8.0;
    }

    // Current operating dot
    let cur_cy = BASELINE - (244.0 / 300.0) * (power_at(opt, cf * 100.0) / opt.max_power) as f32;
    let dot_y = (BASELINE + (cur_cy - BASELINE) * avail) * h_px;
    let dot_x = cf * w_px;
    pb.reset();
    pb.add_circle(dot_x, dot_y, 4.5, 16);
    pb.fill_into(dl, accent);
    pb.stroke_into(dl, 1.2, p.panel, true);

    return kui_ui::canvas_el(ui, w_px, h_px, dl.vertices);
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r_surf = kui::surface_radius();
    let reduced = kui::disabled_motion();

    let opt = default_options(
        kui::tr(ui, "Fast charger 4", "4 号快充桩"),
        kui::tr(ui, "Harbor Street hub, 150 kW", "港湾街充电站 · 150 kW"),
    );

    let root_eid = kui_ui::eid_hash("charge-session");
    let aux_eid = kui_ui::eid_hash("charge-session-aux");
    let pack_eid = kui_ui::eid_hash("charge-pack");
    let curve_eid = kui_ui::eid_hash("charge-curve");
    let act_eid = kui_ui::eid_hash("charge-session-action");

    // State split across root_eid & aux_eid:
    // root_eid: int_val = state (0=Charging, 1=Stopped, 2=Complete), float_val = charge (0..100), float_val2 = limit (50..100), clock = last tick
    // aux_eid: float_val = availability (0..1), float_val2 = travel, scroll_x = last_secs
    var state_i: i64 = 0;
    var charge: f64 = opt.start_charge;
    var limit: f64 = opt.default_limit;
    var avail: f64 = 1.0;
    var travel: f64 = 0.0;
    let now_s = kui_ui::now_secs();

    {
        let st .= ui.state_of(root_eid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = 0;
            st.float_val = opt.start_charge as f32;
            st.float_val2 = opt.default_limit as f32;
        }
        state_i = st.int_val;
        charge = st.float_val;
        limit = st.float_val2;
    }
    {
        let ax .= ui.state_of(aux_eid);
        if !ax.initialized {
            ax.initialized = true;
            ax.float_val = 1.0;
            ax.float_val2 = 0.0;
            ax.scroll_x = now_s as f32;
        }
        avail = ax.float_val;
        travel = ax.float_val2;
        if !reduced {
            let prev_t: f64 = ax.scroll_x;
            var dt = now_s - prev_t;
            if dt < 0.0 || dt > 0.1 { dt = 0.016; }
            ax.scroll_x = now_s as f32;

            let target: f64 = if state_i == 0 { 1.0 } else { 0.0 };
            let tc: f64 = if state_i == 0 { 0.52 } else { 0.43 };
            avail = target + (avail - target) * exp(-dt / tc);
            if abs(target - avail) < 0.005 { avail = target; }
            if avail > 0.0 {
                let rel_p = power_at(opt, charge) / opt.max_power;
                travel = travel + dt * (0.55 + rel_p * 0.45) * avail;
                if travel > 100.0 { travel = travel - 100.0; }
            }
            if state_i == 0 {
                let pw = power_at(opt, charge) * avail;
                let energy = pw * dt * 40.0 * opt.speed / 3600.0;
                charge = min(limit, charge + (energy / opt.capacity) * 100.0);
                if charge >= limit {
                    state_i = 2;
                }
            }
            if state_i == 0 || avail > 0.001 {
                ui.request_animation_frame();
            }
        } else {
            avail = if state_i == 0 { 1.0 } else { 0.0 };
        }
    }

    // Action button click (Stop charging / Resume charging / Start new session)
    if ui.was_clicked(act_eid) {
        if state_i == 0 {
            state_i = 1;
        } else if state_i == 1 {
            state_i = if charge >= limit { 2 } else { 0 };
        } else {
            charge = opt.start_charge;
            avail = 0.0;
            travel = 0.0;
            state_i = if charge >= limit { 2 } else { 0 };
        }
    }

    // Drag charge limit on pack or curve
    var dragging = false;
    if ui.mouse_down_left && (ui.dragging_eid == pack_eid || ui.dragging_eid == curve_eid) {
        dragging = true;
        let b = ui.bounds_of(ui.dragging_eid);
        if b.size.width > 1.0 {
            let u = (ui.mouse_pos.x - b.origin.x) / b.size.width;
            let pct: f64 = if ui.dragging_eid == pack_eid {
                ((u * 1000.0 - BATTERY_LEFT) / BATTERY_WIDTH) * 100.0
            } else {
                u * 100.0
            };
            limit = max(opt.min_limit, min(100.0, floor(pct + 0.5)));
            if state_i == 0 && charge >= limit { state_i = 2; }
            else if state_i == 2 && charge < limit { state_i = 0; }
        }
    }

    {
        let st .= ui.state_of(root_eid);
        st.int_val = state_i;
        st.float_val = charge as f32;
        st.float_val2 = limit as f32;
    }
    {
        let ax .= ui.state_of(aux_eid);
        ax.float_val = avail as f32;
        ax.float_val2 = travel as f32;
    }

    let power = power_at(opt, charge) * avail;
    let energy_added = max(0.0, charge - opt.start_charge) / 100.0 * opt.capacity;
    let cost_val = energy_added * opt.rate;
    let eta_s = eta_seconds(opt, charge, limit);

    let state_word = if state_i == 0 {
        kui::tr(ui, "Charging", "正在充电")
    } else if state_i == 1 {
        kui::tr(ui, "Stopped", "已停止")
    } else {
        kui::tr(ui, "Charged to limit", "已达充电上限")
    };
    let action_word = if state_i == 0 {
        kui::tr(ui, "Stop charging", "停止充电")
    } else if state_i == 1 {
        kui::tr(ui, "Resume charging", "继续充电")
    } else {
        kui::tr(ui, "Start new session", "开始新会话")
    };

    var time_val: u8[>..] = [];
    if state_i == 0 {
        time_val.append(fmt_time_label(ui, eta_s));
    } else if state_i == 1 {
        time_val.append(kui::tr(ui, "Paused", "已暂停"));
    } else {
        time_val.append(kui::tr(ui, "Done", "已完成"));
    }

    let card_w = kui_ui::clampf(ui.viewport_w - 48.0, 320.0, 740.0);
    let side_by_side = card_w >= 480.0;
    let compact_stats = card_w < 580.0;
    let pad_px: f32 = if card_w < 420.0 { 16.0 } else if card_w < 560.0 { 20.0 } else { 28.0 };
    let inner_w = max(220.0, card_w - pad_px * 2.0 - 2.0);
    let pack_h = inner_w * 0.24;
    let accent = p.bright;
    let chg_frac = (charge / 100.0) as f32;
    let lim_frac = (limit / 100.0) as f32;

    var chg_pct_str: u8[>..] = [];
    format(chg_pct_str, (charge + 0.5) as i64, "%");
    var lim_pct_str: u8[>..] = [];
    format(lim_pct_str, (limit + 0.5) as i64, "%");

    let state_icon = if state_i == 0 {
        paint_bolt_mark(ui, p.secondary)
    } else if state_i == 1 {
        kui::glyph_icon(ui, kui::Glyph.Pause, 15.0, p.secondary)
    } else {
        kui::glyph_icon(ui, kui::Glyph.Check, 15.0, p.secondary)
    };

    let header = kui_ui::div(ui)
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
                .gap(2.0)
                .child(kui_ui::text_el(ui, opt.title).text_size(16.0).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, opt.location).text_size(14.0).text_color(p.secondary))
        )
        .child(
            kui_ui::div(ui)
                .flex_none()
                .flex_col()
                .items_end()
                .gap(2.0)
                .child(
                    kui_ui::text_el(ui, chg_pct_str)
                        .text_size(if card_w >= 600.0 { 56.0 } else { 42.0 })
                        .font_medium()
                        .text_color(p.ink)
                        .whitespace_nowrap()
                )
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(4.0)
                        .child(state_icon)
                        .child(kui_ui::text_el(ui, state_word).text_size(13.5).text_color(p.secondary).whitespace_nowrap())
                )
        );

    let lim_x = kui_ui::clampf(inner_w * (BATTERY_LEFT + BATTERY_WIDTH * lim_frac) / 1000.0, 0.0, inner_w);
    let badge_left = kui_ui::clampf(lim_x - 32.0, 0.0, max(0.0, inner_w - 64.0));

    let pack_stage = kui_ui::div(ui)
        .id_u64(pack_eid)
        .relative()
        .w_full()
        .h(pack_h + 52.0)
        .cursor_ew_resize()
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(0.0)
                .top(52.0)
                .child(paint_pack_canvas(ui, inner_w, pack_h, p, accent, chg_frac, lim_frac, avail as f32, travel as f32))
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(lim_x)
                .top(if dragging { 26.0 } else { 28.0 })
                .w(1.0)
                .h(24.0)
                .bg(p.secondary.opacity(0.63))
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(badge_left)
                .top(if dragging { 0.0 } else { 3.0 })
                .w(64.0)
                .h(26.0)
                .rounded(r_surf)
                .border_1()
                .border_color(p.faint.opacity(0.42))
                .bg(p.stage)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::text_el(ui, lim_pct_str).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
        );

    // Charge curve plot + 2x2 readouts
    let plot_w = if side_by_side { max(160.0, inner_w * 0.50) } else { inner_w };
    let plot_h: f32 = if side_by_side { 150.0 } else { 156.0 };

    var curve_sub: u8[>..] = [];
    format(curve_sub, (power + 0.5) as i64, " kW ", kui::tr(ui, "at", "·"), " ", (charge + 0.5) as i64, "%");
    var max_kw_str: u8[>..] = [];
    format(max_kw_str, (opt.max_power + 0.5) as i64, " kW");

    let plot_box = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .flex_col()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(6.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Charge curve", "充电曲线")).text_size(14.0).text_color(p.ink))
                .child(kui_ui::text_el(ui, curve_sub).text_size(13.0).text_color(p.faint).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .id_u64(curve_eid)
                .relative()
                .w_full()
                .h(plot_h)
                .cursor_ew_resize()
                .child(paint_curve_canvas(ui, plot_w, plot_h, opt, p, accent, chg_frac, lim_frac, avail as f32))
                .child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(0.0)
                        .top(0.0)
                        .child(kui_ui::text_el(ui, max_kw_str).text_size(11.5).text_color(p.faint))
                )
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .justify_between()
                .child(kui_ui::text_el(ui, "0%").text_size(12.0).text_color(p.faint))
                .child(kui_ui::text_el(ui, "50%").text_size(12.0).text_color(p.faint))
                .child(kui_ui::text_el(ui, "100%").text_size(12.0).text_color(p.faint))
        );

    var r0_val: u8[>..] = [];
    format(r0_val, (power + 0.5) as i64, " kW");
    var r1_val: u8[>..] = [];
    format(r1_val, fmt_1dp(energy_added), " kWh");
    var r2_lbl: u8[>..] = [];
    format(r2_lbl, kui::tr(ui, "Time to", "充至"), " ", (limit + 0.5) as i64, "%");
    let r3_val = kui::format_money(cost_val, opt.currency, opt.locale);

    let val_sz: f32 = if compact_stats { 16.0 } else { 20.0 };
    let cell_px: f32 = if compact_stats { 12.0 } else { 16.0 };

    let cell00 = kui_ui::div(ui).flex_1().min_w(0.0).px_pad(cell_px).py_pad(12.0).border_b_1().border_r_1().border_color(p.line).flex_col().justify_center().gap(2.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Power", "功率")).text_size(12.0).text_color(p.faint).whitespace_nowrap())
        .child(kui_ui::text_el(ui, r0_val).text_size(val_sz).font_medium().text_color(p.ink).whitespace_nowrap());
    let cell01 = kui_ui::div(ui).flex_1().min_w(0.0).px_pad(cell_px).py_pad(12.0).border_b_1().border_color(p.line).flex_col().justify_center().gap(2.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Energy added", "已充电量")).text_size(12.0).text_color(p.faint).whitespace_nowrap())
        .child(kui_ui::text_el(ui, r1_val).text_size(val_sz).font_medium().text_color(p.ink).whitespace_nowrap());
    let cell10 = kui_ui::div(ui).flex_1().min_w(0.0).px_pad(cell_px).py_pad(12.0).border_r_1().border_color(p.line).flex_col().justify_center().gap(2.0)
        .child(kui_ui::text_el(ui, r2_lbl).text_size(12.0).text_color(p.faint).whitespace_nowrap())
        .child(kui_ui::text_el(ui, time_val).text_size(val_sz).font_medium().text_color(p.ink).whitespace_nowrap());
    let cell11 = kui_ui::div(ui).flex_1().min_w(0.0).px_pad(cell_px).py_pad(12.0).flex_col().justify_center().gap(2.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Cost", "费用")).text_size(12.0).text_color(p.faint).whitespace_nowrap())
        .child(kui_ui::text_el(ui, r3_val).text_size(val_sz).font_medium().text_color(p.ink).whitespace_nowrap());

    var stats_box = kui_ui::div(ui)
        .rounded(r_surf)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .child(kui_ui::div(ui).flex_1().flex_row().child(cell00).child(cell01))
        .child(kui_ui::div(ui).flex_1().flex_row().child(cell10).child(cell11));
    if side_by_side {
        stats_box = stats_box.flex_none().w_pct(0.455).h(196.0);
    } else {
        stats_box = stats_box.w_full().h(148.0);
    }

    var mid_row = if side_by_side {
        kui_ui::div(ui).w_full().mt(20.0).flex_row().gap(20.0)
    } else {
        kui_ui::div(ui).w_full().mt(20.0).flex_col().gap(16.0)
    };
    mid_row = mid_row.child(plot_box).child(stats_box);

    let prim_bg, prim_fg = kui::tone_colors(p, kui::Tone.Primary);
    let btn_ink = if state_i == 0 { p.ink } else { prim_fg };
    let btn_bg = if state_i == 0 {
        if ui.is_hovered(act_eid) { p.hover } else { p.panel }
    } else {
        if ui.is_hovered(act_eid) { kui::primary_hover(p, 0.1) } else { prim_bg }
    };
    let btn_icon = if state_i == 0 {
        kui_ui::div(ui).flex_none().size(10.0).rounded(1.5).border_1().border_color(btn_ink)
    } else if state_i == 1 {
        paint_bolt_mark(ui, btn_ink)
    } else {
        kui::glyph_icon(ui, kui::Glyph.Undo, 14.0, btn_ink)
    };

    let act_btn = kui_ui::div(ui)
        .id_u64(act_eid)
        .flex_none()
        .w(182.0)
        .h(44.0)
        .px_pad(16.0)
        .rounded(r_surf)
        .border_1()
        .border_color(if state_i == 0 { p.faint.opacity(0.38) } else { kui_ui::transparent_black() })
        .bg(btn_bg)
        .cursor_pointer()
        .flex_row()
        .items_center()
        .justify_center()
        .gap(8.0)
        .child(btn_icon)
        .child(kui_ui::text_el(ui, action_word).text_size(13.5).font_medium().text_color(btn_ink).whitespace_nowrap());

    let card = kui_ui::div(ui)
        .id_u64(root_eid)
        .w_full()
        .max_w(740.0)
        .p(pad_px)
        .rounded(r_surf)
        .border_1()
        .border_color(p.line)
        .bg(p.panel)
        .flex_col()
        .gap(8.0)
        .child(header)
        .child(pack_stage)
        .child(mid_row)
        .child(
            kui_ui::div(ui)
                .w_full()
                .mt(16.0)
                .flex_row()
                .justify_end()
                .child(act_btn)
        );

    return kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .child(card);
}
