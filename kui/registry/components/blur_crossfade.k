// BlurCrossfade — Soft-blurring content crossfade whose container glides smoothly to the next size.
// Source-to-source pure-K port of KUI registry/src/components/blur_crossfade.rs
// and apps/story/src/extra_story/affect_pro.rs.

namespace kui_blur_crossfade;

import std;
import math;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.text;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import components.pro_chrome;

enum BlurMorph {
    Height,
    Both,
    None,
}

enum PublishState {
    Idle,
    Publishing,
    Published,
}

enum NoteTone {
    Emerald,
    Blue,
    Amber,
}

struct ReleaseNote {
    key: const u8[:],
    tag_en: const u8[:],
    tag_zh: const u8[:],
    body_en: const u8[:],
    body_zh: const u8[:],
    tone: NoteTone,
}

// Evaluate cubic-bezier(0.22, 1.0, 0.36, 1.0) on t in 0.0..=1.0.
fn bx_ease_out(t_in: f32) -> f32 {
    let t = kui_ui::clamp01(t_in);
    if t <= 0.0 || t >= 1.0 { return t; }
    var u = t;
    for _ in 0..6 {
        let inv = 1.0 - u;
        let x = 3.0 * inv * inv * u * 0.22 + 3.0 * inv * u * u * 0.36 + u * u * u;
        let dx = 3.0 * inv * inv * 0.22 + 6.0 * inv * u * (0.36 - 0.22) + 3.0 * u * u * (1.0 - 0.36);
        if abs(dx) < 0.00001 { break; }
        u = kui_ui::clamp01(u - (x - t) / dx);
    }
    let inv = 1.0 - u;
    3.0 * inv * inv * u + 3.0 * inv * u * u + u * u * u
}

// Evaluate CSS ease-in (cubic-bezier(0.42, 0.0, 1.0, 1.0)) on t in 0.0..=1.0.
fn bx_ease_in(t_in: f32) -> f32 {
    let t = kui_ui::clamp01(t_in);
    if t <= 0.0 || t >= 1.0 { return t; }
    var u = t;
    for _ in 0..6 {
        let inv = 1.0 - u;
        let x = 3.0 * inv * inv * u * 0.42 + 3.0 * inv * u * u + u * u * u;
        let dx = 3.0 * inv * inv * 0.42 + 6.0 * inv * u * (1.0 - 0.42);
        if abs(dx) < 0.00001 { break; }
        u = kui_ui::clamp01(u - (x - t) / dx);
    }
    u * u * (3.0 - 2.0 * u)
}

fn release_note(idx: i64) -> ReleaseNote {
    let k = ((idx % 3) + 3) % 3;
    if k == 0 {
        return ReleaseNote {
            key: "note-shipped",
            tag_en: "Shipped",
            tag_zh: "已上线",
            body_en: "Dark mode is live for everyone.",
            body_zh: "深色模式现已向所有用户开放。",
            tone: NoteTone.Emerald,
        };
    }
    if k == 1 {
        return ReleaseNote {
            key: "note-improved",
            tag_en: "Improved",
            tag_zh: "体验优化",
            body_en: "Search now indexes comments, code blocks, and archived threads in under 40 ms with instant keyboard navigation.",
            body_zh: "全局搜索现可在 40 毫秒内索引评论、代码块与归档讨论串，并支持纯键盘瞬时跳转。",
            tone: NoteTone.Blue,
        };
    }
    ReleaseNote {
        key: "note-fixed",
        tag_en: "Fixed",
        tag_zh: "问题修复",
        body_en: "Popover menus stay anchored when resizing split panels or zooming the canvas.",
        body_zh: "调整分栏宽度或缩放画布时，浮层菜单始终保持精准锚定。",
        tone: NoteTone.Amber,
    }
}

