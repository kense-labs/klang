// InspectComposer — Isometric design-tool pixel inspection scene of an AI chat composer.
// 1:1 source-level, visual, animation, and interaction port of `registry/src/components/inspect_composer.rs`.

namespace kui_inspect_composer;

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
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import components.pro_chrome;

// ── Geometry & Inline SVG Constants ──────────────────────────────────────────

const STAGE_W: i32 = 504;
const STAGE_H: i32 = 404;
const COMP_W: f32 = 320.0;
const WRITE_H: f32 = 106.0;
const BODY_H: f32 = 142.0;
const PERSP_SCALE: f32 = 1.15;
const ABOVE_GAP: f32 = 20.0;
const MAX_EVENTS: i64 = 16;

const LAYER_TAG_SVG: const u8[:] = "<rect x=\"1.5\" y=\"2\" width=\"9\" height=\"3\" rx=\"1\" fill=\"currentColor\"></rect><rect x=\"1.5\" y=\"7\" width=\"6\" height=\"3\" rx=\"1\" fill=\"currentColor\"></rect>";

const PLUS_THIN_SVG: const u8[:] = "<path fill=\"currentColor\" d=\"M8 2.5c.28 0 .5.22.5.5v4.5H13a.5.5 0 0 1 0 1H8.5V13a.5.5 0 0 1-1 0V8.5H3a.5.5 0 0 1 0-1h4.5V3c0-.28.22-.5.5-.5Z\"></path>";

const HAND_MODE_SVG: const u8[:] = "<svg viewBox=\"0 0 68.155 68.155\" fill=\"none\"><path d=\"M52.5305 32.6557V24.8463C52.5305 22.1016 54.7555 19.8766 57.5001 19.8766C60.2448 19.8766 62.4698 22.1016 62.4698 24.8463V42.027C62.4698 53.3194 53.3154 62.4735 42.0233 62.4735H34.2388M22.7127 39.7552L15.94 31.8537C14.8314 30.5602 13.2129 29.8159 11.5094 29.8159H11.1235C8.11379 29.8159 5.67395 32.2558 5.67395 35.2655C5.67395 36.3412 5.99241 37.393 6.58919 38.2881L16.4118 53.0221C20.3482 58.9269 26.9753 62.4735 34.0719 62.4735\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M52.534 24.1378V16.3284C52.534 13.5837 50.3091 11.3588 47.5644 11.3588C44.8197 11.3588 42.5948 13.5837 42.5948 16.3284V29.8174\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M42.5958 29.8198V10.6513C42.5958 7.90661 40.3708 5.68163 37.6262 5.68163C34.8815 5.68163 32.6565 7.90661 32.6565 10.6513V28.4\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M32.6576 28.3975V16.3284C32.6576 13.5837 30.4326 11.3588 27.6879 11.3588C24.9433 11.3588 22.7183 13.5837 22.7183 16.3284V39.7567\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path></svg>";

const FOLDER_MINI_SVG: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"36\" height=\"36\" viewBox=\"0 0 67 67\" fill=\"none\"><path d=\"M11.17 15.35v15.36h44.67v-6.98c0-3.86-3.13-6.98-6.98-6.98H33.5l-3.93-5.89a5.58 5.58 0 0 0-4.64-2.49h-6.78c-3.86 0-6.98 3.13-6.98 6.98Z\" fill=\"#00A1FF\"/><path d=\"M33.5 16.75l-3.93-5.89a5.58 5.58 0 0 0-4.64-2.49h-6.78c-3.86 0-6.98 3.13-6.98 6.98v15.36h44.67v-6.98c0-3.86-3.13-6.98-6.98-6.98H33.5Zm0 0h-9.77\" stroke=\"#00A1FF\" stroke-width=\"4.19\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/><path d=\"M6.59 42.38c-1.05-5.26-1.57-7.89-.08-9.67l.31-.34c1.66-1.66 4.59-1.66 10.45-1.66h32.46c5.86 0 8.79 0 10.45 1.66l.31.34c1.49 1.78.97 4.41-.08 9.67-1.51 7.56-2.26 11.34-5.1 13.66l-.6.46c-3.01 2.13-7.23 2.13-15.66 2.13h-11.1c-8.43 0-12.64 0-15.66-2.13l-.6-.46c-2.84-2.32-3.6-6.1-5.1-13.66Z\" fill=\"#3CC7FF\" stroke=\"#3CC7FF\" stroke-width=\"4.19\"/></svg>";

const CLICKUP_MINI_SVG: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"32\" height=\"32\" viewBox=\"0 0 50 60\" fill=\"none\"><path fill-rule=\"evenodd\" clip-rule=\"evenodd\" d=\"M0 45.9L9.16 38.82C14.06 45.17 19.23 48.17 24.95 48.17C30.66 48.17 35.74 45.27 40.37 38.92L49.71 45.81C43.0 54.88 34.65 59.69 24.95 59.69C15.33 59.69 6.89 54.88 0 45.9Z\" fill=\"#7B68EE\"/><path fill-rule=\"evenodd\" clip-rule=\"evenodd\" d=\"M24.95 15.33L8.63 29.39L1.1 20.59L25.04 0L48.81 20.59L41.19 29.3L24.95 15.33Z\" fill=\"#FF4081\"/></svg>";

const HAND_CURSOR_SVG: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"44\" height=\"44\" viewBox=\"0 0 24 24\"><path d=\"M9 11V4.5a1.5 1.5 0 0 1 3 0V10m0-1.5a1.5 1.5 0 0 1 3 0V11m0-1a1.5 1.5 0 0 1 3 0v1.5m0 0a1.5 1.5 0 0 1 3 0V15a7 7 0 0 1-7 7h-1.2a6 6 0 0 1-4.6-2.2L4.6 16.4a1.6 1.6 0 0 1 2.4-2.1L9 16V11\" fill=\"#ffffff\" stroke=\"#111111\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/></svg>";

// ── Public Enums, Events & Region Definitions ────────────────────────────────

enum InspectComposerRegion {
    Message,
    Toolbar,
    Selector,
    SendFooter,
}

enum InspectComposerEvent {
    PinRegion { has_region: bool, region: InspectComposerRegion },
    PlayingChanged { playing: bool },
}

fn region_from_index(idx: i64) -> InspectComposerRegion {
    var m = idx % 4;
    if m < 0 { m += 4; }
    if m == 0 { return InspectComposerRegion.Message; }
    if m == 1 { return InspectComposerRegion.Toolbar; }
    if m == 2 { return InspectComposerRegion.Selector; }
    InspectComposerRegion.SendFooter
}

fn region_index(reg: InspectComposerRegion) -> i64 {
    match reg {
        Message => 0,
        Toolbar => 1,
        Selector => 2,
        SendFooter => 3,
    }
}

fn region_label(ui: const kui_ui::Ui&, reg: InspectComposerRegion) -> const u8[:] {
    match reg {
        Message => kui::tr(ui, "Message", "输入框"),
        Toolbar => kui::tr(ui, "Toolbar", "工具栏"),
        Selector => kui::tr(ui, "Mode", "模式器"),
        SendFooter => kui::tr(ui, "Send & Apps", "发送与连接"),
    }
}

struct RegionBox {
    fx: f32,
    fy: f32,
    fw: f32,
    fh: f32,
    pad_px: f32,
    guide_x: f32,
    guide_y0: f32,
    guide_y1: f32,
    gap_label: const u8[:],
    dim_prefix: const u8[:],
    dim_px: const u8[:],
}

struct ComposerTargetBox {
    rb: RegionBox,
    region: InspectComposerRegion,
    tag_en: const u8[:],
    tag_zh: const u8[:],
    has_sub_tag: bool,
}

fn region_box(reg: InspectComposerRegion, mirror: bool) -> RegionBox {
    let gx_open: f32 = if mirror { 216.0 } else { 14.0 };
    match reg {
        Message => RegionBox {
            fx: 0.0, fy: 0.0, fw: COMP_W, fh: 64.0, pad_px: 10.0,
            guide_x: gx_open, guide_y0: 54.0, guide_y1: 68.0,
            gap_label: "14px", dim_prefix: "W Fill", dim_px: "300 px",
        },
        Toolbar => RegionBox {
            fx: 0.0, fy: 58.0, fw: COMP_W, fh: 48.0, pad_px: 10.0,
            guide_x: gx_open, guide_y0: 54.0, guide_y1: 68.0,
            gap_label: "14px", dim_prefix: "W Fill", dim_px: "300 px",
        },
        Selector => RegionBox {
            fx: 40.0, fy: 64.0, fw: 96.0, fh: 36.0, pad_px: 6.0,
            guide_x: 132.0, guide_y0: 56.0, guide_y1: 64.0,
            gap_label: "8px", dim_prefix: "W Hug", dim_px: "84 px",
        },
        SendFooter => RegionBox {
            fx: 0.0, fy: 104.0, fw: COMP_W, fh: 38.0, pad_px: 6.0,
            guide_x: gx_open, guide_y0: 96.0, guide_y1: 106.0,
            gap_label: "10px", dim_prefix: "W Fill", dim_px: "308 px",
        },
    }
}

