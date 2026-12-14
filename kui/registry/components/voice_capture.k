// VoiceCapture — Dictation panel with a quiet waveform well, ticking timer, shortcut caps, and under-glow.
// Source-to-source pure-K translation of upstream `registry/src/components/voice_capture.rs`.

namespace kui_voice_capture;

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
import foundation.theme;
import primitives.pro_icons;
import components.pro_chrome;

let ICON_OPTION_SVG: const u8[:] = "<svg viewBox=\"0 0 24 24\" xmlns=\"http://www.w3.org/2000/svg\" fill=\"none\"><path d=\"M4 7h4.5l5 10H20M14.5 7H20\" stroke=\"currentColor\" stroke-width=\"2\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/></svg>";
let ICON_RETURN_SVG: const u8[:] = "<svg viewBox=\"0 0 24 24\" xmlns=\"http://www.w3.org/2000/svg\" fill=\"none\"><path d=\"M18 6v4.5a2.5 2.5 0 0 1-2.5 2.5H6m3.5-3.5L6 13l3.5 3.5\" stroke=\"currentColor\" stroke-width=\"2\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/></svg>";

// Default 68-bar speech rhythm profile (`<= 3` represents quiet breath pauses).
let DEFAULT_VOICE_PROFILE: u8[68] = [
    3, 6, 2, 10, 5, 13, 2, 2, 2, 5, 8, 11, 6, 16, 10, 5, 2, 2, 3, 2, 8, 14, 19, 13, 8, 18, 11, 5,
    2, 2, 2, 6, 10, 6, 13, 8, 3, 2, 2, 2, 2, 5, 11, 16, 21, 14, 10, 6, 11, 8, 3, 2, 2, 5, 8, 5, 2,
    2, 6, 13, 10, 16, 11, 6, 3, 2, 2, 2,
];

enum VoicePhase {
    Recording,
    Paused,
    Transcribing,
    Done,
}

// ── Upstream Speech Rhythm & Timer Math ──────────────────────────────────────

fn format_voice_timer(seconds_in: i64) -> u8[..16] {
    let seconds = max(0, seconds_in);
    let mins = seconds / 60;
    let secs = seconds % 60;
    var out: u8[..16] = [];
    if mins >= 10 {
        out.push(('0' + ((mins / 10) % 10)) as u8);
    }
    out.push(('0' + (mins % 10)) as u8);
    out.push(':');
    out.push(('0' + (secs / 10)) as u8);
    out.push(('0' + (secs % 10)) as u8);
    out
}

fn bar_harmonic(elapsed_ms: f32, idx: i64) -> f32 {
    let period = (640 + ((idx * 53) % 5) * 110) as f32;
    let shifted = elapsed_ms + (idx as f32) * 70.0;
    let n = (shifted - floor(shifted / period) * period) / period;
    let tau = TAU as f32;
    let raw = 0.66 + 0.36 * sin(tau * n) + 0.12 * sin(2.0 * tau * n + 1.0);
    max(0.30, min(1.10, raw))
}

fn bar_height_px(weight: u8, idx: i64, moving: bool, elapsed_ms: f32, loudness: f32) -> f32 {
    let min_dot: f32 = 2.0;
    if weight <= 3 { return min_dot; }
    let wave = if moving { bar_harmonic(elapsed_ms, idx) } else { bar_harmonic(0.0, idx) };
    let gain = max(0.0, min(2.0, loudness));
    if gain <= 0.02 { return min_dot; }
    let raw = (weight as f32) * 1.6 * wave * gain;
    let rounded = max(min_dot, round(raw));
    let ri = rounded as i64;
    let parity_adj = if ((ri - 2) % 2) != 0 { rounded + 1.0 } else { rounded };
    max(min_dot, min(62.0, parity_adj))
}

// ── Upstream Vector Panel & Waveform Well ────────────────────────────────────

fn add_left_rounded_rect(pb: kui_ui::PathBuilder&, x: f32, y: f32, w: f32, h: f32, r_in: f32) {
    let r = min(r_in, min(w * 0.5, h * 0.5));
    let k = 0.5522848 * r;
    pb.move_to(kui_ui::point(x + w, y));
    pb.line_to(kui_ui::point(x + r, y));
    pb.cubic_to(
        kui_ui::point(x + r - k, y),
        kui_ui::point(x, y + r - k),
        kui_ui::point(x, y + r),
    );
    pb.line_to(kui_ui::point(x, y + h - r));
    pb.cubic_to(
        kui_ui::point(x, y + h - r + k),
        kui_ui::point(x + r - k, y + h),
        kui_ui::point(x + r, y + h),
    );
    pb.line_to(kui_ui::point(x + w, y + h));
    pb.close();
}

