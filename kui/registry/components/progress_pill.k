// ProgressPill — Slim floating agent progress pill with twinkling 3x3 pixel mark, step shimmer, and drifting under-glow.
// Source-to-source pure-K translation of upstream `registry/src/components/progress_pill.rs`.

namespace kui_progress_pill;

import std;
import math;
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

// ── Upstream Step Evaluation & Pixel Mark Helpers ────────────────────────────

struct PillSnapshot {
    step_index: i64,
    done: bool,
    ratio: f32,
}

fn default_step_label(ui: kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "Read 24 sources", "阅读 24 份来源资料"); }
    if idx == 1 { return kui::tr(ui, "Pull the numbers", "提取核心指标数据"); }
    kui::tr(ui, "Draft the report", "撰写分析报告初稿")
}

fn evaluate_pill_snapshot(
    step_count: i64,
    initial_step: i64,
    hold_ms: i64,
    playing: bool,
    reduced_motion: bool,
    elapsed_ms: f64,
) -> PillSnapshot {
    let n = if step_count < 1 { 1 } else { step_count };
    let clamped_init = if initial_step >= n { n - 1 } else { initial_step };
    let ticks_tbl: f32[4] = [4.0, 11.0, 9.0, 6.0];

    if !playing || reduced_motion || hold_ms <= 0 {
        let tick_cap = ticks_tbl[clamped_init % 4] + 2.0;
        let sub = max(0.0, min(0.92, 1.0 / tick_cap));
        let ratio = min(0.97, ((clamped_init as f32) + sub) / (n as f32));
        return PillSnapshot { step_index: clamped_init, done: false, ratio: ratio };
    }

    let step_dur: f64 = if hold_ms < 400 { 400.0 } else { hold_ms as f64 };
    let done_dur: f64 = step_dur * 0.8;
    let total_cycle: f64 = step_dur * (n as f64) + done_dur;
    let raw = elapsed_ms + (clamped_init as f64) * step_dur;
    let shifted = raw - floor(raw / total_cycle) * total_cycle;
    let active_span = step_dur * (n as f64);

    if shifted >= active_span {
        return PillSnapshot { step_index: n - 1, done: true, ratio: 1.0 };
    }
    var idx = floor(shifted / step_dur) as i64;
    if idx >= n { idx = n - 1; }
    let within_ms = max(0.0, shifted - (idx as f64) * step_dur);
    let ticks = 1.0 + (floor(within_ms / 250.0) as f32);
    let cap = ticks_tbl[idx % 4] + 2.0;
    let sub = min(1.0, ticks / cap);
    let ratio = min(0.97, ((idx as f32) + sub) / (n as f32));
    PillSnapshot { step_index: idx, done: false, ratio: ratio }
}

fn slide_get(s: kui_ui::Slide&, ui: kui_ui::Ui&) -> f32 {
    let v, act = s.value(ui.reduced_motion);
    if act { ui.request_animation_frame(); }
    v
}

fn push_i64_str(buf: u8[..48]&, v: i64) {
    var n = v;
    if n < 0 { buf.push('-'); n = -n; }
    if n == 0 { buf.push('0'); return; }
    var rev: u8[..16] = [];
    while n > 0 {
        rev.push((48 + (n % 10)) as u8);
        n = n / 10;
    }
    var i = rev.len - 1;
    while i >= 0 { buf.push(rev[i]); i -= 1; }
}

// 3x3 mirrored twinkling pixel agent mark matching upstream `render_circular_pixel_mark`
fn render_circular_pixel_mark(
    ui: kui_ui::Ui&,
    mark_color: kgpui::Hsla,
    tile_bg: kgpui::Hsla,
    working: bool,
    reduced: bool,
    elapsed_ms: f32,
) -> kui_ui::El {
    // Symmetric 3x3 pattern for seed "analyst"
    let cells: bool[9] = [true, false, true, false, true, false, true, true, true];
    let wave_ms: f32[9] = [0.0, 140.0, 280.0, 140.0, 280.0, 420.0, 280.0, 420.0, 560.0];
    let sq: f32 = 3.75;
    let gap: f32 = 1.9;
    let tau_f = TAU as f32;

    var grid = kui_ui::div(ui).flex_col().gap(gap);
    for r in 0..3 {
        var row_el = kui_ui::div(ui).flex_row().items_center().gap(gap);
        for c in 0..3 {
            let i = r * 3 + c;
            let on = cells[i];
            var alpha: f32 = if on { 1.0 } else { 0.0 };
            if working && !reduced {
                let phase = ((elapsed_ms + wave_ms[i]) / 1200.0) * tau_f;
                let wave = 0.60 + 0.40 * cos(phase);
                alpha = if on { wave } else { 0.16 * wave };
            }
            row_el = row_el.child(
                kui_ui::div(ui)
                    .size(sq)
                    .rounded(0.95)
                    .bg(mark_color.with_alpha(mark_color.a * alpha))
            );
        }
        grid = grid.child(row_el);
    }

    kui_ui::div(ui)
        .size(48.0)
        .flex_none()
        .rounded_full()
        .bg(tile_bg)
        .flex_row()
        .items_center()
        .justify_center()
        .child(grid)
}

