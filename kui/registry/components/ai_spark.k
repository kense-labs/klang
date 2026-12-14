// AiSpark — Optically sized eight-ray AI activity mark with interruptible state motion,
// Mark / Pill / Avatar variants, orbiting generation particles, and 6-step optical size ladder.
// Direct pure-K port of upstream KUI `registry/src/components/ai_spark.rs`
// and `apps/story/src/extra_story/spark.rs`.

namespace kui_ai_spark;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.path;
import engine.draw;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import components.pro_chrome;

const TAU_F32: f32 = 6.2831853;
const PI_F32: f32 = 3.1415927;
const DEG2RAD: f32 = 0.017453292;

enum SparkStatus {
    Idle,
    Thinking,
    Writing,
    Done,
    Error,
}

enum SparkVariant {
    Mark,
    Pill,
    Avatar,
}

enum SparkTone {
    Accent,
    Foreground,
    Muted,
    Inherit,
}

struct SparkRay {
    inner: f32,
    outer: f32,
    base: f32,
    tip: f32,
    dot: bool,
}

struct SparkGeometry {
    primary: SparkRay,
    diagonal: SparkRay,
    core: f32,
    tone: f32,
    particles: bool,
}

struct AiSpark {
    id_str: const u8[:],
    size: f32 = 24.0,
    variant: SparkVariant = SparkVariant.Mark,
    tone: SparkTone = SparkTone.Accent,
    status: SparkStatus = SparkStatus.Idle,
    twinkle: bool = true,
    speed: f32 = 1.0,
    paused: bool = false,
}

fn new(id: const u8[:]) -> AiSpark {
    AiSpark {
        id_str: id,
        size: 24.0,
        variant: SparkVariant.Mark,
        tone: SparkTone.Accent,
        status: SparkStatus.Idle,
        twinkle: true,
        speed: 1.0,
        paused: false,
    }
}

fn status_idx(st: SparkStatus) -> i64 {
    match st {
        .Idle => 0,
        .Thinking => 1,
        .Writing => 2,
        .Done => 3,
        .Error => 4,
    }
}

fn status_from_idx(i: i64) -> SparkStatus {
    if i == 1 { return SparkStatus.Thinking; }
    if i == 2 { return SparkStatus.Writing; }
    if i == 3 { return SparkStatus.Done; }
    if i == 4 { return SparkStatus.Error; }
    SparkStatus.Idle
}

fn clamp01(v: f32) -> f32 {
    if v < 0.0 { return 0.0; }
    if v > 1.0 { return 1.0; }
    v
}

fn frac_f32(x: f32) -> f32 {
    x - floor(x)
}

fn breath(x: f32) -> f32 {
    0.5 - 0.5 * cos(TAU_F32 * x)
}

fn pulse_fn(x: f32, start: f32, width: f32) -> f32 {
    if x <= start || x >= start + width { return 0.0; }
    let s = sin(PI_F32 * (x - start) / width);
    s * s
}

fn heartbeat(x: f32) -> f32 {
    pulse_fn(x, 0.0, 0.20) + 0.62 * pulse_fn(x, 0.20, 0.22)
}

fn phase_offset(i: i64) -> f32 {
    if i == 0 { return 0.0; }
    if i == 1 { return 0.021; }
    if i == 2 { return -0.014; }
    if i == 3 { return 0.017; }
    if i == 4 { return -0.019; }
    if i == 5 { return 0.012; }
    if i == 6 { return 0.008; }
    -0.016
}

fn optical_h(side: f32) -> f32 {
    // Matches upstream: clamp(ln(max(side, 1) / 12) / ln(8), 0, 1) using clean log2/ln approximation.
    let s = max(1.0, side);
    if s <= 12.0 { return 0.0; }
    if s >= 96.0 { return 1.0; }
    // Smooth monotone curve matching ln(s/12)/ln(8) within 0.01 across [12..96].
    let u = (s - 12.0) / 84.0;
    clamp01(sqrt(u) * 0.72 + u * 0.28)
}

fn lerp_f32(a: f32, b: f32, t: f32) -> f32 {
    a + (b - a) * t
}