fn composer_target_box(target_idx: i64, mirror: bool) -> ComposerTargetBox {
    if target_idx >= 0 && target_idx <= 3 {
        let reg = region_from_index(target_idx);
        return ComposerTargetBox {
            rb: region_box(reg, mirror),
            region: reg,
            tag_en: "",
            tag_zh: "",
            has_sub_tag: false,
        };
    }
    if target_idx == 4 {
        return ComposerTargetBox {
            rb: RegionBox {
                fx: 6.0, fy: 64.0, fw: 34.0, fh: 36.0, pad_px: 3.0,
                guide_x: 118.0, guide_y0: 56.0, guide_y1: 64.0,
                gap_label: "8px", dim_prefix: "W Fixed", dim_px: "28 × 28 px",
            },
            region: InspectComposerRegion.Toolbar,
            tag_en: "Attach +", tag_zh: "添加附件", has_sub_tag: true,
        };
    }
    if target_idx == 5 {
        return ComposerTargetBox {
            rb: RegionBox {
                fx: 244.0, fy: 64.0, fw: 34.0, fh: 36.0, pad_px: 3.0,
                guide_x: 206.0, guide_y0: 56.0, guide_y1: 64.0,
                gap_label: "8px", dim_prefix: "W Fixed", dim_px: "28 × 28 px",
            },
            region: InspectComposerRegion.Toolbar,
            tag_en: "Voice Mic", tag_zh: "语音输入", has_sub_tag: true,
        };
    }
    if target_idx == 6 {
        return ComposerTargetBox {
            rb: RegionBox {
                fx: 278.0, fy: 64.0, fw: 34.0, fh: 36.0, pad_px: 3.0,
                guide_x: 214.0, guide_y0: 56.0, guide_y1: 64.0,
                gap_label: "8px", dim_prefix: "W Fixed", dim_px: "28 × 28 px",
            },
            region: InspectComposerRegion.Toolbar,
            tag_en: "Send Button", tag_zh: "发送按钮", has_sub_tag: true,
        };
    }
    if target_idx == 7 {
        return ComposerTargetBox {
            rb: RegionBox {
                fx: 8.0, fy: 107.0, fw: 132.0, fh: 30.0, pad_px: 4.0,
                guide_x: 146.0, guide_y0: 98.0, guide_y1: 107.0,
                gap_label: "9px", dim_prefix: "W Hug", dim_px: "124 px",
            },
            region: InspectComposerRegion.SendFooter,
            tag_en: "Folder Scope", tag_zh: "目录范围", has_sub_tag: true,
        };
    }
    ComposerTargetBox {
        rb: RegionBox {
            fx: 154.0, fy: 107.0, fw: 158.0, fh: 30.0, pad_px: 4.0,
            guide_x: 248.0, guide_y0: 98.0, guide_y1: 107.0,
            gap_label: "9px", dim_prefix: "W Hug", dim_px: "150 px",
        },
        region: InspectComposerRegion.SendFooter,
        tag_en: "Connect Apps", tag_zh: "连接应用", has_sub_tag: true,
    }
}

// ── 3D Perspective Homography (`ComposerTilt` from upstream) ─────────────────

struct ComposerTilt {
    flat: bool,
    mirror: bool,
    ox: f32,
    oy: f32,
}

fn ctilt_new(flat: bool, mirror: bool) -> ComposerTilt {
    var ox: f32 = 96.0;
    var oy: f32 = 172.0;
    if flat {
        ox = 58.0;
        oy = 150.0;
    } else if mirror {
        ox = 38.0;
        oy = 172.0;
    }
    ComposerTilt { flat: flat, mirror: mirror, ox: ox, oy: oy }
}

fn ctilt_scale(tf: ComposerTilt) -> f32 {
    if tf.flat { 1.0 } else { PERSP_SCALE }
}

fn ctilt_project(tf: ComposerTilt, u: f32, v: f32) -> f32, f32 {
    if tf.flat { return tf.ox + u, tf.oy + v; }
    let s: f32 = PERSP_SCALE;
    if tf.mirror {
        let u_rel = u - COMP_W;
        let xp = 0.963063 * u_rel + 0.118249 * v;
        let yp = 0.014517 * u_rel + 0.874312 * v;
        let wp = max(0.25, 1.0 + 0.000244 * u_rel - 0.000428 * v);
        return tf.ox + COMP_W * s + (xp / wp) * s, tf.oy + (yp / wp) * s;
    }
    let xp = 0.963063 * u - 0.118249 * v;
    let yp = -0.014517 * u + 0.874312 * v;
    let wp = max(0.25, 1.0 - 0.000244 * u - 0.000428 * v);
    return tf.ox + (xp / wp) * s, tf.oy + (yp / wp) * s;
}

fn ctilt_unproject(tf: ComposerTilt, sx: f32, sy: f32) -> f32, f32 {
    if tf.flat { return sx - tf.ox, sy - tf.oy; }
    let s: f32 = PERSP_SCALE;
    if tf.mirror {
        let dx = (sx - (tf.ox + COMP_W * s)) / s;
        let dy = (sy - tf.oy) / s;
        let a11 = 0.963063 - 0.000244 * dx;
        let a12 = 0.118249 + 0.000428 * dx;
        let a21 = 0.014517 - 0.000244 * dy;
        let a22 = 0.874312 + 0.000428 * dy;
        let det = a11 * a22 - a12 * a21;
        if abs(det) < 1e-6 { return 0.0, 0.0; }
        return (dx * a22 - dy * a12) / det + COMP_W, (a11 * dy - a21 * dx) / det;
    }
    let dx = (sx - tf.ox) / s;
    let dy = (sy - tf.oy) / s;
    let a11 = 0.963063 + 0.000244 * dx;
    let a12 = -0.118249 + 0.000428 * dx;
    let a21 = -0.014517 + 0.000244 * dy;
    let a22 = 0.874312 + 0.000428 * dy;
    let det = a11 * a22 - a12 * a21;
    if abs(det) < 1e-6 { return 0.0, 0.0; }
    return (dx * a22 - dy * a12) / det, (a11 * dy - a21 * dx) / det;
}

fn ic_smoothstep(e0: f32, e1: f32, x: f32) -> f32 {
    let t = max(0.0, min(1.0, (x - e0) / (e1 - e0)));
    t * t * (3.0 - 2.0 * t)
}

fn stage_mask_alpha(sx: f32, sy: f32, mirror: bool) -> f32 {
    let mx = if mirror {
        ic_smoothstep(8.0, 504.0 * 0.27, sx)
    } else {
        1.0 - ic_smoothstep(504.0 * 0.66, 504.0 * 0.94, sx)
    };
    let my_bot = 1.0 - ic_smoothstep(404.0 * 0.64, 404.0 * 0.87, sy);
    let my_top = ic_smoothstep(14.0, 404.0 * 0.25, sy);
    max(0.0, min(1.0, mx * my_bot * my_top))
}

fn step_composer_timeline(playing: bool, hold_ms: i64, delay_ms: i64, elapsed_ms: i64) -> InspectComposerRegion, f32 {
    if !playing || elapsed_ms < delay_ms {
        return InspectComposerRegion.Message, 1.0;
    }
    let active_ms = elapsed_ms - delay_ms;
    let enter_ms: i64 = 520;
    let exit_ms: i64 = 180;
    let hold_c = if hold_ms < 400 { 400 } else { hold_ms };
    let cycle_ms = enter_ms + hold_c + exit_ms;
    let reg_idx = ((active_ms / cycle_ms) + 1) % 4;
    let within = active_ms % cycle_ms;
    let reveal: f32 = if within < enter_ms {
        (within as f32) / enter_ms
    } else if within < enter_ms + hold_c {
        1.0
    } else {
        1.0 - max(0.0, min(1.0, ((within - enter_ms - hold_c) as f32) / exit_ms))
    };
    return region_from_index(reg_idx), reveal;
}

fn hit_target_uv(u: f32, v: f32) -> i64 {
    if u < 0.0 || u > COMP_W || v < 0.0 || v > BODY_H { return -1; }
    if v < 60.0 { return 0; }
    if v < 104.0 {
        if u >= 4.0 && u <= 39.0 { return 4; }
        if u >= 40.0 && u <= 142.0 { return 2; }
        if u >= 242.0 && u <= 277.0 { return 5; }
        if u >= 278.0 && u <= 316.0 { return 6; }
        return 1;
    }
    if u >= 6.0 && u <= 142.0 { return 7; }
    if u >= 152.0 && u <= 314.0 { return 8; }
    3
}

// ── Cached 504×404 RGBA8 SDF Base Plate (Predecessor Fade + Shadow + Shell) ─

root struct ComposerPlateCache {
    valid: bool = false,
    dark: bool = false,
    has_above: bool = true,
    mirror: bool = true,
    flat: bool = false,
    pixels: u8[>..] = [],
}

var g_plate_cache: ComposerPlateCache = ComposerPlateCache {};

fn sd_round_rect(px_x: f32, px_y: f32, x0: f32, y0: f32, x1: f32, y1: f32, r: f32) -> f32 {
    let cx = (x0 + x1) * 0.5;
    let cy = (y0 + y1) * 0.5;
    let hx = (x1 - x0) * 0.5 - r;
    let hy = (y1 - y0) * 0.5 - r;
    let dx = abs(px_x - cx) - hx;
    let dy = abs(px_y - cy) - hy;
    let ox = max(0.0, dx);
    let oy = max(0.0, dy);
    sqrt(ox * ox + oy * oy) + min(0.0, max(dx, dy)) - r
}

fn blend_over(dst: f32[4], sr: f32, sg: f32, sb: f32, src_a: f32) -> f32[4] {
    let sa = kui_ui::clamp01(src_a);
    if sa <= 0.00001 { return dst; }
    let inv = 1.0 - sa;
    [
        sr * sa + dst[0] * inv,
        sg * sa + dst[1] * inv,
        sb * sa + dst[2] * inv,
        sa + dst[3] * inv,
    ]
}

