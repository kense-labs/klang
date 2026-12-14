// TextReveal — Reveal a sentence as a short sequence of rising words.
// Source-to-source pure-K port of KUI registry/src/components/text_reveal.rs
// and apps/story/src/extra_story/media.rs.

namespace kui_text_reveal;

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

struct WordSpan {
    line_idx: i64 = 0,
    start_byte: i64 = 0,
    end_byte: i64 = 0,
    has_trailing_space: bool = false,
}

struct TextReveal {
    id_str: const u8[:] = "text-reveal",
    text: const u8[:] = "",
    delay: f32 = 0.0,
    clock: kui_ui::PhaseClock = kui_ui::PhaseClock {},
    heading_level: i32 = 2,
    in_view: bool = true,
    host_visible: bool = true,
    font_px: f32 = 26.0,
    line_px: f32 = 33.0,
    semibold: bool = true,
}

fn new(text: const u8[:], id: const u8[:] = "text-reveal") -> TextReveal {
    TextReveal {
        id_str: id,
        text: text,
        delay: 0.0,
        clock: kui_ui::phase_clock_new(),
        heading_level: 2,
        in_view: true,
        host_visible: true,
        font_px: 26.0,
        line_px: 33.0,
        semibold: true,
    }
}

fn with_delay(tr: TextReveal&, seconds: f32) {
    tr.delay = max(0.0, seconds);
}

fn with_heading_level(tr: TextReveal&, level: i32) {
    if level < 1 { tr.heading_level = 1; }
    else if level > 6 { tr.heading_level = 6; }
    else { tr.heading_level = level; }
}

fn set_text(tr: TextReveal&, text: const u8[:], reduced: bool) {
    tr.text = text;
    tr.clock.restart(reduced);
}

fn replay(tr: TextReveal&, reduced: bool) {
    tr.clock.restart(reduced);
}

fn split_lines_words(text: const u8[:]) -> WordSpan[..128], i64 {
    var spans: WordSpan[..128] = [];
    var line_idx: i64 = 0;
    var i: i64 = 0;
    while i < text.len {
        var line_end = i;
        while line_end < text.len && text[line_end] != '\n' {
            line_end += 1;
        }
        var p = i;
        var first_in_line = spans.len;
        while p < line_end {
            while p < line_end && text[p] == ' ' { p += 1; }
            if p >= line_end { break; }
            let w_start = p;
            while p < line_end && text[p] != ' ' { p += 1; }
            let w_end = p;
            if spans.len < 128 {
                if spans.len > first_in_line {
                    spans[spans.len - 1].has_trailing_space = true;
                }
                spans.push(WordSpan {
                    line_idx: line_idx,
                    start_byte: w_start,
                    end_byte: w_end,
                    has_trailing_space: false,
                });
            }
        }
        line_idx += 1;
        if line_end < text.len && text[line_end] == '\n' {
            i = line_end + 1;
        } else {
            break;
        }
    }
    if line_idx == 0 { line_idx = 1; }
    return spans, line_idx;
}