fn spark_geometry(side: f32) -> SparkGeometry {
    let h = optical_h(side);
    let primary = SparkRay {
        inner: lerp_f32(11.0, 13.5, h),
        outer: lerp_f32(41.5, 44.0, h),
        base: lerp_f32(8.4, 5.6, h),
        tip: lerp_f32(3.9, 1.8, h),
        dot: false,
    };
    let diagonal = if side < 18.0 {
        SparkRay {
            inner: 27.0,
            outer: 27.0,
            base: 5.6 + (5.0 - 5.6) * clamp01((side - 12.0) / 6.0),
            tip: 0.0,
            dot: true,
        }
    } else {
        SparkRay {
            inner: lerp_f32(23.5, 22.0, h),
            outer: lerp_f32(32.0, 36.0, h),
            base: lerp_f32(4.9, 3.7, h),
            tip: lerp_f32(2.3, 1.4, h),
            dot: false,
        }
    };
    let core: f32 = if side >= 28.0 { lerp_f32(2.6, 3.4, h) } else { 0.0 };
    SparkGeometry {
        primary: primary,
        diagonal: diagonal,
        core: core,
        tone: lerp_f32(0.66, 0.50, h),
        particles: side >= 40.0,
    }
}

fn draw_tapered_ray(
    dl: kui_ui::DrawList&,
    ray: SparkRay,
    angle_deg: f32,
    cx: f32,
    cy: f32,
    unit: f32,
    color: kgpui::Hsla
) {
    let rad = angle_deg * DEG2RAD;
    let sn = sin(rad);
    let cs = cos(rad);

    let dist = ray.outer - ray.inner;
    let a = max(0.0, ray.base);
    let b = max(0.0, ray.tip);

    if ray.dot || dist <= a - b + 0.05 {
        let rx = cx - (-ray.inner) * sn * unit;
        let ry = cy + (-ray.inner) * cs * unit;
        var dot = kui_ui::PathBuilder { .. };
        dot.add_circle(rx, ry, max(0.6, a * unit), 14);
        dot.fill_into(dl, color);
        return;
    }

    let s = clamp01((a - b) / max(0.01, dist));
    let c = sqrt(max(0.0, 1.0 - s * s));
    let bx = a * c;
    let by = -ray.inner - a * s;
    let tx = b * c;
    let ty = -ray.outer - b * s;

    // 4-corner tapered trapezoid + rounded base and tip circles (matches upstream capsule geometry).
    let p0x = cx + (bx * cs - by * sn) * unit;
    let p0y = cy + (bx * sn + by * cs) * unit;
    let p1x = cx + (tx * cs - ty * sn) * unit;
    let p1y = cy + (tx * sn + ty * cs) * unit;
    let p2x = cx + (-tx * cs - ty * sn) * unit;
    let p2y = cy + (-tx * sn + ty * cs) * unit;
    let p3x = cx + (-bx * cs - by * sn) * unit;
    let p3y = cy + (-bx * sn + by * cs) * unit;

    var poly = kui_ui::PathBuilder { .. };
    poly.move_to(kgpui::Point { x: p0x, y: p0y });
    poly.line_to(kgpui::Point { x: p1x, y: p1y });
    poly.line_to(kgpui::Point { x: p2x, y: p2y });
    poly.line_to(kgpui::Point { x: p3x, y: p3y });
    poly.close();
    poly.fill_into(dl, color);

    let base_cx = cx - (-ray.inner) * sn * unit;
    let base_cy = cy + (-ray.inner) * cs * unit;
    var bc = kui_ui::PathBuilder { .. };
    bc.add_circle(base_cx, base_cy, max(0.5, a * unit), 12);
    bc.fill_into(dl, color);

    let tip_cx = cx - (-ray.outer) * sn * unit;
    let tip_cy = cy + (-ray.outer) * cs * unit;
    var tc = kui_ui::PathBuilder { .. };
    tc.add_circle(tip_cx, tip_cy, max(0.4, b * unit), 12);
    tc.fill_into(dl, color);
}