fn paint_shell_sdf(
    c_in: f32[4],
    u: f32,
    v: f32,
    px_u: f32,
    fade: f32,
    tray_r: f32,
    tray_g: f32,
    tray_b: f32,
    card_r: f32,
    card_g: f32,
    card_b: f32,
    bdr_r: f32,
    bdr_g: f32,
    bdr_b: f32,
    border_a: f32,
    send_fill_a: f32,
) -> f32[4] {
    if u < -3.0 || u > COMP_W + 3.0 || v < -3.0 || v > BODY_H + 3.0 {
        return c_in;
    }
    var c = c_in;
    let d_body = sd_round_rect(u, v, 0.0, 0.0, COMP_W, BODY_H, 16.0);
    let cov_body = kui_ui::clamp01(0.5 - d_body / px_u) * fade;
    if cov_body > 0.0 {
        c = blend_over(c, tray_r, tray_g, tray_b, cov_body);
        let b_cov = kui_ui::clamp01(0.5 - (abs(d_body + 0.5) - 0.5) / px_u) * fade;
        if b_cov > 0.0 {
            c = blend_over(c, bdr_r, bdr_g, bdr_b, b_cov * border_a);
        }
    }

    let d_write = sd_round_rect(u, v, 0.0, 0.0, COMP_W, WRITE_H, 16.0);
    let cov_write = kui_ui::clamp01(0.5 - d_write / px_u) * fade;
    if cov_write > 0.0 {
        c = blend_over(c, card_r, card_g, card_b, cov_write);
        let b_cov = kui_ui::clamp01(0.5 - (abs(d_write + 0.5) - 0.5) / px_u) * fade;
        if b_cov > 0.0 {
            c = blend_over(c, bdr_r, bdr_g, bdr_b, b_cov * border_a);
        }

        // Circular send button background (`28x28` centered at `(296, 82)`)
        let du = u - 296.0;
        let dv = v - 82.0;
        let d_send = sqrt(du * du + dv * dv) - 14.0;
        let cov_send = kui_ui::clamp01(0.5 - d_send / px_u) * fade;
        if cov_send > 0.0 {
            c = blend_over(c, bdr_r, bdr_g, bdr_b, cov_send * send_fill_a);
        }
    }
    c
}

fn rasterize_base_plate(
    dark: bool,
    has_above: bool,
    mirror: bool,
    flat: bool,
    out: u8[>..]&,
) {
    let w_i: i64 = STAGE_W;
    let h_i: i64 = STAGE_H;
    let total = w_i * h_i * 4;
    if out.len != total {
        out.resize(total, 0);
    }

    let tf = ctilt_new(flat, mirror);
    let tray_r: f32 = if dark { 20.0 / 255.0 } else { 245.0 / 255.0 };
    let tray_g: f32 = if dark { 20.0 / 255.0 } else { 245.0 / 255.0 };
    let tray_b: f32 = if dark { 22.0 / 255.0 } else { 245.0 / 255.0 };
    let card_r: f32 = if dark { 28.0 / 255.0 } else { 1.0 };
    let card_g: f32 = if dark { 28.0 / 255.0 } else { 1.0 };
    let card_b: f32 = if dark { 31.0 / 255.0 } else { 1.0 };
    let bdr_r: f32 = if dark { 1.0 } else { 0.0 };
    let bdr_g: f32 = if dark { 1.0 } else { 0.0 };
    let bdr_b: f32 = if dark { 1.0 } else { 0.0 };
    let border_a: f32 = if dark { 0.095 } else { 0.07 };
    let send_a: f32 = if dark { 0.085 } else { 0.06 };
    let sh_a: f32 = if dark { 0.42 } else { 0.10 };

    let bayer: f32[16] = [
        0.0, 8.0, 2.0, 10.0,
        12.0, 4.0, 14.0, 6.0,
        3.0, 11.0, 1.0, 9.0,
        15.0, 7.0, 13.0, 5.0,
    ];
    let px_u: f32 = 1.0;
    let above_u_off: f32 = if mirror { 16.0 } else { -16.0 };
    let above_v_off: f32 = -(BODY_H + ABOVE_GAP);

    var py: i64 = 0;
    while py < h_i {
        let sy: f32 = py + 0.5;
        let row_off = py * w_i;
        var px_i: i64 = 0;
        while px_i < w_i {
            let dst = (row_off + px_i) * 4;
            let sx: f32 = px_i + 0.5;
            let mask = stage_mask_alpha(sx, sy, mirror);
            if mask <= 0.002 {
                out[dst] = 0;
                out[dst + 1] = 0;
                out[dst + 2] = 0;
                out[dst + 3] = 0;
                px_i += 1;
                continue;
            }

            let u, v = ctilt_unproject(tf, sx, sy);
            var c: f32[4] = [0.0, 0.0, 0.0, 0.0];

            // Optional faded predecessor composer above the foreground composer
            if has_above {
                let au = u - above_u_off;
                let av = v - above_v_off;
                if av >= 8.0 && av <= BODY_H + 3.0 && au >= -3.0 && au <= COMP_W + 3.0 {
                    let above_fade = ic_smoothstep(8.0, BODY_H - 6.0, av);
                    if above_fade > 0.005 {
                        c = paint_shell_sdf(
                            c, au, av, px_u, above_fade,
                            tray_r, tray_g, tray_b,
                            card_r, card_g, card_b,
                            bdr_r, bdr_g, bdr_b,
                            border_a, send_a,
                        );
                    }
                }
            }

            // Soft SDF elevation shadow beneath the main composer
            if u >= -24.0 && u <= COMP_W + 24.0 && v >= -16.0 && v <= BODY_H + 36.0 {
                let d_sh = sd_round_rect(u, v - 10.0, 4.0, 4.0, COMP_W - 4.0, BODY_H - 4.0, 16.0);
                if d_sh < 24.0 {
                    let s_t = 1.0 - max(0.0, d_sh) / 24.0;
                    let s_cov = s_t * s_t * sh_a;
                    c = blend_over(c, 0.0, 0.0, 0.0, s_cov);
                }
            }

            // Foreground composer tray + write surface + circular send pill
            c = paint_shell_sdf(
                c, u, v, px_u, 1.0,
                tray_r, tray_g, tray_b,
                card_r, card_g, card_b,
                bdr_r, bdr_g, bdr_b,
                border_a, send_a,
            );

            let out_a = kui_ui::clamp01(c[3] * mask);
            if out_a > 0.0001 {
                let dither = (bayer[(py & 3) * 4 + (px_i & 3)] / 16.0 - 0.5) / 255.0;
                let denom = max(0.0001, c[3]);
                let r = kui_ui::clamp01(c[0] / denom + dither);
                let g = kui_ui::clamp01(c[1] / denom + dither);
                let b = kui_ui::clamp01(c[2] / denom + dither);
                out[dst] = kui_ui::clampf(r * 255.0 + 0.5, 0.0, 255.0) as u8;
                out[dst + 1] = kui_ui::clampf(g * 255.0 + 0.5, 0.0, 255.0) as u8;
                out[dst + 2] = kui_ui::clampf(b * 255.0 + 0.5, 0.0, 255.0) as u8;
                out[dst + 3] = kui_ui::clampf(out_a * 255.0 + 0.5, 0.0, 255.0) as u8;
            } else {
                out[dst] = 0;
                out[dst + 1] = 0;
                out[dst + 2] = 0;
                out[dst + 3] = 0;
            }
            px_i += 1;
        }
        py += 1;
    }

    // 8-neighbor RGB edge-bleed pass so linear texture filtering never fringes dark
    let ndx: i64[8] = [-1, 1, 0, 0, -1, 1, -1, 1];
    let ndy: i64[8] = [0, 0, -1, 1, -1, -1, 1, 1];
    var y: i64 = 1;
    while y < h_i - 1 {
        let row = y * w_i;
        var x: i64 = 1;
        while x < w_i - 1 {
            let idx = (row + x) * 4;
            if out[idx + 3] != 0 {
                x += 1;
                continue;
            }
            var best_a: u8 = 0;
            var best_r: u8 = 0;
            var best_g: u8 = 0;
            var best_b: u8 = 0;
            var ni: i64 = 0;
            while ni < 8 {
                let n = ((y + ndy[ni]) * w_i + (x + ndx[ni])) * 4;
                let na = out[n + 3];
                if na > best_a {
                    best_a = na;
                    best_r = out[n];
                    best_g = out[n + 1];
                    best_b = out[n + 2];
                }
                ni += 1;
            }
            if best_a > 0 {
                out[idx] = best_r;
                out[idx + 1] = best_g;
                out[idx + 2] = best_b;
            }
            x += 1;
        }
        y += 1;
    }
}

fn ensure_base_plate(dark: bool, has_above: bool, mirror: bool, flat: bool) {
    if g_plate_cache.valid
        && g_plate_cache.dark == dark
        && g_plate_cache.has_above == has_above
        && g_plate_cache.mirror == mirror
        && g_plate_cache.flat == flat
        && g_plate_cache.pixels.len == (STAGE_W as i64) * STAGE_H * 4
    {
        return;
    }
    rasterize_base_plate(dark, has_above, mirror, flat, g_plate_cache.pixels);
    g_plate_cache.valid = true;
    g_plate_cache.dark = dark;
    g_plate_cache.has_above = has_above;
    g_plate_cache.mirror = mirror;
    g_plate_cache.flat = flat;
}

// ── Masked Vector Inspection Overlay Helpers ─────────────────────────────────

fn emit_masked_quad(
    dl: kui_ui::DrawList&,
    x0: f32, y0: f32,
    x1: f32, y1: f32,
    x2: f32, y2: f32,
    x3: f32, y3: f32,
    col: kgpui::QuadColor,
    mirror: bool,
) {
    let a0 = col.a * stage_mask_alpha(x0, y0, mirror);
    let a1 = col.a * stage_mask_alpha(x1, y1, mirror);
    let a2 = col.a * stage_mask_alpha(x2, y2, mirror);
    let a3 = col.a * stage_mask_alpha(x3, y3, mirror);
    if max(max(a0, a1), max(a2, a3)) <= 0.002 { return; }

    dl.vertices.push(kui_ui::PathVertex { x: x0, y: y0, r: col.r, g: col.g, b: col.b, a: a0 });
    dl.vertices.push(kui_ui::PathVertex { x: x1, y: y1, r: col.r, g: col.g, b: col.b, a: a1 });
    dl.vertices.push(kui_ui::PathVertex { x: x2, y: y2, r: col.r, g: col.g, b: col.b, a: a2 });
    dl.vertices.push(kui_ui::PathVertex { x: x0, y: y0, r: col.r, g: col.g, b: col.b, a: a0 });
    dl.vertices.push(kui_ui::PathVertex { x: x2, y: y2, r: col.r, g: col.g, b: col.b, a: a2 });
    dl.vertices.push(kui_ui::PathVertex { x: x3, y: y3, r: col.r, g: col.g, b: col.b, a: a3 });
}

