// ImageReveal — 2x2 progressive diffusion-step image reveal with Queued/Live/Done/Error modes.
// Source-to-source pure-K port of KUI `components/image_reveal.rs` and `extra_story/image_reveal.rs`.

namespace kui_image_reveal;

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
import foundation.init;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;

let STEPS: i64 = 30;
let LEAD_IN_SECS: f32 = 0.40;
let STEP_SECS: f32 = 0.153;
let TOTAL_SECS: f32 = 4.99;

enum Mode {
    Live,
    Queued,
    Done,
    Error,
}

struct State {
    id_str: const u8[:],
    mode: Mode = Mode.Live,
}

fn new(id: const u8[:] = "kui-image-reveal") -> State {
    State {
        id_str: id,
        mode: Mode.Live,
    }
}

fn fill_r(dl: kui_ui::DrawList&, pb: kui_ui::PathBuilder&, x: f32, y: f32, w: f32, h: f32, col: kgpui::Hsla) {
    pb.reset();
    pb.add_rect(x, y, w, h);
    pb.fill_into(dl, col);
}

fn fill_rr(dl: kui_ui::DrawList&, pb: kui_ui::PathBuilder&, x: f32, y: f32, w: f32, h: f32, r: f32, col: kgpui::Hsla) {
    pb.reset();
    pb.add_rounded_rect(x, y, w, h, r, r);
    pb.fill_into(dl, col);
}

fn hash01(seed: i64) -> f32 {
    var x = (seed * 374761393 + 668265263) & 0x7fffffff;
    x = ((x ^ (x >> 13)) * 1274126177) & 0x7fffffff;
    let u = ((x ^ (x >> 16)) & 0x7fff) as f32;
    u / 32767.0
}

fn tile_name(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "A quiet room", "安静的房间"); }
    if idx == 1 { return kui::tr(ui, "A family drawing room", "家庭起居室"); }
    if idx == 2 { return kui::tr(ui, "The Pantheon in Rome", "罗马万神庙"); }
    kui::tr(ui, "The interior of a church", "教堂内部")
}

fn mode_label(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "Live", "实时"); }
    if idx == 1 { return kui::tr(ui, "Queued", "排队中"); }
    if idx == 2 { return kui::tr(ui, "Done", "已完成"); }
    kui::tr(ui, "Error", "失败")
}

