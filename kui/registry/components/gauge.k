// Gauge — Accessible 270-degree circular meter with smooth Slide transitions, rounded caps, and semantic thresholds.
// Source-to-source pure-K port of KUI registry/src/components/gauge.rs & extra_story/charts.rs.

namespace kui_gauge;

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

enum GaugeTone {
    Accent,
    Success,
    Warning,
    Danger,
}

struct GaugeThreshold {
    from: f32,
    label: const u8[:],
    tone: GaugeTone,
}

struct Gauge {
    id_str: const u8[:],
    label: const u8[:],
    detail: const u8[:] = "",
    min_val: f32 = 0.0,
    max_val: f32 = 100.0,
    value: f32 = 0.0,
    tone: GaugeTone = GaugeTone.Accent,
    size: f32 = 176.0,
}

fn new(id: const u8[:], label: const u8[:], value: f32) -> Gauge {
    Gauge {
        id_str: id,
        label: label,
        detail: "",
        min_val: 0.0,
        max_val: 100.0,
        value: if is_finite(value) { value } else { 0.0 },
        tone: GaugeTone.Accent,
        size: 176.0,
    }
}

fn with_range(g: Gauge, lo: f32, hi: f32) -> Gauge {
    if is_finite(lo) && is_finite(hi) && hi > lo {
        return Gauge { min_val: lo, max_val: hi, ..g };
    }
    g
}

fn with_detail(g: Gauge, detail: const u8[:]) -> Gauge {
    Gauge { detail: detail, ..g }
}

fn with_tone(g: Gauge, tone: GaugeTone) -> Gauge {
    Gauge { tone: tone, ..g }
}

fn gauge_fraction(g: Gauge) -> f32 {
    kui_ui::clamp01((g.value - g.min_val) / max(0.0001, g.max_val - g.min_val))
}

fn tone_color(p: kui::Paint, tone: GaugeTone) -> kgpui::Hsla {
    match tone {
        Accent => p.bright,
        Success => p.success,
        Warning => kui_ui::rgb(0xd49522),
        Danger => p.danger,
    }
}

fn draw_ring_arc(dl: kui_ui::DrawList&, pb: kui_ui::PathBuilder&, w: f32, h: f32, frac: f32, color: kgpui::Hsla) {
    let sz = min(w, h / 0.9);
    if sz <= 0.0 { return; }
    let cx = w * 0.5;
    let cy = sz * 0.5;
    let radius = sz * 0.42;
    let start: f32 = -1.25 * (PI as f32);
    let span: f32 = 1.5 * (PI as f32) * kui_ui::clamp01(frac);
    let stroke_w = sz * 0.09;
    let segs = max(8, ceil(72.0 * kui_ui::clamp01(frac)) as i64);
    pb.reset();
    pb.add_arc(cx, cy, radius, start, start + span, segs);
    pb.stroke_into(dl, stroke_w, color, true);
}

