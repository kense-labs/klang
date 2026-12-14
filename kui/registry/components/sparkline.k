// Sparkline — Compact smooth trend sparkline with summary value, delta badge, pointer inspection, and range selector.
// Source-to-source pure-K port of KUI registry/src/components/sparkline.rs & family_story/insights.rs.

namespace kui_sparkline;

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
import foundation.theme;
import foundation.init;
import primitives.control;
import primitives.family;
import primitives.presentation;
import primitives.plot;

struct Sparkline {
    id_str: const u8[:],
    title: const u8[:] = "",
    delta: f32 = 0.0,
    has_delta: bool = false,
    width: f32 = 340.0,
    height: f32 = 84.0,
}

fn new(id: const u8[:], title: const u8[:] = "") -> Sparkline {
    Sparkline { id_str: id, title: title, delta: 0.0, has_delta: false, width: 340.0, height: 84.0 }
}

fn with_delta(c: Sparkline, pct: f32) -> Sparkline {
    if is_finite(pct) {
        return Sparkline { delta: pct, has_delta: true, ..c };
    }
    c
}

fn format_grouped(v: f32) -> u8[>..] {
    var out: u8[>..] = [];
    let rounded: i64 = if is_finite(v) { round(v) as i64 } else { 0 };
    if rounded < 0 { out.push('-'); }
    let mag: i64 = if rounded < 0 { -rounded } else { rounded };
    let digits = str(mag);
    for i in 0..digits.len {
        if i > 0 && ((digits.len - i) % 3) == 0 {
            out.push(',');
        }
        out.push(digits[i]);
    }
    out
}

fn format_delta(pct: f32) -> u8[>..] {
    var out: u8[>..] = [];
    let d10 = round(abs(pct) * 10.0) as i64;
    if pct >= 0.0 { out.push('+'); } else { out.push('-'); }
    format(out, d10 / 10, ".", d10 % 10, "%");
    out
}