fn paint_interior_scene(dl: kui_ui::DrawList&, pb: kui_ui::PathBuilder&, tile: i64, s: f32) {
    if tile == 0 {
        fill_r(dl, pb, 0.0, 0.0, s, s * 0.72, kui_ui::rgb(0xdfd5c6));
        fill_r(dl, pb, 0.0, s * 0.72, s, s * 0.28, kui_ui::rgb(0xa48563));
        let wx = s * 0.56;
        let wy = s * 0.16;
        let ww = s * 0.28;
        let wh = s * 0.46;
        fill_rr(dl, pb, wx, wy, ww, wh, ww * 0.48, kui_ui::rgb(0xfbf1de));
        fill_r(dl, pb, wx, wy + wh * 0.45, ww, wh * 0.55, kui_ui::rgb(0xfbf1de));
        fill_r(dl, pb, wx + ww * 0.5 - 1.5, wy, 3.0, wh, kui_ui::rgb(0xcabaa5));
        fill_r(dl, pb, wx, wy + wh * 0.55, ww, 3.0, kui_ui::rgb(0xcabaa5));
        pb.reset();
        pb.move_to(kgpui::Point { x: wx, y: wy + wh });
        pb.line_to(kgpui::Point { x: wx + ww, y: wy + wh });
        pb.line_to(kgpui::Point { x: s * 0.44, y: s });
        pb.line_to(kgpui::Point { x: s * 0.10, y: s });
        pb.close();
        pb.fill_into(dl, kui_ui::rgba(0xfff4d644));
        fill_rr(dl, pb, s * 0.14, s * 0.64, s * 0.46, s * 0.06, 2.0, kui_ui::rgb(0x7c593c));
        fill_r(dl, pb, s * 0.18, s * 0.70, 5.0, s * 0.12, kui_ui::rgb(0x5c402a));
        fill_r(dl, pb, s * 0.52, s * 0.70, 5.0, s * 0.12, kui_ui::rgb(0x5c402a));
        fill_rr(dl, pb, s * 0.22, s * 0.52, s * 0.09, s * 0.12, 8.0, kui_ui::rgb(0xc8beae));
    } else if tile == 1 {
        fill_r(dl, pb, 0.0, 0.0, s, s * 0.70, kui_ui::rgb(0x576359));
        fill_r(dl, pb, 0.0, s * 0.70, s, s * 0.30, kui_ui::rgb(0x7e5a3c));
        let fx = s * 0.30;
        let fw = s * 0.40;
        fill_rr(dl, pb, fx, s * 0.44, fw, s * 0.26, 2.0, kui_ui::rgb(0xe3dad0));
        fill_rr(dl, pb, fx + fw * 0.20, s * 0.52, fw * 0.60, s * 0.18, 4.0, kui_ui::rgb(0x282320));
        fill_rr(dl, pb, fx + fw * 0.38, s * 0.61, fw * 0.24, s * 0.08, 6.0, kui_ui::rgb(0xe88d42));
        fill_rr(dl, pb, fx + fw * 0.18, s * 0.12, fw * 0.64, s * 0.30, fw * 0.30, kui_ui::rgb(0xc8a462));
        fill_rr(dl, pb, fx + fw * 0.22, s * 0.15, fw * 0.56, s * 0.26, fw * 0.26, kui_ui::rgb(0xcfd4cf));
        fill_rr(dl, pb, s * 0.14, s * 0.76, s * 0.72, s * 0.18, 4.0, kui_ui::rgb(0x9b4f3d));
        fill_rr(dl, pb, s * 0.07, s * 0.54, s * 0.20, s * 0.22, 8.0, kui_ui::rgb(0xc69664));
        fill_rr(dl, pb, s * 0.73, s * 0.54, s * 0.20, s * 0.22, 8.0, kui_ui::rgb(0xc69664));
    } else if tile == 2 {
        fill_r(dl, pb, 0.0, 0.0, s, s, kui_ui::rgb(0x3a322b));
        fill_rr(dl, pb, -s * 0.10, -s * 0.18, s * 1.20, s * 0.76, s * 0.55, kui_ui::rgb(0x5b4d3f));
        fill_rr(dl, pb, s * 0.04, -s * 0.06, s * 0.92, s * 0.56, s * 0.44, kui_ui::rgb(0x705f4f));
        fill_rr(dl, pb, s * 0.38, s * 0.06, s * 0.24, s * 0.10, s * 0.05, kui_ui::rgb(0xf8ecd2));
        pb.reset();
        pb.move_to(kgpui::Point { x: s * 0.39, y: s * 0.14 });
        pb.line_to(kgpui::Point { x: s * 0.61, y: s * 0.14 });
        pb.line_to(kgpui::Point { x: s * 0.88, y: s * 0.86 });
        pb.line_to(kgpui::Point { x: s * 0.54, y: s * 0.86 });
        pb.close();
        pb.fill_into(dl, kui_ui::rgba(0xffe9bc42));
        fill_r(dl, pb, 0.0, s * 0.74, s, s * 0.26, kui_ui::rgb(0xc5b299));
        for ci in 0..5 {
            let cx = s * (0.10 + (ci as f32) * 0.19);
            fill_r(dl, pb, cx, s * 0.46, s * 0.06, s * 0.29, kui_ui::rgb(0xb89f82));
        }
    } else {
        fill_r(dl, pb, 0.0, 0.0, s, s, kui_ui::rgb(0x2c2b30));
        fill_r(dl, pb, s * 0.16, s * 0.08, s * 0.68, s * 0.68, kui_ui::rgb(0x47454c));
        fill_rr(dl, pb, s * 0.37, s * 0.16, s * 0.26, s * 0.26, s * 0.13, kui_ui::rgb(0xd8a86a));
        fill_rr(dl, pb, s * 0.41, s * 0.20, s * 0.18, s * 0.18, s * 0.09, kui_ui::rgb(0x7099c4));
        fill_rr(dl, pb, s * 0.46, s * 0.25, s * 0.08, s * 0.08, s * 0.04, kui_ui::rgb(0xf8e1a6));
        fill_rr(dl, pb, s * 0.35, s * 0.46, s * 0.10, s * 0.24, s * 0.05, kui_ui::rgb(0xc6985e));
        fill_rr(dl, pb, s * 0.55, s * 0.46, s * 0.10, s * 0.24, s * 0.05, kui_ui::rgb(0xc6985e));
        fill_r(dl, pb, 0.0, s * 0.74, s, s * 0.26, kui_ui::rgb(0x888178));
        fill_r(dl, pb, s * 0.08, s * 0.77, s * 0.32, s * 0.05, kui_ui::rgb(0x463428));
        fill_r(dl, pb, s * 0.60, s * 0.77, s * 0.32, s * 0.05, kui_ui::rgb(0x463428));
        fill_r(dl, pb, s * 0.06, s * 0.86, s * 0.35, s * 0.06, kui_ui::rgb(0x3a2a20));
        fill_r(dl, pb, s * 0.59, s * 0.86, s * 0.35, s * 0.06, kui_ui::rgb(0x3a2a20));
    }
}

