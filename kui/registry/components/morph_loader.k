// A compact status mark with interruptible, curved stroke transitions.
// Direct pure-K port of upstream KUI `registry/src/components/morph_loader.rs`
// and `apps/story/src/extra_story/loader.rs`.

namespace kui_morph_loader;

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
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;

enum LoaderVariant {
    Dots,
    Bars,
    Ring,
    Square,
}

enum LoaderStatus {
    Loading,
    Success,
    Error,
}

struct Stroke {
    cx: f32,
    cy: f32,
    length: f32,
    angle: f32,
    bend: f32,
    width: f32,
    opacity: f32,
}

fn make_line(ax: f32, ay: f32, bx: f32, by: f32, w: f32) -> Stroke {
    let dx = bx - ax;
    let dy = by - ay;
    let len = sqrt(dx * dx + dy * dy);
    let ang = atan2(dy, dx) * 57.2957795;
    return Stroke {
        cx: (ax + bx) * 0.5,
        cy: (ay + by) * 0.5,
        length: len,
        angle: ang,
        bend: 0.0,
        width: w,
        opacity: 1.0,
    };
}

fn target_strokes(variant: LoaderVariant, status: LoaderStatus, w: f32) -> Stroke[4] {
    match status {
        Success => {
            return [
                make_line(5.0, 12.5, 7.6, 15.1, w),
                make_line(7.6, 15.1, 10.2, 17.7, w),
                make_line(10.2, 17.7, 14.6, 12.6, w),
                make_line(14.6, 12.6, 19.0, 7.5, w),
            ];
        },
        Error => {
            return [
                make_line(6.5, 6.5, 12.0, 12.0, w),
                make_line(12.0, 12.0, 17.5, 17.5, w),
                make_line(17.5, 6.5, 12.0, 12.0, w),
                make_line(12.0, 12.0, 6.5, 17.5, w),
            ];
        },
        Loading => {
            match variant {
                Dots => {
                    return [
                        Stroke { cx: 5.0, cy: 12.0, length: 0.01, angle: 0.0, bend: 0.0, width: 4.0, opacity: 1.0 },
                        Stroke { cx: 12.0, cy: 12.0, length: 0.01, angle: 0.0, bend: 0.0, width: 4.0, opacity: 1.0 },
                        Stroke { cx: 19.0, cy: 12.0, length: 0.01, angle: 0.0, bend: 0.0, width: 4.0, opacity: 1.0 },
                        Stroke { cx: 12.0, cy: 12.0, length: 0.01, angle: 0.0, bend: 0.0, width: 0.0, opacity: 0.0 },
                    ];
                },
                Bars => {
                    return [
                        make_line(4.5, 6.0, 4.5, 18.0, 3.0),
                        make_line(9.5, 6.0, 9.5, 18.0, 3.0),
                        make_line(14.5, 6.0, 14.5, 18.0, 3.0),
                        make_line(19.5, 6.0, 19.5, 18.0, 3.0),
                    ];
                },
                Ring => {
                    let c32: f32 = cos(32.0 * 0.017453292) as f32;
                    let s32: f32 = sin(32.0 * 0.017453292) as f32;
                    let cr: f32 = 8.5 * c32;
                    let arc_len: f32 = 17.0 * s32;
                    let b: f32 = 1.0 / 8.5;
                    let angs: f32[4] = [0.0, 90.0, 180.0, 270.0];
                    var out: Stroke[4] = [
                        Stroke { .. }, Stroke { .. }, Stroke { .. }, Stroke { .. }
                    ];
                    for i in 0..4 {
                        let dir: f32 = (angs[i] - 90.0) * 0.017453292;
                        out[i] = Stroke {
                            cx: 12.0 + cr * cos(dir),
                            cy: 12.0 + cr * sin(dir),
                            length: arc_len,
                            angle: angs[i],
                            bend: b,
                            width: w,
                            opacity: 1.0,
                        };
                    }
                    return out;
                },
                Square => {
                    return [
                        make_line(5.0, 5.0, 19.0, 5.0, w),
                        make_line(19.0, 5.0, 19.0, 19.0, w),
                        make_line(19.0, 19.0, 5.0, 19.0, w),
                        make_line(5.0, 19.0, 5.0, 5.0, w),
                    ];
                },
            }
        },
    }
}

fn smooth_step(v: f32) -> f32 {
    let t = kui_ui::clamp01(v);
    return t * t * (3.0 - 2.0 * t);
}

fn square_turn(t: f32) -> f32 {
    let turns = t / 0.9;
    let fl = floor(turns);
    let fr = turns - fl;
    return (fl + smooth_step(min(1.0, fr / 0.8))) * 90.0;
}

