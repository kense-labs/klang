// TextMorph — Morph a short label with stable glyphs and a measured spring width.
// Source-to-source pure-K port of KUI registry/src/components/text_morph.rs
// and apps/story/src/extra_story/media.rs.

namespace kui_text_morph;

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

struct GlyphMotion {
    cp: u32 = 0,
    bytes: u8[..8] = [],
    occurrence: i64 = 0,
    position: kui_ui::Slide = kui_ui::Slide {},
    opacity: kui_ui::Slide = kui_ui::Slide {},
    top: kui_ui::Slide = kui_ui::Slide {},
    present: bool = false,
}

struct TextMorph {
    id_str: const u8[:] = "text-morph",
    current: u8[..128] = [],
    measured_text: u8[..128] = [],
    has_measured: bool = false,
    measured_width: f32 = 0.0,
    width: kui_ui::Slide = kui_ui::Slide {},
    glyphs: GlyphMotion[..96] = [],
    in_view: bool = true,
    host_visible: bool = true,
    font_px: f32 = 20.0,
}

// New letters wait 0.05s, then 0.032s per letter, and the stagger stops after eight.
fn enter_delay(order: i64) -> f32 {
    0.05 + (min(order, 8) as f32) * 0.032
}

fn new(text: const u8[:], id: const u8[:] = "text-morph") -> TextMorph {
    var m = TextMorph {
        id_str: id,
        width: kui_ui::slide_new(0.0),
        ..
    };
    let n = min(text.len, 128);
    if n > 0 {
        m.current.append(text[0..n]);
        m.measured_text.append(text[0..n]);
    }
    m
}

fn buf_eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len {
        if a[i] != b[i] { return false; }
    }
    true
}

fn set_text(st: TextMorph&, text: const u8[:]) {
    if buf_eq(st.current, text) { return; }
    st.current.resize(0);
    let n = min(text.len, 128);
    if n > 0 { st.current.append(text[0..n]); }
}

