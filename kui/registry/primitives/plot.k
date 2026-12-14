// Device-independent GPU vector chart engine: Spark, Bar, Line, Calendar Heatmap, Donut.
// Implements shape-preserving monotone cubic spline (`smooth_at`), spring entrance,
// and shared pointer/keyboard inspection.
// Exact 1:1 port of KUI registry/src/primitives/plot.rs.

namespace kui;

import std;
import math;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import foundation.theme;
import .family;
import .presentation;

struct Sample {
    label: const u8[:],
    value: f32,
    comparison: f32 = -1.0,
    has_comparison: bool = false,
}

fn sample_new(label: const u8[:], val: f32) -> Sample {
    Sample {
        label: label,
        value: if is_finite(val) && val > 0.0 { val } else { 0.0 },
        comparison: -1.0,
        has_comparison: false,
    }
}

fn with_compare(s: Sample, other: f32) -> Sample {
    Sample {
        comparison: max(0.0, other),
        has_comparison: true,
        ..s
    }
}

enum PlotKind {
    Spark,
    Bar,
    Line,
    Calendar,
    Donut,
}

// Shape-preserving monotone cubic Hermite interpolation (exact match with plot.rs `smooth_at`).
fn smooth_at(values: const f32[:], t_in: f32) -> f32 {
    if values.len == 0 { return 0.0; }
    let last = values.len - 1;
    if last == 0 { return values[0]; }

    fn tangent(vs: const f32[:], idx: i64, last_i: i64) -> f32 {
        if idx == 0 { return vs[1] - vs[0]; }
        if idx == last_i { return vs[last_i] - vs[last_i - 1]; }
        let a = vs[idx] - vs[idx - 1];
        let b = vs[idx + 1] - vs[idx];
        if a * b <= 0.0 { return 0.0; }
        2.0 * a * b / (a + b)
    }

    let pos = kui_ui::clamp01(t_in) * last;
    let i = min(last - 1, floor(pos) as i64);
    let u = pos - i;
    let u2 = u * u;
    let u3 = u2 * u;
    let h00 = 2.0 * u3 - 3.0 * u2 + 1.0;
    let h10 = u3 - 2.0 * u2 + u;
    let h01 = -2.0 * u3 + 3.0 * u2;
    let h11 = u3 - u2;
    let m0 = tangent(values, i, last);
    let m1 = tangent(values, i + 1, last);
    h00 * values[i] + h10 * m0 + h01 * values[i + 1] + h11 * m1
}