fn note_tone_colors(tone: NoteTone, dark: bool) -> kgpui::Hsla, kgpui::Hsla {
    if tone == NoteTone.Emerald {
        if dark { return kgpui::hsla(160.0 / 360.0, 0.84, 0.39, 0.14), kui_ui::rgb(0x34d399); }
        return kgpui::hsla(160.0 / 360.0, 0.84, 0.39, 0.12), kui_ui::rgb(0x0f9f6e);
    }
    if tone == NoteTone.Blue {
        if dark { return kgpui::hsla(217.0 / 360.0, 0.91, 0.60, 0.15), kui_ui::rgb(0x60a5fa); }
        return kgpui::hsla(217.0 / 360.0, 0.91, 0.60, 0.12), kui_ui::rgb(0x2563eb);
    }
    if dark { return kgpui::hsla(38.0 / 360.0, 0.92, 0.50, 0.15), kui_ui::rgb(0xfbbf24); }
    return kgpui::hsla(38.0 / 360.0, 0.92, 0.50, 0.13), kui_ui::rgb(0xb45309);
}

fn render_note_content(ui: kui_ui::Ui&, note: ReleaseNote, dark: bool, body_fg: kgpui::Hsla) -> kui_ui::El {
    let tag_bg, tag_fg = note_tone_colors(note.tone, dark);
    let tag_txt = kui::tr(ui, note.tag_en, note.tag_zh);
    let body_txt = kui::tr(ui, note.body_en, note.body_zh);
    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_start()
        .gap(6.0)
        .child(
            kui_ui::div(ui)
                .px_pad(9.0)
                .py_pad(2.5)
                .flex_none()
                .rounded_full()
                .bg(tag_bg)
                .child(
                    kui_ui::text_el(ui, tag_txt)
                        .text_size(11.0)
                        .line_height(17.0)
                        .font_semibold()
                        .text_color(tag_fg)
                        .whitespace_nowrap()
                )
        )
        .child(
            kui_ui::text_el(ui, body_txt)
                .w_full()
                .text_size(13.0)
                .line_height(19.5)
                .text_color(body_fg)
        )
}

fn render_blurred_note(
    ui: kui_ui::Ui&,
    note: ReleaseNote,
    dark: bool,
    body_fg: kgpui::Hsla,
    opacity_in: f32,
    blur_radius: f32,
    scale_delta: f32,
    drift_x: f32,
) -> kui_ui::El {
    let op = kui_ui::clamp01(opacity_in);
    if op <= 0.004 { return kui_ui::div(ui); }
    if blur_radius <= 0.25 && abs(scale_delta) < 0.001 && abs(drift_x) < 0.15 {
        return kui_ui::div(ui)
            .w_full()
            .opacity(op)
            .child(render_note_content(ui, note, dark, body_fg));
    }
    let r = blur_radius * 0.36;
    let radial_push = scale_delta * 75.0;
    let sx = drift_x;
    let sy = -scale_delta * 45.0;
    let dxs: f32[5] = [sx, sx - r - radial_push * 0.4, sx + r + radial_push * 0.4, sx - r * 0.85 - radial_push * 0.3, sx + r * 0.85 + radial_push * 0.3];
    let dys: f32[5] = [sy, -r * 0.72 + sy, -r * 0.72 + sy, r * 0.72 + sy, r * 0.72 + sy];
    let ws: f32[5] = [0.34, 0.165, 0.165, 0.165, 0.165];

    var stack = kui_ui::div(ui).w_full().relative();
    for idx in 0..5 {
        let tap_a = kui_ui::clamp01(op * ws[idx] * 1.18);
        if tap_a <= 0.003 { continue; }
        if idx == 0 {
            stack = stack.child(
                kui_ui::div(ui)
                    .relative()
                    .left(dxs[idx])
                    .top(dys[idx])
                    .w_full()
                    .opacity(tap_a)
                    .child(render_note_content(ui, note, dark, body_fg))
            );
        } else {
            stack = stack.child(
                kui_ui::div(ui)
                    .absolute()
                    .left(dxs[idx])
                    .right(-dxs[idx])
                    .top(dys[idx])
                    .opacity(tap_a)
                    .child(render_note_content(ui, note, dark, body_fg))
            );
        }
    }
    stack
}

fn estimate_note_height(ui: const kui_ui::Ui&, note: ReleaseNote) -> f32 {
    let body_txt = kui::tr(ui, note.body_en, note.body_zh);
    let tb = kui_ui::measure_text_wrapped(body_txt, 298.0, 13.0, 19.5, kui_ui::FontFamily.Sans, kui_ui::FontWeight.Regular, false);
    22.0 + 6.0 + tb.height
}