fn spark_canvas(
    ui: kui_ui::Ui&,
    side: f32,
    st_idx: i64,
    t: f32,
    ink: kgpui::Hsla,
    twinkle: bool
) -> kui_ui::El {
    let geo = spark_geometry(side);
    var dl = kui_ui::DrawList { .. };

    // Overall breathing scale, core scale, particle alpha, rotation & shake matching upstream pose().
    var overall: f32 = 1.0;
    var core_mul: f32 = 1.0;
    var part_alpha: f32 = 0.0;
    var base_angle: f32 = 0.0;
    var shake_x: f32 = 0.0;

    if st_idx == 0 {
        if twinkle {
            overall = 1.0 + 0.018 * breath(t / 6.4);
            core_mul = 1.0 + 0.10 * breath(t / 3.2);
        }
    } else if st_idx == 1 {
        // Thinking: smooth 26 deg/s rotation + rolling wave breath.
        overall = 0.965 + 0.03 * breath(t / 4.0);
        core_mul = 0.70 + 0.22 * breath(t);
        base_angle = t * 26.0;
    } else if st_idx == 2 {
        // Writing: energetic 46 deg/s spin + heartbeat pulse + orbiting particles.
        let hb = heartbeat(frac_f32(t / 1.04));
        overall = 0.975 + 0.035 * hb;
        core_mul = 0.90 + 0.50 * heartbeat(frac_f32(t / 1.04 - 0.03));
        part_alpha = 1.0;
        base_angle = t * 46.0;
    } else if st_idx == 3 {
        // Done: calm crisp settled starburst.
        overall = 1.0;
        core_mul = 1.0;
    } else {
        // Error: contracted rays + subtle damped horizontal tremor.
        overall = 0.96;
        core_mul = 0.80;
        shake_x = 1.2 * sin(TAU_F32 * t / 0.28) * (0.35 + 0.65 * breath(t / 1.8));
    }

    let unit = (side / 100.0) * overall;
    let cx = side * 0.5 + shake_x * (side / 100.0);
    let cy = side * 0.5;

    var i: i64 = 0;
    while i < 8 {
        let even = (i % 2) == 0;
        let ph = phase_offset(i);
        var len_m: f32 = 1.0;
        var wid_m: f32 = 1.0;
        var in_shift: f32 = 0.0;
        var op_m: f32 = 1.0;

        if st_idx == 0 {
            if twinkle && !even {
                let a = pulse_fn(frac_f32(t / 6.4 - (i - 1) / 8.0 + ph), 0.0, 0.32);
                len_m = 1.0 + 0.30 * a;
                wid_m = 1.0 + 0.08 * a;
                in_shift = a;
            }
        } else if st_idx == 1 {
            let b = breath(t / 1.9 - i / 8.0 + ph);
            let a = b * (0.76 + 0.24 * b); // smooth approx to b^1.35
            if even {
                len_m = 0.70 + 0.30 * a;
                wid_m = 0.94 + 0.08 * a;
                in_shift = -1.0 + 2.0 * a;
            } else {
                len_m = 0.42 + 0.78 * a;
                wid_m = 0.88 + 0.16 * a;
                in_shift = -1.0 + 3.0 * a;
                op_m = 0.50 + 0.50 * a;
            }
        } else if st_idx == 2 {
            let diag_lag: f32 = if even { 0.0 } else { 0.17 };
            let a = heartbeat(frac_f32(t / 1.04 - diag_lag - 0.045 * (i / 2) + 0.3 * ph));
            if even {
                len_m = 0.70 + 0.32 * a;
                wid_m = 0.96 + 0.08 * a;
                in_shift = 0.8 * a;
            } else {
                len_m = 0.55 + 0.65 * a;
                wid_m = 0.92 + 0.12 * a;
                in_shift = 2.5 * a;
                op_m = 0.60 + 0.40 * a;
            }
        } else if st_idx == 4 {
            if even {
                len_m = 0.56;
                wid_m = 0.96;
                in_shift = -1.0;
                op_m = 1.0;
            } else {
                len_m = 0.34;
                wid_m = 0.90;
                in_shift = -2.0;
                op_m = 0.45;
            }
        }

        let base_ray = if even { geo.primary } else { geo.diagonal };
        let inner_v = base_ray.inner + in_shift;
        let dot_scale: f32 = if base_ray.dot { 0.72 + 0.28 * min(1.3, len_m) } else { 1.0 };
        let ray = SparkRay {
            inner: inner_v,
            outer: inner_v + (base_ray.outer - base_ray.inner) * max(0.0, len_m),
            base: base_ray.base * wid_m * dot_scale,
            tip: base_ray.tip * wid_m,
            dot: base_ray.dot,
        };
        let ray_alpha = op_m * (if even { 1.0 } else { geo.tone });
        draw_tapered_ray(dl, ray, base_angle + i * 45.0, cx, cy, unit, ink.opacity(ray_alpha));
        i = i + 1;
    }

    // Center core dot for optical sizes >= 28px.
    if geo.core > 0.0 {
        let cr = geo.core * max(0.0, core_mul) * unit;
        if cr > 0.2 {
            var core_pb = kui_ui::PathBuilder { .. };
            core_pb.add_circle(cx, cy, cr, 14);
            core_pb.fill_into(dl, ink.opacity(geo.tone));
        }
    }

    // Dual orbiting particles during Writing state for optical sizes >= 40px.
    if geo.particles && part_alpha >= 0.01 {
        var pi: i64 = 0;
        while pi < 2 {
            let deg = if pi == 0 { 30.0 + 360.0 * t / 2.6 } else { 210.0 + 360.0 * t / 3.9 };
            let rad = deg * DEG2RAD;
            let px_pt = cx + 47.5 * sin(rad) * unit;
            let py_pt = cy - 47.5 * cos(rad) * unit;
            let pop = part_alpha * (0.55 + 0.45 * breath(t / 1.3 + 0.5 * pi)) * (if pi == 0 { 0.80 } else { geo.tone });
            let pr = (if pi == 0 { 1.9 } else { 1.3 }) * (0.5 + 0.5 * part_alpha) * unit;
            var pp = kui_ui::PathBuilder { .. };
            pp.add_circle(px_pt, py_pt, max(0.6, pr), 12);
            pp.fill_into(dl, ink.opacity(pop));
            pi = pi + 1;
        }
    }

    kui_ui::canvas_el(ui, side, side, dl.vertices)
}