// Paint the `68px` capsule card whose right `135px` tail smoothly fades to transparency.
fn render_fading_capsule(
    ui: kui_ui::Ui&,
    w: f32,
    h: f32,
    card_bg: kgpui::Hsla,
    border_col: kgpui::Hsla,
    shadow_col: kgpui::Hsla,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let r = h * 0.5;
    let fade_w = min(135.0, w * 0.35);
    let solid_w = max(r + 8.0, w - fade_w);

    // Shadow under solid left capsule
    pb.reset();
    pb.add_rounded_rect(2.0, 5.0, solid_w, h - 2.0, r, r);
    pb.fill_into(dl, shadow_col);

    // Solid left capsule body
    pb.reset();
    pb.add_rounded_rect(0.0, 0.0, solid_w + 1.0, h, r, r);
    pb.fill_into(dl, card_bg);

    // Crisp left + top + bottom border along solid portion
    pb.reset();
    pb.move_to(kui_ui::point(solid_w, 0.5));
    pb.line_to(kui_ui::point(r, 0.5));
    pb.add_arc(r, r, r - 0.5, -(PI as f32) * 0.5, -(PI as f32) * 1.5, 16);
    pb.line_to(kui_ui::point(solid_w, h - 0.5));
    pb.stroke_into(dl, 1.0, border_col);

    // Smooth 24-slice horizontal fade-out tail on the right
    let slices: i64 = 24;
    let slice_w = fade_w / (slices as f32);
    for i in 0..slices {
        let u = (i + 0.5) / (slices as f32);
        let fade = (1.0 - u) * (1.0 - u);
        if fade <= 0.004 { continue; }
        let sx = solid_w + i * slice_w;
        let sw = slice_w + 0.45;
        pb.reset();
        pb.add_rect(sx, 5.0, sw, h - 2.0);
        pb.fill_into(dl, shadow_col.with_alpha(shadow_col.a * fade));

        pb.reset();
        pb.add_rect(sx, 0.0, sw, h);
        pb.fill_into(dl, card_bg.with_alpha(card_bg.a * fade));

        pb.reset();
        pb.move_to(kui_ui::point(sx, 0.5));
        pb.line_to(kui_ui::point(sx + sw, 0.5));
        pb.stroke_into(dl, 1.0, border_col.with_alpha(border_col.a * fade));

        pb.reset();
        pb.move_to(kui_ui::point(sx, h - 0.5));
        pb.line_to(kui_ui::point(sx + sw, h - 0.5));
        pb.stroke_into(dl, 1.0, border_col.with_alpha(border_col.a * fade));
    }

    kui_ui::canvas_el(ui, w, h, dl.vertices).absolute().left(0.0).top(0.0)
}

// ── State ────────────────────────────────────────────────────────────────────

struct ProgressPill {
    id_str: const u8[:],
    playing: bool = true,
    user_paused: bool = false,
    paused_elapsed_ms: f64 = 0.0,
    hovered: bool = false,
    hover_slide: kui_ui::Slide = kui_ui::slide_new(0.0),
    press_slide: kui_ui::Slide = kui_ui::slide_snappy(0.0),
    bar_slide: kui_ui::Slide = kui_ui::slide_new(0.36),
    step: i64 = 1,
    hold_ms: i64 = 2600,
    started_at: f64 = 0.0,
    step_entered_at: f64 = 0.0,
    last_step: i64 = 1,
    last_done: bool = false,
    inited: bool = false,
}

var g_progress_pill: ProgressPill = ProgressPill { id_str: "progress-pill" };

fn ensure_init(st: ProgressPill&, now: f64) {
    if !st.inited {
        st.started_at = now;
        st.step_entered_at = now;
        st.bar_slide = kui_ui::slide_new(0.36);
        st.inited = true;
    }
}

