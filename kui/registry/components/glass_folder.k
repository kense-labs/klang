// GlassFolder — Translucent frosted-glass folder illustration whose pocket tips open on hover/click.
// Source-to-source pure-K translation of upstream `registry/src/components/glass_folder.rs`.

namespace kui_glass_folder;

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
import components.pro_chrome;

// ── Geometry & Motion helpers matching upstream glass_folder.rs ───────────────

fn gf_lerp(a: f32, b: f32, t: f32) -> f32 {
    a + (b - a) * t
}

fn gf_clamp(v: f32, lo: f32, hi: f32) -> f32 {
    if v < lo { lo } else if v > hi { hi } else { v }
}

fn slide_get(s: kui_ui::Slide&, ui: kui_ui::Ui&) -> f32 {
    let v, act = s.value(ui.reduced_motion);
    if act { ui.request_animation_frame(); }
    v
}

// Pose `(tx, ty, deg_clockwise)` in `600 x 500` folder units for document `slot` of `count`.
fn document_pose(slot: i64, count: i64, open_t: f32) -> f32, f32, f32 {
    if count <= 0 {
        return 160.0, 66.0, 0.0;
    }
    if count == 1 {
        return gf_lerp(160.0, 164.0, open_t), gf_lerp(68.0, 52.0, open_t), gf_lerp(-3.0, -6.0, open_t);
    }
    if count == 2 {
        if slot == 0 {
            return gf_lerp(72.0, 60.0, open_t), gf_lerp(78.0, 66.0, open_t), gf_lerp(5.0, 8.5, open_t);
        }
        return gf_lerp(244.0, 254.0, open_t), gf_lerp(68.0, 54.0, open_t), gf_lerp(-4.0, -6.5, open_t);
    }
    if count == 3 {
        if slot == 0 {
            return gf_lerp(40.0, 32.0, open_t), gf_lerp(80.0, 70.0, open_t), gf_lerp(6.0, 9.0, open_t);
        }
        if slot == 1 {
            return gf_lerp(280.0, 286.0, open_t), gf_lerp(80.0, 76.0, open_t), gf_lerp(6.0, 5.0, open_t);
        }
        return gf_lerp(160.0, 166.0, open_t), gf_lerp(66.0, 52.0, open_t), gf_lerp(-4.0, -7.0, open_t);
    }
    let last: f32 = if count > 1 { count - 1 } else { 1 };
    let u = slot / last;
    let base_x = gf_lerp(26.0, 294.0, u);
    let fan_x = base_x + (u - 0.5) * 24.0 * open_t;
    let arch = abs(u - 0.5) * 2.0;
    let base_y = gf_lerp(64.0, 84.0, arch);
    let fan_y = base_y - gf_lerp(15.0, 6.0, arch) * open_t;
    let base_deg = if slot + 1 == count { -4.0 } else { gf_lerp(7.0, 4.0, u) };
    let fan_deg = base_deg + (if slot + 1 == count { -3.0 } else { 2.5 }) * open_t;
    return fan_x, fan_y, fan_deg;
}