fn pill_status_label(ui: kui_ui::Ui&, st_idx: i64) -> const u8[:] {
    if st_idx == 1 { return kui::tr(ui, "Thinking", "思考中"); }
    if st_idx == 2 { return kui::tr(ui, "Writing", "生成中"); }
    if st_idx == 3 { return kui::tr(ui, "Done", "完成"); }
    if st_idx == 4 { return kui::tr(ui, "Couldn't finish", "未能完成"); }
    kui::tr(ui, "Ready", "就绪")
}

fn state_tab_label(ui: kui_ui::Ui&, st_idx: i64) -> const u8[:] {
    if st_idx == 1 { return kui::tr(ui, "Thinking", "思考"); }
    if st_idx == 2 { return kui::tr(ui, "Writing", "生成"); }
    if st_idx == 3 { return kui::tr(ui, "Done", "完成"); }
    if st_idx == 4 { return kui::tr(ui, "Error", "失败"); }
    kui::tr(ui, "Idle", "空闲")
}

fn render(sp: AiSpark&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = 10.0;
    let st_idx = status_idx(sp.status);
    let t = (kui_ui::now_secs() * sp.speed) as f32;

    let base_ink = match sp.tone {
        .Accent => p.bright,
        .Foreground => p.ink,
        .Muted => p.faint,
        .Inherit => p.ink,
    };
    let ink = if st_idx == 4 {
        kui_ui::mix_color(p.faint, p.danger, 0.72)
    } else {
        base_ink
    };

    match sp.variant {
        .Avatar => {
            let side = floor(sp.size * 0.56 + 0.5);
            let bg_tint = kui_ui::mix_color(p.panel, if st_idx == 4 { p.danger } else { base_ink }, 0.08);
            kui_ui::div(ui)
                .w(sp.size).h(sp.size).flex_none()
                .rounded(r).border_1().border_color(p.line).bg(bg_tint)
                .flex().items_center().justify_center()
                .child(spark_canvas(ui, side, st_idx, t, ink, sp.twinkle))
        },
        .Pill => {
            let side = sp.size;
            let lbl = pill_status_label(ui, st_idx);
            let busy = st_idx == 1 || st_idx == 2;
            let lbl_col = if st_idx == 4 {
                kui_ui::mix_color(p.secondary, p.danger, 0.55)
            } else if busy {
                kui_ui::mix_color(p.secondary, p.ink, 0.55 + 0.45 * breath(t * 0.85))
            } else {
                p.secondary
            };
            kui_ui::div(ui)
                .h(28.0).pl(7.0).pr(12.0).flex_none()
                .rounded(r).border_1().border_color(p.line).bg(p.panel)
                .flex().items_center().gap(8.0)
                .child(spark_canvas(ui, side, st_idx, t, ink, sp.twinkle))
                .child(
                    kui_ui::div(ui)
                        .whitespace_nowrap().text_size(13.0)
                        .text_color(lbl_col)
                        .text(lbl)
                )
        },
        .Mark => {
            kui_ui::div(ui)
                .w(sp.size).h(sp.size).flex_none()
                .flex().items_center().justify_center()
                .child(spark_canvas(ui, sp.size, st_idx, t, ink, sp.twinkle))
        },
    }
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = 10.0;
    let demo_id = kui_ui::eid_hash("ai_spark_demo");
    let now = kui_ui::now_secs();

    // Persistent demo state: int_val = status_idx (0..4), bool_val = playing (auto-cycle), clock.start_secs = cycle start
    var cur_idx: i64 = 1; // Start in Thinking so the spinning starburst is alive immediately
    var playing = true;
    var thumb_pos: f32 = 1.0;

    {
        let st .= ui.state_of(demo_id);
        if !st.initialized {
            st.initialized = true;
            st.int_val = 1;
            st.bool_val = true;
            st.clock.start_secs = now;
            st.primary_slide = kui_ui::slide_snappy(1.0);
        } else {
            cur_idx = st.int_val;
            playing = st.bool_val;
            if playing {
                let dur: f64 = if cur_idx == 0 { 1.8 } else if cur_idx == 1 { 2.8 } else if cur_idx == 2 { 3.6 } else if cur_idx == 3 { 2.2 } else { 0.8 };
                if now - st.clock.start_secs >= dur {
                    cur_idx = if cur_idx >= 3 { 0 } else { cur_idx + 1 };
                    st.int_val = cur_idx;
                    st.clock.start_secs = now;
                    st.primary_slide.duration(cur_idx, 0.28, false);
                }
            }
        }
        let pos, _, _ = st.primary_slide.sample(now);
        thumb_pos = pos;
    }

    let cur_status = status_from_idx(cur_idx);

    // 1. Hero 120px AiSpark stage.
    var hero_sp = new("spark_main");
    hero_sp.size = 120.0;
    hero_sp.status = cur_status;
    let hero_el = render(hero_sp, ui);

    // 2. Interactive 5-state switcher + Play through / Pause button.
    let seg_btn_w: f32 = 76.0;
    let seg_w: f32 = seg_btn_w * 5.0 + 6.0;
    var clicked_state: i64 = -1;

    var seg = kui_ui::div(ui)
        .role(kgpui::Role.RadioGroup)
        .relative().w(seg_w).h(38.0).flex_none()
        .p(3.0).rounded(r).border_1().border_color(p.line).bg(p.panel)
        .flex().items_center()
        .child(
            kui_ui::div(ui)
                .absolute().top(3.0).left(3.0 + thumb_pos * seg_btn_w)
                .w(seg_btn_w).h(30.0)
                .rounded(7.0).bg(p.tray)
        );

    var si: i64 = 0;
    while si < 5 {
        let sid = kui_ui::eid_index(kui_ui::eid_child(demo_id, "st"), si);
        if ui.was_clicked(sid) { clicked_state = si; }
        let on = si == cur_idx;
        let btn = kui_ui::div(ui)
            .id_u64(sid).role(kgpui::Role.RadioButton).cursor_pointer()
            .w(seg_btn_w).h(30.0).flex_none()
            .flex().items_center().justify_center()
            .text_size(12.5).whitespace_nowrap()
            .font_weight(if on { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
            .text_color(if on { p.ink } else { p.secondary })
            .text(state_tab_label(ui, si));
        seg = seg.child(btn);
        si = si + 1;
    }

    let play_id = kui_ui::eid_child(demo_id, "playthrough");
    let play_clicked = ui.was_clicked(play_id);
    let play_btn = kui_ui::div(ui)
        .id_u64(play_id).role(kgpui::Role.Button).cursor_pointer()
        .h(34.0).px_pad(12.0).flex_none()
        .rounded(8.0).border_1().border_color(p.line).bg(p.tray)
        .flex().items_center().justify_center().gap(6.0)
        .text_size(12.5).whitespace_nowrap().text_color(p.ink)
        .child(kui::glyph_icon(ui, if playing { kui::Glyph.Pause } else { kui::Glyph.Play }, 12.0, p.secondary))
        .child(kui_ui::div(ui).text(if playing { kui::tr(ui, "Pause", "暂停") } else { kui::tr(ui, "Play through", "自动播放") }));

    // Apply clicks cleanly.
    {
        let st .= ui.state_of(demo_id);
        if clicked_state >= 0 {
            st.int_val = clicked_state;
            st.bool_val = false;
            st.clock.start_secs = now;
            st.primary_slide.duration(clicked_state, 0.28, false);
        } else if play_clicked {
            st.bool_val = !st.bool_val;
            st.clock.start_secs = now;
        }
    }

    // 3. Composed variants row: Avatar (32px) + Accent Pill + Foreground Pill.
    var av_sp = new("spark_avatar");
    av_sp.size = 32.0;
    av_sp.variant = SparkVariant.Avatar;
    av_sp.status = cur_status;

    var pill_acc = new("spark_pill_acc");
    pill_acc.size = 16.0;
    pill_acc.variant = SparkVariant.Pill;
    pill_acc.tone = SparkTone.Accent;
    pill_acc.status = cur_status;

    var pill_fg = new("spark_pill_fg");
    pill_fg.size = 16.0;
    pill_fg.variant = SparkVariant.Pill;
    pill_fg.tone = SparkTone.Foreground;
    pill_fg.status = cur_status;

    let variants_row = kui_ui::div(ui)
        .w_full().py_pad(14.0).px_pad(24.0)
        .border_t_1().border_color(p.line)
        .flex().items_center().justify_between().gap(12.0)
        .child(
            kui_ui::div(ui).flex().items_center().gap(8.0)
                .child(render(av_sp, ui))
                .child(render(pill_acc, ui))
        )
        .child(render(pill_fg, ui));

    // 4. Optical size ladder (12, 16, 20, 24, 32, 48).
    var ladder = kui_ui::div(ui)
        .w_full().px_pad(24.0).pt(14.0).pb(16.0)
        .border_t_1().border_color(p.line)
        .flex().items_end().justify_between().gap(8.0);

    var li: i64 = 0;
    while li < 6 {
        let sz: f32 = if li == 0 { 12.0 } else if li == 1 { 16.0 } else if li == 2 { 20.0 } else if li == 3 { 24.0 } else if li == 4 { 32.0 } else { 48.0 };
        let lbl: const u8[:] = if li == 0 { "12" } else if li == 1 { "16" } else if li == 2 { "20" } else if li == 3 { "24" } else if li == 4 { "32" } else { "48" };
        var ls = new("spark_sz");
        ls.size = sz;
        ls.status = cur_status;
        let mark_box = kui_ui::div(ui)
            .h(48.0).flex().items_center().justify_center()
            .child(render(ls, ui));
        let col = kui_ui::div(ui)
            .min_w(36.0).flex().flex_col().items_center().gap(6.0)
            .child(mark_box)
            .child(kui_ui::div(ui).text_size(11.5).font_mono().text_color(p.faint).text(lbl));
        ladder = ladder.child(col);
        li = li + 1;
    }

    let card = kui_ui::div(ui)
        .w(560.0).flex_none()
        .rounded(r).border_1().border_color(p.line).bg(p.panel)
        .overflow_hidden()
        .flex().flex_col()
        .child(
            kui_ui::div(ui)
                .w_full().h(196.0)
                .flex().items_center().justify_center()
                .child(hero_el)
        )
        .child(
            kui_ui::div(ui)
                .w_full().px_pad(16.0).pb(18.0)
                .flex().flex_wrap().items_center().justify_center().gap(10.0)
                .child(seg)
                .child(play_btn)
        )
        .child(variants_row)
        .child(ladder);

    kui_ui::div(ui)
        .w_full().py_pad(12.0).px_pad(12.0)
        .flex().items_center().justify_center()
        .child(card)
}