fn render(st: TextReveal&, ui: kui_ui::Ui&) -> kui_ui::El {
    let paint = kui::paint_get();
    let reduced = kui::disabled_motion() || ui.reduced_motion;
    let spans, line_count = split_lines_words(st.text);
    let count = spans.len;
    // Source: step = min(stagger.word 0.04, considered 0.48 / word count).
    let step = min(0.04, 0.48 / (max(1, count) as f32));
    let last: f32 = if count > 0 { (count - 1) as f32 } else { 0.0 };
    let last_line: f32 = if line_count > 0 { (line_count - 1) as f32 } else { 0.0 };
    let total: f32 = if reduced {
        0.16
    } else {
        st.delay + last * step + last_line * step + 0.76
    };

    var age: f32 = total;
    var animating = false;
    if st.host_visible && st.in_view {
        if reduced {
            let a = st.clock.age(false);
            if st.clock.start_secs >= 0.0 && a < 0.16 {
                age = a;
                animating = true;
            } else {
                age = 0.16;
            }
        } else {
            let t_val, active = st.clock.time(total, false);
            age = t_val;
            animating = active;
        }
    } else {
        age = min(total, st.clock.age(reduced));
    }
    if animating {
        ui.request_animation_frame();
    }

    let font_px = st.font_px;
    let line_px = st.line_px;
    let rise_px = 0.62 * font_px;
    let weight = if st.semibold { kui_ui::FontWeight.SemiBold } else { kui_ui::FontWeight.Medium };
    let zero_w = kui_ui::measure_text_width("0", font_px, kui_ui::FontFamily.Sans, weight);
    let column = max(220.0, zero_w * 24.0);
    let space_w = kui_ui::measure_text_width(" ", font_px, kui_ui::FontFamily.Sans, weight);

    var result = kui_ui::div(ui)
        .id(st.id_str)
        .role(if st.heading_level > 0 { kgpui::Role.Heading } else { kgpui::Role.Paragraph })
        .aria_label(st.text)
        .flex_col()
        .w_full()
        .max_w(column)
        .gap(2.0);

    var global_idx: i64 = 0;
    for li in 0..line_count {
        var row = kui_ui::div(ui).flex_row().flex_wrap().items_end();
        for si in 0..spans.len {
            let sp = spans[si];
            if sp.line_idx != li { continue; }
            let start = st.delay + (global_idx as f32) * step + (li as f32) * step;
            global_idx += 1;

            var rise: f32 = 1.0;
            var fade: f32 = 1.0;
            if reduced {
                rise = 1.0;
                fade = kui_ui::standard_ease(kui_ui::clamp01(age / 0.16));
            } else {
                let local = age - start;
                rise = kui_ui::ease(kui_ui::clamp01(local / 0.76));
                fade = kui_ui::standard_ease(kui_ui::clamp01(local / 0.44));
            }

            let word_slice = st.text[sp.start_byte..sp.end_byte];
            let pad_top = 0.08 * font_px;
            let pad_bottom = 0.14 * font_px;
            let txt = kui_ui::text_el(ui, word_slice)
                .text_size(font_px)
                .line_height(line_px)
                .font_weight(weight)
                .text_color(paint.ink)
                .whitespace_nowrap();
            let word_box = kui_ui::div(ui)
                .overflow_hidden()
                .pt(pad_top)
                .pb(pad_bottom)
                .mt(-pad_top)
                .mb(-pad_bottom)
                .child(
                    kui_ui::div(ui)
                        .relative()
                        .top(rise_px * (1.0 - rise))
                        .opacity(fade)
                        .child(txt)
                );
            row = row.child(word_box);
            if sp.has_trailing_space {
                row = row.child(kui_ui::div(ui).w(space_w).h(1.0).flex_none());
            }
        }
        result = result.child(row);
    }
    result
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let radius = kui::surface_radius();
    let reduced = kui::disabled_motion() || ui.reduced_motion;
    let sid = kui_ui::eid_hash("demo:text-reveal");
    let replay_id = kui_ui::eid_hash("reveal-replay");

    let copy = kui::tr(
        ui,
        "Small details make\nevery interaction\nfeel considered.",
        "微小的细节，\n让每一次交互\n都显得深思熟虑。",
    );
    let caption = kui::tr(
        ui,
        "Each word rises out of its line and sharpens as it lands.",
        "每个词从行间升起，落定之时渐趋清晰。",
    );
    let replay_lbl = kui::tr(ui, "Replay", "重新播放");

    var st = new(copy, "text-reveal");
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            st.clock = r.clock;
        }
    }
    if ui.was_clicked(replay_id) {
        st.replay(reduced);
    }

    let reveal_el = st.render(ui);

    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.clock = st.clock;
    }

    let replay_btn = kui::face(ui, "reveal-replay", replay_lbl, 32.0, radius, kui::Tone.Surface)
        .px_pad(12.0)
        .border_1()
        .border_color(p.line)
        .hover_bg(p.hover)
        .child(
            kui_ui::text_el(ui, replay_lbl)
                .text_size(12.5)
                .font_medium()
                .text_color(p.ink)
                .whitespace_nowrap()
        );

    let card = kui_ui::div(ui)
        .w_full()
        .max_w(480.0)
        .p(28.0)
        .rounded(radius)
        .border_1()
        .border_color(p.line)
        .bg(p.panel)
        .flex_col()
        .items_start()
        .gap(16.0)
        .child(reveal_el)
        .child(
            kui_ui::text_el(ui, caption)
                .text_size(14.0)
                .line_height(21.0)
                .text_color(p.secondary)
        )
        .child(replay_btn);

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