// Build the exact `600 x 500` back folder silhouette with smoothstep top-left tab ramp (`r = 38`).
fn build_folder_back_path(pb: kui_ui::PathBuilder&, ox: f32, oy: f32, sc: f32, y_shift: f32 = 0.0, inset: f32 = 0.0) {
    pb.reset();
    let r = max(6.0, 38.0 - inset);
    let x0 = inset;
    let x1 = 600.0 - inset;
    let y0 = inset + y_shift;
    let y_sh = 38.0 + inset + y_shift;
    let y1 = 500.0 - inset + y_shift;

    pb.move_to(kui_ui::point(ox + (x0 + r) * sc, oy + y0 * sc));
    pb.line_to(kui_ui::point(ox + 176.0 * sc, oy + y0 * sc));
    for i in 1..15 {
        let s: f32 = i / 14.0;
        let fx = 176.0 + 70.0 * s;
        let fy = y0 + (y_sh - y0) * s * s * (3.0 - 2.0 * s);
        pb.line_to(kui_ui::point(ox + fx * sc, oy + fy * sc));
    }
    pb.line_to(kui_ui::point(ox + (x1 - r) * sc, oy + y_sh * sc));
    pb.quad_to(kui_ui::point(ox + x1 * sc, oy + y_sh * sc), kui_ui::point(ox + x1 * sc, oy + (y_sh + r) * sc));
    pb.line_to(kui_ui::point(ox + x1 * sc, oy + (y1 - r) * sc));
    pb.quad_to(kui_ui::point(ox + x1 * sc, oy + y1 * sc), kui_ui::point(ox + (x1 - r) * sc, oy + y1 * sc));
    pb.line_to(kui_ui::point(ox + (x0 + r) * sc, oy + y1 * sc));
    pb.quad_to(kui_ui::point(ox + x0 * sc, oy + y1 * sc), kui_ui::point(ox + x0 * sc, oy + (y1 - r) * sc));
    pb.line_to(kui_ui::point(ox + x0 * sc, oy + (y0 + r) * sc));
    pb.quad_to(kui_ui::point(ox + x0 * sc, oy + y0 * sc), kui_ui::point(ox + (x0 + r) * sc, oy + y0 * sc));
    pb.close();
}

// Build a rotated rounded rectangle clipped softly at y <= 494 in folder coordinates.
fn build_rotated_round_rect(
    pb: kui_ui::PathBuilder&,
    ox: f32,
    oy: f32,
    sc: f32,
    pivot_x: f32,
    pivot_y: f32,
    cos_r: f32,
    sin_r: f32,
    lx0: f32,
    ly0: f32,
    lx1: f32,
    ly1: f32,
    rad: f32,
) {
    pb.reset();
    let r = min(rad, min((lx1 - lx0) * 0.5, (ly1 - ly0) * 0.5));
    let pi_f = PI as f32;
    let n_arc: i64 = 5;
    var first = true;
    let cxs: f32[4] = [lx1 - r, lx1 - r, lx0 + r, lx0 + r];
    let cys: f32[4] = [ly0 + r, ly1 - r, ly1 - r, ly0 + r];
    let a0s: f32[4] = [-pi_f * 0.5, 0.0, pi_f * 0.5, pi_f];

    for ci in 0..4 {
        for si in 0..(n_arc + 1) {
            let ang = a0s[ci] + pi_f * 0.5 * (si / (n_arc as f32));
            let dx = cxs[ci] + cos(ang) * r - 140.0;
            let dy = cys[ci] + sin(ang) * r - 175.0;
            let fx = pivot_x + dx * cos_r - dy * sin_r;
            var fy = pivot_y + dx * sin_r + dy * cos_r;
            if fy > 494.0 { fy = 494.0; }
            let pt = kui_ui::point(ox + fx * sc, oy + fy * sc);
            if first {
                pb.move_to(pt);
                first = false;
            } else {
                pb.line_to(pt);
            }
        }
    }
    pb.close();
}