fn emit_masked_proj_seg(
    dl: kui_ui::DrawList&,
    tf: ComposerTilt,
    u0: f32, v0: f32,
    u1: f32, v1: f32,
    width_px: f32,
    col: kgpui::QuadColor,
    mirror: bool,
) {
    let du = u1 - u0;
    let dv = v1 - v0;
    let uv_len = sqrt(du * du + dv * dv);
    if uv_len < 0.05 { return; }
    var steps: i64 = ceil(uv_len / 12.0) as i64;
    if steps < 1 { steps = 1; }
    let half = width_px * 0.5;
    var si: i64 = 0;
    while si < steps {
        let t0: f32 = (si as f32) / steps;
        let t1: f32 = ((si + 1) as f32) / steps;
        let xa, ya = ctilt_project(tf, u0 + du * t0, v0 + dv * t0);
        let xb, yb = ctilt_project(tf, u0 + du * t1, v0 + dv * t1);
        let dx = xb - xa;
        let dy = yb - ya;
        let slen = sqrt(dx * dx + dy * dy);
        if slen > 0.05 {
            let nx = (-dy / slen) * half;
            let ny = (dx / slen) * half;
            emit_masked_quad(
                dl,
                xa + nx, ya + ny,
                xb + nx, yb + ny,
                xb - nx, yb - ny,
                xa - nx, ya - ny,
                col,
                mirror,
            );
        }
        si += 1;
    }
}

fn draw_diag_hatch_strip(
    dl: kui_ui::DrawList&,
    tf: ComposerTilt,
    x0: f32, y0: f32,
    x1: f32, y1: f32,
    step: f32,
    phase: f32,
    width_px: f32,
    col: kgpui::QuadColor,
    mirror: bool,
) {
    if x1 <= x0 + 0.4 || y1 <= y0 + 0.4 { return; }
    let k_min = x0 + y0;
    let k_max = x1 + y1;
    let n0 = floor((k_min - phase) / step);
    var k = phase + n0 * step;
    while k <= k_max + step {
        let u_a = max(x0, k - y1);
        let u_b = min(x1, k - y0);
        if u_b > u_a + 0.3 {
            emit_masked_proj_seg(dl, tf, u_a, k - u_a, u_b, k - u_b, width_px, col, mirror);
        }
        k += step;
    }
}

fn draw_proj_dashed_round_rect(
    dl: kui_ui::DrawList&,
    tf: ComposerTilt,
    x0: f32, y0: f32,
    x1: f32, y1: f32,
    rad_in: f32,
    width_px: f32,
    col: kgpui::QuadColor,
    mirror: bool,
) {
    if x1 <= x0 + 1.0 || y1 <= y0 + 1.0 { return; }
    let r = max(0.0, min(rad_in, min((x1 - x0) * 0.5, (y1 - y0) * 0.5)));
    let pi_f = PI as f32;
    let cxs: f32[4] = [x1 - r, x1 - r, x0 + r, x0 + r];
    let cys: f32[4] = [y0 + r, y1 - r, y1 - r, y0 + r];
    let a0s: f32[4] = [-pi_f * 0.5, 0.0, pi_f * 0.5, pi_f];

    var pu: f32[21] = [0.0; 21];
    var pv: f32[21] = [0.0; 21];
    var pi: i64 = 0;
    var ci: i64 = 0;
    while ci < 4 {
        var si: i64 = 0;
        while si < 5 {
            let ang = a0s[ci] + pi_f * 0.5 * (si / 4.0);
            pu[pi] = cxs[ci] + cos(ang) * r;
            pv[pi] = cys[ci] + sin(ang) * r;
            pi += 1;
            si += 1;
        }
        ci += 1;
    }
    pu[20] = pu[0];
    pv[20] = pv[0];

    let period: f32 = 5.0;
    let dash_len: f32 = 2.7;
    var dist: f32 = 0.0;
    var seg_i: i64 = 0;
    while seg_i < 20 {
        let ua = pu[seg_i];
        let va = pv[seg_i];
        let ub = pu[seg_i + 1];
        let vb = pv[seg_i + 1];
        let seg_len = sqrt((ub - ua) * (ub - ua) + (vb - va) * (vb - va));
        if seg_len > 0.01 {
            var pos: f32 = 0.0;
            while pos < seg_len {
                let total_d = dist + pos;
                let cyc = total_d - floor(total_d / period) * period;
                if cyc < dash_len {
                    let step_l = min(seg_len - pos, dash_len - cyc);
                    let t0 = pos / seg_len;
                    let t1 = (pos + step_l) / seg_len;
                    emit_masked_proj_seg(
                        dl, tf,
                        ua + (ub - ua) * t0, va + (vb - va) * t0,
                        ua + (ub - ua) * t1, va + (vb - va) * t1,
                        width_px, col, mirror,
                    );
                    pos += max(0.001, step_l);
                } else {
                    let step_l = min(seg_len - pos, period - cyc);
                    pos += max(0.001, step_l);
                }
            }
            dist += seg_len;
        }
        seg_i += 1;
    }
}

fn draw_tilted_handle(
    dl: kui_ui::DrawList&,
    tf: ComposerTilt,
    hx: f32,
    hy: f32,
    bdr_col: kgpui::QuadColor,
    fill_col: kgpui::QuadColor,
    mirror: bool,
) {
    let ro: f32 = 2.55;
    let ox0, oy0 = ctilt_project(tf, hx - ro, hy - ro);
    let ox1, oy1 = ctilt_project(tf, hx + ro, hy - ro);
    let ox2, oy2 = ctilt_project(tf, hx + ro, hy + ro);
    let ox3, oy3 = ctilt_project(tf, hx - ro, hy + ro);
    emit_masked_quad(dl, ox0, oy0, ox1, oy1, ox2, oy2, ox3, oy3, bdr_col, mirror);

    let ri: f32 = 1.55;
    let ix0, iy0 = ctilt_project(tf, hx - ri, hy - ri);
    let ix1, iy1 = ctilt_project(tf, hx + ri, hy - ri);
    let ix2, iy2 = ctilt_project(tf, hx + ri, hy + ri);
    let ix3, iy3 = ctilt_project(tf, hx - ri, hy + ri);
    emit_masked_quad(dl, ix0, iy0, ix1, iy1, ix2, iy2, ix3, iy3, fill_col, mirror);
}

fn build_overlay_tris(
    dl: kui_ui::DrawList&,
    tf: ComposerTilt,
    dark: bool,
    mirror: bool,
    cur_fx: f32,
    cur_fy: f32,
    cur_fw: f32,
    cur_fh: f32,
    cur_pad: f32,
    cur_gx: f32,
    cur_gy0: f32,
    cur_gy1: f32,
    reveal: f32,
) {
    let box_alpha = kui::pro_ease(kui_ui::clamp01((reveal - 0.10) / 0.45));
    let handle_alpha = kui::pro_ease(kui_ui::clamp01((reveal - 0.24) / 0.45));
    let guide_alpha = kui::pro_ease(kui_ui::clamp01((reveal - 0.42) / 0.48));

    let blue_c = if dark { kui_ui::rgb(0x3b82f6) } else { kui_ui::rgb(0x0190fe) };
    let red_c = kui_ui::rgb(0xff3b30);
    let handle_fill = if dark { kui_ui::rgb(0x19191b) } else { kgpui::white() };
    let hatch_a: f32 = if dark { 0.30 } else { 0.26 };

    let fr = cur_fx + cur_fw;
    let fb = cur_fy + cur_fh;
    let pad_v = max(4.0, cur_pad);

    // 1) Pure diagonal padding hatch (ZERO solid fill tint) + r=3 inner dashed contour + outer frame
    if box_alpha > 0.005 {
        let hatch_step: f32 = 3.8 / 0.85;
        let hatch_phase: f32 = 0.45 / 0.85;
        let hatch_col = kui_ui::to_rgba(blue_c.with_alpha(hatch_a * box_alpha));

        draw_diag_hatch_strip(dl, tf, cur_fx, cur_fy, fr, cur_fy + pad_v, hatch_step, hatch_phase, 0.85, hatch_col, mirror);
        draw_diag_hatch_strip(dl, tf, cur_fx, fb - pad_v, fr, fb, hatch_step, hatch_phase, 0.85, hatch_col, mirror);
        draw_diag_hatch_strip(dl, tf, cur_fx, cur_fy + pad_v, cur_fx + pad_v, fb - pad_v, hatch_step, hatch_phase, 0.85, hatch_col, mirror);
        draw_diag_hatch_strip(dl, tf, fr - pad_v, cur_fy + pad_v, fr, fb - pad_v, hatch_step, hatch_phase, 0.85, hatch_col, mirror);

        let inner_col = kui_ui::to_rgba(blue_c.with_alpha(0.86 * box_alpha));
        draw_proj_dashed_round_rect(dl, tf, cur_fx + pad_v, cur_fy + pad_v, fr - pad_v, fb - pad_v, 3.0, 0.95, inner_col, mirror);

        let outer_col = kui_ui::to_rgba(blue_c.with_alpha(box_alpha));
        emit_masked_proj_seg(dl, tf, cur_fx, cur_fy, fr, cur_fy, 1.25, outer_col, mirror);
        emit_masked_proj_seg(dl, tf, fr, cur_fy, fr, fb, 1.25, outer_col, mirror);
        emit_masked_proj_seg(dl, tf, fr, fb, cur_fx, fb, 1.25, outer_col, mirror);
        emit_masked_proj_seg(dl, tf, cur_fx, fb, cur_fx, cur_fy, 1.25, outer_col, mirror);
    }

    // 2) 4 perspective-tilted 5x5 corner resize handles
    if handle_alpha > 0.005 {
        let h_bdr = kui_ui::to_rgba(blue_c.with_alpha(handle_alpha));
        let h_fill = kui_ui::to_rgba(handle_fill.with_alpha(handle_alpha));
        draw_tilted_handle(dl, tf, cur_fx, cur_fy, h_bdr, h_fill, mirror);
        draw_tilted_handle(dl, tf, fr, cur_fy, h_bdr, h_fill, mirror);
        draw_tilted_handle(dl, tf, fr, fb, h_bdr, h_fill, mirror);
        draw_tilted_handle(dl, tf, cur_fx, fb, h_bdr, h_fill, mirror);
    }

    // 3) `#ff3b30` DASHED animated vertical spacing guide + 7px T-caps (`±3.5`)
    if guide_alpha > 0.005 && cur_gy1 > cur_gy0 {
        let g_end = cur_gy0 + (cur_gy1 - cur_gy0) * guide_alpha;
        let g_col = kui_ui::to_rgba(red_c.with_alpha(guide_alpha));
        var vy = cur_gy0;
        while vy < g_end {
            let vy2 = min(g_end, vy + 3.0);
            if vy2 > vy + 0.15 {
                emit_masked_proj_seg(dl, tf, cur_gx, vy, cur_gx, vy2, 1.25, g_col, mirror);
            }
            vy += 5.0;
        }
        emit_masked_proj_seg(dl, tf, cur_gx - 3.5, cur_gy0, cur_gx + 3.5, cur_gy0, 1.25, g_col, mirror);
        emit_masked_proj_seg(dl, tf, cur_gx - 3.5, g_end, cur_gx + 3.5, g_end, 1.25, g_col, mirror);
    }
}