fn lerp_angle(a: f32, b: f32, t: f32, period: f32) -> f32 {
    let adj = b + floor(((a - b) / period) + 0.5) * period;
    return a + (adj - a) * t;
}

fn interp_stroke(a: Stroke, b: Stroke, t: f32) -> Stroke {
    let period: f32 = if abs(b.bend) < 0.004 && abs(a.bend) < 0.004 { 180.0 } else { 360.0 };
    return Stroke {
        cx: a.cx + (b.cx - a.cx) * t,
        cy: a.cy + (b.cy - a.cy) * t,
        length: a.length + (b.length - a.length) * t,
        angle: lerp_angle(a.angle, b.angle, t, period),
        bend: a.bend + (b.bend - a.bend) * t,
        width: a.width + (b.width - a.width) * t,
        opacity: a.opacity + (b.opacity - a.opacity) * t,
    };
}

fn variant_from_int(v: i64) -> LoaderVariant {
    if v == 1 { return LoaderVariant.Bars; }
    if v == 2 { return LoaderVariant.Ring; }
    if v == 3 { return LoaderVariant.Square; }
    return LoaderVariant.Dots;
}

fn status_from_int(s: i64) -> LoaderStatus {
    if s == 1 { return LoaderStatus.Success; }
    if s == 2 { return LoaderStatus.Error; }
    return LoaderStatus.Loading;
}

fn paint_morph_canvas(
    ui: kui_ui::Ui&,
    side: f32,
    strokes: Stroke[4],
    rotation_deg: f32,
    scale: f32,
    ink: kgpui::Hsla,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let unit = side / 24.0;
    let r_rad = rotation_deg * 0.017453292;
    let r_sin = sin(r_rad);
    let r_cos = cos(r_rad);

    for i in 0..4 {
        let st = strokes[i];
        let col = ink.opacity(kui_ui::clamp01(st.opacity));
        let w = max(0.0, st.width) * unit * scale;
        if w <= 0.01 || col.a <= 0.005 { continue; }

        let half = max(0.01, st.length) * 0.5;
        let s_rad = st.angle * 0.017453292;
        let s_sin = sin(s_rad);
        let s_cos = cos(s_rad);

        let fx0 = (st.cx - s_cos * half - 12.0) * scale;
        let fy0 = (st.cy - s_sin * half - 12.0) * scale;
        let tx0 = (st.cx + s_cos * half - 12.0) * scale;
        let ty0 = (st.cy + s_sin * half - 12.0) * scale;

        let p_from = kgpui::Point { x: (12.0 + fx0 * r_cos - fy0 * r_sin) * unit, y: (12.0 + fx0 * r_sin + fy0 * r_cos) * unit };
        let p_to = kgpui::Point { x: (12.0 + tx0 * r_cos - ty0 * r_sin) * unit, y: (12.0 + tx0 * r_sin + ty0 * r_cos) * unit };

        pb.reset();
        pb.move_to(p_from);
        if abs(st.bend) >= 0.004 && st.length > 0.2 {
            // Subdivide circular arc matching curvature `bend = 1/R`
            let rad = 1.0 / abs(st.bend);
            let chord = st.length;
            let sag_sq = max(0.0, rad * rad - half * half);
            let sag = rad - sqrt(sag_sq);
            let sign_b: f32 = if st.bend > 0.0 { 1.0 } else { -1.0 };
            let nx = -s_sin * sign_b;
            let ny = s_cos * sign_b;
            let segs: i64 = 10;
            for k in 1..segs + 1 {
                let u: f32 = (k as f32) / segs;
                let s_off = (u - 0.5) * chord;
                let h_off = 4.0 * u * (1.0 - u) * sag;
                let gx = (st.cx + s_cos * s_off + nx * h_off - 12.0) * scale;
                let gy = (st.cy + s_sin * s_off + ny * h_off - 12.0) * scale;
                pb.line_to(kgpui::Point {
                    x: (12.0 + gx * r_cos - gy * r_sin) * unit,
                    y: (12.0 + gx * r_sin + gy * r_cos) * unit,
                });
            }
        } else {
            pb.line_to(p_to);
        }
        pb.stroke_into(dl, w, col, false);

        // Rounded endcaps (circles at from and to)
        let cap_r = w * 0.5;
        pb.reset();
        pb.add_circle(p_from.x, p_from.y, cap_r, 12);
        pb.fill_into(dl, col);
        pb.reset();
        pb.add_circle(p_to.x, p_to.y, cap_r, 12);
        pb.fill_into(dl, col);
    }

    return kui_ui::canvas_el(ui, side, side, dl.vertices);
}