fn render_tile_canvas(
    ui: kui_ui::Ui&,
    tile: i64,
    s: f32,
    progress: f32,
    is_queued: bool,
    is_error: bool,
    step_num: i64,
    p: kui::Paint,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    if !is_queued {
        paint_interior_scene(dl, pb, tile, s);
    } else {
        fill_r(dl, pb, 0.0, 0.0, s, s, p.tray);
    }

    let reveal_y = if is_queued {
        0.0
    } else if is_error {
        s * 0.38
    } else {
        s * kui_ui::clamp01(progress)
    };

    if is_queued || progress < 0.999 || is_error {
        let cells: i64 = 12;
        let cell = s / (cells as f32);
        let tint_a = if tile == 0 {
            kui_ui::rgb(0xc6b8a5)
        } else if tile == 1 {
            kui_ui::rgb(0x6c7268)
        } else if tile == 2 {
            kui_ui::rgb(0x6f5d4e)
        } else {
            kui_ui::rgb(0x4b4c57)
        };
        let tint_b = if tile == 0 {
            kui_ui::rgb(0x9a846b)
        } else if tile == 1 {
            kui_ui::rgb(0x474e47)
        } else if tile == 2 {
            kui_ui::rgb(0x3f362e)
        } else {
            kui_ui::rgb(0x2a2a31)
        };
        for gy in 0..cells {
            let cy = (gy as f32) * cell;
            if cy + cell >= reveal_y - cell * 1.2 {
                let dist = (cy - reveal_y) / (cell * 2.2);
                let cover = if is_queued { 1.0 } else { kui_ui::clamp01(dist + 0.5) };
                if cover > 0.02 {
                    for gx in 0..cells {
                        let sstep: i64 = if is_queued { 0 } else { step_num * 37 };
                        let seed = tile * 4099 + gy * 131 + gx * 17 + sstep;
                        let h1 = hash01(seed);
                        let h2 = hash01(seed + 911);
                        let n_col = kui_ui::mix_color(tint_a, tint_b, h1 * 0.75 + h2 * 0.25);
                        fill_r(dl, pb, (gx as f32) * cell, cy, cell + 0.6, cell + 0.6, n_col.opacity(cover * 0.96));
                    }
                }
            }
        }
        if !is_queued && !is_error && progress > 0.01 && progress < 0.99 {
            fill_r(dl, pb, 0.0, reveal_y - 2.0, s, 4.0, kui_ui::rgba(0xfff6e570));
        }
    }

    fill_r(dl, pb, 0.0, s - 46.0, s, 46.0, kui_ui::rgba(0x0b0d1066));
    if is_error {
        fill_r(dl, pb, 0.0, 0.0, s, s, kui_ui::rgba(0x141518ba));
    }

    kui_ui::canvas_el(ui, s, s, dl.vertices)
}