// Build the foreshortened front pocket polygon (`y_top = lerp(108, 124, open_t)`, flaring by `9.5 * open_t` at top).
fn build_front_pocket_path(
    pb: kui_ui::PathBuilder&,
    ox: f32,
    oy: f32,
    sc: f32,
    open_t: f32,
    v0: f32 = 0.0,
    v1: f32 = 1.0,
    inset: f32 = 0.0,
) {
    pb.reset();
    let y_top = gf_lerp(108.0, 124.0, open_t);
    let y_bot: f32 = 500.0;
    let r_top = gf_lerp(38.0, 18.0, open_t);
    let r_bot: f32 = 38.0;

    let fy0 = y_top + (y_bot - y_top) * v0 + inset;
    let fy1 = y_top + (y_bot - y_top) * v1 - inset;
    let flare0 = 9.5 * open_t * (1.0 - v0);
    let flare1 = 9.5 * open_t * (1.0 - v1);
    let xl0 = -flare0 + inset;
    let xr0 = 600.0 + flare0 - inset;
    let xl1 = -flare1 + inset;
    let xr1 = 600.0 + flare1 - inset;

    let rt = if v0 <= 0.01 { max(4.0, r_top - inset) } else { 0.0 };
    let rb = if v1 >= 0.99 { max(4.0, r_bot - inset) } else { 0.0 };

    pb.move_to(kui_ui::point(ox + (xl0 + rt) * sc, oy + fy0 * sc));
    pb.line_to(kui_ui::point(ox + (xr0 - rt) * sc, oy + fy0 * sc));
    if rt > 0.5 {
        let xr_rt = 600.0 + 9.5 * open_t * (1.0 - (v0 + rt / (y_bot - y_top))) - inset;
        pb.quad_to(kui_ui::point(ox + xr0 * sc, oy + fy0 * sc), kui_ui::point(ox + xr_rt * sc, oy + (fy0 + rt) * sc));
    }
    if rb > 0.5 {
        let xr_rb = 600.0 + 9.5 * open_t * (1.0 - (v1 - rb / (y_bot - y_top))) - inset;
        pb.line_to(kui_ui::point(ox + xr_rb * sc, oy + (fy1 - rb) * sc));
        pb.quad_to(kui_ui::point(ox + xr1 * sc, oy + fy1 * sc), kui_ui::point(ox + (xr1 - rb) * sc, oy + fy1 * sc));
        pb.line_to(kui_ui::point(ox + (xl1 + rb) * sc, oy + fy1 * sc));
        let xl_rb = -9.5 * open_t * (1.0 - (v1 - rb / (y_bot - y_top))) + inset;
        pb.quad_to(kui_ui::point(ox + xl1 * sc, oy + fy1 * sc), kui_ui::point(ox + xl_rb * sc, oy + (fy1 - rb) * sc));
    } else {
        pb.line_to(kui_ui::point(ox + xr1 * sc, oy + fy1 * sc));
        pb.line_to(kui_ui::point(ox + xl1 * sc, oy + fy1 * sc));
    }
    if rt > 0.5 {
        let xl_rt = -9.5 * open_t * (1.0 - (v0 + rt / (y_bot - y_top))) + inset;
        pb.line_to(kui_ui::point(ox + xl_rt * sc, oy + (fy0 + rt) * sc));
        pb.quad_to(kui_ui::point(ox + xl0 * sc, oy + fy0 * sc), kui_ui::point(ox + (xl0 + rt) * sc, oy + fy0 * sc));
    } else {
        pb.line_to(kui_ui::point(ox + xl0 * sc, oy + fy0 * sc));
    }
    pb.close();
}

// ── State ────────────────────────────────────────────────────────────────────

struct GlassFolder {
    id_str: const u8[:],
    doc_count: i64 = 3,
    hovered: bool = false,
    pinned_open: bool = false,
    hover_slide: kui_ui::Slide = kui_ui::slide_new(0.0),
    open_slide: kui_ui::Slide = kui_ui::slide_new(0.0),
    press_slide: kui_ui::Slide = kui_ui::slide_snappy(0.0),
    tilt_x: kui_ui::Slide = kui_ui::slide_snappy(0.0),
    tilt_y: kui_ui::Slide = kui_ui::slide_snappy(0.0),
    inited: bool = false,
}

var g_glass_folder: GlassFolder = GlassFolder { id_str: "glass-folder" };

fn ensure_init(st: GlassFolder&) {
    if !st.inited {
        st.doc_count = 3;
        st.hovered = false;
        st.pinned_open = false;
        st.hover_slide = kui_ui::slide_new(0.0);
        st.open_slide = kui_ui::slide_new(0.0);
        st.press_slide = kui_ui::slide_snappy(0.0);
        st.tilt_x = kui_ui::slide_snappy(0.0);
        st.tilt_y = kui_ui::slide_snappy(0.0);
        st.inited = true;
    }
}