fn render_sparkline(
    c: Sparkline,
    ui: kui_ui::Ui&,
    samples: const kui::Sample[:],
    range_labels: const (const u8[:])[:],
    selected_range: i64,
) -> kui_ui::El, i64 {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let accent = kui::theme_global().tokens.colors.accent;
    let base = kui_ui::eid_hash(c.id_str);
    let canvas_id = kui_ui::eid_child(base, "canvas");

    var next_range = selected_range;
    for i in 0..range_labels.len {
        let rid = kui_ui::eid_index(kui_ui::eid_child(base, "rng"), i);
        if ui.was_clicked(rid) {
            next_range = i;
        }
    }

    var pinned_idx: i64 = -1;
    var hovered_idx: i64 = -1;
    {
        let sr .= ui.state_of(canvas_id);
        if !sr.initialized {
            sr.initialized = true;
            sr.int_val = -1;
            sr.primary_slide.reset(0.0);
            sr.secondary_slide.reset(0.0);
        }
        pinned_idx = sr.int_val;
    }

    let pad_l: f32 = 8.0;
    let pad_r: f32 = 8.0;
    let pad_t: f32 = 10.0;
    let pad_b: f32 = 8.0;
    let pw = max(20.0, c.width - pad_l - pad_r);
    let ph = max(20.0, c.height - pad_t - pad_b);

    if samples.len > 0 {
        let cb = ui.bounds_of(canvas_id);
        if cb.size.width > 10.0 && cb.size.height > 10.0 {
            let lx = ui.mouse_pos.x - cb.origin.x;
            let ly = ui.mouse_pos.y - cb.origin.y;
            let inside = lx >= 0.0 && lx <= cb.size.width && ly >= 0.0 && ly <= cb.size.height;
            if inside && (ui.is_hovered(canvas_id) || ui.was_clicked(canvas_id)) {
                let frac = kui_ui::clamp01((lx - pad_l) / pw);
                let hit = min(samples.len - 1, max(0, round(frac * (samples.len - 1)) as i64));
                if ui.was_clicked(canvas_id) {
                    pinned_idx = if pinned_idx == hit { -1 } else { hit };
                } else {
                    hovered_idx = hit;
                }
            }
        }
    }
    if pinned_idx >= samples.len { pinned_idx = -1; }
    let inspect_idx = if hovered_idx >= 0 { hovered_idx } else { pinned_idx };

    var focus_pos: f32 = if inspect_idx >= 0 { inspect_idx } else { 0.0 };
    var focus_vis: f32 = if inspect_idx >= 0 { 1.0 } else { 0.0 };
    var p_anim = false;
    {
        let sr .= ui.state_of(canvas_id);
        sr.int_val = pinned_idx;
        if inspect_idx >= 0 {
            sr.primary_slide.duration(inspect_idx, 0.20, rm);
        }
        sr.secondary_slide.duration(if inspect_idx >= 0 { 1.0 } else { 0.0 }, 0.16, rm);
        let pv, pa = sr.primary_slide.value(rm);
        let vv, va = sr.secondary_slide.value(rm);
        focus_pos = pv;
        focus_vis = kui_ui::clamp01(vv);
        p_anim = pa || va;
    }
    if p_anim { ui.request_animation_frame(); }

    var min_v: f32 = 1e30;
    var max_v: f32 = 0.0;
    var vals: f32[>..] = [];
    for s in samples {
        vals.push(s.value);
        if s.value < min_v { min_v = s.value; }
        if s.value > max_v { max_v = s.value; }
    }
    if samples.len == 0 { min_v = 0.0; max_v = 1.0; }
    let span = max(1.0, (max_v - min_v) * 1.18);
    let base_v = max(0.0, min_v - span * 0.12);
    let top_v = base_v + span;

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    if samples.len >= 2 {
        let segs: i64 = 72;
        // Subtle area wash beneath curve
        pb.reset();
        for i in 0..segs + 1 {
            let t = (i as f32) / segs;
            let v = kui::smooth_at(vals, t);
            let x = pad_l + t * pw;
            let y = pad_t + ph - kui_ui::clamp01((v - base_v) / max(1.0, top_v - base_v)) * ph;
            if i == 0 {
                pb.move_to(kui_ui::point(x, pad_t + ph));
                pb.line_to(kui_ui::point(x, y));
            } else {
                pb.line_to(kui_ui::point(x, y));
            }
        }
        pb.line_to(kui_ui::point(pad_l + pw, pad_t + ph));
        pb.close();
        pb.fill_into(dl, accent.opacity(0.11));

        // Monotone cubic Hermite stroke
        pb.reset();
        for i in 0..segs + 1 {
            let t = (i as f32) / segs;
            let v = kui::smooth_at(vals, t);
            let x = pad_l + t * pw;
            let y = pad_t + ph - kui_ui::clamp01((v - base_v) / max(1.0, top_v - base_v)) * ph;
            if i == 0 { pb.move_to(kui_ui::point(x, y)); } else { pb.line_to(kui_ui::point(x, y)); }
        }
        pb.stroke_into(dl, 2.2, accent, true);

        // Terminal indicator dot when not scrubbing
        if focus_vis <= 0.05 {
            let lv = vals[vals.len - 1];
            let lx = pad_l + pw;
            let ly = pad_t + ph - kui_ui::clamp01((lv - base_v) / max(1.0, top_v - base_v)) * ph;
            pb.reset();
            pb.add_circle(lx, ly, 3.2, 14);
            pb.fill_into(dl, accent);
        }

        // Gliding crosshair & focus dot
        if focus_vis > 0.02 {
            let ft = kui_ui::clamp01(focus_pos / max(1, samples.len - 1));
            let fv = kui::smooth_at(vals, ft);
            let fx = pad_l + ft * pw;
            let fy = pad_t + ph - kui_ui::clamp01((fv - base_v) / max(1.0, top_v - base_v)) * ph;
            pb.reset();
            pb.move_to(kui_ui::point(fx, pad_t));
            pb.line_to(kui_ui::point(fx, pad_t + ph));
            pb.stroke_into(dl, 1.0, p.faint.opacity(0.55 * focus_vis), false);
            pb.reset();
            pb.add_circle(fx, fy, 6.2 * focus_vis, 16);
            pb.fill_into(dl, accent.opacity(0.24 * focus_vis));
            pb.reset();
            pb.add_circle(fx, fy, 3.5 * focus_vis, 14);
            pb.fill_into(dl, accent.opacity(focus_vis));
        }
    }

    let canvas = kui_ui::canvas_el(ui, c.width, c.height, dl.vertices)
        .id_u64(canvas_id)
        .role(kgpui::Role.Button)
        .aria_label(c.title)
        .tab_index(0)
        .cursor_pointer();

    let display_val: f32 = if inspect_idx >= 0 && inspect_idx < samples.len {
        samples[inspect_idx].value
    } else if samples.len > 0 {
        samples[samples.len - 1].value
    } else {
        0.0
    };
    let val_str = format_grouped(display_val);
    let sub_str: u8[>..] = if inspect_idx >= 0 && inspect_idx < samples.len {
        str(samples[inspect_idx].label)
    } else if samples.len > 0 {
        str(samples[0].label, " – ", samples[samples.len - 1].label)
    } else {
        str("")
    };

    var val_row = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(
            kui_ui::text_el(ui, val_str)
                .text_size(24.0)
                .font_semibold()
                .font_mono()
                .text_color(p.ink)
                .whitespace_nowrap(),
        );

    if c.has_delta && inspect_idx < 0 {
        let pos = c.delta >= 0.0;
        let d_col = if pos { p.success } else { p.danger };
        let d_bg = p.panel.blend(d_col.opacity(0.14));
        val_row = val_row.child(
            kui_ui::div(ui)
                .flex_none()
                .px_pad(7.0)
                .py_pad(2.0)
                .rounded(5.0)
                .bg(d_bg)
                .child(
                    kui_ui::text_el(ui, format_delta(c.delta))
                        .text_size(11.5)
                        .font_medium()
                        .font_mono()
                        .text_color(d_col)
                        .whitespace_nowrap(),
                ),
        );
    }

    var card = kui_ui::div(ui)
        .w_full()
        .max_w(c.width + 34.0)
        .p(16.0)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::text_el(ui, c.title)
                        .text_size(13.5)
                        .font_medium()
                        .text_color(p.secondary)
                        .whitespace_nowrap(),
                )
                .child(
                    kui_ui::text_el(ui, sub_str)
                        .text_size(11.5)
                        .text_color(p.faint)
                        .whitespace_nowrap(),
                ),
        )
        .child(val_row)
        .child(canvas);

    var root = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .gap(12.0)
        .child(card);

    if range_labels.len > 0 {
        var bar = kui_ui::div(ui)
            .role(kgpui::Role.RadioGroup)
            .flex_none()
            .flex_row()
            .items_center()
            .gap(2.0)
            .p(3.0)
            .rounded(r)
            .bg(p.tray);
        for i in 0..range_labels.len {
            let rid = kui_ui::eid_index(kui_ui::eid_child(base, "rng"), i);
            let act = i == next_range;
            bar = bar.child(
                kui_ui::div(ui)
                    .id_u64(rid)
                    .role(kgpui::Role.RadioButton)
                    .tab_index(0)
                    .flex_none()
                    .h(28.0)
                    .px_pad(11.0)
                    .rounded(max(4.0, r - 2.0))
                    .bg(if act { p.panel } else { kgpui::transparent_black() })
                    .hover_bg(if act { p.panel } else { p.hover })
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .child(
                        kui_ui::text_el(ui, range_labels[i])
                            .text_size(12.0)
                            .font_medium()
                            .text_color(if act { p.ink } else { p.secondary })
                            .whitespace_nowrap(),
                    ),
            );
        }
        root = root.child(bar);
    }

    return root, next_range;
}