// ── String & Buffer Helpers ──────────────────────────────────────────────────

fn buf64(s: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    var n = min(s.len, 64);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf256(s: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    var n = min(s.len, 256);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(s[0..n]); }
    out
}

fn push_i64_str(buf: u8[..48]&, v: i64) {
    var n = v;
    if n < 0 { buf.push('-'); n = -n; }
    if n == 0 { buf.push('0'); return; }
    var rev: u8[..16] = [];
    while n > 0 {
        rev.push(('0' + (n % 10)) as u8);
        n = n / 10;
    }
    var i = rev.len - 1;
    while i >= 0 {
        buf.push(rev[i]);
        i -= 1;
    }
}

fn slide_get(s: kui_ui::Slide&, ui: kui_ui::Ui&, reduced: bool) -> f32 {
    let v, act = s.value(reduced);
    if act { ui.request_animation_frame(); }
    v
}

// ── State Struct, Constructors, Builders & Runtime Methods ───────────────────

struct InspectComposer {
    id_str: const u8[:] = "inspect-composer",
    has_message: bool = false,
    message: u8[..256] = [],
    has_custom_above: bool = false,
    has_above: bool = false,
    above: u8[..256] = [],
    has_mode: bool = false,
    mode: u8[..64] = [],
    playing: bool = true,
    hold_ms: i64 = 1600,
    delay_ms: i64 = 600,
    mirror: bool = true,
    flat: bool = false,
    manual_target: i64 = -1,
    pinned_target: i64 = -1,
    has_pinned_region: bool = false,
    pinned_region_val: InspectComposerRegion = InspectComposerRegion.Message,
    fx_slide: kui_ui::Slide = kui_ui::slide_new(0.0),
    fy_slide: kui_ui::Slide = kui_ui::slide_new(0.0),
    fw_slide: kui_ui::Slide = kui_ui::slide_new(320.0),
    fh_slide: kui_ui::Slide = kui_ui::slide_new(64.0),
    pad_slide: kui_ui::Slide = kui_ui::slide_new(10.0),
    gx_slide: kui_ui::Slide = kui_ui::slide_new(216.0),
    gy0_slide: kui_ui::Slide = kui_ui::slide_new(54.0),
    gy1_slide: kui_ui::Slide = kui_ui::slide_new(68.0),
    press_slide: kui_ui::Slide = kui_ui::slide_snappy(0.0),
    was_pressed: bool = false,
    loading: bool = false,
    empty: bool = false,
    clock_start: f64 = 0.0,
    inited: bool = false,
    events: InspectComposerEvent[..16] = [],
}

fn init_composer(st: InspectComposer&, id_s: const u8[:]) {
    let r0 = region_box(InspectComposerRegion.Message, true);
    st.id_str = id_s;
    st.has_message = false;
    st.message.resize(0);
    st.has_custom_above = false;
    st.has_above = false;
    st.above.resize(0);
    st.has_mode = false;
    st.mode.resize(0);
    st.playing = true;
    st.hold_ms = 1600;
    st.delay_ms = 600;
    st.mirror = true;
    st.flat = false;
    st.manual_target = -1;
    st.pinned_target = -1;
    st.has_pinned_region = false;
    st.pinned_region_val = InspectComposerRegion.Message;
    st.fx_slide = kui_ui::slide_new(r0.fx);
    st.fy_slide = kui_ui::slide_new(r0.fy);
    st.fw_slide = kui_ui::slide_new(r0.fw);
    st.fh_slide = kui_ui::slide_new(r0.fh);
    st.pad_slide = kui_ui::slide_new(r0.pad_px);
    st.gx_slide = kui_ui::slide_new(r0.guide_x);
    st.gy0_slide = kui_ui::slide_new(r0.guide_y0);
    st.gy1_slide = kui_ui::slide_new(r0.guide_y1);
    st.press_slide = kui_ui::slide_snappy(0.0);
    st.was_pressed = false;
    st.loading = false;
    st.empty = false;
    st.clock_start = kui_ui::now_secs();
    st.inited = true;
    st.events.resize(0);
}

fn new(id: const u8[:] = "inspect-composer") -> InspectComposer {
    var st = InspectComposer {};
    init_composer(st, id);
    st
}

fn ensure_init(st: InspectComposer&, now: f64) {
    if !st.inited {
        let r0 = region_box(InspectComposerRegion.Message, st.mirror);
        st.fx_slide = kui_ui::slide_new(r0.fx);
        st.fy_slide = kui_ui::slide_new(r0.fy);
        st.fw_slide = kui_ui::slide_new(r0.fw);
        st.fh_slide = kui_ui::slide_new(r0.fh);
        st.pad_slide = kui_ui::slide_new(r0.pad_px);
        st.gx_slide = kui_ui::slide_new(r0.guide_x);
        st.gy0_slide = kui_ui::slide_new(r0.guide_y0);
        st.gy1_slide = kui_ui::slide_new(r0.guide_y1);
        st.press_slide = kui_ui::slide_snappy(0.0);
        st.was_pressed = false;
        st.clock_start = now;
        st.inited = true;
    }
}

fn with_message(st: InspectComposer, msg: const u8[:]) -> InspectComposer {
    var out = st;
    out.has_message = true;
    out.message = buf256(msg);
    out
}

fn with_above(st: InspectComposer, above_msg: const u8[:]) -> InspectComposer {
    var out = st;
    out.has_custom_above = true;
    if above_msg.len > 0 {
        out.has_above = true;
        out.above = buf256(above_msg);
    } else {
        out.has_above = false;
        out.above.resize(0);
    }
    out
}

fn with_above(st: InspectComposer, show_above: bool, above_msg: const u8[:] = "") -> InspectComposer {
    var out = st;
    out.has_custom_above = true;
    out.has_above = show_above;
    if show_above {
        out.above = buf256(above_msg);
    } else {
        out.above.resize(0);
    }
    out
}

fn with_mode(st: InspectComposer, mode_str: const u8[:]) -> InspectComposer {
    var out = st;
    out.has_mode = true;
    out.mode = buf64(mode_str);
    out
}

fn with_playing(st: InspectComposer, playing: bool) -> InspectComposer {
    var out = st;
    out.playing = playing;
    out
}

fn with_hold(st: InspectComposer, hold_ms: i64) -> InspectComposer {
    var out = st;
    out.hold_ms = if hold_ms < 400 { 400 } else { hold_ms };
    out
}

fn with_delay(st: InspectComposer, delay_ms: i64) -> InspectComposer {
    var out = st;
    out.delay_ms = if delay_ms < 0 { 0 } else { delay_ms };
    out
}

fn with_mirror(st: InspectComposer, mirror: bool) -> InspectComposer {
    var out = st;
    out.mirror = mirror;
    if !out.gx_slide.started {
        let r0 = region_box(InspectComposerRegion.Message, mirror);
        out.gx_slide = kui_ui::slide_new(r0.guide_x);
    }
    out
}

fn with_flat(st: InspectComposer, flat: bool) -> InspectComposer {
    var out = st;
    out.flat = flat;
    out
}

fn with_loading(st: InspectComposer, loading: bool) -> InspectComposer {
    var out = st;
    out.loading = loading;
    out
}

fn with_empty(st: InspectComposer, empty: bool) -> InspectComposer {
    var out = st;
    out.empty = empty;
    out
}

fn emit(st: InspectComposer&, ev: InspectComposerEvent) {
    if st.events.len >= MAX_EVENTS {
        var idx: i64 = 1;
        while idx < st.events.len {
            st.events[idx - 1] = st.events[idx];
            idx += 1;
        }
        st.events[st.events.len - 1] = ev;
        return;
    }
    st.events.push(ev);
}

fn events(st: const InspectComposer&) -> const InspectComposerEvent[:] {
    st.events
}

fn clear_events(st: InspectComposer&) {
    st.events.resize(0);
}

fn is_playing(st: const InspectComposer&) -> bool { st.playing }

fn set_playing(st: InspectComposer&, playing: bool) {
    if st.playing != playing {
        st.playing = playing;
        st.clock_start = kui_ui::now_secs();
        st.emit(InspectComposerEvent.PlayingChanged { playing: playing });
    }
}

fn pinned_region(st: const InspectComposer&) -> InspectComposerRegion, bool {
    return st.pinned_region_val, st.has_pinned_region;
}