// Render any PlotKind (Spark, Bar, Line, Calendar, Donut) into a crisp GPU vector element.
fn render_plot(
    ui: kui_ui::Ui&,
    id_name: const u8[:],
    kind: PlotKind,
    title: const u8[:],
    samples: const Sample[:],
    width_px: f32 = 340.0,
    height_px: f32 = 160.0,
) -> kui_ui::El {
    let p = paint_get();
    let rm = disabled_motion();
    let accent = theme_global().tokens.colors.accent;
    let base_id = kui_ui::eid_hash(id_name);
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    var max_v: f32 = 1.0;
    var sum_v: f32 = 0.0;
    for s in samples {
        if s.value > max_v { max_v = s.value; }
        if s.has_comparison && s.comparison > max_v { max_v = s.comparison; }
        sum_v += s.value;
    }

    let pad_l: f32 = 8.0;
    let pad_r: f32 = 8.0;
    let pad_t: f32 = 10.0;
    let pad_b: f32 = 10.0;
    let pw = max(20.0, width_px - pad_l - pad_r);
    let ph = max(20.0, height_px - pad_t - pad_b);

    // Interactive sample inspection (click canvas or legend/x-axis pills + hover scrub)
    var pinned_idx: i64 = -1;
    var hovered_idx: i64 = -1;
    {
        let sr .= ui.state_of(base_id);
        if !sr.initialized {
            sr.initialized = true;
            sr.int_val = -1;
            sr.primary_slide.reset(0.0);
            sr.secondary_slide.reset(0.0);
        }
        pinned_idx = sr.int_val;
    }
    if samples.len > 0 {
        for i in 0..samples.len {
            let sid = kui_ui::eid_index(base_id, 100 + i);
            if ui.was_clicked(sid) {
                pinned_idx = if pinned_idx == i { -1 } else { i };
            }
            if ui.is_hovered(sid) {
                hovered_idx = i;
            }
        }
        let cb = ui.bounds_of(base_id);
        if cb.size.width > 10.0 && cb.size.height > 10.0 {
            let local_x = ui.mouse_pos.x - cb.origin.x;
            let local_y = ui.mouse_pos.y - cb.origin.y;
            let inside_c = local_x >= 0.0 && local_x <= cb.size.width && local_y >= 0.0 && local_y <= cb.size.height;
            if inside_c && (ui.is_hovered(base_id) || ui.was_clicked(base_id)) {
                var hit_i: i64 = -1;
                if kind == PlotKind.Donut && sum_v > 0.0 {
                    let dx = local_x - width_px * 0.5;
                    let dy = local_y - height_px * 0.5;
                    var ang = atan2(dy, dx) + (PI as f32) * 0.5;
                    if ang < 0.0 { ang += TAU; }
                    let frac = ang / TAU;
                    var acc: f32 = 0.0;
                    for i in 0..samples.len {
                        acc += samples[i].value / sum_v;
                        if frac <= acc { hit_i = i; break; }
                    }
                    if hit_i < 0 { hit_i = samples.len - 1; }
                } else {
                    let frac = kui_ui::clamp01((local_x - pad_l) / pw);
                    hit_i = min(samples.len - 1, max(0, floor(frac * samples.len) as i64));
                }
                if hit_i >= 0 {
                    if ui.was_clicked(base_id) {
                        pinned_idx = if pinned_idx == hit_i { -1 } else { hit_i };
                    } else if hovered_idx < 0 {
                        hovered_idx = hit_i;
                    }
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
        let sr .= ui.state_of(base_id);
        sr.int_val = pinned_idx;
        if inspect_idx >= 0 {
            sr.primary_slide.duration(inspect_idx, 0.22, rm);
        }
        sr.secondary_slide.duration(if inspect_idx >= 0 { 1.0 } else { 0.0 }, 0.18, rm);
        let pv, pa = sr.primary_slide.value(rm);
        let vv, va = sr.secondary_slide.value(rm);
        focus_pos = pv;
        focus_vis = kui_ui::clamp01(vv);
        p_anim = pa || va;
    }
    if p_anim { ui.request_animation_frame(); }

    match kind {
        Bar => {
            if samples.len > 0 {
                // Horizontal grid lines
                for g in 0..4 {
                    let gy = pad_t + ph * (g / 3.0);
                    pb.reset();
                    pb.move_to(kui_ui::point(pad_l, gy));
                    pb.line_to(kui_ui::point(pad_l + pw, gy));
                    pb.stroke_into(dl, 1.0, p.line, false);
                }
                let step = pw / samples.len;
                let bw = max(4.0, step * 0.62);
                // Smooth gliding hover/selection highlight column
                if focus_vis > 0.02 {
                    let hx = pad_l + focus_pos * step + step * 0.08;
                    pb.reset();
                    pb.add_rect(hx, pad_t, max(4.0, step * 0.84), ph);
                    pb.fill_into(dl, p.hover.opacity(0.65 * focus_vis));
                }
                for i in 0..samples.len {
                    let s = samples[i];
                    let dist = abs(i - focus_pos);
                    let sel_boost: f32 = if focus_vis > 0.02 { max(0.0, 1.0 - dist) * focus_vis } else { 0.0 };
                    let bh = (s.value / max_v) * ph;
                    let x = pad_l + i * step + (step - bw) * 0.5;
                    let y = pad_t + ph - bh;
                    let col = if focus_vis > 0.02 {
                        accent.opacity(0.38 + 0.62 * sel_boost)
                    } else {
                        accent
                    };
                    pb.reset();
                    pb.add_rect(x, y, bw, max(2.0, bh));
                    pb.fill_into(dl, col);
                }
            }
        },
        Line => {
            if samples.len >= 2 {
                for g in 0..4 {
                    let gy = pad_t + ph * (g / 3.0);
                    pb.reset();
                    pb.move_to(kui_ui::point(pad_l, gy));
                    pb.line_to(kui_ui::point(pad_l + pw, gy));
                    pb.stroke_into(dl, 1.0, p.line, false);
                }
                var vals: f32[>..] = [];
                for s in samples { vals.push(s.value); }
                let segs: i64 = 48;
                // Subtle area fill under curve
                pb.reset();
                for i in 0..segs + 1 {
                    let t = (i as f32) / segs;
                    let v = max(0.0, smooth_at(vals, t));
                    let x = pad_l + t * pw;
                    let y = pad_t + ph - (v / max_v) * ph;
                    if i == 0 { pb.move_to(kui_ui::point(x, pad_t + ph)); pb.line_to(kui_ui::point(x, y)); }
                    else { pb.line_to(kui_ui::point(x, y)); }
                }
                pb.line_to(kui_ui::point(pad_l + pw, pad_t + ph));
                pb.close();
                pb.fill_into(dl, accent.opacity(0.10));

                // Smooth curve stroke
                pb.reset();
                for i in 0..segs + 1 {
                    let t = (i as f32) / segs;
                    let v = max(0.0, smooth_at(vals, t));
                    let x = pad_l + t * pw;
                    let y = pad_t + ph - (v / max_v) * ph;
                    if i == 0 { pb.move_to(kui_ui::point(x, y)); } else { pb.line_to(kui_ui::point(x, y)); }
                }
                pb.stroke_into(dl, 2.2, accent, true);

                // Smooth gliding crosshair & focus dot along the spline
                if focus_vis > 0.02 {
                    let ft = kui_ui::clamp01(focus_pos / max(1, samples.len - 1));
                    let fv = max(0.0, smooth_at(vals, ft));
                    let fx = pad_l + ft * pw;
                    let fy = pad_t + ph - (fv / max_v) * ph;
                    pb.reset();
                    pb.move_to(kui_ui::point(fx, pad_t));
                    pb.line_to(kui_ui::point(fx, pad_t + ph));
                    pb.stroke_into(dl, 1.2, p.faint.opacity(0.55 * focus_vis), false);
                    pb.reset();
                    pb.add_circle(fx, fy, 6.5 * focus_vis, 18);
                    pb.fill_into(dl, accent.opacity(0.24 * focus_vis));
                    pb.reset();
                    pb.add_circle(fx, fy, 3.8 * focus_vis, 16);
                    pb.fill_into(dl, accent.opacity(focus_vis));
                }
            }
        },
        Spark => {
            if samples.len >= 2 {
                var vals: f32[>..] = [];
                for s in samples { vals.push(s.value); }
                let segs: i64 = 32;
                pb.reset();
                for i in 0..segs + 1 {
                    let t = (i as f32) / segs;
                    let v = max(0.0, smooth_at(vals, t));
                    let x = pad_l + t * pw;
                    let y = pad_t + ph - (v / max_v) * ph;
                    if i == 0 { pb.move_to(kui_ui::point(x, y)); } else { pb.line_to(kui_ui::point(x, y)); }
                }
                pb.stroke_into(dl, 2.0, accent, true);

                if focus_vis > 0.02 {
                    let ft = kui_ui::clamp01(focus_pos / max(1, samples.len - 1));
                    let fv = max(0.0, smooth_at(vals, ft));
                    let fx = pad_l + ft * pw;
                    let fy = pad_t + ph - (fv / max_v) * ph;
                    pb.reset();
                    pb.add_circle(fx, fy, 4.0 * focus_vis, 14);
                    pb.fill_into(dl, accent.opacity(focus_vis));
                }
            }
        },
        Calendar => {
            let cols = max(1, (samples.len + 6) / 7);
            let cell = min(14.0, min(pw / cols, ph / 7.0) - 2.0);
            for i in 0..samples.len {
                let col = i / 7;
                let row = i % 7;
                let intensity = kui_ui::clamp01(samples[i].value / max_v);
                let cx = pad_l + col * (cell + 3.0);
                let cy = pad_t + row * (cell + 3.0);
                let is_hi = focus_vis > 0.02 && abs(i - focus_pos) < 0.8;
                let fill_c = if is_hi { p.bright } else { p.stage.blend(accent.opacity(0.15 + intensity * 0.85)) };
                pb.reset();
                pb.add_rect(cx, cy, max(4.0, cell), max(4.0, cell));
                pb.fill_into(dl, fill_c);
            }
        },
        Donut => {
            let cx = width_px * 0.5;
            let cy = height_px * 0.5;
            let r = min(pw, ph) * 0.38;
            let sw = max(12.0, r * 0.36);
            if sum_v > 0.0 {
                var ang: f32 = -(PI as f32) * 0.5;
                for i in 0..samples.len {
                    let frac = samples[i].value / sum_v;
                    let sweep = frac * TAU;
                    let dist = abs(i - focus_pos);
                    let sel_boost: f32 = if focus_vis > 0.02 { max(0.0, 1.0 - dist) * focus_vis } else { 0.0 };
                    let arc_r = r + 5.0 * sel_boost;
                    let col = if focus_vis > 0.02 {
                        series_color(i).opacity(0.40 + 0.60 * sel_boost)
                    } else {
                        series_color(i)
                    };
                    if sweep > 0.02 {
                        pb.reset();
                        pb.add_arc(cx, cy, arc_r, ang + 0.02, ang + sweep - 0.02, max(8, (sweep * 12.0) as i64));
                        pb.stroke_into(dl, sw + 2.5 * sel_boost, col, false);
                    }
                    ang += sweep;
                }
            }
        },
    }

    let canvas = kui_ui::canvas_el(ui, width_px, height_px, dl.vertices)
        .id_u64(base_id)
        .role(kgpui::Role.Button)
        .tab_index(0)
        .cursor_pointer();
    if title.len == 0 { return canvas; }
    let sub: u8[>..] = if inspect_idx >= 0 && inspect_idx < samples.len {
        let sp = samples[inspect_idx];
        let pct_str: u8[>..] = if kind == PlotKind.Donut && sum_v > 0.0 {
            str(" (", round((sp.value / sum_v) * 100.0) as i64, "%)")
        } else {
            str("")
        };
        str(sp.label, " · ", format_compact_num(sp.value), pct_str)
    } else if samples.len > 0 {
        if ui.chinese {
            str(samples.len, " 个采样点 · 合计 ", format_compact_num(sum_v))
        } else {
            str(samples.len, " points · total ", format_compact_num(sum_v))
        }
    } else {
        if ui.chinese { str("暂无数据") } else { str("No data") }
    };

    if kind == PlotKind.Donut {
        var legend = kui_ui::div(ui).flex_1().flex_col().gap(4.0);
        for i in 0..samples.len {
            let sid = kui_ui::eid_index(base_id, 100 + i);
            let is_hi = inspect_idx == i;
            let pct: i64 = if sum_v > 0.0 { round((samples[i].value / sum_v) * 100.0) as i64 } else { 0 };
            legend = legend.child(
                kui_ui::div(ui)
                    .id_u64(sid).role(kgpui::Role.Button).tab_index(0)
                    .w_full().px_pad(8.0).py_pad(5.0).rounded(6.0)
                    .bg(if is_hi { p.hover } else { kgpui::transparent_black() }).hover_bg(p.hover)
                    .flex_row().items_center().justify_between().gap(8.0).cursor_pointer()
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(7.0)
                            .child(kui_ui::div(ui).size(9.0).rounded_full().bg(series_color(i)).flex_none())
                            .child(kui_ui::text_el(ui, samples[i].label).text_size(12.5).text_color(p.ink).whitespace_nowrap())
                    )
                    .child(kui_ui::text_el(ui, str(pct, "%")).text_size(12.0).font_mono().font_medium().text_color(if is_hi { p.ink } else { p.secondary }).whitespace_nowrap())
            );
        }
        return chart_frame(ui, title, sub).max_w(440.0)
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().gap(18.0)
                    .child(canvas)
                    .child(legend)
            );
    }

    var frame = chart_frame(ui, title, sub).max_w(max(300.0, width_px + 34.0)).child(canvas);
    if (kind == PlotKind.Bar || kind == PlotKind.Line) && samples.len > 0 && samples.len <= 10 {
        var x_row = kui_ui::div(ui).w(width_px).px_pad(pad_l).flex_row().items_center().justify_between();
        for i in 0..samples.len {
            let sid = kui_ui::eid_index(base_id, 100 + i);
            let is_hi = inspect_idx == i;
            x_row = x_row.child(
                kui_ui::div(ui)
                    .id_u64(sid).role(kgpui::Role.Button).tab_index(0)
                    .px_pad(5.0).py_pad(2.0).rounded(4.0)
                    .bg(if is_hi { p.hover } else { kgpui::transparent_black() }).hover_bg(p.hover)
                    .cursor_pointer()
                    .child(kui_ui::text_el(ui, samples[i].label).text_size(10.5).text_color(if is_hi { p.ink } else { p.faint }).whitespace_nowrap())
            );
        }
        frame = frame.child(x_row);
    }
    frame
}