struct MorphLoader {
    id: u8[..64],
    size: f32,
    stroke_width: f32,
    tone: bool,
    variant: LoaderVariant,
    status: LoaderStatus,
}

fn new(id: const u8[:], size: f32 = 24.0, variant: LoaderVariant = LoaderVariant.Dots, status: LoaderStatus = LoaderStatus.Loading) -> MorphLoader {
    var mid: u8[..64] = [];
    mid.append(id);
    return MorphLoader {
        id: mid,
        size: max(8.0, size),
        stroke_width: 2.5,
        tone: true,
        variant: variant,
        status: status,
    };
}

fn render(ml: const MorphLoader&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let reduced = kui::disabled_motion();
    let eid = kui_ui::eid_hash(ml.id);

    let v_idx: i64 = match ml.variant { Dots => 0, Bars => 1, Ring => 2, Square => 3 };
    let s_idx: i64 = match ml.status { Loading => 0, Success => 1, Error => 2 };
    let cur_key: i64 = s_idx * 4 + v_idx;

    var prev_key = cur_key;
    var morph_t: f32 = 1.0;
    var loop_t: f32 = 0.0;
    var pop_age: f32 = 10.0;
    {
        let st .= ui.state_of(eid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = cur_key;
            st.float_val = cur_key;
            st.primary_slide = kui_ui::slide_new(1.0);
            st.clock.restart(false);
            st.clock2.stop();
        } else if st.int_val != cur_key {
            st.float_val = st.int_val;
            st.int_val = cur_key;
            st.primary_slide.reset(0.0);
            let dur: f32 = if s_idx != 0 { 0.52 } else { 0.46 };
            st.primary_slide.duration(1.0, dur, reduced);
            if s_idx != 0 {
                st.clock2.restart(reduced);
            } else {
                st.clock2.stop();
            }
        }
        prev_key = (st.float_val + 0.5) as i64;
        let mv, m_act = st.primary_slide.value(reduced);
        morph_t = kui_ui::clamp01(mv);
        loop_t = if reduced { 0.0 } else { st.clock.age(false) };
        pop_age = if s_idx != 0 && !reduced { st.clock2.age(false) } else { 10.0 };
        if m_act || (s_idx == 0 && !reduced) || (pop_age < 0.45 && !reduced) {
            ui.request_animation_frame();
        }
    }

    let from_st = target_strokes(variant_from_int(prev_key % 4), status_from_int(prev_key / 4), ml.stroke_width);
    let to_st = target_strokes(ml.variant, ml.status, ml.stroke_width);

    var draw_st: Stroke[4] = [Stroke { .. }, Stroke { .. }, Stroke { .. }, Stroke { .. }];
    let tau: f32 = 6.2831853;
    let pi_f: f32 = 3.1415926;
    for i in 0..4 {
        let stag_t = if s_idx != 0 { kui_ui::clamp01((morph_t - i * 0.06) / 0.82) } else { morph_t };
        var st = interp_stroke(from_st[i], to_st[i], stag_t);
        if s_idx == 0 && !reduced {
            match ml.variant {
                Dots => {
                    if i < 3 {
                        let wv = max(0.0, sin((loop_t / 0.9) * tau - 0.8 * i));
                        st.cy = st.cy - 3.2 * wv;
                        st.width = st.width + 0.6 * wv;
                    }
                },
                Bars => {
                    let wv = 0.5 + 0.5 * sin((loop_t / 0.95) * tau - 0.7 * i);
                    st.length = st.length - 7.5 * (1.0 - wv);
                },
                Ring => {
                    let wv = sin(loop_t * tau / 1.4);
                    st.length = st.length - 3.2 * (0.5 + 0.5 * wv);
                },
                Square => {
                    let fr = (loop_t / 0.9) - floor(loop_t / 0.9);
                    let wv = sin(smooth_step(min(1.0, fr / 0.8)) * pi_f);
                    st.length = st.length - 8.0 * wv;
                },
            }
        }
        draw_st[i] = st;
    }

    var rot: f32 = 0.0;
    if s_idx == 0 && !reduced {
        match ml.variant {
            Ring => { rot = loop_t * 330.0; },
            Square => { rot = square_turn(loop_t); },
            _ => { rot = 0.0; },
        }
    }

    var sc: f32 = 1.0;
    if pop_age < 0.42 && !reduced {
        let ph = pop_age / 0.42;
        if ph < 0.35 {
            sc = 1.0 + 0.14 * kui_ui::ease(ph / 0.35);
        } else {
            sc = 1.14 - 0.14 * kui_ui::standard_ease((ph - 0.35) / 0.65);
        }
    }

    let accent = kui::theme_global().tokens.colors.accent;
    let ink_col = if !ml.tone {
        accent
    } else {
        match ml.status {
            Loading => accent,
            Success => p.success,
            Error => p.danger,
        }
    };

    return kui_ui::div(ui)
        .id(ml.id)
        .flex_none()
        .size(ml.size)
        .child(paint_morph_canvas(ui, ml.size, draw_st, rot, sc, ink_col));
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r_surf = kui::surface_radius();
    let reduced = kui::disabled_motion();
    let state_eid = kui_ui::eid_hash("morph-loader-demo-state");

    let sh_ids: const u8[:][4] = ["loader-dots", "loader-bars", "loader-ring", "loader-square"];
    let sh_en: const u8[:][4] = ["Dots", "Bars", "Ring", "Square"];
    let sh_zh: const u8[:][4] = ["圆点", "竖条", "圆环", "方形"];
    let suc_eid = kui_ui::eid_hash("loader-success");
    let fail_eid = kui_ui::eid_hash("loader-fail");

    var sel_var: i64 = 0;
    var cur_stat: i64 = 0;
    {
        let st .= ui.state_of(state_eid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = 0;
            st.float_val = 0.0;
        }
        sel_var = st.int_val;
        cur_stat = (st.float_val + 0.5) as i64;

        for i in 0..4 {
            if ui.was_clicked(kui_ui::eid_hash(sh_ids[i])) {
                sel_var = i;
                cur_stat = 0;
                st.clock.stop();
            }
        }
        if cur_stat == 0 {
            if ui.was_clicked(suc_eid) {
                cur_stat = 1;
                st.clock.restart(false);
            } else if ui.was_clicked(fail_eid) {
                cur_stat = 2;
                st.clock.restart(false);
            }
        } else {
            let age = st.clock.age(false);
            if age >= 1.7 {
                cur_stat = 0;
                st.clock.stop();
            } else if !reduced {
                ui.request_animation_frame();
            }
        }
        st.int_val = sel_var;
        st.float_val = cur_stat;
    }

    let loader = new("morph-loader", 72.0, variant_from_int(sel_var), status_from_int(cur_stat));
    let loader_el = render(loader, ui);

    var shapes = kui_ui::div(ui)
        .flex_none()
        .h(36.0)
        .p(2.0)
        .rounded(r_surf)
        .border_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(2.0);
    for i in 0..4 {
        let seid = kui_ui::eid_hash(sh_ids[i]);
        let is_sel = sel_var == i;
        shapes = shapes.child(
            kui_ui::div(ui)
                .id(sh_ids[i])
                .flex_none()
                .h(30.0)
                .px_pad(12.0)
                .rounded(r_surf)
                .bg(if is_sel { p.tray } else if ui.is_hovered(seid) { p.hover } else { kui_ui::transparent_black() })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_center()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, sh_en[i], sh_zh[i]))
                        .text_size(13.0)
                        .text_color(if is_sel { p.ink } else { p.secondary })
                        .whitespace_nowrap()
                )
        );
    }

    let enabled = cur_stat == 0;
    let actions = kui_ui::div(ui)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .id_u64(suc_eid)
                .flex_none()
                .h(36.0)
                .px_pad(14.0)
                .rounded(r_surf)
                .border_1()
                .border_color(p.line)
                .bg(if enabled && ui.is_hovered(suc_eid) { p.hover } else { kui_ui::transparent_black() })
                .opacity(if enabled { 1.0 } else { 0.45 })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Succeed", "成功"))
                        .text_size(13.0)
                        .text_color(p.ink)
                        .whitespace_nowrap()
                )
        )
        .child(
            kui_ui::div(ui)
                .id_u64(fail_eid)
                .flex_none()
                .h(36.0)
                .px_pad(14.0)
                .rounded(r_surf)
                .border_1()
                .border_color(p.line)
                .bg(if enabled && ui.is_hovered(fail_eid) { p.hover } else { kui_ui::transparent_black() })
                .opacity(if enabled { 1.0 } else { 0.45 })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Fail", "失败"))
                        .text_size(13.0)
                        .text_color(p.ink)
                        .whitespace_nowrap()
                )
        );

    return kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .justify_center()
        .gap(20.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .max_w(480.0)
                .h(200.0)
                .flex_row()
                .items_center()
                .justify_center()
                .child(loader_el)
        )
        .child(
            kui_ui::div(ui)
                .flex_row()
                .flex_wrap()
                .items_center()
                .justify_center()
                .gap(10.0)
                .child(shapes)
                .child(actions)
        );
}