fn render(st: TextMorph&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let reduced = kui::disabled_motion() || ui.reduced_motion;
    let font_px = st.font_px;
    let weight = kui_ui::FontWeight.Medium;

    // Shape current string into codepoint positions.
    var cps: u32[..64] = [];
    var byte_starts: i64[..64] = [];
    var byte_ends: i64[..64] = [];
    var xs: f32[..64] = [];
    var cur_x: f32 = 0.0;
    var pos: i64 = 0;
    while pos < st.current.len && cps.len < 64 {
        let cp, nxt = kui_ui::utf8_next(st.current, pos);
        cps.push(cp);
        byte_starts.push(pos);
        byte_ends.push(nxt);
        xs.push(cur_x);
        cur_x += kui_ui::char_advance_ratio(cp, kui_ui::FontFamily.Sans, weight) * font_px;
        pos = nxt;
    }
    let target = cur_x;

    let changed = !buf_eq(st.measured_text, st.current);
    let first = !st.has_measured;
    let font_changed = !changed && st.has_measured && abs(st.measured_width - target) > 0.5;

    if first || font_changed {
        st.width.reset(target);
    } else if changed {
        st.width.duration(target, 0.42, reduced);
    }

    if first || changed || font_changed {
        var old_used: bool[..96] = [];
        for _ in 0..st.glyphs.len { old_used.push(false); }

        var next: GlyphMotion[..96] = [];
        var entering: i64 = 0;

        for idx in 0..cps.len {
            let cp = cps[idx];
            var occ: i64 = 0;
            for prev_i in 0..idx {
                if cps[prev_i] == cp { occ += 1; }
            }
            let target_x = xs[idx];

            var found_old: i64 = -1;
            for oi in 0..st.glyphs.len {
                if !old_used[oi] && st.glyphs[oi].cp == cp && st.glyphs[oi].occurrence == occ {
                    found_old = oi;
                    break;
                }
            }

            if found_old >= 0 {
                old_used[found_old] = true;
                var g = st.glyphs[found_old];
                g.present = true;
                if font_changed {
                    g.position.reset(target_x);
                } else {
                    g.position.duration(target_x, 0.42, reduced);
                }
                g.opacity.duration(1.0, 0.24, reduced);
                g.top.duration(0.0, 0.28, reduced);
                if next.len < 96 { next.push(g); }
            } else {
                let order = entering;
                entering += 1;
                var op = kui_ui::slide_new(if first { 1.0 } else { 0.0 });
                var tp = kui_ui::slide_new(if first { 0.0 } else { 0.14 * font_px });
                if !first {
                    let delay = enter_delay(order);
                    op.delayed(1.0, 0.28, delay, reduced);
                    tp.delayed(0.0, 0.28, delay, reduced);
                }
                var b: u8[..8] = [];
                let bs = byte_starts[idx];
                let be = byte_ends[idx];
                let blen = min(8, be - bs);
                if blen > 0 { b.append(st.current[bs..(bs + blen)]); }
                if next.len < 96 {
                    next.push(GlyphMotion {
                        cp: cp,
                        bytes: b,
                        occurrence: occ,
                        position: kui_ui::slide_new(target_x),
                        opacity: op,
                        top: tp,
                        present: true,
                    });
                }
            }
        }

        for oi in 0..st.glyphs.len {
            if !old_used[oi] {
                var g = st.glyphs[oi];
                g.present = false;
                g.opacity.duration(0.0, 0.18, reduced);
                g.top.duration(-2.0, 0.18, reduced);
                if next.len < 96 { next.push(g); }
            }
        }
        st.glyphs = next;
    }

    st.has_measured = true;
    st.measured_width = target;
    st.measured_text.resize(0);
    if st.current.len > 0 { st.measured_text.append(st.current); }

    let visible = st.host_visible && st.in_view;
    let w_val, w_act = st.width.value(reduced);
    var any_anim = visible && w_act;
    let width = max(0.0, w_val);
    let line_h = font_px * 1.4;

    var row = kui_ui::div(ui)
        .id(st.id_str)
        .role(kgpui::Role.Label)
        .aria_label(st.current)
        .relative()
        .w(width)
        .h(line_h);

    var kept: GlyphMotion[..96] = [];
    for gi in 0..st.glyphs.len {
        var g = st.glyphs[gi];
        let x, x_act = g.position.value(reduced);
        let op_raw, op_act = g.opacity.value(reduced);
        let top_y, t_act = g.top.value(reduced);
        let op = kui_ui::clamp01(op_raw);
        if visible && (x_act || op_act || t_act) { any_anim = true; }
        if op > 0.001 {
            row = row.child(
                kui_ui::div(ui)
                    .absolute()
                    .left(x)
                    .top(top_y)
                    .opacity(op)
                    .child(
                        kui_ui::text_el(ui, g.bytes)
                            .text_size(font_px)
                            .line_height(line_h)
                            .font_medium()
                            .text_color(p.ink)
                            .whitespace_nowrap()
                    )
            );
        }
        if g.present || op > 0.001 {
            if kept.len < 96 { kept.push(g); }
        }
    }
    st.glyphs = kept;

    if any_anim {
        ui.request_animation_frame();
    }
    row
}

var g_demo_morph: TextMorph = TextMorph {};
var g_demo_inited: bool = false;
var g_demo_zh: bool = false;

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let radius = kui::surface_radius();
    let sid = kui_ui::eid_hash("demo:text-morph");
    let btn_id = kui_ui::eid_hash("change-text-motion");
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;

    var step: i64 = 0;
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            step = r.int_val;
        }
    }

    if ui.was_clicked(btn_id) {
        step += 1;
    }

    let phrase = if (step % 2) == 1 {
        kui::tr(ui, "Make it useful", "让细节发光")
    } else {
        kui::tr(ui, "Make it simple", "让想法发生")
    };

    if !g_demo_inited || g_demo_zh != zh {
        g_demo_morph = new(phrase, "text-morph");
        g_demo_inited = true;
        g_demo_zh = zh;
    } else {
        g_demo_morph.set_text(phrase);
    }

    let morph_el = g_demo_morph.render(ui);

    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.int_val = step;
    }

    let lbl = kui::tr(ui, "Change text", "切换文字");
    let action_btn = kui::face(ui, "change-text-motion", lbl, 36.0, radius, kui::Tone.Surface)
        .px_pad(12.0)
        .border_1()
        .border_color(p.line)
        .hover_bg(p.hover)
        .child(
            kui_ui::text_el(ui, lbl)
                .text_size(13.0)
                .font_medium()
                .text_color(p.ink)
                .whitespace_nowrap()
        );

    kui_ui::div(ui)
        .w_full()
        .h_full()
        .p(20.0)
        .bg(p.stage)
        .flex_col()
        .gap(32.0)
        .items_center()
        .justify_center()
        .child(morph_el)
        .child(action_btn)
}
