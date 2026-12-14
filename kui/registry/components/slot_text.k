// SlotText — Rolling text for short counters and values.
// Source-to-source pure-K port of KUI registry/src/components/slot_text.rs
// and apps/story/src/extra_story/media.rs.

namespace kui_slot_text;

import std;
import math;
import engine.color;
import engine.motion;
import engine.style;
import engine.text;
import engine.state;
import engine.element;
import foundation.init;
import foundation.theme;
import primitives.control;
import primitives.family;

struct Reel {
    target: u8[..8] = [],
    from: f32 = 0.0,
    to: f32 = 0.0,
    width: kui_ui::Slide = kui_ui::Slide {},
    has_measured: bool = false,
    measured_width: f32 = 0.0,
    exiting: bool = false,
}

fn digit_of(part: const u8[:]) -> i32 {
    if part.len == 1 && part[0] >= '0' && part[0] <= '9' {
        return (part[0] - '0') as i32;
    }
    -1
}

fn rem_euclid_10(v: f32) -> f32 {
    var m = v % 10.0;
    if m < 0.0 { m += 10.0; }
    m
}

// Source landing curve: cubic-bezier(0.12, 0.8, 0.16, 1).
fn landing(x_in: f32) -> f32 {
    if x_in <= 0.0 || x_in >= 1.0 {
        return kui_ui::clamp01(x_in);
    }
    let x1: f32 = 0.12;
    let y1: f32 = 0.80;
    let x2: f32 = 0.16;
    let y2: f32 = 1.00;
    var lo: f32 = 0.0;
    var hi: f32 = 1.0;
    for _ in 0..16 {
        let t = (lo + hi) * 0.5;
        let v = 1.0 - t;
        let at = 3.0 * x1 * v * v * t + 3.0 * x2 * v * t * t + t * t * t;
        if at < x_in { lo = t; } else { hi = t; }
    }
    let t = (lo + hi) * 0.5;
    let v = 1.0 - t;
    3.0 * y1 * v * v * t + 3.0 * y2 * v * t * t + t * t * t
}

fn reel_time(duration: f32, stagger: f32, index: i64) -> f32 {
    duration + (index as f32) * stagger
}

fn slice_eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len {
        if a[i] != b[i] { return false; }
    }
    true
}

// Match digit columns from the right, without treating separators as digits.
// Prefix/suffix symbols keep their identity; interior separators match by trailing digit count.
fn match_reels(old_reels: const Reel[:], new_parts: const (u8[..8])[:]) -> i64[..32] {
    var old_digits: i64[..32] = [];
    for i in 0..old_reels.len {
        if digit_of(old_reels[i].target) >= 0 && old_digits.len < 32 {
            old_digits.push(i);
        }
    }
    var new_digits: i64[..32] = [];
    for i in 0..new_parts.len {
        if digit_of(new_parts[i]) >= 0 && new_digits.len < 32 {
            new_digits.push(i);
        }
    }

    var result: i64[..32] = [];
    for _ in 0..new_parts.len { result.push(-1); }
    var used: bool[..32] = [];
    for _ in 0..old_reels.len { used.push(false); }

    let pair_n = min(old_digits.len, new_digits.len);
    for k in 0..pair_n {
        let oi = old_digits[old_digits.len - 1 - k];
        let ni = new_digits[new_digits.len - 1 - k];
        result[ni] = oi;
        used[oi] = true;
    }

    for ni in 0..new_parts.len {
        if digit_of(new_parts[ni]) >= 0 { continue; }
        var before: i64 = 0;
        for d in new_digits { if d < ni { before += 1; } }
        let after = new_digits.len - before;
        for oi in 0..old_reels.len {
            if used[oi] || !slice_eq(old_reels[oi].target, new_parts[ni]) || digit_of(old_reels[oi].target) >= 0 {
                continue;
            }
            var old_before: i64 = 0;
            for d in old_digits { if d < oi { old_before += 1; } }
            let old_after = old_digits.len - old_before;
            let ok = if before == 0 {
                old_before == 0
            } else if after == 0 {
                old_after == 0
            } else {
                old_before > 0 && old_after == after
            };
            if ok {
                result[ni] = oi;
                used[oi] = true;
                break;
            }
        }
    }
    result
}