struct BlurCrossfadeShowcase {
    id_str: const u8[:] = "blur-crossfade",
    step: i64 = 0,
    prev_step: i64 = 0,
    last_dir: f32 = 1.0,
    publish_state: PublishState = PublishState.Idle,
    prev_pub_state: PublishState = PublishState.Idle,
    publish_at_secs: f64 = -10.0,
    pub_swap_clock: kui_ui::PhaseClock = kui_ui::PhaseClock {},
    note_clock: kui_ui::PhaseClock = kui_ui::PhaseClock {},
    note_swapping: bool = false,
    h_slide: kui_ui::Slide = kui_ui::Slide {},
    drift_slide: kui_ui::Slide = kui_ui::Slide {},
    pub_w_slide: kui_ui::Slide = kui_ui::Slide {},
    dots: kui_ui::Slide[3] = [kui_ui::Slide {}, kui_ui::Slide {}, kui_ui::Slide {}],
    pill_left: kui_ui::Slide = kui_ui::Slide {},
    pill_right: kui_ui::Slide = kui_ui::Slide {},
    sized: bool = false,
}

fn new(id: const u8[:] = "blur-crossfade") -> BlurCrossfadeShowcase {
    BlurCrossfadeShowcase {
        id_str: id,
        step: 0,
        prev_step: 0,
        last_dir: 1.0,
        publish_state: PublishState.Idle,
        prev_pub_state: PublishState.Idle,
        publish_at_secs: -10.0,
        pub_swap_clock: kui_ui::phase_clock_new(),
        note_clock: kui_ui::phase_clock_new(),
        note_swapping: false,
        h_slide: kui_ui::slide_new(0.0),
        drift_slide: kui_ui::slide_new(0.0),
        pub_w_slide: kui_ui::slide_new(0.0),
        dots: [kui_ui::slide_snappy(18.0), kui_ui::slide_snappy(6.0), kui_ui::slide_snappy(6.0)],
        pill_left: kui_ui::slide_snappy(0.0),
        pill_right: kui_ui::slide_snappy(18.0),
        sized: false,
    }
}

fn step_with_dir(st: BlurCrossfadeShowcase&, index: i64, dir: f32, ui: const kui_ui::Ui&, reduced: bool) {
    let clamped = ((index % 3) + 3) % 3;
    if st.step == clamped { return; }
    let prev = st.step;
    st.prev_step = prev;
    st.step = clamped;
    st.last_dir = dir;

    let target_h = estimate_note_height(ui, release_note(clamped));
    if reduced {
        st.h_slide.reset(target_h);
        st.drift_slide.reset(0.0);
        st.note_swapping = false;
    } else {
        st.h_slide.duration(target_h, 0.42, false);
        let cur_drift, _ = st.drift_slide.value(false);
        let impulse = kui_ui::clampf(cur_drift * 0.55 + dir * 11.0, -18.0, 18.0);
        st.drift_slide.reset(impulse);
        st.drift_slide.duration(0.0, 0.42, false);
        st.note_swapping = true;
        st.note_clock.restart(false);
    }

    for i in 0..3 {
        st.dots[i].duration(if i == clamped { 18.0 } else { 6.0 }, 0.24, reduced);
    }
    // Asymmetric 4-edge liquid pill stretch across [0..18], [11..29], [22..40]
    let target_left = (clamped as f32) * 11.0;
    let target_right = target_left + 18.0;
    if clamped > prev {
        st.pill_right.duration(target_right, 0.17, reduced);
        st.pill_left.duration(target_left, 0.28, reduced);
    } else {
        st.pill_left.duration(target_left, 0.17, reduced);
        st.pill_right.duration(target_right, 0.28, reduced);
    }
}

fn trigger_publish(st: BlurCrossfadeShowcase&, now: f64, reduced: bool) {
    if st.publish_state == PublishState.Publishing { return; }
    st.prev_pub_state = st.publish_state;
    if st.publish_state == PublishState.Published {
        st.publish_state = PublishState.Idle;
        st.pub_swap_clock.restart(reduced);
        return;
    }
    if reduced {
        st.publish_state = PublishState.Published;
        st.publish_at_secs = now;
        return;
    }
    st.publish_state = PublishState.Publishing;
    st.publish_at_secs = now;
    st.pub_swap_clock.restart(false);
}