fn render(c: Sparkline, ui: kui_ui::Ui&, samples: const kui::Sample[:]) -> kui_ui::El {
    let empty: (const u8[:])[0] = [];
    let el, _ = render_sparkline(c, ui, samples, empty, 0);
    el
}

fn build_demo_samples(ui: const kui_ui::Ui&, period: i64) -> kui::Sample[>..], u8[>..] {
    var out: kui::Sample[>..] = [];
    var label_buf: u8[>..] = [];
    let day_word = kui::tr(ui, "Day", "日");
    if period == 0 {
        let vals: f32[7] = [1841.0, 2138.0, 2095.0, 2320.0, 2267.0, 2161.0, 2486.0];
        let labels_en: (const u8[:])[7] = ["Day 1", "Day 2", "Day 3", "Day 4", "Day 5", "Day 6", "Day 7"];
        let labels_zh: (const u8[:])[7] = ["日 1", "日 2", "日 3", "日 4", "日 5", "日 6", "日 7"];
        for i in 0..7 {
            let lbl = if ui.chinese { labels_zh[i] } else { labels_en[i] };
            out.push(kui::sample_new(lbl, vals[i]));
        }
        return out, label_buf;
    }
    let count: i64 = if period == 1 { 30 } else { 90 };
    let base: f32 = if period == 1 { 2140.0 } else { 2060.0 };
    let step: f32 = if period == 1 { 18.5 } else { 11.2 };
    let swing: f32 = 135.0;
    for i in 0..count {
        let value = base + ((i % 7) as f32) * 22.0 + sin((i as f32) * 1.83) * swing + (i as f32) * step;
        out.push(kui::sample_new(day_word, value));
    }
    return out, label_buf;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:sparkline");
    var period: i64 = 0;
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            period = max(0, min(2, r.int_val));
        }
    }
    let deltas: f32[3] = [7.2, 14.8, 26.4];
    let labels: (const u8[:])[3] = ["1W", "1M", "1Y"];
    let samples, _ = build_demo_samples(ui, period);
    let sp = new("sparkline-demo", kui::tr(ui, "Daily active users", "每日活跃用户"))
        .with_delta(deltas[period]);
    let el, next_p = render_sparkline(sp, ui, samples, labels, period);
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.int_val = next_p;
    }
    el
}