fn render(st: GlassFolder&, ui: kui_ui::Ui&) -> kui_ui::El {
    ensure_init(st);
    let dark = ui.dark_mode;
    let reduced = ui.reduced_motion;
    let base = kui_ui::eid_hash(st.id_str);
    let stage_id = kui_ui::eid_child(base, "stage");

    let stage_w: f32 = 420.0;
    let stage_h: f32 = 280.0;

    let is_hov = ui.is_hovered(stage_id);
    if is_hov != st.hovered {
        st.hovered = is_hov;
        if !is_hov {
            st.press_slide.set(0.0, reduced);
            st.tilt_x.duration(0.0, 0.36, reduced);
            st.tilt_y.duration(0.0, 0.36, reduced);
        }
    }

    if is_hov {
        let hb = ui.bounds_of(stage_id);
        if hb.size.width > 4.0 && hb.size.height > 4.0 {
            let nx = gf_clamp(((ui.mouse_pos.x - hb.origin.x) / hb.size.width - 0.5) * 2.0, -1.0, 1.0);
            let ny = gf_clamp(((ui.mouse_pos.y - hb.origin.y) / hb.size.height - 0.5) * 2.0, -1.0, 1.0);
            st.tilt_x.duration(nx, 0.18, reduced);
            st.tilt_y.duration(ny, 0.18, reduced);
        }
    }

    let is_pressed = ui.is_pressed(stage_id);
    st.press_slide.set(if is_pressed { 1.0 } else { 0.0 }, reduced);

    if ui.was_clicked(stage_id) {
        st.pinned_open = !st.pinned_open;
    }
    for ev in ui.events {
        match ev.kind {
            KeyDown => {
                let k = ui.event_key_name(ev);
                if k == "Enter" || k == "Space" || k == " " {
                    st.pinned_open = !st.pinned_open;
                }
            },
            _ => {},
        }
    }

    let target_peek: f32 = if st.hovered { 1.0 } else { 0.0 };
    let target_open: f32 = if st.pinned_open { 1.0 } else { 0.0 };
    st.hover_slide.duration(target_peek, 0.24, reduced);
    st.open_slide.duration(target_open, 0.48, reduced);

    let hover_t = if reduced { target_peek } else { gf_clamp(slide_get(st.hover_slide, ui), 0.0, 1.0) };
    let full_open_t = if reduced { target_open } else { gf_clamp(slide_get(st.open_slide, ui), 0.0, 1.0) };
    let press_t = if reduced { 0.0 } else { gf_clamp(slide_get(st.press_slide, ui), 0.0, 1.0) };
    let cur_tx = if reduced { 0.0 } else { gf_clamp(slide_get(st.tilt_x, ui), -1.0, 1.0) };
    let cur_ty = if reduced { 0.0 } else { gf_clamp(slide_get(st.tilt_y, ui), -1.0, 1.0) };

    let open_t = gf_clamp(full_open_t + 0.30 * hover_t * (1.0 - full_open_t), 0.0, 1.0);

    let icon_scale = gf_lerp(1.0, 1.03, open_t);
    let press_scale = 1.0 - 0.026 * press_t;
    let folder_w = 186.0 * icon_scale * press_scale;
    let sc = folder_w / 600.0;
    let folder_h = 500.0 * sc;
    let par_dx = cur_tx * 5.5;
    let par_dy = cur_ty * 3.8 - hover_t * 2.2 + press_t * 1.8;
    let ox = (stage_w - folder_w) * 0.5 + par_dx;
    let oy = (stage_h - folder_h) * 0.5 + par_dy;

    let back_c = if dark { kui_ui::rgb(0x3e8fc7) } else { kui_ui::rgb(0x5bb7ea) };
    let sh_c = if dark { kgpui::black() } else { kui_ui::rgb(0x3c82b4) };
    let paper_top_c = if dark { kui_ui::rgb(0x2c2f38) } else { kui_ui::rgb(0xfbfdff) };
    let paper_bot_c = if dark { kui_ui::rgb(0x23262f) } else { kui_ui::rgb(0xe2eaf3) };
    let paper_stroke_rgb = if dark { kgpui::white() } else { kui_ui::rgb(0x1a3d61) };
    let line_c = if dark { kui_ui::rgb(0xe0f0ff).with_alpha(0.27) } else { kui_ui::rgb(0x14385c).with_alpha(0.19) };
    let doc_sh_c = if dark { kgpui::black().with_alpha(0.14) } else { kui_ui::rgb(0x001e3c).with_alpha(0.08) };
    let glass_top_c = if dark { kui_ui::rgb(0x5eb8e8) } else { kui_ui::rgb(0x88d6f8) };
    let glass_bot_c = if dark { kui_ui::rgb(0x2c80bc) } else { kui_ui::rgb(0x44a8dc) };
    let depth_c = if dark { kui_ui::rgb(0x001226) } else { kui_ui::rgb(0x00284b) };

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    // 1) Soft multi-pass ambient drop shadow under the back folder silhouette
    let sh_passes: i64 = 5;
    for sp in 0..sh_passes {
        let frac: f32 = sp / ((sh_passes - 1) as f32);
        let spread = 2.0 + frac * 14.0;
        let y_drop = 8.0 + frac * 22.0;
        let a_sh = (if dark { 0.14 } else { 0.085 }) * (1.0 - frac * 0.68);
        build_folder_back_path(pb, ox, oy, sc, y_drop, -spread);
        pb.fill_into(dl, sh_c.with_alpha(a_sh));
    }

    // 2) Back folder silhouette + inner top highlight rim
    build_folder_back_path(pb, ox, oy, sc, 0.0, 0.0);
    pb.fill_into(dl, back_c);

    pb.reset();
    pb.move_to(kui_ui::point(ox + 38.0 * sc, oy + 2.5 * sc));
    pb.line_to(kui_ui::point(ox + 176.0 * sc, oy + 2.5 * sc));
    for i in 1..15 {
        let s: f32 = i / 14.0;
        let fx = 176.0 + 70.0 * s;
        let fy = 2.5 + 38.0 * s * s * (3.0 - 2.0 * s);
        pb.line_to(kui_ui::point(ox + fx * sc, oy + fy * sc));
    }
    pb.line_to(kui_ui::point(ox + 562.0 * sc, oy + 40.5 * sc));
    pb.stroke_into(dl, 1.5, kgpui::white().with_alpha(if dark { 0.42 } else { 0.64 }));

    // 3) Angled paper documents with exact upstream DOC_LINES
    let doc_ly: f32[7] = [87.0, 115.0, 143.0, 171.0, 199.0, 227.0, 255.0];
    let doc_lw: f32[7] = [78.0, 180.0, 140.0, 175.0, 126.0, 168.0, 110.0];
    let count = st.doc_count;
    let pi_f = PI as f32;

    for slot in 0..count {
        let is_front = slot + 1 == count;
        let base_tx, base_ty, deg = document_pose(slot, count, open_t);
        let denom: f32 = if count > 1 { count - 1 } else { 1 };
        let depth_factor = 0.65 + 0.35 * (slot / denom);
        let tx = base_tx + cur_tx * 9.5 * depth_factor;
        let ty = base_ty + cur_ty * 6.0 * depth_factor;
        let rad = (deg + cur_tx * 1.4 * depth_factor) * (pi_f / 180.0);
        let sin_r = sin(rad);
        let cos_r = cos(rad);
        let pivot_x = tx + 140.0;
        let pivot_y = ty + 175.0;

        build_rotated_round_rect(pb, ox, oy, sc, pivot_x, pivot_y + 3.2, cos_r, sin_r, 0.0, 0.0, 280.0, 350.0, 19.4);
        pb.fill_into(dl, doc_sh_c);

        build_rotated_round_rect(pb, ox, oy, sc, pivot_x, pivot_y, cos_r, sin_r, 0.6, 0.6, 279.4, 349.4, 19.4);
        pb.fill_into(dl, paper_top_c);

        build_rotated_round_rect(pb, ox, oy, sc, pivot_x, pivot_y, cos_r, sin_r, 0.6, 170.0, 279.4, 349.4, 12.0);
        pb.fill_into(dl, paper_bot_c.with_alpha(0.55));

        for li in 0..7 {
            let ly = doc_ly[li];
            let lw = doc_lw[li];
            build_rotated_round_rect(pb, ox, oy, sc, pivot_x, pivot_y, cos_r, sin_r, 30.0, ly, 30.0 + lw, ly + 8.5, 4.25);
            pb.fill_into(dl, line_c);
        }

        let stroke_a = if dark {
            if is_front { 0.24 } else { 0.15 }
        } else {
            if is_front { 0.15 } else { 0.10 }
        };
        build_rotated_round_rect(pb, ox, oy, sc, pivot_x, pivot_y, cos_r, sin_r, 0.6, 0.6, 279.4, 349.4, 19.4);
        pb.stroke_into(dl, 1.0, paper_stroke_rgb.with_alpha(stroke_a));
    }

    // 4) Frosted translucent front glass pocket
    build_front_pocket_path(pb, ox, oy, sc, open_t, 0.0, 1.0, 0.0);
    let veil_c = if dark { kui_ui::rgb(0x1f5a86).with_alpha(0.36) } else { kui_ui::rgb(0xbce8ff).with_alpha(0.38) };
    pb.fill_into(dl, veil_c);

    let bands: i64 = 8;
    for bi in 0..bands {
        let bv0: f32 = bi / (bands as f32);
        let bv1: f32 = (bi + 1) / (bands as f32);
        let mid_v = (bv0 + bv1) * 0.5;
        let g_col = kui::pro_mix_color(glass_top_c, glass_bot_c, mid_v);
        let g_a = gf_lerp(if dark { 0.42 } else { 0.44 }, if dark { 0.64 } else { 0.58 }, mid_v);
        build_front_pocket_path(pb, ox, oy, sc, open_t, bv0, bv1, 0.0);
        pb.fill_into(dl, g_col.with_alpha(g_a));
    }

    let depth_v0 = if dark { 0.72 } else { 0.76 };
    for di in 0..3 {
        let dv0 = depth_v0 + (1.0 - depth_v0) * (di / 3.0);
        let dv1 = depth_v0 + (1.0 - depth_v0) * ((di + 1) / 3.0);
        let dv_mid = (di + 0.5) / 3.0;
        let da = dv_mid * (if dark { 0.34 } else { 0.24 });
        build_front_pocket_path(pb, ox, oy, sc, open_t, dv0, dv1, 0.0);
        pb.fill_into(dl, depth_c.with_alpha(da));
    }

    build_front_pocket_path(pb, ox, oy, sc, open_t, 0.0, 1.0, 0.8);
    pb.stroke_into(dl, 1.1, kgpui::white().with_alpha(if dark { 0.18 } else { 0.30 }));

    let y_p_top = gf_lerp(108.0, 124.0, open_t);
    let r_p_top = gf_lerp(38.0, 18.0, open_t);
    let flare_top = 9.5 * open_t;
    pb.reset();
    pb.move_to(kui_ui::point(ox + (-flare_top + r_p_top * 0.85) * sc, oy + (y_p_top + 1.4) * sc));
    pb.line_to(kui_ui::point(ox + (600.0 + flare_top - r_p_top * 0.85) * sc, oy + (y_p_top + 1.4) * sc));
    pb.stroke_into(dl, 1.35, kgpui::white().with_alpha(if dark { 0.50 } else { 0.72 }));

    let a11y = kui::tr(
        ui,
        "Blue folder holding three documents behind a frosted front pocket",
        "磨砂玻璃前袋中收纳三份文档的蓝色文件夹插画",
    );

    kui_ui::div(ui)
        .id_u64(stage_id)
        .role(kgpui::Role.Image)
        .aria_label(a11y)
        .w(stage_w)
        .h(stage_h)
        .relative()
        .overflow_hidden()
        .cursor_pointer()
        .child(
            kui_ui::radial_glow_el(
                ui,
                250.0,
                160.0,
                kui_ui::rgb(0x5bb7ea).with_alpha(if dark { 0.14 + 0.08 * open_t } else { 0.16 + 0.08 * open_t }),
            )
            .absolute()
            .left((stage_w - 250.0) * 0.5 + par_dx * 0.5)
            .top(stage_h * 0.44 + par_dy * 0.4)
        )
        .child(kui_ui::canvas_el(ui, stage_w, stage_h, dl.vertices))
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
        .p(20.0)
        .child(render(g_glass_folder, ui))
}