struct SlotText {
    id_str: const u8[:] = "slot-text",
    value: u8[..32] = [],
    reels: Reel[..32] = [],
    clock: kui_ui::PhaseClock = kui_ui::PhaseClock {},
    duration: f32 = 0.9,
    stagger: f32 = 0.07,
    spins: i32 = 1,
    font_size: f32 = 28.0,
}

fn split_utf8_parts(s: const u8[:]) -> (u8[..8])[..32] {
    var parts: (u8[..8])[..32] = [];
    var pos: i64 = 0;
    while pos < s.len && parts.len < 32 {
        let _, nxt = kui_ui::utf8_next(s, pos);
        var buf: u8[..8] = [];
        let n = min(8, nxt - pos);
        if n > 0 { buf.append(s[pos..(pos + n)]); }
        parts.push(buf);
        pos = nxt;
    }
    parts
}

fn new(value: const u8[:], font_size: f32 = 28.0, id: const u8[:] = "slot-text") -> SlotText {
    var st = SlotText {
        id_str: id,
        clock: kui_ui::phase_clock_new(),
        duration: 0.9,
        stagger: 0.07,
        spins: 1,
        font_size: font_size,
        ..
    };
    let n = min(value.len, 32);
    if n > 0 { st.value.append(value[0..n]); }
    let parts = split_utf8_parts(value);
    for p in parts {
        let d = digit_of(p);
        let fv: f32 = if d >= 0 { d as f32 } else { 0.0 };
        st.reels.push(Reel {
            target: p,
            from: fv,
            to: fv,
            width: kui_ui::slide_new(0.0),
            has_measured: false,
            measured_width: 0.0,
            exiting: false,
        });
    }
    st
}

fn set_value(st: SlotText&, value: const u8[:], reduced: bool) {
    if slice_eq(st.value, value) { return; }
    let age = st.clock.age(reduced);
    let parts = split_utf8_parts(value);
    let matches = match_reels(st.reels, parts);

    var next: Reel[..32] = [];
    for idx in 0..parts.len {
        let m_oi = matches[idx];
        let new_d = digit_of(parts[idx]);
        var from_v: f32 = if new_d >= 0 { new_d as f32 } else { 0.0 };
        var to_v: f32 = from_v;
        var w_slide = kui_ui::slide_new(0.0);
        var has_m = true;
        var m_w: f32 = 0.0;

        if m_oi >= 0 && m_oi < st.reels.len {
            let old_r = st.reels[m_oi];
            w_slide = old_r.width;
            has_m = old_r.has_measured;
            m_w = old_r.measured_width;
            if new_d >= 0 && digit_of(old_r.target) >= 0 {
                let prog = landing(kui_ui::clamp01(age / reel_time(st.duration, st.stagger, m_oi)));
                let cur = old_r.from + (old_r.to - old_r.from) * prog;
                let base_f = floor(cur);
                let dist = rem_euclid_10((new_d as f32) - rem_euclid_10(base_f));
                from_v = cur;
                if !slice_eq(old_r.target, parts[idx]) {
                    to_v = base_f + dist + (st.spins as f32) * 10.0;
                } else {
                    to_v = max(old_r.to, cur);
                }
            }
        }
        if next.len < 32 {
            next.push(Reel {
                target: parts[idx],
                from: from_v,
                to: to_v,
                width: w_slide,
                has_measured: has_m,
                measured_width: m_w,
                exiting: false,
            });
        }
    }

    for oi in 0..st.reels.len {
        var claimed = false;
        for m in matches {
            if m == oi { claimed = true; break; }
        }
        if claimed { continue; }
        var gone = st.reels[oi];
        gone.measured_width = 0.0;
        gone.has_measured = true;
        if !gone.exiting {
            gone.exiting = true;
            gone.width.duration(0.0, 0.35, reduced);
        }
        if next.len < 32 { next.push(gone); }
    }

    st.value.resize(0);
    let n = min(value.len, 32);
    if n > 0 { st.value.append(value[0..n]); }
    st.reels = next;
    st.clock.restart(reduced);
}