fn render_fading_panel_canvas(
    ui: kui_ui::Ui&,
    bw: f32,
    bh: f32,
    panel_bg: kgpui::Hsla,
    border_col: kgpui::Hsla,
    shadow_col: kgpui::Hsla,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let r = min(20.0, bh * 0.5);
    let fade_w = min(132.0, bw * 0.34);
    let solid_w = max(r + 12.0, bw - fade_w);

    // Soft elevation shadow under solid portion
    pb.reset();
    add_left_rounded_rect(pb, 2.0, 6.0, solid_w, max(1.0, bh - 2.0), r);
    pb.fill_into(dl, shadow_col);

    // Solid left panel body
    pb.reset();
    add_left_rounded_rect(pb, 0.0, 0.0, solid_w, bh, r);
    pb.fill_into(dl, panel_bg);

    // Top, left, bottom 1px border on solid portion
    let k = 0.5522848 * r;
    pb.reset();
    pb.move_to(kui_ui::point(solid_w, 0.5));
    pb.line_to(kui_ui::point(r, 0.5));
    pb.cubic_to(
        kui_ui::point(r - k, 0.5),
        kui_ui::point(0.5, r - k),
        kui_ui::point(0.5, r),
    );
    pb.line_to(kui_ui::point(0.5, bh - r));
    pb.cubic_to(
        kui_ui::point(0.5, bh - r + k),
        kui_ui::point(r - k, bh - 0.5),
        kui_ui::point(r, bh - 0.5),
    );
    pb.line_to(kui_ui::point(solid_w, bh - 0.5));
    pb.stroke_into(dl, 1.0, border_col, false);

    // Right horizontal quadratic fade-out tail (28 slices)
    let slices: i64 = 28;
    let slice_w = fade_w / (slices as f32);
    for i in 0..slices {
        let u = ((i as f32) + 0.5) / (slices as f32);
        let fade = (1.0 - u) * (1.0 - u);
        if fade <= 0.004 { continue; }
        let sx = solid_w + (i as f32) * slice_w;
        let sw = slice_w + 0.4;

        pb.reset();
        pb.add_rect(sx, 6.0, sw, max(1.0, bh - 2.0));
        pb.fill_into(dl, shadow_col.opacity(shadow_col.a * fade));

        pb.reset();
        pb.add_rect(sx, 0.0, sw, bh);
        pb.fill_into(dl, panel_bg.opacity(panel_bg.a * fade));

        // Top & bottom fading border strokes
        pb.reset();
        pb.add_rect(sx, 0.0, sw, 1.0);
        pb.fill_into(dl, border_col.opacity(border_col.a * fade));

        pb.reset();
        pb.add_rect(sx, bh - 1.0, sw, 1.0);
        pb.fill_into(dl, border_col.opacity(border_col.a * fade));
    }

    kui_ui::canvas_el(ui, bw, bh, dl.vertices)
}

fn render_well_canvas(
    ui: kui_ui::Ui&,
    bw: f32,
    bh: f32,
    well_bg: kgpui::Hsla,
    bar_tint: kgpui::Hsla,
    moving: bool,
    active_ms: f32,
    loudness: f32,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let r = min(14.0, bh * 0.5);
    let fade_w = min(126.0, bw * 0.34);
    let solid_w = max(r + 8.0, bw - fade_w);

    // Quiet well solid left region
    pb.reset();
    add_left_rounded_rect(pb, 0.0, 0.0, solid_w, bh, r);
    pb.fill_into(dl, well_bg);

    // Quadratic right-edge fade tail (20 slices)
    let slices: i64 = 20;
    let slice_w = fade_w / (slices as f32);
    for i in 0..slices {
        let u = ((i as f32) + 0.5) / (slices as f32);
        let fade = (1.0 - u) * (1.0 - u);
        if fade <= 0.005 { continue; }
        let sx = solid_w + (i as f32) * slice_w;
        pb.reset();
        pb.add_rect(sx, 0.0, slice_w + 0.4, bh);
        pb.fill_into(dl, well_bg.opacity(well_bg.a * fade));
    }

    // 68 vertical waveform bars (`2px` wide, `5px` pitch starting at `20px`)
    let bar_w: f32 = 2.0;
    let pitch: f32 = 5.0;
    let start_x: f32 = 20.0;
    for idx in 0..68 {
        let bx = start_x + (idx as f32) * pitch;
        if bx + bar_w > bw - 6.0 { break; }
        let right_fade = if bx <= solid_w {
            1.0
        } else {
            let u = kui_ui::clamp01((bx - solid_w) / fade_w);
            (1.0 - u) * (1.0 - u)
        };
        if right_fade <= 0.02 { continue; }
        let h = min(bh - 12.0, bar_height_px(DEFAULT_VOICE_PROFILE[idx], idx, moving, active_ms, loudness));
        let by = round((bh - h) * 0.5);
        pb.reset();
        pb.add_rounded_rect(bx, by, bar_w, h, 1.0, 1.0);
        pb.fill_into(dl, bar_tint.opacity(bar_tint.a * right_fade));
    }

    kui_ui::canvas_el(ui, bw, bh, dl.vertices)
}