fn render_progress_ring(ui: kui_ui::Ui&, progress: f32, active: bool) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    pb.add_circle(7.0, 7.0, 5.2, 20);
    pb.stroke_into(dl, 1.5, kui_ui::rgba(0xffffff44));
    if active && progress > 0.01 {
        let pi: f32 = 3.14159265;
        pb.reset();
        pb.add_arc(7.0, 7.0, 5.2, -pi * 0.5, -pi * 0.5 + kui_ui::clamp01(progress) * pi * 2.0, 20);
        pb.stroke_into(dl, 1.8, kui_ui::rgb(0xffffff));
    }
    kui_ui::canvas_el(ui, 14.0, 14.0, dl.vertices)
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let sid = kui_ui::eid_hash(st.id_str);
    let restart_eid = kui_ui::eid_child(sid, "restart");
    let retry_eid = kui_ui::eid_child(sid, "retry");
    let tile2_sid = kui_ui::eid_child(sid, "tile2");
    let mode_base = kui_ui::eid_child(sid, "mode");
    let tile_base = kui_ui::eid_child(sid, "tile");

    var clicked_mode: i64 = -1;
    for mi in 0..4 {
        if ui.was_clicked(kui_ui::eid_index(mode_base, mi)) {
            clicked_mode = mi;
        }
    }
    let clicked_restart = ui.was_clicked(restart_eid);
    let clicked_retry = ui.was_clicked(retry_eid);

    var mode_idx: i64 = 0;
    var elapsed: f32 = 0.0;
    var tile2_retrying = false;
    var tile2_elapsed: f32 = 0.0;
    var needs_raf = false;

    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = 0;
            r.clock.restart(ui.reduced_motion);
            r.float_val = if ui.reduced_motion { TOTAL_SECS } else { 1.9 };
        }
        if clicked_restart {
            r.int_val = 0;
            r.float_val = 0.0;
            r.clock.restart(ui.reduced_motion);
        } else if clicked_mode >= 0 {
            r.int_val = clicked_mode;
            r.float_val = 0.0;
            r.clock.restart(ui.reduced_motion);
        }

        mode_idx = r.int_val;
        if mode_idx == 0 {
            if ui.reduced_motion {
                elapsed = TOTAL_SECS;
            } else {
                let rem_dur = max(0.01, TOTAL_SECS - r.float_val);
                let t, running = r.clock.time(rem_dur, false);
                elapsed = r.float_val + t;
                if running { needs_raf = true; }
            }
        }
    }

    {
        let r2 .= ui.state_of(tile2_sid);
        if clicked_restart || clicked_mode >= 0 {
            r2.bool_val = false;
        }
        if clicked_retry && mode_idx == 3 {
            r2.bool_val = true;
            r2.clock.restart(ui.reduced_motion);
        }
        if r2.bool_val && mode_idx == 3 {
            tile2_retrying = true;
            if ui.reduced_motion {
                tile2_elapsed = TOTAL_SECS;
            } else {
                let t2, run2 = r2.clock.time(TOTAL_SECS, false);
                tile2_elapsed = t2;
                if run2 { needs_raf = true; }
            }
        }
    }

    if needs_raf {
        ui.request_animation_frame();
    }

    if mode_idx == 1 { st.mode = Mode.Queued; }
    else if mode_idx == 2 { st.mode = Mode.Done; }
    else if mode_idx == 3 { st.mode = Mode.Error; }
    else { st.mode = Mode.Live; }

    let container_w = kui_ui::clampf(ui.viewport_w - 48.0, 296.0, 522.0);
    let tile_size = (container_w - 8.0) * 0.5;

    var grid = kui_ui::div(ui).w(container_w).flex().flex_col().gap(8.0);
    for row_i in 0..2 {
        var row_el = kui_ui::div(ui).w(container_w).flex().gap(8.0);
        for col_i in 0..2 {
            let idx = row_i * 2 + col_i;

            var tile_queued = false;
            var tile_error = false;
            var tile_done = false;
            var tile_step: i64 = STEPS;
            var tile_prog: f32 = 1.0;

            if mode_idx == 1 {
                tile_queued = true;
                tile_step = 0;
                tile_prog = 0.0;
            } else if mode_idx == 2 {
                tile_done = true;
            } else if mode_idx == 3 {
                if idx == 2 && !tile2_retrying {
                    tile_error = true;
                    tile_step = 11;
                    tile_prog = 0.38;
                } else if idx == 2 && tile2_retrying {
                    if tile2_elapsed < LEAD_IN_SECS {
                        tile_queued = true;
                        tile_step = 0;
                        tile_prog = 0.0;
                    } else if tile2_elapsed >= TOTAL_SECS {
                        tile_done = true;
                    } else {
                        let st_f = (tile2_elapsed - LEAD_IN_SECS) / STEP_SECS;
                        tile_step = kui_ui::clampf(st_f, 1.0, STEPS as f32) as i64;
                        tile_prog = (tile_step as f32) / (STEPS as f32);
                    }
                } else {
                    tile_done = true;
                }
            } else {
                let eff = elapsed - (idx as f32) * 0.06;
                if eff < LEAD_IN_SECS {
                    tile_queued = true;
                    tile_step = 0;
                    tile_prog = 0.0;
                } else if eff >= TOTAL_SECS {
                    tile_done = true;
                } else {
                    let st_f = (eff - LEAD_IN_SECS) / STEP_SECS;
                    tile_step = kui_ui::clampf(st_f, 1.0, STEPS as f32) as i64;
                    tile_prog = (tile_step as f32) / (STEPS as f32);
                }
            }

            let canvas_view = render_tile_canvas(
                ui, idx, tile_size, tile_prog, tile_queued, tile_error, tile_step, p,
            );
            let tname = tile_name(ui, idx);

            var tile_box = kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(tile_base, idx))
                .relative()
                .w(tile_size)
                .h(tile_size)
                .rounded(10.0)
                .border_1()
                .border_color(p.line)
                .overflow_hidden()
                .aria_label(tname)
                .child(
                    kui_ui::div(ui)
                        .absolute()
                        .top(0.0)
                        .left(0.0)
                        .w(tile_size)
                        .h(tile_size)
                        .child(canvas_view),
                );

            if tile_error {
                let retry_lbl = kui::tr(ui, "Retry", "重试");
                let err_box = kui_ui::div(ui)
                    .absolute()
                    .top(0.0)
                    .left(0.0)
                    .w(tile_size)
                    .h(tile_size)
                    .flex()
                    .flex_col()
                    .items_center()
                    .justify_center()
                    .gap(10.0)
                    .p(14.0)
                    .child(
                        kui_ui::div(ui)
                            .text_size(13.0)
                            .font_medium()
                            .text_color(kui_ui::rgb(0xf8fafc))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Sample failed", "样例生成失败"))),
                    )
                    .child(
                        kui_ui::div(ui)
                            .id_u64(retry_eid)
                            .role(kgpui::Role.Button)
                            .aria_label(retry_lbl)
                            .h(30.0)
                            .px_pad(12.0)
                            .rounded(8.0)
                            .bg(kui_ui::rgba(0xffffffe8))
                            .flex()
                            .items_center()
                            .gap(6.0)
                            .cursor_pointer()
                            .text_size(12.0)
                            .font_medium()
                            .text_color(kui_ui::rgb(0x141518))
                            .whitespace_nowrap()
                            .child(kui::glyph_icon(ui, kui::Glyph.Undo, 13.0, kui_ui::rgb(0x141518)))
                            .child(kui_ui::text_el(ui, retry_lbl)),
                    );
                tile_box = tile_box.child(err_box);
            } else {
                var status_buf: u8[>..] = [];
                if tile_queued {
                    status_buf.append(kui::tr(ui, "Queued", "排队中"));
                } else if tile_done {
                    status_buf.append(tname);
                } else {
                    if ui.chinese {
                        format(status_buf, "生成中 · ", tile_step, " / ", STEPS);
                    } else {
                        format(status_buf, "Generating · ", tile_step, " / ", STEPS);
                    }
                }
                var pill = kui_ui::div(ui)
                    .absolute()
                    .bottom(10.0)
                    .left(10.0)
                    .h(26.0)
                    .px_pad(9.0)
                    .rounded_full()
                    .bg(kui_ui::rgba(0x101216b8))
                    .flex()
                    .items_center()
                    .gap(6.0);
                if !tile_done {
                    pill = pill.child(render_progress_ring(ui, tile_prog, !tile_queued));
                }
                pill = pill.child(
                    kui_ui::div(ui)
                        .text_size(11.5)
                        .font_medium()
                        .text_color(kui_ui::rgb(0xf8fafc))
                        .whitespace_nowrap()
                        .child(kui_ui::text_el(ui, status_buf)),
                );
                tile_box = tile_box.child(pill);
            }
            row_el = row_el.child(tile_box);
        }
        grid = grid.child(row_el);
    }

    var controls = kui_ui::div(ui).w(container_w).flex().flex_wrap().gap(4.0).justify_center();
    for ci in 0..4 {
        let is_act = mode_idx == ci;
        let ceid = kui_ui::eid_index(mode_base, ci);
        let mlbl = mode_label(ui, ci);
        controls = controls.child(
            kui_ui::div(ui)
                .id_u64(ceid)
                .role(kgpui::Role.Button)
                .aria_label(mlbl)
                .h(32.0)
                .px_pad(12.0)
                .rounded(8.0)
                .bg(if is_act { p.bright } else if ui.is_hovered(ceid) { p.hover } else { kgpui::transparent_black() })
                .flex()
                .items_center()
                .justify_center()
                .flex_none()
                .cursor_pointer()
                .text_size(13.0)
                .font_medium()
                .text_color(if is_act { p.inverse } else { p.ink })
                .whitespace_nowrap()
                .child(kui_ui::text_el(ui, mlbl)),
        );
    }

    let restart_lbl = kui::tr(ui, "Generate again", "重新生成");
    let header = kui_ui::div(ui)
        .w(container_w)
        .flex()
        .flex_wrap()
        .justify_between()
        .items_center()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .flex()
                .flex_col()
                .gap(2.0)
                .child(
                    kui_ui::div(ui)
                        .text_size(14.0)
                        .font_medium()
                        .text_color(p.ink)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Quiet interiors", "静谧室内"))),
                )
                .child(
                    kui_ui::div(ui)
                        .text_size(12.0)
                        .text_color(p.secondary)
                        .child(kui_ui::text_el(
                            ui,
                            kui::tr(
                                ui,
                                "30 steps · 4 images · Local simulation",
                                "30 步 · 4 张图片 · 本地模拟",
                            ),
                        )),
                ),
        )
        .child(
            kui_ui::div(ui)
                .id_u64(restart_eid)
                .role(kgpui::Role.Button)
                .aria_label(restart_lbl)
                .h(32.0)
                .px_pad(12.0)
                .rounded(8.0)
                .border_1()
                .border_color(p.line)
                .bg(if ui.is_hovered(restart_eid) { p.hover } else { p.panel })
                .flex()
                .items_center()
                .justify_center()
                .flex_none()
                .cursor_pointer()
                .text_size(13.0)
                .font_medium()
                .text_color(p.ink)
                .whitespace_nowrap()
                .child(kui_ui::text_el(ui, restart_lbl)),
        );

    kui_ui::div(ui)
        .w_full()
        .p(16.0)
        .bg(p.stage)
        .text_color(p.ink)
        .flex()
        .items_center()
        .justify_center()
        .child(
            kui_ui::div(ui)
                .w(container_w)
                .flex()
                .flex_col()
                .gap(12.0)
                .child(header)
                .child(grid)
                .child(controls),
        )
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    var st = new("kui-image-reveal-demo");
    render(st, ui)
}