fn digit_str(d: i32) -> const u8[:] {
    match d {
        0 => "0", 1 => "1", 2 => "2", 3 => "3", 4 => "4",
        5 => "5", 6 => "6", 7 => "7", 8 => "8", _ => "9",
    }
}

fn render(st: SlotText&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let reduced = kui::disabled_motion() || ui.reduced_motion;
    let last_idx = if st.reels.len > 0 { st.reels.len - 1 } else { 0 };
    let max_t = reel_time(st.duration, st.stagger, last_idx);

    var age: f32 = max_t + 1.0;
    var anim = false;
    if !reduced {
        let tv, act = st.clock.time(max_t, false);
        age = tv;
        anim = act;
    }

    let window_h = st.font_size * 1.15;
    let pitch = st.font_size * 1.60;
    let reel_pad = st.font_size * 0.225;
    let bleed_y = st.font_size * 0.22;
    let bleed_x = st.font_size * 0.08;

    // Retain non-exiting or still-shrinking reels
    var kept: Reel[..32] = [];
    for ri in 0..st.reels.len {
        var r = st.reels[ri];
        let wv, _ = r.width.value(reduced);
        if !r.exiting || wv > 0.5 {
            kept.push(r);
        }
    }
    st.reels = kept;

    var row = kui_ui::div(ui)
        .id(st.id_str)
        .role(kgpui::Role.Label)
        .aria_label(st.value)
        .flex_row()
        .items_start();

    for idx in 0..st.reels.len {
        var reel = st.reels[idx];
        let target_w: f32 = if reel.exiting {
            0.0
        } else {
            max(1.0, kui_ui::measure_text_width(reel.target, st.font_size, kui_ui::FontFamily.Sans, kui_ui::FontWeight.SemiBold))
        };
        if !reel.exiting {
            if !reel.has_measured {
                reel.width.reset(target_w);
            } else if abs(reel.measured_width - target_w) > 0.01 {
                reel.width.duration(target_w, min(0.6, reel_time(st.duration, st.stagger, idx)), reduced);
            }
            reel.has_measured = true;
            reel.measured_width = target_w;
        }
        let w_val, w_act = reel.width.value(reduced);
        if w_act { anim = true; }
        let width = max(0.0, w_val);

        var cell = kui_ui::div(ui).relative().w(width).h(window_h).flex_none();
        if digit_of(reel.target) >= 0 {
            let progress: f32 = if reduced {
                1.0
            } else {
                landing(kui_ui::clamp01(age / reel_time(st.duration, st.stagger, idx)))
            };
            let number = reel.from + (reel.to - reel.from) * progress;
            let fl = floor(number);
            let dig = (rem_euclid_10(fl) as i32) % 10;
            let next_dig = (dig + 1) % 10;
            let frac = number - fl;
            let strip = bleed_y - reel_pad;

            cell = cell.child(
                kui_ui::div(ui)
                    .absolute()
                    .top(-bleed_y)
                    .left(-bleed_x)
                    .right(-bleed_x)
                    .bottom(-bleed_y)
                    .overflow_hidden()
                    .child(
                        kui_ui::div(ui)
                            .absolute()
                            .left(0.0)
                            .right(0.0)
                            .top(strip - frac * pitch)
                            .h(pitch)
                            .pt(reel_pad)
                            .flex_row()
                            .justify_center()
                            .child(
                                kui_ui::text_el(ui, digit_str(dig))
                                    .text_size(st.font_size)
                                    .line_height(window_h)
                                    .font_semibold()
                                    .text_color(p.ink)
                                    .whitespace_nowrap()
                            )
                    )
                    .child(
                        kui_ui::div(ui)
                            .absolute()
                            .left(0.0)
                            .right(0.0)
                            .top(strip + (1.0 - frac) * pitch)
                            .h(pitch)
                            .pt(reel_pad)
                            .flex_row()
                            .justify_center()
                            .child(
                                kui_ui::text_el(ui, digit_str(next_dig))
                                    .text_size(st.font_size)
                                    .line_height(window_h)
                                    .font_semibold()
                                    .text_color(p.ink)
                                    .whitespace_nowrap()
                            )
                    )
            );
        } else {
            cell = cell.child(
                kui_ui::text_el(ui, reel.target)
                    .text_size(st.font_size)
                    .line_height(window_h)
                    .font_semibold()
                    .text_color(p.ink)
                    .whitespace_nowrap()
            );
        }
        st.reels[idx] = reel;
        row = row.child(cell);
    }

    if anim { ui.request_animation_frame(); }
    row
}