fn render_kbd_cap(ui: kui_ui::Ui&, label: const u8[:], is_opt: bool, bg: kgpui::Hsla, fg: kgpui::Hsla) -> kui_ui::El {
    var cap = kui_ui::div(ui)
        .min_w(16.0)
        .h(16.0)
        .px_pad(4.5)
        .rounded(4.0)
        .bg(bg)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center();
    if is_opt {
        cap = cap.child(kui_ui::svg_el(ui, ICON_OPTION_SVG, 10.5, 24.0, fg));
    } else {
        cap = cap.child(
            kui_ui::text_el(ui, label)
                .text_size(10.5)
                .line_height(12.0)
                .font_medium()
                .text_color(fg)
                .whitespace_nowrap()
        );
    }
    cap
}

// ── VoiceCapture State & Component ───────────────────────────────────────────

fn slide_get(s: kui_ui::Slide&, ui: kui_ui::Ui&) -> f32 {
    let v, act = s.value(ui.reduced_motion);
    if act { ui.request_animation_frame(); }
    v
}

struct VoiceCapture {
    id: u64,
    playing: bool = true,
    paused: bool = false,
    start_seconds: i64 = 14,
    loudness: f32 = 1.0,
    confirmed_at: f64 = -10.0,
    boost_at: f64 = -10.0,
    amp_slide: kui_ui::Slide = kui_ui::slide_new(1.0),
    boost_slide: kui_ui::Slide = kui_ui::slide_snappy(0.0),
    state_slide: kui_ui::Slide = kui_ui::slide_snappy(0.0),
    started_at: f64 = 0.0,
    accumulated_ms: f64 = 0.0,
    segment_started_at: f64 = 0.0,
}

var vc_state: VoiceCapture = VoiceCapture { id: 0, .. };
var vc_init: bool = false;

fn toggle_pause(st: VoiceCapture&, now: f64) {
    if st.paused {
        st.paused = false;
        st.confirmed_at = -10.0;
        st.segment_started_at = now;
    } else {
        st.accumulated_ms += max(0.0, (now - st.segment_started_at) * 1000.0);
        st.paused = true;
    }
}

fn confirm_voice(st: VoiceCapture&, now: f64) {
    if !st.paused {
        st.accumulated_ms += max(0.0, (now - st.segment_started_at) * 1000.0);
        st.segment_started_at = now;
    }
    st.paused = false;
    st.confirmed_at = now;
}

fn cancel_voice(st: VoiceCapture&, now: f64) {
    st.paused = true;
    st.confirmed_at = -10.0;
    st.accumulated_ms = 0.0;
    st.segment_started_at = now;
}

fn pulse_waveform(st: VoiceCapture&, now: f64, reduced: bool) {
    if reduced { return; }
    st.boost_at = now;
    st.boost_slide.duration(1.0, 0.07, false);
}