fn render_with_thresholds(g: Gauge, ui: kui_ui::Ui&, thresholds: const GaugeThreshold[:]) -> kui_ui::El {
    let p = kui::paint_get();
    let rm = kui::disabled_motion();
    let eid = kui_ui::eid_hash(g.id_str);
    let target_frac = gauge_fraction(g);

    var progress: f32 = target_frac;
    var active = false;
    {
        let sr .= ui.state_of(eid);
        if !sr.initialized {
            sr.initialized = true;
            sr.primary_slide.reset(target_frac);
        }
        sr.primary_slide.duration(target_frac, 0.42, rm);
        let pv, pa = sr.primary_slide.value(rm);
        progress = kui_ui::clamp01(pv);
        active = pa;
    }
    if active { ui.request_animation_frame(); }

    let current = g.min_val + progress * (g.max_val - g.min_val);
    var resolved_tone = g.tone;
    var best_idx: i64 = -1;
    var best_from: f32 = -1e30;
    for i in 0..thresholds.len {
        let b = thresholds[i];
        if is_finite(b.from) && b.from <= current && b.from >= best_from {
            best_from = b.from;
            resolved_tone = b.tone;
            best_idx = i;
        }
    }

    let color = tone_color(p, resolved_tone);
    let w = g.size;
    let h = w * 0.9;
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    draw_ring_arc(dl, pb, w, h, 1.0, color.opacity(0.13));
    if progress > 0.001 {
        draw_ring_arc(dl, pb, w, h, progress, color);
    }

    let pct_i = round(progress * 100.0) as i64;
    var readout_col = kui_ui::div(ui)
        .absolute()
        .top(0.0)
        .left(0.0)
        .w_full()
        .h(w)
        .flex_col()
        .items_center()
        .justify_center()
        .gap(4.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_end()
                .justify_center()
                .child(
                    kui_ui::text_el(ui, str(pct_i))
                        .text_size(w * 30.0 / 176.0)
                        .line_height(w * 30.0 / 176.0)
                        .font_medium()
                        .font_mono()
                        .text_color(p.ink)
                        .whitespace_nowrap(),
                )
                .child(
                    kui_ui::text_el(ui, "%")
                        .ml(1.0)
                        .text_size(w * 15.0 / 176.0)
                        .line_height(w * 18.0 / 176.0)
                        .text_color(p.secondary)
                        .whitespace_nowrap(),
                ),
        );
    if best_idx >= 0 && thresholds[best_idx].label.len > 0 {
        readout_col = readout_col.child(
            kui_ui::text_el(ui, thresholds[best_idx].label)
                .text_size(12.0)
                .line_height(17.0)
                .font_medium()
                .text_color(color)
                .text_center()
                .whitespace_nowrap(),
        );
    }

    let meter = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Meter)
        .aria_label(str(g.label, ": ", pct_i, "%"))
        .relative()
        .flex_none()
        .w(w)
        .h(h)
        .child(kui_ui::canvas_el(ui, w, h, dl.vertices))
        .child(readout_col);

    var caption = kui_ui::div(ui)
        .flex_col()
        .items_center()
        .gap(3.0)
        .child(
            kui_ui::text_el(ui, g.label)
                .text_size(14.0)
                .line_height(20.0)
                .font_medium()
                .text_color(p.ink)
                .whitespace_nowrap(),
        );
    if g.detail.len > 0 {
        caption = caption.child(
            kui_ui::text_el(ui, g.detail)
                .text_size(12.0)
                .line_height(17.0)
                .text_color(p.faint)
                .whitespace_nowrap(),
        );
    }

    kui_ui::div(ui)
        .flex_none()
        .flex_col()
        .items_center()
        .gap(10.0)
        .child(meter)
        .child(caption)
}

fn render(g: Gauge, ui: kui_ui::Ui&) -> kui_ui::El {
    let empty: GaugeThreshold[0] = [];
    render_with_thresholds(g, ui, empty)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:gauge");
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
    let v_storage: f32[3] = [68.0, 37.0, 91.0];
    let v_avail: f32[3] = [96.0, 81.0, 99.0];
    let v_cpu: f32[3] = [42.0, 74.0, 23.0];

    let g0 = new("gauge-storage", kui::tr(ui, "Storage", "存储空间"), v_storage[step])
        .with_detail(kui::tr(ui, "Used capacity", "已使用的容量"))
        .with_tone(GaugeTone.Accent);
    let g1 = new("gauge-availability", kui::tr(ui, "Availability", "可用性"), v_avail[step])
        .with_detail(kui::tr(ui, "Last 30 days", "过去 30 天"))
        .with_tone(GaugeTone.Success);
    let g2 = new("gauge-processor", kui::tr(ui, "Processor", "处理器"), v_cpu[step])
        .with_detail(kui::tr(ui, "Current load", "当前负载"))
        .with_tone(GaugeTone.Warning);

    let meters_row = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_center()
        .gap(28.0)
        .child(render(g0, ui))
        .child(render(g1, ui))
        .child(render(g2, ui));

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
        .p(20.0)
        .flex_col()
        .items_center()
        .justify_center()
        .gap(28.0)
        .child(meters_row)
        .child(btn)
}