fn pub_label_of(ui: const kui_ui::Ui&, ps: PublishState) -> const u8[:] {
    match ps {
        Idle => kui::tr(ui, "Publish", "发布"),
        Publishing => kui::tr(ui, "Publishing…", "发布中…"),
        Published => kui::tr(ui, "Published", "已发布"),
    }
}

fn render(st: BlurCrossfadeShowcase&, ui: kui_ui::Ui&) -> kui_ui::El {
    let theme = kui::theme_global();
    let dark = theme.mode == kui::ThemeMode.Dark;
    let reduced = kui::disabled_motion() || ui.reduced_motion;
    let now = kui_ui::now_secs();
    let base = kui_ui::eid_hash(st.id_str);
    let pub_btn_id = kui_ui::eid_child(base, "publish-btn");
    let next_btn_id = kui_ui::eid_child(base, "next-btn");

    // Advance timed Publish -> Publishing... (950ms) -> Published (2200ms) -> Idle
    if !reduced && st.publish_state == PublishState.Publishing && (now - st.publish_at_secs) >= 0.95 {
        st.prev_pub_state = PublishState.Publishing;
        st.publish_state = PublishState.Published;
        st.publish_at_secs = now;
        st.pub_swap_clock.restart(false);
    } else if !reduced && st.publish_state == PublishState.Published && (now - st.publish_at_secs) >= 2.20 {
        st.prev_pub_state = PublishState.Published;
        st.publish_state = PublishState.Idle;
        st.pub_swap_clock.restart(false);
    }

    // Input events
    if ui.was_clicked(pub_btn_id) { trigger_publish(st, now, reduced); }
    if ui.was_clicked(next_btn_id) { step_with_dir(st, (st.step + 1) % 3, 1.0, ui, reduced); }
    for i in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(kui_ui::eid_child(base, "dot"), i)) {
            let dir: f32 = if i >= st.step { 1.0 } else { -1.0 };
            step_with_dir(st, i, dir, ui, reduced);
        }
    }
    if ui.key_pressed_named("ArrowRight") || ui.key_pressed_named("right") || ui.key_pressed_named("j") {
        step_with_dir(st, (st.step + 1) % 3, 1.0, ui, reduced);
    } else if ui.key_pressed_named("ArrowLeft") || ui.key_pressed_named("left") || ui.key_pressed_named("k") {
        step_with_dir(st, (st.step + 2) % 3, -1.0, ui, reduced);
    } else if ui.key_pressed_named("Enter") || ui.key_pressed_named("enter") {
        trigger_publish(st, now, reduced);
    }

    let cur_note = release_note(st.step);
    let prev_note = release_note(st.prev_step);
    let nat_h = estimate_note_height(ui, cur_note);
    if !st.sized {
        st.h_slide.reset(nat_h);
        st.sized = true;
    }

    let dur_secs: f32 = 0.42;
    let out_secs: f32 = dur_secs * 0.80;
    var age: f32 = dur_secs;
    var anim = false;
    if st.note_swapping && !reduced {
        let tv, act = st.note_clock.time(dur_secs, false);
        age = tv;
        if act { anim = true; }
    }
    let anim_h, h_act = st.h_slide.value(reduced);
    let drift_x, d_act = st.drift_slide.value(reduced);
    if h_act || d_act { anim = true; }
    if st.note_swapping && age >= dur_secs && !h_act && !d_act {
        st.note_swapping = false;
    }

    let pub_label = pub_label_of(ui, st.publish_state);
    let target_pub_w = kui_ui::measure_text_width(pub_label, 12.5, kui_ui::FontFamily.Sans, kui_ui::FontWeight.Medium) + 24.0;
    if st.pub_w_slide.to <= 1.0 {
        st.pub_w_slide.reset(target_pub_w);
    } else if abs(st.pub_w_slide.to - target_pub_w) > 0.5 {
        st.pub_w_slide.duration(target_pub_w, 0.36, reduced);
    }
    let pub_w, pw_act = st.pub_w_slide.value(reduced);
    let pub_age, pub_act = st.pub_swap_clock.time(0.34, reduced);
    if pw_act || pub_act || st.publish_state != PublishState.Idle { anim = true; }

    var dot_ws: f32[3] = [18.0, 6.0, 6.0];
    for i in 0..3 {
        let dv, da = st.dots[i].value(reduced);
        dot_ws[i] = max(6.0, dv);
        if da { anim = true; }
    }
    let p_left, pl_act = st.pill_left.value(reduced);
    let p_right, pr_act = st.pill_right.value(reduced);
    if pl_act || pr_act { anim = true; }
    if anim { ui.request_animation_frame(); }

    let card_bg = if dark { kui_ui::rgb(0x232326) } else { kui_ui::rgb(0xffffff) };
    let card_border = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.08) };
    let title_fg = if dark { kui_ui::rgb(0xededed) } else { kui_ui::rgb(0x171717) };
    let sub_fg = kui_ui::rgb(0x8f8f8f);
    let panel_bg = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.04) } else { kui_ui::rgb(0xf7f7f8) };
    let body_fg = if dark { kui_ui::rgb(0xc8c8cc) } else { kui_ui::rgb(0x3b3b40) };
    let primary_bg = if dark { kui_ui::rgb(0xededef) } else { kui_ui::rgb(0x26252b) };
    let primary_hover = if dark { kui_ui::rgb(0xffffff) } else { kui_ui::rgb(0x171717) };
    let primary_fg = if dark { kui_ui::rgb(0x171717) } else { kui_ui::rgb(0xffffff) };
    let dot_active = if dark { kui_ui::rgb(0xededef) } else { kui_ui::rgb(0x171717) };
    let dot_idle = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.20) } else { kui_ui::rgb(0xe0e0e2) };

    let sub_label = if st.publish_state == PublishState.Published {
        kui::tr(ui, "3 changes · live", "3 项更新 · 已发布")
    } else {
        kui::tr(ui, "3 changes · draft", "3 项更新 · 草稿")
    };
    let pub_t = bx_ease_out(kui_ui::clamp01(pub_age / 0.34));

    let publish_btn = kui_ui::div(ui)
        .id_u64(pub_btn_id)
        .role(kgpui::Role.Button)
        .aria_label(pub_label)
        .tab_index(0)
        .flex_none()
        .w(max(64.0, pub_w))
        .h(30.0)
        .rounded(9.0)
        .bg(primary_bg)
        .hover_bg(primary_hover)
        .cursor_pointer()
        .focus_ring(theme.tokens.colors.focus_outline)
        .flex_row()
        .items_center()
        .justify_center()
        .overflow_hidden()
        .child(
            kui_ui::div(ui)
                .opacity(pub_t)
                .child(
                    kui_ui::text_el(ui, pub_label)
                        .text_size(12.5)
                        .line_height(18.0)
                        .font_medium()
                        .text_color(primary_fg)
                        .whitespace_nowrap()
                )
        );

    let header = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .flex_col()
                .gap(2.0)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Release 2.4", "版本 2.4"))
                        .text_size(14.0)
                        .line_height(19.0)
                        .font_semibold()
                        .text_color(title_fg)
                        .whitespace_nowrap()
                )
                .child(
                    kui_ui::div(ui)
                        .opacity(pub_t)
                        .child(
                            kui_ui::text_el(ui, sub_label)
                                .text_size(12.0)
                                .line_height(18.0)
                                .text_color(sub_fg)
                                .whitespace_nowrap()
                        )
                )
        )
        .child(publish_btn);

    // Note crossfade body
    let swapping = st.note_swapping && !reduced;
    let t_in = if swapping { bx_ease_out(kui_ui::clamp01(age / dur_secs)) } else { 1.0 };
    let t_out = if swapping { bx_ease_in(kui_ui::clamp01(age / out_secs)) } else { 1.0 };
    let in_blur: f32 = if swapping { (10.0 + abs(drift_x) * 0.22) * (1.0 - t_in) } else { 0.0 };
    let in_scale: f32 = if swapping { -0.02 * (1.0 - t_in) } else { 0.0 };
    let out_blur: f32 = (10.0 + abs(drift_x) * 0.22) * t_out;
    let out_scale: f32 = 0.02 * t_out;

    var note_box = kui_ui::div(ui).relative().w_full().flex_col();
    if swapping && anim_h > 10.0 {
        note_box = note_box.h(anim_h).overflow_hidden();
    }
    if swapping && t_out < 0.996 {
        note_box = note_box.child(
            kui_ui::div(ui)
                .absolute()
                .top(0.0)
                .left(0.0)
                .right(0.0)
                .child(render_blurred_note(ui, prev_note, dark, body_fg, 1.0 - t_out, out_blur, out_scale, -st.last_dir * 9.0 * t_out))
        );
    }
    note_box = note_box.child(
        render_blurred_note(ui, cur_note, dark, body_fg, t_in, in_blur, in_scale, if swapping { drift_x } else { 0.0 })
    );

    let panel = kui_ui::div(ui)
        .mt(15.0)
        .w_full()
        .rounded(12.0)
        .bg(panel_bg)
        .px_pad(14.0)
        .py_pad(12.0)
        .child(note_box);

    // Liquid stretching indicator dots + Next button
    var dots_hit = kui_ui::div(ui).relative().flex_row().items_center().gap(5.0);
    for idx in 0..3 {
        let is_act = idx == st.step;
        let did = kui_ui::eid_index(kui_ui::eid_child(base, "dot"), idx);
        dots_hit = dots_hit.child(
            kui_ui::div(ui)
                .id_u64(did)
                .role(kgpui::Role.Button)
                .aria_label(if idx == 0 { "Step 1" } else if idx == 1 { "Step 2" } else { "Step 3" })
                .tab_index(0)
                .w(dot_ws[idx])
                .h(14.0)
                .flex_none()
                .flex_row()
                .items_center()
                .cursor_pointer()
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .h(6.0)
                        .rounded_full()
                        .bg(if is_act { kgpui::transparent_black() } else { dot_idle })
                )
        );
    }

    let stretch_w = max(6.0, p_right - p_left);
    let dots_row = kui_ui::div(ui)
        .relative()
        .h(14.0)
        .flex_row()
        .items_center()
        .child(dots_hit)
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(p_left)
                .top(4.0)
                .w(stretch_w)
                .h(6.0)
                .rounded_full()
                .bg(dot_active)
        );

    let next_lbl = kui::tr(ui, "Next", "下一条");
    let pp = kui::pro_palette();
    let next_btn_el = kui_ui::div(ui)
        .id_u64(next_btn_id)
        .role(kgpui::Role.Button)
        .aria_label(next_lbl)
        .tab_index(0)
        .h(28.0)
        .px_pad(10.0)
        .flex_none()
        .rounded(7.0)
        .bg(pp.card)
        .hover_bg(pp.chip_hover)
        .border_1()
        .border_color(pp.line_strong)
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .focus_ring(pp.focus)
        .child(kui_ui::text_el(ui, next_lbl).text_size(12.5).font_medium().text_color(pp.ink).whitespace_nowrap());

    let footer = kui_ui::div(ui)
        .mt(12.0)
        .w_full()
        .h(30.0)
        .flex_row()
        .items_center()
        .justify_between()
        .child(dots_row)
        .child(next_btn_el);

    let card = kui_ui::div(ui)
        .w(360.0)
        .max_w(360.0)
        .rounded(16.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .shadow(kui_ui::box_shadow(
            kgpui::hsla(0.0, 0.0, 0.0, if dark { 0.42 } else { 0.08 }),
            kui_ui::point(0.0, if dark { 10.0 } else { 8.0 }),
            if dark { 28.0 } else { 24.0 },
            -12.0,
        ))
        .p(17.0)
        .flex_col()
        .child(header)
        .child(panel)
        .child(footer);

    kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .h_full()
        .p(24.0)
        .bg(if dark { kui_ui::rgb(0x0c0c0e) } else { kui_ui::rgb(0xf8f8fa) })
        .flex_row()
        .items_center()
        .justify_center()
        .child(card)
}

var g_bx: BlurCrossfadeShowcase = BlurCrossfadeShowcase {};
var g_bx_inited: bool = false;

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    if !g_bx_inited {
        g_bx = new("blur-crossfade");
        g_bx_inited = true;
    }
    g_bx.render(ui)
}