fn toggle_or_replay(st: ProgressPill&, is_done: bool, now: f64) {
    if is_done {
        st.step = 0;
        st.paused_elapsed_ms = 0.0;
        st.started_at = now;
        st.step_entered_at = now;
        st.playing = true;
        st.user_paused = false;
    } else if st.playing {
        st.paused_elapsed_ms += (now - st.started_at) * 1000.0;
        st.playing = false;
        st.user_paused = true;
    } else {
        st.started_at = now;
        st.playing = true;
        st.user_paused = false;
    }
}

fn render(st: ProgressPill&, ui: kui_ui::Ui&) -> kui_ui::El {
    let dark = ui.dark_mode;
    let reduced = ui.reduced_motion;
    let now = kui_ui::now_secs();
    ensure_init(st, now);

    let base = kui_ui::eid_hash(st.id_str);
    let card_id = kui_ui::eid_child(base, "pill-card");

    let live_delta_ms: f64 = if st.playing { (now - st.started_at) * 1000.0 } else { 0.0 };
    let elapsed_ms = st.paused_elapsed_ms + live_delta_ms;
    let elapsed_secs = elapsed_ms / 1000.0;

    let step_count: i64 = 3;
    let eval_playing = st.playing || st.user_paused;
    let snap = evaluate_pill_snapshot(step_count, st.step, st.hold_ms, eval_playing, reduced, elapsed_ms);

    if st.last_step != snap.step_index || st.last_done != snap.done {
        st.last_step = snap.step_index;
        st.last_done = snap.done;
        st.step_entered_at = now;
    }

    // Interactions: hover expands detail badge + thickens bar, click pauses/resumes/replays, keys advance/toggle
    st.hovered = ui.is_hovered(card_id);
    st.press_slide.duration(if ui.is_pressed(card_id) { 1.0 } else { 0.0 }, 0.10, reduced);
    if ui.was_clicked(card_id) {
        toggle_or_replay(st, snap.done, now);
    }
    for ev in ui.events {
        match ev.kind {
            KeyDown => {
                let k = ui.event_key_name(ev);
                if k == "Space" || k == " " || k == "Enter" {
                    toggle_or_replay(st, snap.done, now);
                } else if k == "ArrowRight" || k == "n" {
                    st.step = (st.step + 1) % step_count;
                    st.paused_elapsed_ms = 0.0;
                    st.started_at = now;
                    st.step_entered_at = now;
                }
            },
            _ => {},
        }
    }

    st.hover_slide.duration(if st.hovered { 1.0 } else { 0.0 }, if st.hovered { 0.22 } else { 0.26 }, reduced);
    st.bar_slide.duration(snap.ratio, if reduced { 0.001 } else { 0.48 }, reduced);
    let hov_t = max(0.0, min(1.0, slide_get(st.hover_slide, ui)));
    let down_t = max(0.0, min(1.0, slide_get(st.press_slide, ui)));
    let sprung_ratio = max(0.0, min(1.0, slide_get(st.bar_slide, ui)));

    let live_motion = st.playing && !reduced;
    if live_motion { ui.request_animation_frame(); }

    let title_str = kui::tr(ui, "Q3 revenue report", "Q3 营收分析报告");
    let agent_name = kui::tr(ui, "Analyst", "分析师");
    let step_label = if snap.done {
        kui::tr(ui, "Report ready", "报告已就绪")
    } else {
        default_step_label(ui, snap.step_index)
    };

    let pct_int = (sprung_ratio * 100.0 + 0.5) as i64;
    var pct_buf: u8[..48] = [];
    push_i64_str(pct_buf, pct_int);
    pct_buf.push('%');

    let shown_step = min(step_count, snap.step_index + 1);
    let state_badge = if snap.done {
        kui::tr(ui, "Replay", "重播")
    } else if !st.playing {
        kui::tr(ui, "Paused", "已暂停")
    } else {
        kui::tr(ui, "Live", "运行中")
    };
    var detail_buf: u8[..48] = [];
    push_i64_str(detail_buf, shown_step);
    detail_buf.push('/');
    push_i64_str(detail_buf, step_count);
    detail_buf.append(" · ");
    detail_buf.append(state_badge);

    var agent_prefix: u8[..48] = [];
    agent_prefix.append(agent_name);
    agent_prefix.append(" ·");

    // Color tokens matching upstream
    let card_bg = if dark { kui_ui::rgb(0x161618) } else { kgpui::white() };
    let border_col = if dark { kgpui::white().with_alpha(0.10) } else { kgpui::black().with_alpha(0.08) };
    let shadow_col = if dark { kgpui::black().with_alpha(0.42) } else { kgpui::black().with_alpha(0.055) };
    let ink_col = if dark { kgpui::white().with_alpha(0.88) } else { kgpui::black().with_alpha(0.84) };
    let pct_col = if dark { kgpui::white().with_alpha(0.64) } else { kgpui::black().with_alpha(0.62) };
    let muted_col = if dark { kgpui::white().with_alpha(0.40) } else { kgpui::black().with_alpha(0.40) };
    let tile_bg = if dark { kgpui::white().with_alpha(0.05) } else { kgpui::black().with_alpha(0.035) };
    let mark_col = if dark { kgpui::hsla(218.0 / 360.0, 1.0, 0.65, 0.85) } else { kgpui::hsla(215.0 / 360.0, 1.0, 0.44, 0.78) };
    let track_col = if dark { kgpui::white().with_alpha(0.08) } else { kgpui::black().with_alpha(0.06) };
    let fill_col = if dark { kgpui::white().with_alpha(0.82) } else { kgpui::black().with_alpha(0.78) };
    let sheen_on_fill = if dark { kgpui::black().with_alpha(0.42) } else { kgpui::white().with_alpha(0.72) };
    let glint_on_track = if dark { kgpui::white().with_alpha(0.16) } else { kgpui::black().with_alpha(0.12) };

    // Step entrance animation (`420ms` upward micro-glide + fade)
    let step_age = (now - st.step_entered_at) as f32;
    let enter_t: f32 = if reduced || elapsed_secs < 0.08 {
        1.0
    } else {
        kui::pro_ease(max(0.0, min(1.0, step_age / 0.42)))
    };
    let step_dy = 5.0 * (1.0 - enter_t);

    // Subtle shimmer tint pulsing across active step text
    let shimmer_k: f32 = if live_motion && !snap.done {
        0.5 + 0.5 * sin(((elapsed_secs as f32) / 1.8) * (TAU as f32))
    } else {
        0.0
    };
    let step_text_col = kui::pro_mix_color(pct_col, ink_col, shimmer_k * 0.55);

    // 4px -> 5.5px progress bar with synchronized 1.8s traveling sheen
    let content_w = 210.0 + 38.0 * hov_t;
    let bar_h = 4.0 + 1.5 * hov_t;
    var bar_dl = kui_ui::DrawList { .. };
    var bar_pb = kui_ui::PathBuilder { .. };
    let br = bar_h * 0.5;
    bar_pb.add_rounded_rect(0.0, 0.0, content_w, bar_h, br, br);
    bar_pb.fill_into(bar_dl, track_col);

    let fill_w = max(0.0, min(content_w, content_w * sprung_ratio));
    if fill_w > 1.0 {
        bar_pb.reset();
        bar_pb.add_rounded_rect(0.0, 0.0, fill_w, bar_h, br, br);
        bar_pb.fill_into(bar_dl, fill_col);
    }

    if live_motion && !snap.done {
        let sp = (elapsed_secs as f32) / 1.8 - floor((elapsed_secs as f32) / 1.8);
        let sheen_w: f32 = 72.0;
        let center_x = -sheen_w * 0.5 + sp * (content_w + sheen_w);
        let segs: i64 = 12;
        let seg_w = sheen_w / (segs as f32);
        for k in 0..segs {
            let u = (k + 0.5) / (segs as f32);
            let bell = sin(u * (PI as f32));
            let b2 = bell * bell;
            let sx0 = max(0.0, center_x - sheen_w * 0.5 + k * seg_w);
            let sx1 = min(content_w, sx0 + seg_w + 0.3);
            if sx1 <= sx0 + 0.2 { continue; }
            let mid = (sx0 + sx1) * 0.5;
            let scol = if mid <= fill_w {
                sheen_on_fill.with_alpha(sheen_on_fill.a * b2)
            } else {
                glint_on_track.with_alpha(glint_on_track.a * b2)
            };
            bar_pb.reset();
            bar_pb.add_rect(sx0, 0.0, sx1 - sx0, bar_h);
            bar_pb.fill_into(bar_dl, scol);
        }
    }

    // Header right readout (+ hover-expanded detail chip)
    var readout_row = kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0 * hov_t);
    if hov_t > 0.04 {
        readout_row = readout_row.child(
            kui_ui::div(ui)
                .h(16.0)
                .px_pad(5.5 * hov_t)
                .rounded_full()
                .bg(tile_bg)
                .opacity(hov_t)
                .flex_row()
                .items_center()
                .child(kui_ui::text_el(ui, detail_buf[..]).text_size(10.0).text_color(muted_col).whitespace_nowrap())
        );
    }
    readout_row = readout_row.child(
        kui_ui::text_el(ui, pct_buf[..]).text_size(11.5).text_color(pct_col).whitespace_nowrap()
    );

    let card_lift_y = -1.8 * hov_t * (1.0 - down_t) + 1.5 * down_t;
    let pill_card = kui_ui::div(ui)
        .id_u64(card_id)
        .role(kgpui::Role.Button)
        .aria_label(title_str)
        .relative()
        .top(card_lift_y)
        .w(452.0)
        .h(68.0)
        .pl(10.0 + 1.2 * down_t)
        .pr(20.0)
        .flex_row()
        .items_center()
        .gap(12.0)
        .cursor_pointer()
        .child(render_fading_capsule(ui, 452.0, 68.0, card_bg, border_col, shadow_col))
        .child(render_circular_pixel_mark(ui, mark_col, tile_bg, !snap.done && st.playing, reduced, elapsed_ms as f32))
        .child(
            kui_ui::div(ui)
                .relative()
                .w(content_w)
                .flex_none()
                .flex_col()
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(8.0)
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w(0.0)
                                .overflow_hidden()
                                .child(kui_ui::text_el(ui, title_str).text_size(13.0).text_color(ink_col).whitespace_nowrap().truncate())
                        )
                        .child(readout_row)
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .h(17.0)
                        .overflow_hidden()
                        .flex_row()
                        .items_center()
                        .gap(4.0)
                        .child(kui_ui::text_el(ui, agent_prefix[..]).text_size(11.5).text_color(muted_col).whitespace_nowrap())
                        .child(
                            kui_ui::div(ui)
                                .relative()
                                .top(step_dy)
                                .opacity(enter_t)
                                .child(kui_ui::text_el(ui, step_label).text_size(11.5).text_color(step_text_col).whitespace_nowrap())
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .mt(7.0)
                        .w_full()
                        .h(bar_h)
                        .child(kui_ui::canvas_el(ui, content_w, bar_h, bar_dl.vertices))
                )
        );

    // Drifting blue-purple-pink atmospheric glow beneath the capsule
    let drift_x: f32 = if live_motion {
        6.0 - 6.0 * cos(((elapsed_secs as f32) / 9.0) * (PI as f32))
    } else {
        0.0
    };
    let g_op = min(0.88, (if dark { 0.48 } else { 0.62 }) + 0.14 * hov_t);
    let c_blue = if dark { kui_ui::rgb(0x4fb0fe) } else { kui_ui::rgb(0x0190fe) };
    let c_purple = if dark { kui_ui::rgb(0xb98af0) } else { kui_ui::rgb(0xa651f0) };
    let c_pink = if dark { kui_ui::rgb(0xf06db5) } else { kui_ui::rgb(0xee3e9e) };

    let stack = kui_ui::div(ui)
        .relative()
        .w(452.0)
        .pt(20.0)
        .pb(48.0)
        .child(kui_ui::radial_glow_el(ui, 160.0, 68.0, c_blue.with_alpha(g_op * 0.68)).absolute().left(16.0 + drift_x).top(56.0))
        .child(kui_ui::radial_glow_el(ui, 170.0, 68.0, c_purple.with_alpha(g_op * 0.64)).absolute().left(104.0 + drift_x).top(54.0))
        .child(kui_ui::radial_glow_el(ui, 155.0, 64.0, c_pink.with_alpha(g_op * 0.60)).absolute().left(198.0 + drift_x).top(52.0))
        .child(pill_card);

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(title_str)
        .w_full()
        .min_h(168.0)
        .flex_row()
        .items_center()
        .justify_center()
        .overflow_hidden()
        .child(stack)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let dark = ui.dark_mode;
    let stage_bg = if dark { kui_ui::rgb(0x0c0c0e) } else { kui_ui::rgb(0xf8f8fa) };
    let border_c = if dark { kgpui::white().with_alpha(0.08) } else { kgpui::black().with_alpha(0.06) };

    kui_ui::div(ui)
        .w_full()
        .h_full()
        .rounded(16.0)
        .bg(stage_bg)
        .border_1()
        .border_color(border_c)
        .flex_col()
        .items_center()
        .justify_center()
        .p(16.0)
        .child(render(g_progress_pill, ui))
}