fn set_pinned_region(
    st: InspectComposer&,
    has_region: bool,
    region: InspectComposerRegion = InspectComposerRegion.Message,
) {
    let next_target: i64 = if has_region { region_index(region) } else { -1 };
    let changed = (st.has_pinned_region != has_region)
        || (has_region && st.pinned_region_val != region)
        || (st.pinned_target != next_target);
    if changed {
        st.has_pinned_region = has_region;
        st.pinned_region_val = region;
        st.pinned_target = next_target;
        st.emit(InspectComposerEvent.PinRegion { has_region: has_region, region: region });
    }
}

fn set_pinned_region(st: InspectComposer&, region: InspectComposerRegion) {
    st.set_pinned_region(true, region);
}

fn is_mirror(st: const InspectComposer&) -> bool { st.mirror }
fn is_flat(st: const InspectComposer&) -> bool { st.flat }
fn is_loading(st: const InspectComposer&) -> bool { st.loading }

fn set_loading(st: InspectComposer&, loading: bool) {
    st.loading = loading;
}

fn is_empty(st: const InspectComposer&) -> bool { st.empty }

fn set_empty(st: InspectComposer&, empty: bool) {
    st.empty = empty;
}

// ── Composer Contents Renderer (Rows A / B / C) ──────────────────────────────

fn wrap_footer_tile(
    ui: kui_ui::Ui&,
    chip_sz: f32,
    s_ui: f32,
    tile_bg: kgpui::Hsla,
    tile_bdr: kgpui::Hsla,
    artwork_el: kui_ui::El,
) -> kui_ui::El {
    kui_ui::div(ui)
        .size(chip_sz)
        .rounded(4.5 * s_ui)
        .bg(tile_bg)
        .border_1()
        .border_color(tile_bdr)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .child(artwork_el)
}

fn append_composer_contents(
    scene: kui_ui::El,
    ui: kui_ui::Ui&,
    message: const u8[:],
    mode_str: const u8[:],
    tf: ComposerTilt,
    u_off: f32,
    v_off: f32,
    dark: bool,
    mirror: bool,
    extra_fade: f32,
) -> kui_ui::El {
    var out = scene;
    let s_ui = ctilt_scale(tf);
    let hint_c = if dark { kgpui::white().with_alpha(0.38) } else { kgpui::black().with_alpha(0.36) };
    let icon_c = if dark { kgpui::white().with_alpha(0.55) } else { kgpui::black().with_alpha(0.45) };
    let muted_c = if dark { kgpui::white().with_alpha(0.50) } else { kgpui::black().with_alpha(0.45) };
    let faint_c = if dark { kgpui::white().with_alpha(0.30) } else { kgpui::black().with_alpha(0.28) };
    let tile_bg = if dark { kui_ui::rgb(0x27272b) } else { kgpui::white() };
    let tile_bdr = if dark { kgpui::white().with_alpha(0.09) } else { kgpui::black().with_alpha(0.07) };

    // Row A: Prompt message (`u = 14, v = 14`)
    let mx, my = ctilt_project(tf, 14.0 + u_off, 14.0 + v_off);
    let m_alpha = stage_mask_alpha(mx + 120.0 * s_ui, my + 12.0 * s_ui, mirror) * extra_fade;
    if m_alpha > 0.02 {
        out = out.child(
            kui_ui::div(ui)
                .absolute()
                .left(mx)
                .top(my)
                .w(286.0 * s_ui)
                .h(40.0 * s_ui)
                .overflow_hidden()
                .opacity(m_alpha)
                .child(
                    kui_ui::text_el(ui, message)
                        .text_size(13.0 * s_ui)
                        .line_height(20.0 * s_ui)
                        .text_color(hint_c)
                )
        );
    }

    // Row B: Toolbar (`u = 10..310, v = 68`)
    let tx, ty = ctilt_project(tf, 10.0 + u_off, 68.0 + v_off);
    let t_alpha = stage_mask_alpha(tx + 140.0 * s_ui, ty + 14.0 * s_ui, mirror) * extra_fade;
    if t_alpha > 0.02 {
        out = out.child(
            kui_ui::div(ui)
                .absolute()
                .left(tx)
                .top(ty)
                .w(300.0 * s_ui)
                .h(28.0 * s_ui)
                .flex_row()
                .items_center()
                .justify_between()
                .opacity(t_alpha)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(4.0 * s_ui)
                        .child(
                            kui_ui::div(ui)
                                .size(28.0 * s_ui)
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .child(kui_ui::svg_el(ui, PLUS_THIN_SVG, 16.0 * s_ui, 16.0, icon_c))
                        )
                        .child(
                            kui_ui::div(ui)
                                .h(28.0 * s_ui)
                                .px_pad(8.0 * s_ui)
                                .flex_row()
                                .items_center()
                                .gap(6.0 * s_ui)
                                .child(kui_ui::svg_el(ui, HAND_MODE_SVG, 15.0 * s_ui, 68.155, icon_c).flex_none())
                                .child(
                                    kui_ui::text_el(ui, mode_str)
                                        .text_size(13.0 * s_ui)
                                        .line_height(18.0 * s_ui)
                                        .text_color(muted_c)
                                        .whitespace_nowrap()
                                )
                                .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 13.0 * s_ui, faint_c).flex_none())
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(4.0 * s_ui)
                        .child(
                            kui_ui::div(ui)
                                .size(28.0 * s_ui)
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .child(kui::pro_icon(ui, kui::ProIcon.Mic, 15.0 * s_ui, icon_c))
                        )
                        .child(
                            kui_ui::div(ui)
                                .size(28.0 * s_ui)
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 15.0 * s_ui, faint_c))
                        )
                )
        );
    }

    // Row C: Tray footer (`Work in a folder` + `Connect apps` with Gmail, Slack, ClickUp)
    let fx_p, fy_p = ctilt_project(tf, 12.0 + u_off, 111.0 + v_off);
    let f_alpha = stage_mask_alpha(fx_p + 150.0 * s_ui, fy_p + 12.0 * s_ui, mirror) * extra_fade;
    if f_alpha > 0.02 {
        let app_sz: f32 = floor(12.5 * s_ui + 0.5);
        let chip_sz = 18.5 * s_ui;
        let gmail_art = kui::pro_app_artwork("gmail");
        let gmail_el = if gmail_art.len > 0 {
            kui_ui::svg_el(ui, gmail_art, app_sz, 24.0, icon_c)
        } else {
            kui::pro_icon(ui, kui::ProIcon.Mail, app_sz, icon_c)
        };
        let slack_art = kui::pro_app_artwork("slack");
        let slack_el = if slack_art.len > 0 {
            kui_ui::svg_el(ui, slack_art, app_sz, 24.0, icon_c)
        } else {
            kui::pro_icon(ui, kui::ProIcon.Sparkles, app_sz, icon_c)
        };
        let clickup_el = kui_ui::svg_el(ui, CLICKUP_MINI_SVG, app_sz, 60.0, icon_c);
        let folder_el = kui_ui::svg_el(ui, FOLDER_MINI_SVG, 15.0 * s_ui, 67.0, icon_c).flex_none();

        out = out.child(
            kui_ui::div(ui)
                .absolute()
                .left(fx_p)
                .top(fy_p)
                .w(296.0 * s_ui)
                .h(24.0 * s_ui)
                .flex_row()
                .items_center()
                .justify_between()
                .opacity(f_alpha)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(6.0 * s_ui)
                        .child(folder_el)
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Work in a folder", "在文件夹中协作"))
                                .text_size(12.0 * s_ui)
                                .line_height(16.0 * s_ui)
                                .text_color(muted_c)
                                .whitespace_nowrap()
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(7.0 * s_ui)
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Connect apps", "连接应用"))
                                .text_size(12.0 * s_ui)
                                .line_height(16.0 * s_ui)
                                .text_color(muted_c)
                                .whitespace_nowrap()
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .items_center()
                                .gap(3.5 * s_ui)
                                .child(wrap_footer_tile(ui, chip_sz, s_ui, tile_bg, tile_bdr, gmail_el))
                                .child(wrap_footer_tile(ui, chip_sz, s_ui, tile_bg, tile_bdr, slack_el))
                                .child(wrap_footer_tile(ui, chip_sz, s_ui, tile_bg, tile_bdr, clickup_el))
                        )
                )
        );
    }
    out
}

// ── Pointer & Keyboard Input Processing ──────────────────────────────────────

fn point_in_bounds(hb: kui_ui::Bounds, x: f32, y: f32) -> bool {
    x >= hb.origin.x
        && x <= hb.origin.x + hb.size.width
        && y >= hb.origin.y
        && y <= hb.origin.y + hb.size.height
}

fn hit_target_pos(st: const InspectComposer&, hb: kui_ui::Bounds, x: f32, y: f32) -> i64 {
    if hb.size.width <= 2.0 { return -1; }
    let sx = x - hb.origin.x;
    let sy = y - hb.origin.y;
    let tf = ctilt_new(st.flat, st.mirror);
    let u, v = ctilt_unproject(tf, sx, sy);
    hit_target_uv(u, v)
}

