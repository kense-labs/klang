// Shared chart series palette, frames, titles, and numeric formatting helpers.
// Exact 1:1 port of KUI registry/src/primitives/presentation.rs.

namespace kui;

import std;
import math;
import engine.color;
import engine.motion;
import engine.text;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import .family;

// Six distinct high-contrast data visualization series hues.
let CHART_SERIES_HEX: u32[6] = [0x245bc4, 0x08776d, 0x7142b6, 0xd97706, 0xb93c67, 0x16a34a];
let CHART_SERIES_DARK_HEX: u32[6] = [0x8bb4ff, 0x68d4c4, 0xbc9cff, 0xfbbf24, 0xff94b3, 0x4ade80];

fn series_color(index: i64) -> kgpui::Hsla {
    let dark = theme_global().mode == ThemeMode.Dark;
    let i = ((index % 6) + 6) % 6;
    if dark { kui_ui::rgb(CHART_SERIES_DARK_HEX[i]) } else { kui_ui::rgb(CHART_SERIES_HEX[i]) }
}

fn chart_frame(ui: kui_ui::Ui&, title: const u8[:], subtitle: const u8[:] = "") -> kui_ui::El {
    let p = paint_get();
    let r = surface_radius();
    kui_ui::div(ui)
        .flex_col()
        .gap(12.0)
        .p(16.0)
        .w_full()
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .child(
            kui_ui::div(ui)
                .flex_col().gap(2.0)
                .child(kui_ui::text_el(ui, title).text_size(14.0).font_medium().text_color(p.ink))
                .when(subtitle.len > 0) {
                    it.child(kui_ui::text_el(ui, subtitle).text_size(12.0).text_color(p.faint))
                }
        )
}

fn format_compact_num(v: f32) -> u8[>..] {
    var out: u8[>..] = [];
    let a = abs(v);
    if v < 0.0 { out.push('-'); }
    if a >= 1000000.0 {
        let m10 = round(a / 100000.0) as i64;
        format(out, m10 / 10, ".", m10 % 10, "M");
    } else if a >= 1000.0 {
        let k10 = round(a / 100.0) as i64;
        format(out, k10 / 10, ".", k10 % 10, "K");
    } else {
        let i = round(a) as i64;
        if abs(a - i) < 0.05 {
            format(out, i);
        } else {
            let d10 = round(a * 10.0) as i64;
            format(out, d10 / 10, ".", d10 % 10);
        }
    }
    return out;
}

struct RollingWheel {
    target: i32 = 0,
    wheel: kui_ui::Slide = kui_ui::Slide {},
    width: kui_ui::Slide = kui_ui::Slide {},
}

// Place-keyed digit wheels matching Rust `primitives::presentation::RollingNumber`.
struct RollingNumber {
    wheels: RollingWheel[..16] = [],
    number: f32 = 0.0,
    started: bool = false,
    initial_roll: bool = true,
}

fn rolling_number_new(value: f32, initial_roll: bool = true) -> RollingNumber {
    RollingNumber {
        wheels: [],
        number: value,
        started: false,
        initial_roll: initial_roll,
    }
}

fn rolling_mod10(v: i32) -> i32 {
    let m = v % 10;
    if m < 0 { m + 10 } else { m }
}

fn update(rn: RollingNumber&, value: f32, reduced: bool) {
    let first = !rn.started;
    if !first && value == rn.number { return; }
    let down = !first && value < rn.number;
    rn.number = value;
    rn.started = true;

    var digits: i32[..16] = [];
    var n = round(abs(value)) as i64;
    if n == 0 {
        digits.push(0);
    } else {
        while n > 0 && digits.len < 16 {
            digits.push((n % 10) as i32);
            n = n / 10;
        }
    }
    let len = digits.len;
    while rn.wheels.len < len {
        var w = RollingWheel { .. };
        w.wheel.reset(0.0);
        w.width.reset(if first { 1.0 } else { 0.0 });
        rn.wheels.push(w);
    }
    for i in 0..rn.wheels.len {
        let active_f: f32 = if i < len { 1.0 } else { 0.0 };
        rn.wheels[i].width.duration(active_f, 0.42, reduced);
        if i < len {
            let d = digits[i];
            let delta = d - rolling_mod10(rn.wheels[i].target);
            if down {
                rn.wheels[i].target -= rolling_mod10(-delta);
            } else {
                rn.wheels[i].target += rolling_mod10(delta);
            }
            let tgt = rn.wheels[i].target as f32;
            if first && !rn.initial_roll {
                rn.wheels[i].wheel.reset(tgt);
            } else if first {
                let delay = min(0.25, ((len - 1 - i) as f32) * 0.035);
                rn.wheels[i].wheel.delayed(tgt, 0.48, delay, reduced);
            } else {
                rn.wheels[i].wheel.duration(tgt, 0.40, reduced);
            }
        }
    }
}

fn render(rn: RollingNumber&, ui: kui_ui::Ui&, em: f32, ink: kgpui::Hsla) -> kui_ui::El {
    let reduced = disabled_motion() || ui.reduced_motion;
    rn.update(rn.number, reduced);
    let h = em * 1.2;
    let digit_w = kui_ui::measure_text_width("0", em);
    let comma_w = kui_ui::measure_text_width(",", em);
    var digits_row = kui_ui::div(ui).flex_row().items_center().text_size(em).line_height(h).text_color(ink);
    if rn.number < 0.0 {
        digits_row = digits_row.child(kui_ui::text_el(ui, "−").text_size(em).line_height(h).text_color(ink));
    }
    let count = rn.wheels.len;
    var rev_i: i64 = count - 1;
    while rev_i >= 0 {
        let wv, wmov = rn.wheels[rev_i].width.value(reduced);
        if wmov { ui.request_animation_frame(); }
        let alpha = kui_ui::clamp01(wv);
        if alpha >= 0.001 {
            let pos, pmov = rn.wheels[rev_i].wheel.value(reduced);
            if pmov { ui.request_animation_frame(); }
            let first_d = floor(pos) as i32;
            let frac = pos - first_d;
            let d0 = rolling_mod10(first_d);
            let d1 = rolling_mod10(first_d + 1);
            var s0: u8[..4] = [];
            s0.push((48 + d0) as u8);
            var s1: u8[..4] = [];
            s1.push((48 + d1) as u8);
            let col = kui_ui::div(ui)
                .h(h)
                .w(digit_w * alpha)
                .relative()
                .overflow_hidden()
                .opacity(alpha)
                .child(kui_ui::text_el(ui, s0).text_size(em).line_height(h).text_color(ink).absolute().left(0.0).top(-frac * h))
                .child(kui_ui::text_el(ui, s1).text_size(em).line_height(h).text_color(ink).absolute().left(0.0).top((1.0 - frac) * h));
            digits_row = digits_row.child(col);
            if rev_i > 0 && (rev_i % 3) == 0 {
                digits_row = digits_row.child(
                    kui_ui::div(ui).opacity(alpha).w(comma_w * alpha).overflow_hidden()
                        .child(kui_ui::text_el(ui, ",").text_size(em).line_height(h).text_color(ink))
                );
            }
        }
        rev_i -= 1;
    }
    digits_row
}
