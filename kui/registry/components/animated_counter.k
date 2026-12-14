// AnimatedCounter — Formatted tabular numeric counter with place-keyed rolling digits and smooth transitions.
// Source-to-source pure-K port of KUI registry/src/components/animated_counter.rs & extra_story/charts.rs.

namespace kui_animated_counter;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import foundation.init;
import primitives.control;
import primitives.family;

struct AnimatedCounter {
    id_str: const u8[:],
    value: f64 = 0.0,
    label: const u8[:] = "",
    prefix: const u8[:] = "",
    suffix: const u8[:] = "",
    decimals: i64 = 0,
    size: f32 = 30.0,
    wheel_seconds: f32 = 0.40,
}

fn new(id: const u8[:], value: f64) -> AnimatedCounter {
    AnimatedCounter {
        id_str: id,
        value: if is_finite(value) { value } else { 0.0 },
        label: "",
        prefix: "",
        suffix: "",
        decimals: 0,
        size: 30.0,
        wheel_seconds: 0.40,
    }
}

fn with_label(c: AnimatedCounter, label: const u8[:]) -> AnimatedCounter {
    AnimatedCounter { label: label, ..c }
}

fn with_prefix(c: AnimatedCounter, prefix: const u8[:]) -> AnimatedCounter {
    AnimatedCounter { prefix: prefix, ..c }
}

fn with_suffix(c: AnimatedCounter, suffix: const u8[:]) -> AnimatedCounter {
    AnimatedCounter { suffix: suffix, ..c }
}

fn with_decimals(c: AnimatedCounter, decimals: i64) -> AnimatedCounter {
    AnimatedCounter { decimals: max(0, min(6, decimals)), ..c }
}

fn with_size(c: AnimatedCounter, sz: f32) -> AnimatedCounter {
    AnimatedCounter { size: max(10.0, min(96.0, sz)), ..c }
}

fn wheel_target(prev: i32, digit: i32, upward: bool) -> i32 {
    let rem_prev = ((prev % 10) + 10) % 10;
    let delta = digit - rem_prev;
    if upward {
        return prev + (((delta % 10) + 10) % 10);
    }
    prev - (((-delta % 10) + 10) % 10)
}

fn format_number(val: f64, decimals: i64, prefix: const u8[:], suffix: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    out.append(prefix);
    let neg = val < 0.0;
    if neg {
        // True minus sign (U+2212) matching upstream
        out.append("−");
    }
    let mag = abs(val);
    var scale: f64 = 1.0;
    for _ in 0..decimals { scale *= 10.0; }
    let scaled = round(mag * scale) as i64;
    let div_i = scale as i64;
    let whole = scaled / max(1, div_i);
    let frac = scaled % max(1, div_i);

    let w_digits = str(whole);
    for i in 0..w_digits.len {
        if i > 0 && ((w_digits.len - i) % 3) == 0 {
            out.push(',');
        }
        out.push(w_digits[i]);
    }
    if decimals > 0 {
        out.push('.');
        let f_digits = str(frac);
        var zeros = decimals - f_digits.len;
        while zeros > 0 {
            out.push('0');
            zeros -= 1;
        }
        out.append(f_digits);
    }
    out.append(suffix);
    out
}

fn render(c: AnimatedCounter, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let rm = kui::disabled_motion();
    let eid = kui_ui::eid_hash(c.id_str);
    let target = c.value as f32;

    var shown: f32 = target;
    var active = false;
    {
        let sr .= ui.state_of(eid);
        if !sr.initialized {
            sr.initialized = true;
            sr.primary_slide.reset(target);
        }
        sr.primary_slide.duration(target, c.wheel_seconds, rm);
        let sv, sa = sr.primary_slide.value(rm);
        shown = sv;
        active = sa;
    }
    if active { ui.request_animation_frame(); }

    let formatted = format_number(shown as f64, c.decimals, c.prefix, c.suffix);
    let aria: u8[>..] = if c.label.len > 0 {
        str(c.label, ": ", formatted)
    } else {
        str(formatted)
    };

    var col = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Label)
        .aria_label(aria)
        .flex_none()
        .flex_col()
        .items_start()
        .gap(6.0);
    if c.label.len > 0 {
        col = col.child(
            kui_ui::text_el(ui, c.label)
                .text_size(12.0)
                .line_height(16.8)
                .text_color(p.faint)
                .whitespace_nowrap(),
        );
    }
    col = col.child(
        kui_ui::text_el(ui, formatted)
            .text_size(c.size)
            .line_height(c.size * 1.05)
            .font_medium()
            .font_mono()
            .text_color(p.ink)
            .whitespace_nowrap(),
    );
    col
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:animated-counter");
    let btn_id = kui_ui::eid_child(sid, "change-values");
    var step: i64 = 0;
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            step = r.int_val % 3;
        }
    }
    if ui.was_clicked(btn_id) {
        step = (step + 1) % 3;
    }

    let p = kui::paint_get();
    let rad = kui::surface_radius();
    let reqs: f64[3] = [12480.0, 18216.0, 9845.0];
    let resp: f64[3] = [97.5, 99.2, 94.7];
    let rev: f64[3] = [12540.25, 18375.50, 9760.80];

    let c0 = new("ac-requests", reqs[step])
        .with_label(kui::tr(ui, "Total requests", "请求总数"))
        .with_decimals(0);
    let c1 = new("ac-response", resp[step])
        .with_label(kui::tr(ui, "Response rate", "响应率"))
        .with_suffix("%")
        .with_decimals(1);
    let c2 = new("ac-revenue", rev[step])
        .with_label(kui::tr(ui, "Revenue", "收入"))
        .with_prefix("$")
        .with_decimals(2);

    let row = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_center()
        .gap(32.0)
        .child(render(c0, ui))
        .child(render(c1, ui))
        .child(render(c2, ui));

    let btn_lbl = kui::tr(ui, "Change values", "切换数值");
    let btn = kui_ui::div(ui)
        .id_u64(btn_id)
        .role(kgpui::Role.Button)
        .aria_label(btn_lbl)
        .tab_index(0)
        .flex_none()
        .h(36.0)
        .px_pad(14.0)
        .rounded(rad)
        .bg(p.panel)
        .hover_bg(p.hover)
        .border_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .child(
            kui_ui::text_el(ui, btn_lbl)
                .text_size(13.5)
                .font_medium()
                .text_color(p.ink)
                .whitespace_nowrap(),
        );

    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.int_val = step;
    }

    kui_ui::div(ui)
        .w_full()
        .p(24.0)
        .flex_col()
        .items_center()
        .justify_center()
        .gap(32.0)
        .child(row)
        .child(btn)
}