fn process_inputs(
    st: InspectComposer&,
    ui: kui_ui::Ui&,
    base: u64,
    scene_id: u64,
    now: f64,
    reduced: bool,
) {
    let hb = ui.bounds_of(scene_id);
    let has_bounds = hb.size.width > 2.0 && hb.size.height > 2.0;
    let focused_here = ui.is_focused(base) || ui.is_focused(scene_id);
    var saw_mouse_move = false;

    var ev_i: i64 = 0;
    while ev_i < ui.events.len {
        let ev = ui.events[ev_i];
        match ev.kind {
            MouseMove => {
                saw_mouse_move = true;
                if has_bounds && point_in_bounds(hb, ev.x, ev.y) {
                    let hit = hit_target_pos(st, hb, ev.x, ev.y);
                    if st.manual_target != hit {
                        let was_some = st.manual_target >= 0;
                        st.manual_target = hit;
                        if hit < 0 && was_some && st.pinned_target < 0 && !st.has_pinned_region {
                            st.clock_start = now;
                        }
                    }
                } else if st.manual_target >= 0 {
                    st.manual_target = -1;
                    st.press_slide.duration(0.0, 0.12, reduced);
                    st.was_pressed = false;
                    if st.pinned_target < 0 && !st.has_pinned_region {
                        st.clock_start = now;
                    }
                }
            },
            MouseDown => {
                if ev.button == 1 && has_bounds && point_in_bounds(hb, ev.x, ev.y) {
                    st.press_slide.duration(1.0, 0.08, reduced);
                    st.was_pressed = true;
                    let hit = hit_target_pos(st, hb, ev.x, ev.y);
                    let next_target: i64 = if st.pinned_target == hit { -1 } else { hit };
                    let next_has = next_target >= 0;
                    let next_reg = if next_has {
                        composer_target_box(next_target, st.mirror).region
                    } else {
                        InspectComposerRegion.Message
                    };
                    st.pinned_target = next_target;
                    st.has_pinned_region = next_has;
                    st.pinned_region_val = next_reg;
                    if next_target < 0 && st.manual_target < 0 {
                        st.clock_start = now;
                    }
                    st.emit(InspectComposerEvent.PinRegion { has_region: next_has, region: next_reg });
                }
            },
            MouseUp => {
                if ev.button == 1 && st.was_pressed {
                    st.press_slide.duration(0.0, 0.14, reduced);
                    st.was_pressed = false;
                }
            },
            KeyDown => {
                if focused_here && !ev.cancelled {
                    let k = ui.event_key_name(ev);
                    let no_mods = !ev.ctrl && !ev.meta && !ev.alt;
                    if k == "Down" || k == "Right" || (no_mods && (k == "j" || k == "J")) {
                        let cur: i64 = if st.pinned_target >= 0 {
                            st.pinned_target
                        } else if st.has_pinned_region {
                            region_index(st.pinned_region_val)
                        } else {
                            0
                        };
                        let next_idx = (cur + 1) % 9;
                        let next_reg = composer_target_box(next_idx, st.mirror).region;
                        st.pinned_target = next_idx;
                        st.has_pinned_region = true;
                        st.pinned_region_val = next_reg;
                        st.emit(InspectComposerEvent.PinRegion { has_region: true, region: next_reg });
                        ui.events[ev_i].cancelled = true;
                    } else if k == "Up" || k == "Left" || (no_mods && (k == "k" || k == "K")) {
                        let cur: i64 = if st.pinned_target >= 0 {
                            st.pinned_target
                        } else if st.has_pinned_region {
                            region_index(st.pinned_region_val)
                        } else {
                            0
                        };
                        let next_idx = (cur + 8) % 9;
                        let next_reg = composer_target_box(next_idx, st.mirror).region;
                        st.pinned_target = next_idx;
                        st.has_pinned_region = true;
                        st.pinned_region_val = next_reg;
                        st.emit(InspectComposerEvent.PinRegion { has_region: true, region: next_reg });
                        ui.events[ev_i].cancelled = true;
                    } else if k == "Escape" {
                        st.pinned_target = -1;
                        st.has_pinned_region = false;
                        st.manual_target = -1;
                        st.clock_start = now;
                        st.emit(InspectComposerEvent.PinRegion {
                            has_region: false,
                            region: InspectComposerRegion.Message,
                        });
                        ui.events[ev_i].cancelled = true;
                    } else if k == "Return" || k == "Space" || k == " " {
                        st.playing = !st.playing;
                        st.clock_start = now;
                        st.emit(InspectComposerEvent.PlayingChanged { playing: st.playing });
                        ui.events[ev_i].cancelled = true;
                    }
                }
            },
            _ => {},
        }
        ev_i += 1;
    }

    if !saw_mouse_move && !ui.is_hovered(scene_id) && st.manual_target >= 0 {
        st.manual_target = -1;
        st.press_slide.duration(0.0, 0.12, reduced);
        st.was_pressed = false;
        if st.pinned_target < 0 && !st.has_pinned_region {
            st.clock_start = now;
        }
    }
}

// ── Main Render ──────────────────────────────────────────────────────────────