var g_slot: SlotText = SlotText {};
var g_slot_inited: bool = false;

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let radius = kui::surface_radius();
    let reduced = kui::disabled_motion() || ui.reduced_motion;
    let sid = kui_ui::eid_hash("demo:slot-text");
    let period_base = kui_ui::eid_hash("slot-period");

    let deltas: const u8[:][4] = ["+6.8%", "+12.4%", "+18.2%", "+31.6%"];
    let amounts: const u8[:][4] = ["$4,820", "$31,904", "$128,450", "$1,492,000"];
    let period_names: const u8[:][4] = [
        kui::tr(ui, "Today", "今日"),
        kui::tr(ui, "Week", "本周"),
        kui::tr(ui, "Month", "本月"),
        kui::tr(ui, "Year", "全年"),
    ];

    var selected: i64 = 1;
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            selected = r.int_val & 3;
        }
    }

    if !g_slot_inited {
        g_slot = new(amounts[selected], 28.0, "slot-text");
        g_slot_inited = true;
    }

    for idx in 0..4 {
        if ui.was_clicked(kui_ui::eid_index(period_base, idx)) {
            selected = idx;
            g_slot.set_value(amounts[idx], reduced);
        }
    }

    let slot_el = g_slot.render(ui);

    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.int_val = selected;
    }

    let header = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .justify_between()
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(7.0)
                .child(kui_ui::div(ui).size(7.0).flex_none().rounded_full().bg(p.success))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Revenue", "营业收入"))
                        .text_size(13.5)
                        .font_medium()
                        .text_color(p.secondary)
                        .whitespace_nowrap()
                )
        )
        .child(
            kui_ui::div(ui)
                .px_pad(8.0)
                .py_pad(2.0)
                .flex_none()
                .rounded_full()
                .bg(p.success.opacity(0.12))
                .child(
                    kui_ui::text_el(ui, deltas[selected])
                        .text_size(12.0)
                        .font_medium()
                        .text_color(p.success)
                        .whitespace_nowrap()
                )
        );

    var tray = kui_ui::div(ui)
        .w_full()
        .p(3.0)
        .rounded(radius)
        .bg(p.tray)
        .flex_row()
        .items_center()
        .gap(2.0);

    for idx in 0..4 {
        let is_sel = idx == selected;
        var btn = kui_ui::div(ui)
            .id_u64(kui_ui::eid_index(period_base, idx))
            .role(kgpui::Role.Button)
            .aria_label(period_names[idx])
            .tab_index(0)
            .selected(is_sel)
            .flex_1()
            .min_w(0.0)
            .h(30.0)
            .rounded(max(4.0, radius - 2.0))
            .flex_row()
            .items_center()
            .justify_center()
            .cursor_pointer()
            .focus_ring(p.focus);
        if is_sel {
            btn = btn.bg(p.panel).shadow_sm();
        } else {
            btn = btn.bg(kgpui::transparent_black()).hover_bg(p.hover);
        }
        btn = btn.child(
            kui_ui::text_el(ui, period_names[idx])
                .text_size(12.5)
                .font_weight(if is_sel { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                .text_color(if is_sel { p.ink } else { p.secondary })
                .whitespace_nowrap()
        );
        tray = tray.child(btn);
    }

    let card = kui_ui::div(ui)
        .w_full()
        .max_w(460.0)
        .p(22.0)
        .rounded(radius)
        .border_1()
        .border_color(p.line)
        .bg(p.panel)
        .flex_col()
        .gap(16.0)
        .child(header)
        .child(slot_el)
        .child(tray);

    kui_ui::div(ui)
        .w_full()
        .h_full()
        .p(20.0)
        .bg(p.stage)
        .flex_col()
        .items_center()
        .justify_center()
        .child(card)
}