fn render_voice_capture(st: VoiceCapture&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let dark = p.dark;
    let reduced = ui.reduced_motion;
    let now = kui_ui::now_secs();
    let total_elapsed_s = max(0.0, (now - st.started_at) as f32);

    let well_id = kui_ui::eid_child(st.id, "well-pulse");
    let rec_id = kui_ui::eid_child(st.id, "rec-toggle");
    let done_id = kui_ui::eid_child(st.id, "done-btn");
    let cancel_id = kui_ui::eid_child(st.id, "cancel-btn");

    // 1. Handle interactions (clicks + keyboard shortcuts)
    if ui.was_clicked(rec_id) {
        toggle_pause(st, now);
        ui.request_animation_frame();
    } else if ui.was_clicked(done_id) {
        confirm_voice(st, now);
        ui.request_animation_frame();
    } else if ui.was_clicked(cancel_id) {
        cancel_voice(st, now);
        ui.request_animation_frame();
    } else if ui.was_clicked(well_id) {
        pulse_waveform(st, now, reduced);
        ui.request_animation_frame();
    }

    if ui.key_pressed_named("Escape") || ui.key_pressed_named("escape") {
        cancel_voice(st, now);
        ui.request_animation_frame();
    } else if ui.key_pressed_named("Enter") || ui.key_pressed_named("enter") {
        confirm_voice(st, now);
        ui.request_animation_frame();
    } else if ui.key_pressed_named(" ") || ui.key_pressed_named("space") {
        toggle_pause(st, now);
        ui.request_animation_frame();
    } else if ui.key_pressed_named("ArrowUp") || ui.key_pressed_named("up") || ui.key_pressed_named("b") || ui.key_pressed_named("B") {
        pulse_waveform(st, now, reduced);
        ui.request_animation_frame();
    }

    // Decay waveform click-boost cleanly after 70ms peak
    if st.boost_at >= 0.0 {
        let boost_age = (now - st.boost_at) as f32;
        if boost_age >= 0.07 {
            st.boost_slide.duration(0.0, 0.42, reduced);
            st.boost_at = -10.0;
        } else {
            ui.request_animation_frame();
        }
    }

    // 2. Smoothly sequence `Recording` / `Paused` / `Transcribing` (`0..0.38s`) / `Done` (`0.38..1.55s`)
    var voice_phase = if st.paused { VoicePhase.Paused } else { VoicePhase.Recording };
    if st.confirmed_at >= 0.0 {
        let age = max(0.0, (now - st.confirmed_at) as f32);
        if reduced {
            if age < 1.0 { voice_phase = VoicePhase.Done; } else { st.confirmed_at = -10.0; }
        } else if age < 0.38 {
            voice_phase = VoicePhase.Transcribing;
        } else if age < 1.55 {
            voice_phase = VoicePhase.Done;
        } else {
            st.confirmed_at = -10.0;
        }
    }

    let is_rec_or_trans = match voice_phase {
        Recording => true,
        Transcribing => true,
        Paused => false,
        Done => false,
    };
    let moving = st.playing && !reduced && is_rec_or_trans;
    if moving || st.confirmed_at >= 0.0 {
        ui.request_animation_frame();
    }

    let target_amp: f32 = match voice_phase {
        Recording => st.loudness,
        Paused => 0.22,
        Transcribing => 0.44,
        Done => 0.10,
    };
    let target_state_val: f32 = match voice_phase {
        Recording => 0.0,
        Paused => 0.33,
        Transcribing => 0.66,
        Done => 1.0,
    };
    st.amp_slide.duration(target_amp, 0.24, reduced);
    st.state_slide.duration(target_state_val, 0.24, reduced);
    let sprung_amp = slide_get(st.amp_slide, ui);
    let boost_t = kui_ui::clamp01(slide_get(st.boost_slide, ui));
    let state_t = kui_ui::clamp01(slide_get(st.state_slide, ui));
    let eff_loudness = max(0.0, min(2.0, sprung_amp + 0.68 * boost_t));

    var active_ms: f32 = 0.0;
    if st.playing && !reduced {
        if st.paused {
            active_ms = st.accumulated_ms as f32;
        } else {
            active_ms = (st.accumulated_ms + max(0.0, (now - st.segment_started_at) * 1000.0)) as f32;
        }
    }
    let shown_secs = st.start_seconds + floor(active_ms / 1000.0) as i64;
    let timer_buf = format_voice_timer(shown_secs);

    // 3. Exact upstream palette
    let panel_bg = if dark { kui_ui::rgb(0x161618) } else { kui_ui::rgb(0xffffff) };
    let border_col = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.10) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.08) };
    let shadow_col = if dark { kgpui::hsla(0.0, 0.0, 0.0, 0.44) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.055) };
    let well_bg = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.035) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.03) };
    let bar_col = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.80) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.72) };
    let ink_col = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.86) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.82) };
    let muted_col = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.40) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.40) };
    let key_bg = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.06) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.045) };
    let sep_col = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.10) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.08) };
    let rec_red = kui_ui::rgb(0xe5484d);
    let purple_c = kui_ui::rgb(0x8b5cf6);

    let bar_tint = match voice_phase {
        Transcribing => kui::pro_mix_color(bar_col, purple_c, 0.48),
        Done => kui::pro_mix_color(bar_col, p.green, 0.55),
        Recording => kui::pro_mix_color(bar_col, kui_ui::rgb(0xa855f7), boost_t * 0.28),
        Paused => kui::pro_mix_color(bar_col, kui_ui::rgb(0xa855f7), boost_t * 0.28),
    };

    // 4. Breathing / morphing indicator
    let rec_hovered = ui.is_hovered(rec_id);
    var dot_alpha: f32 = 1.0;
    match voice_phase {
        Paused => { dot_alpha = 0.88; },
        Transcribing => {
            dot_alpha = 0.65 + 0.35 * cos((total_elapsed_s / 0.55) * (TAU as f32));
        },
        Done => { dot_alpha = 1.0; },
        Recording => {
            if moving {
                dot_alpha = 0.675 + 0.325 * cos((total_elapsed_s / 1.6) * (TAU as f32));
            }
        },
    }
    let dot_color = match voice_phase {
        Paused => p.amber,
        Transcribing => purple_c,
        Done => p.green,
        Recording => rec_red,
    };

    var rec_indicator = kui_ui::div(ui);
    match voice_phase {
        Done => {
            rec_indicator = kui::pro_icon(ui, kui::ProIcon.Check, 12.0, p.green);
        },
        Paused => {
            rec_indicator = kui::pro_icon(ui, kui::ProIcon.Play, 10.0, dot_color);
        },
        Transcribing => {
            rec_indicator = kui_ui::div(ui).size(6.5).rounded_full().bg(dot_color.opacity(dot_alpha));
        },
        Recording => {
            if rec_hovered {
                rec_indicator = kui::pro_icon(ui, kui::ProIcon.Pause, 10.0, rec_red);
            } else {
                rec_indicator = kui_ui::div(ui).size(6.0).rounded_full().bg(dot_color.opacity(dot_alpha));
            }
        },
    }

    let rec_aria = if st.paused { kui::tr(ui, "Resume dictation", "继续听写") } else { kui::tr(ui, "Pause dictation", "暂停听写") };
    let rec_bg = if rec_hovered { p.hover } else { kgpui::transparent_black() };
    let rec_btn = kui_ui::div(ui)
        .id_u64(rec_id)
        .role(kgpui::Role.Button)
        .aria_label(rec_aria)
        .cursor_pointer()
        .flex_none()
        .min_w(46.0)
        .h(24.0)
        .px_pad(5.0)
        .rounded(6.0)
        .bg(rec_bg)
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(
            kui_ui::div(ui)
                .w(12.0)
                .flex_none()
                .flex_row()
                .items_center()
                .justify_center()
                .child(rec_indicator)
        )
        .child(
            kui_ui::text_el(ui, timer_buf)
                .text_size(12.0)
                .line_height(16.0)
                .font_medium()
                .font_mono()
                .text_color(ink_col)
                .whitespace_nowrap()
        );

    var done_label: const u8[:] = kui::tr(ui, "Done", "完成");
    var done_color = ink_col;
    match voice_phase {
        Transcribing => {
            done_label = kui::tr(ui, "Transcribing…", "转写中…");
            done_color = purple_c;
        },
        Done => {
            done_label = kui::tr(ui, "Saved", "已保存");
            done_color = p.green;
        },
        Recording => {},
        Paused => {},
    }

    let done_hov = ui.is_hovered(done_id);
    let done_btn = kui_ui::div(ui)
        .id_u64(done_id)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Done", "完成"))
        .cursor_pointer()
        .flex_none()
        .h(24.0)
        .px_pad(5.0)
        .rounded(6.0)
        .bg(if done_hov { p.hover } else { kgpui::transparent_black() })
        .flex_row()
        .items_center()
        .gap(4.0)
        .child(
            kui_ui::text_el(ui, done_label)
                .text_size(12.0)
                .line_height(16.0)
                .font_medium()
                .text_color(done_color)
                .whitespace_nowrap()
        )
        .child(
            kui_ui::div(ui)
                .ml(2.0)
                .flex_none()
                .child(render_kbd_cap(ui, "⌥", true, key_bg, muted_col))
        )
        .child(render_kbd_cap(ui, "Space", false, key_bg, muted_col));

    let cancel_hov = ui.is_hovered(cancel_id);
    let cancel_btn = kui_ui::div(ui)
        .id_u64(cancel_id)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Cancel", "取消"))
        .cursor_pointer()
        .flex_none()
        .h(24.0)
        .px_pad(5.0)
        .rounded(6.0)
        .bg(if cancel_hov { p.hover } else { kgpui::transparent_black() })
        .flex_row()
        .items_center()
        .gap(4.0)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Cancel", "取消"))
                .text_size(12.0)
                .line_height(16.0)
                .font_medium()
                .text_color(muted_col)
                .whitespace_nowrap()
        )
        .child(
            kui_ui::div(ui)
                .ml(2.0)
                .flex_none()
                .child(render_kbd_cap(ui, "Esc", false, key_bg, muted_col))
        );

    let footer = kui_ui::div(ui)
        .relative()
        .h(36.0)
        .px_pad(6.0)
        .flex_row()
        .items_center()
        .gap(10.0)
        .child(rec_btn)
        .child(kui_ui::div(ui).w(1.0).h(12.0).bg(sep_col).flex_none())
        .child(done_btn)
        .child(cancel_btn);

    let panel_w: f32 = 468.0;
    let panel_h: f32 = 126.0;
    let well_w: f32 = panel_w - 12.0;
    let well_h: f32 = 80.0;

    let well_interactive = kui_ui::div(ui)
        .id_u64(well_id)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Voice loudness waveform", "语音音量波形"))
        .cursor_pointer()
        .relative()
        .w(well_w)
        .h(well_h)
        .flex_none()
        .child(render_well_canvas(ui, well_w, well_h, well_bg, bar_tint, moving, active_ms, eff_loudness));

    let panel = kui_ui::div(ui)
        .relative()
        .w(panel_w)
        .h(panel_h)
        .pt(6.0)
        .pl(6.0)
        .pr(6.0)
        .pb(2.0)
        .flex_col()
        .gap(2.0)
        .child(
            kui_ui::div(ui)
                .absolute()
                .inset_0()
                .child(render_fading_panel_canvas(ui, panel_w, panel_h, panel_bg, border_col, shadow_col))
        )
        .child(well_interactive)
        .child(footer);

    // 5. Drifting blue-purple-pink radial under-glow
    let drift_x = if moving { 6.0 - 6.0 * cos((total_elapsed_s / 9.0) * (PI as f32)) } else { 0.0 };
    let base_glow: f32 = if dark { 0.50 } else { 0.68 };
    let glow_opacity = max(0.15, min(0.88, base_glow * (1.0 - 0.35 * state_t) + 0.18 * boost_t));
    let glow_blue = if dark { kui_ui::rgb(0x4fb0fe) } else { kui_ui::rgb(0x0190fe) };
    let glow_purple = if dark { kui_ui::rgb(0xb98af0) } else { kui_ui::rgb(0xa651f0) };
    let glow_pink = if dark { kui_ui::rgb(0xf06db5) } else { kui_ui::rgb(0xee3e9e) };

    let glow_layer = kui_ui::div(ui)
        .absolute()
        .left(8.0 + drift_x)
        .top(108.0)
        .w(376.0)
        .h(74.0)
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(0.0)
                .top(6.0)
                .child(kui_ui::radial_glow_el(ui, 180.0, 62.0, glow_blue.opacity(0.56 * glow_opacity)))
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(98.0)
                .top(4.0)
                .child(kui_ui::radial_glow_el(ui, 184.0, 62.0, glow_purple.opacity(0.52 * glow_opacity)))
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(198.0)
                .top(2.0)
                .child(kui_ui::radial_glow_el(ui, 174.0, 60.0, glow_pink.opacity(0.48 * glow_opacity)))
        );

    let stack = kui_ui::div(ui)
        .relative()
        .w(panel_w)
        .pt(20.0)
        .pb(56.0)
        .child(glow_layer)
        .child(panel);

    let stage_bg = if dark { kui_ui::rgb(0x0c0c0e) } else { kui_ui::rgb(0xf8f8fa) };
    kui_ui::div(ui)
        .id_u64(st.id)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Voice dictation panel", "语音听写面板"))
        .size_full()
        .bg(stage_bg)
        .flex_col()
        .items_center()
        .justify_center()
        .overflow_hidden()
        .child(stack)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    if !vc_init {
        let now = kui_ui::now_secs();
        vc_state = VoiceCapture {
            id: kui_ui::eid_hash("voice-capture"),
            started_at: now,
            segment_started_at: now,
            ..
        };
        vc_init = true;
    }
    render_voice_capture(vc_state, ui)
}