fn render(st: InspectComposer&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let dark = p.dark || ui.dark_mode;
    let reduced = kui::disabled_motion() || ui.reduced_motion;
    let now = kui_ui::now_secs();
    ensure_init(st, now);

    let base = kui_ui::eid_hash(st.id_str);
    let elapsed_s = max(0.0, now - st.clock_start);

    // 1) Loading shimmer skeleton state (matches Rust lines 1236-1266)
    if st.loading {
        let cycles = elapsed_s / 1.4;
        let phase: f32 = if reduced {
            0.0
        } else {
            ui.request_animation_frame();
            (cycles - floor(cycles)) as f32
        };
        return kui_ui::div(ui)
            .id_u64(kui_ui::eid_child(base, "loading"))
            .w_full()
            .h(STAGE_H)
            .flex_row()
            .items_center()
            .justify_center()
            .child(
                kui_ui::div(ui)
                    .w(300.0)
                    .p(14.0)
                    .rounded(16.0)
                    .bg(p.card)
                    .border_1()
                    .border_color(p.line)
                    .flex_col()
                    .gap(14.0)
                    .child(kui::pro_skeleton_bar_shimmer(ui, 228.0, 28.0, 6.0, phase))
                    .child(kui::pro_skeleton_bar_shimmer(ui, 272.0, 24.0, 8.0, phase))
                    .child(kui::pro_skeleton_bar_shimmer(ui, 260.0, 18.0, 6.0, phase))
            );
    }

    // 2) Empty state (matches Rust lines 1268-1284)
    if st.empty {
        return kui_ui::div(ui)
            .id_u64(kui_ui::eid_child(base, "empty"))
            .w_full()
            .child(kui::pro_empty_state(
                ui,
                kui::ProIcon.NewChat,
                kui::tr(ui, "No composer to inspect", "暂无可检视的输入框"),
                kui::tr(
                    ui,
                    "Provide a prompt message to render the composer inspection scene.",
                    "提供提示词文案后即可展示输入框像素检视场景。",
                ),
            ));
    }

    let scene_id = kui_ui::eid_child(base, "scene");
    process_inputs(st, ui, base, scene_id, now, reduced);

    let post_elapsed_s = max(0.0, now - st.clock_start);
    let elapsed_ms = (post_elapsed_s * 1000.0) as i64;
    let interactive_override: i64 = if st.manual_target >= 0 {
        st.manual_target
    } else if st.pinned_target >= 0 {
        st.pinned_target
    } else if st.has_pinned_region {
        region_index(st.pinned_region_val)
    } else {
        -1
    };
    let auto_animate = !reduced && st.playing && interactive_override < 0;

    var active_target_idx: i64 = 0;
    var reveal: f32 = 1.0;
    if interactive_override >= 0 {
        active_target_idx = interactive_override;
        reveal = 1.0;
    } else if reduced || !st.playing {
        active_target_idx = 0;
        reveal = 1.0;
    } else {
        let reg, rev = step_composer_timeline(st.playing, st.hold_ms, st.delay_ms, elapsed_ms);
        active_target_idx = region_index(reg);
        reveal = rev;
    }

    if auto_animate {
        ui.request_animation_frame();
    }

    let tb = composer_target_box(active_target_idx, st.mirror);
    let rb = tb.rb;
    st.fx_slide.duration(rb.fx, 0.24, reduced);
    st.fy_slide.duration(rb.fy, 0.24, reduced);
    st.fw_slide.duration(rb.fw, 0.24, reduced);
    st.fh_slide.duration(rb.fh, 0.24, reduced);
    st.pad_slide.duration(rb.pad_px, 0.22, reduced);
    st.gx_slide.duration(rb.guide_x, 0.24, reduced);
    st.gy0_slide.duration(rb.guide_y0, 0.24, reduced);
    st.gy1_slide.duration(rb.guide_y1, 0.24, reduced);

    let cur_fx = if reduced { rb.fx } else { slide_get(st.fx_slide, ui, reduced) };
    let cur_fy = if reduced { rb.fy } else { slide_get(st.fy_slide, ui, reduced) };
    let cur_fw = if reduced { rb.fw } else { slide_get(st.fw_slide, ui, reduced) };
    let cur_fh = if reduced { rb.fh } else { slide_get(st.fh_slide, ui, reduced) };
    let cur_pad = if reduced { rb.pad_px } else { slide_get(st.pad_slide, ui, reduced) };
    let cur_gx = if reduced { rb.guide_x } else { slide_get(st.gx_slide, ui, reduced) };
    let cur_gy0 = if reduced { rb.guide_y0 } else { slide_get(st.gy0_slide, ui, reduced) };
    let cur_gy1 = if reduced { rb.guide_y1 } else { slide_get(st.gy1_slide, ui, reduced) };
    let press_t = if reduced { 0.0 } else { slide_get(st.press_slide, ui, reduced) };

    // Resolve configurable message, optional predecessor above, and mode strings
    let main_msg: const u8[:] = if st.has_message {
        st.message[..]
    } else {
        kui::tr(
            ui,
            "Ask the agents to ship the new pricing page",
            "让智能体团队构建并上线全新定价页面",
        )
    };
    let show_above = if st.has_custom_above { st.has_above } else { true };
    let above_msg: const u8[:] = if st.has_custom_above {
        st.above[..]
    } else {
        kui::tr(
            ui,
            "Summarize the pricing research for the team",
            "为团队整理五家竞品的定价调研结论",
        )
    };
    let mode_str: const u8[:] = if st.has_mode {
        st.mode[..]
    } else {
        kui::tr(ui, "Auto", "自动")
    };

    let tf = ctilt_new(st.flat, st.mirror);

    // Cached 504×404 SDF base plate (tilted shells + predecessor fade + SDF shadow + edge mask)
    ensure_base_plate(dark, show_above, st.mirror, st.flat);

    // Crisp tilted inspection overlay (pure hatch + r=3 dashed inner + tilted 5x5 handles + dashed animated red guide)
    var dl = kui_ui::DrawList { .. };
    build_overlay_tris(
        dl, tf, dark, st.mirror,
        cur_fx, cur_fy, cur_fw, cur_fh, cur_pad,
        cur_gx, cur_gy0, cur_gy1, reveal,
    );

    var scene = kui_ui::div(ui)
        .id_u64(scene_id)
        .relative()
        .w(STAGE_W)
        .h(STAGE_H)
        .flex_none()
        .overflow_hidden()
        .cursor_pointer()
        .child(
            kui_ui::raster_el(ui, STAGE_W, STAGE_H, STAGE_W, STAGE_H, g_plate_cache.pixels)
                .absolute()
                .left(0.0)
                .top(0.0)
        )
        .child(
            kui_ui::canvas_el(ui, STAGE_W, STAGE_H, dl.vertices)
                .absolute()
                .left(0.0)
                .top(0.0)
        );

    let above_u_off: f32 = if st.mirror { 16.0 } else { -16.0 };
    let above_v_off: f32 = -(BODY_H + ABOVE_GAP);
    if show_above {
        scene = append_composer_contents(
            scene, ui, above_msg, mode_str, tf,
            above_u_off, above_v_off, dark, st.mirror, 0.55,
        );
    }
    scene = append_composer_contents(
        scene, ui, main_msg, mode_str, tf,
        0.0, 0.0, dark, st.mirror, 1.0,
    );

    // ── Figma Inspection Pills & Hand Cursor ──
    let blue_pill = if dark { kui_ui::rgb(0x3b82f6) } else { kui_ui::rgb(0x0190fe) };
    let red_pill = kui_ui::rgb(0xff3b30);
    let white_ink = kgpui::white();

    let tag_a = kui::pro_ease(kui_ui::clamp01((reveal - 0.30) / 0.45));
    let pad_a = kui::pro_ease(kui_ui::clamp01((reveal - 0.38) / 0.45));
    let dim_a = kui::pro_ease(kui_ui::clamp01((reveal - 0.48) / 0.45));
    let cur_a = kui::pro_ease(kui_ui::clamp01(reveal / 0.38));

    // Layer tag pill cleanly ABOVE-LEFT of the selection frame (`cur_fy - 18.0`)
    let tag_u: f32 = if st.mirror {
        max(cur_fx, min(cur_fx + cur_fw - 68.0, cur_fx + 44.0))
    } else if cur_fy > 12.0 {
        cur_fx - 14.0
    } else {
        cur_fx
    };
    let _, tag_top_y = ctilt_project(tf, tag_u, cur_fy);
    let tag_x, _ = ctilt_project(tf, tag_u, cur_fy - 18.0);
    let tag_y = tag_top_y - 18.0 + press_t * 1.0;

    let is_pinned = st.pinned_target >= 0 || st.has_pinned_region;
    var tag_buf: u8[..48] = [];
    if tb.has_sub_tag {
        tag_buf.append(kui::tr(ui, tb.tag_en, tb.tag_zh));
    } else {
        tag_buf.append(region_label(ui, tb.region));
    }
    if is_pinned {
        tag_buf.append(" •");
    }

    scene = scene.child(
        kui_ui::div(ui)
            .absolute()
            .left(tag_x)
            .top(tag_y)
            .h(15.0)
            .px_pad(5.0)
            .rounded(3.0)
            .bg(blue_pill)
            .flex_row()
            .items_center()
            .gap(3.0)
            .opacity(tag_a * stage_mask_alpha(tag_x + 24.0, tag_y + 7.0, st.mirror))
            .child(kui_ui::svg_el(ui, LAYER_TAG_SVG, 9.0, 12.0, white_ink).flex_none())
            .child(kui::pro_swap_label(
                ui,
                kui_ui::eid_child(base, "layer-tag"),
                tag_buf[..],
                9.0,
                white_ink,
                true,
            ))
    );

    var pad_num: u8[..48] = [];
    push_i64_str(pad_num, floor(cur_pad + 0.5) as i64);

    // Top blue padding badge centered along the top edge when wide enough
    if cur_fw >= 88.0 {
        let pt_x, pt_edge_y = ctilt_project(tf, cur_fx + cur_fw * 0.48, cur_fy);
        let pt_y = pt_edge_y - 6.5;
        scene = scene.child(
            kui_ui::div(ui)
                .absolute()
                .left(pt_x)
                .top(pt_y)
                .h(13.0)
                .px_pad(3.5)
                .rounded(3.0)
                .bg(blue_pill)
                .flex_row()
                .items_center()
                .justify_center()
                .opacity(pad_a * stage_mask_alpha(pt_x, pt_y + 6.0, st.mirror))
                .child(
                    kui_ui::text_el(ui, pad_num[..])
                        .text_size(8.5)
                        .line_height(13.0)
                        .font_medium()
                        .text_color(white_ink)
                        .whitespace_nowrap()
                )
        );
    }

    // Side blue padding badge in the outer margin (exact Rust `ps_x` mask coord)
    let pad_side_u = if st.mirror { cur_fx + cur_fw + 5.0 } else { cur_fx - 20.0 };
    let ps_x, ps_mid_y = ctilt_project(tf, pad_side_u, cur_fy + cur_fh * 0.5);
    let ps_y = ps_mid_y - 6.5;
    scene = scene.child(
        kui_ui::div(ui)
            .absolute()
            .left(ps_x)
            .top(ps_y)
            .h(13.0)
            .px_pad(3.5)
            .rounded(3.0)
            .bg(blue_pill)
            .flex_row()
            .items_center()
            .justify_center()
            .opacity(pad_a * stage_mask_alpha(ps_x, ps_y + 6.0, st.mirror))
            .child(
                kui_ui::text_el(ui, pad_num[..])
                    .text_size(8.5)
                    .line_height(13.0)
                    .font_medium()
                    .text_color(white_ink)
                    .whitespace_nowrap()
            )
    );

    // Red spacing guide badge (`14px` / `8px` / `10px` / `9px`)
    let red_u = if !st.mirror && cur_gx < 30.0 { cur_gx - 42.0 } else { cur_gx + 6.0 };
    let rx, r_mid_y = ctilt_project(tf, red_u, (cur_gy0 + cur_gy1) * 0.5);
    let ry = r_mid_y - 6.5;
    scene = scene.child(
        kui_ui::div(ui)
            .absolute()
            .left(rx)
            .top(ry)
            .h(13.0)
            .px_pad(4.0)
            .rounded(3.0)
            .bg(red_pill)
            .flex_row()
            .items_center()
            .justify_center()
            .opacity(dim_a * stage_mask_alpha(rx + 14.0, ry + 6.0, st.mirror))
            .child(kui::pro_swap_label(
                ui,
                kui_ui::eid_child(base, "gap-tag"),
                rb.gap_label,
                8.5,
                white_ink,
                true,
            ))
    );

    // Dimension pill (`W Fill 300 px` / `W Hug 84 px` / `W Fixed 28 × 28 px`)
    let size_u: f32 = if cur_fy < 10.0 && cur_fw > 200.0 {
        148.0
    } else if st.mirror {
        max(cur_fx, cur_fx + cur_fw - 96.0)
    } else {
        cur_fx + max(0.0, cur_fw - 96.0)
    };
    let size_base_v: f32 = if (cur_fy + cur_fh) >= 96.0 && (cur_fy + cur_fh) < 136.0 {
        BODY_H
    } else {
        cur_fy + cur_fh
    };
    let sz_x, sz_bot_y = ctilt_project(tf, size_u, size_base_v);
    let sz_y = sz_bot_y + 6.0;
    scene = scene.child(
        kui_ui::div(ui)
            .absolute()
            .left(sz_x)
            .top(sz_y)
            .h(15.0)
            .px_pad(5.0)
            .rounded(3.0)
            .bg(blue_pill)
            .flex_row()
            .items_center()
            .gap(4.0)
            .opacity(dim_a * stage_mask_alpha(sz_x + 25.0, sz_y, st.mirror))
            .child(
                kui_ui::text_el(ui, rb.dim_prefix)
                    .text_size(9.0)
                    .line_height(14.0)
                    .text_color(white_ink.opacity(0.76))
                    .whitespace_nowrap()
            )
            .child(kui::pro_swap_label(
                ui,
                kui_ui::eid_child(base, "dim-px"),
                rb.dim_px,
                9.0,
                white_ink,
                true,
            ))
    );

    // Hand cursor positioned in open toolbar/frame space
    let cur_u = if cur_fw > 200.0 { 196.0 } else { cur_fx + cur_fw * 0.68 };
    let cx_p, cy_p = ctilt_project(tf, cur_u, cur_fy + cur_fh - 16.0 + press_t * 1.5);
    let cur_slide = (1.0 - cur_a) * 6.0;
    scene = scene.child(
        kui_ui::div(ui)
            .absolute()
            .left(cx_p + cur_slide)
            .top(cy_p + cur_slide)
            .opacity(cur_a * stage_mask_alpha(cx_p, cy_p, st.mirror))
            .child(kui_ui::svg_el(ui, HAND_CURSOR_SVG, 19.0, 24.0, white_ink))
    );

    let a11y = kui::tr(
        ui,
        "Design-tool pixel inspection of a tilted AI chat composer",
        "三维透视倾斜 AI 对话输入框的像素间距检视场景",
    );
    let fv = ui.is_focus_visible(base);
    var root = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Image)
        .aria_label(a11y)
        .tab_index(0)
        .w_full()
        .min_h(STAGE_H)
        .flex_row()
        .items_center()
        .justify_center()
        .border_1()
        .border_color(if fv { p.focus } else { kgpui::transparent_black() });
    if fv {
        root = root.rounded(14.0);
    }
    root.child(scene)
}

// ── Session-Isolated Preview Demo ────────────────────────────────────────────

var previews: InspectComposer[16] = [InspectComposer {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let st .= previews[slot];
    if ui.begin_demo("inspect-composer:preview") {
        init_composer(st, "inspect-composer");
    }
    st.render(ui)
}
