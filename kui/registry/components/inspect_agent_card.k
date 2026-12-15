// InspectAgentCard — Isometric design-tool pixel inspection scene of an autonomous agent card.
// 1:1 source-level pure-K port of upstream `registry/src/components/inspect_agent_card.rs`.

namespace kui_inspect_agent_card;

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
import primitives.brand_mark;
import primitives.pro_icons;
import components.pro_chrome;

// ── Upstream Constants & Inline SVGs ─────────────────────────────────────────

const STAGE_W: i32 = 504;
const STAGE_H: i32 = 404;
const CARD_W: f32 = 320.0;
const MAIN_H: f32 = 176.0;
const ABOVE_H: f32 = 112.0;
const ABOVE_GAP: f32 = 22.0;
const PERSP_SCALE: f32 = 1.15;
const MAX_EVENTS: i64 = 16;

const LAYER_TAG_SVG: const u8[:] = "<rect x=\"1.5\" y=\"2\" width=\"9\" height=\"3\" rx=\"1\" fill=\"currentColor\"></rect><rect x=\"1.5\" y=\"7\" width=\"6\" height=\"3\" rx=\"1\" fill=\"currentColor\"></rect>";

const CHECK_DONE_SVG: const u8[:] = "<path d=\"M5 14L8.5 17.5L19 6.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"2.4\"></path>";

const HAND_CURSOR_SVG: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"44\" height=\"44\" viewBox=\"0 0 24 24\"><path d=\"M9 11V4.5a1.5 1.5 0 0 1 3 0V10m0-1.5a1.5 1.5 0 0 1 3 0V11m0-1a1.5 1.5 0 0 1 3 0v1.5m0 0a1.5 1.5 0 0 1 3 0V15a7 7 0 0 1-7 7h-1.2a6 6 0 0 1-4.6-2.2L4.6 16.4a1.6 1.6 0 0 1 2.4-2.1L9 16V11\" fill=\"#ffffff\" stroke=\"#111111\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/></svg>";

// ── Public Enums, Data Models & Events (1:1 Rust Parity) ─────────────────────

enum InspectAgentStatus {
    Running,
    Done,
}

enum InspectAgentRow {
    Header,
    Task,
    Meta,
}

fn row_from_index(idx: i64) -> InspectAgentRow {
    let m = ((idx % 3) + 3) % 3;
    if m == 0 { return InspectAgentRow.Header; }
    if m == 1 { return InspectAgentRow.Task; }
    InspectAgentRow.Meta
}

fn row_index(row: InspectAgentRow) -> i64 {
    match row {
        Header => 0,
        Task => 1,
        Meta => 2,
    }
}

fn row_label(ui: const kui_ui::Ui&, row: InspectAgentRow) -> const u8[:] {
    match row {
        Header => kui::tr(ui, "Header", "顶栏"),
        Task => kui::tr(ui, "Task", "任务"),
        Meta => kui::tr(ui, "Meta", "统计"),
    }
}

enum InspectAgentCardEvent {
    PinRow { has_row: bool, row: InspectAgentRow },
    PlayingChanged { playing: bool },
}

struct ToolKey {
    buf: u8[..32] = [],
}

struct InspectAgent {
    name: u8[..64] = [],
    model: u8[..64] = [],
    avatar: u8[..32] = [],
    tools: ToolKey[..4] = [],
    task: u8[..160] = [],
    status: InspectAgentStatus = InspectAgentStatus.Running,
    cost: u8[..32] = [],
    time: u8[..32] = [],
}

// ── Fixed-Buffer UTF-8 Copy Helpers ──────────────────────────────────────────

fn buf32(s: const u8[:]) -> u8[..32] {
    var out: u8[..32] = [];
    var n = min(s.len, 32);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf64(s: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    var n = min(s.len, 64);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf160(s: const u8[:]) -> u8[..160] {
    var out: u8[..160] = [];
    var n = min(s.len, 160);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(s[0..n]); }
    out
}

fn trim_ascii(s: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    var hi: i64 = s.len;
    while lo < hi && (s[lo] == ' ' || s[lo] == '\t' || s[lo] == '\r' || s[lo] == '\n') { lo += 1; }
    while hi > lo && (s[hi - 1] == ' ' || s[hi - 1] == '\t' || s[hi - 1] == '\r' || s[hi - 1] == '\n') { hi -= 1; }
    s[lo..hi]
}

fn eq_ci(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    var i: i64 = 0;
    while i < a.len {
        var ca = a[i];
        var cb = b[i];
        if ca >= 'A' && ca <= 'Z' { ca += 32; }
        if cb >= 'A' && cb <= 'Z' { cb += 32; }
        if ca != cb { return false; }
        i += 1;
    }
    true
}

// ── InspectAgent Builders & Canonical Defaults ───────────────────────────────

fn agent_new(name: const u8[:], model: const u8[:], task: const u8[:]) -> InspectAgent {
    InspectAgent {
        name: buf64(name),
        model: buf64(model),
        avatar: buf32("gpt"),
        tools: [],
        task: buf160(task),
        status: InspectAgentStatus.Running,
        cost: buf32("$0.42"),
        time: buf32("48s"),
    }
}

fn new(name: const u8[:], model: const u8[:], task: const u8[:]) -> InspectAgent {
    agent_new(name, model, task)
}

fn with_avatar(a: InspectAgent, avatar: const u8[:]) -> InspectAgent {
    var out = a;
    out.avatar = buf32(avatar);
    out
}

fn with_tools(a: InspectAgent, tools: const (const u8[:])[:]) -> InspectAgent {
    var out = a;
    out.tools.resize(0);
    let n = min(tools.len, 4);
    var i: i64 = 0;
    while i < n {
        out.tools.push(ToolKey { buf: buf32(tools[i]) });
        i += 1;
    }
    out
}

fn with_status(a: InspectAgent, status: InspectAgentStatus) -> InspectAgent {
    var out = a;
    out.status = status;
    out
}

fn with_cost(a: InspectAgent, cost: const u8[:]) -> InspectAgent {
    var out = a;
    out.cost = buf32(cost);
    out
}

fn with_time(a: InspectAgent, time: const u8[:]) -> InspectAgent {
    var out = a;
    out.time = buf32(time);
    out
}

fn default_main_agent() -> InspectAgent {
    let tools: (const u8[:])[2] = ["github", "stripe"];
    agent_new("Coder", "GPT-6 Sol", "Build the page and wire up checkout")
        .with_avatar("gpt")
        .with_tools(tools)
        .with_status(InspectAgentStatus.Running)
        .with_cost("$0.42")
        .with_time("48s")
}

fn default_above_agent() -> InspectAgent {
    let tools: (const u8[:])[2] = ["notion", "slack"];
    agent_new("Researcher", "Sonnet 5.5", "Compare the pricing of five competitors")
        .with_avatar("claude")
        .with_tools(tools)
        .with_status(InspectAgentStatus.Done)
        .with_cost("$0.18")
        .with_time("55s")
}

// ── Row Metrics & 7 Interactive Target Boxes ─────────────────────────────────

struct RowMetrics {
    frame_top: f32,
    frame_h: f32,
    content_w: f32,
    guide_y0: f32,
    guide_y1: f32,
    gap_label: const u8[:],
}

fn row_metrics(row: InspectAgentRow) -> RowMetrics {
    match row {
        Header => RowMetrics {
            frame_top: 0.0,
            frame_h: 46.0,
            content_w: 242.0,
            guide_y0: -16.0,
            guide_y1: 0.0,
            gap_label: "16px",
        },
        Task => RowMetrics {
            frame_top: 50.0,
            frame_h: 54.0,
            content_w: 242.0,
            guide_y0: 38.0,
            guide_y1: 50.0,
            gap_label: "12px",
        },
        Meta => RowMetrics {
            frame_top: 106.0,
            frame_h: 38.0,
            content_w: 242.0,
            guide_y0: 98.0,
            guide_y1: 106.0,
            gap_label: "8px",
        },
    }
}

struct AgentTargetBox {
    fx: f32,
    fy: f32,
    fw: f32,
    fh: f32,
    pad_px: f32,
    gx: f32,
    gy0: f32,
    gy1: f32,
    gap_label: const u8[:],
    dim_prefix: const u8[:],
    dim_w: f32,
    tag_en: const u8[:],
    tag_zh: const u8[:],
    has_sub_tag: bool,
    row: InspectAgentRow,
}

fn target_box_tag_label(tb: AgentTargetBox, ui: const kui_ui::Ui&) -> const u8[:] {
    if tb.has_sub_tag {
        return kui::tr(ui, tb.tag_en, tb.tag_zh);
    }
    row_label(ui, tb.row)
}

fn agent_target_box(target_idx: i64, mirror: bool) -> AgentTargetBox {
    let gx_open: f32 = if mirror { 96.0 } else { 218.0 };
    if target_idx >= 0 && target_idx <= 2 {
        let row = row_from_index(target_idx);
        let m = row_metrics(row);
        return AgentTargetBox {
            fx: 0.0,
            fy: m.frame_top,
            fw: CARD_W,
            fh: m.frame_h,
            pad_px: 10.0,
            gx: gx_open,
            gy0: m.guide_y0,
            gy1: m.guide_y1,
            gap_label: m.gap_label,
            dim_prefix: "W Fill",
            dim_w: m.content_w,
            tag_en: "",
            tag_zh: "",
            has_sub_tag: false,
            row: row,
        };
    }
    if target_idx == 3 {
        return AgentTargetBox {
            fx: 6.0, fy: 6.0, fw: 158.0, fh: 34.0, pad_px: 4.0,
            gx: 142.0, gy0: 0.0, gy1: 6.0, gap_label: "8px",
            dim_prefix: "W Hug", dim_w: 150.0,
            tag_en: "Agent · Model", tag_zh: "智能体模型", has_sub_tag: true, row: InspectAgentRow.Header,
        };
    }
    if target_idx == 4 {
        return AgentTargetBox {
            fx: 184.0, fy: 6.0, fw: 68.0, fh: 26.0, pad_px: 4.0,
            gx: 242.0, gy0: 0.0, gy1: 6.0, gap_label: "6px",
            dim_prefix: "W Hug", dim_w: 60.0,
            tag_en: "Status Pill", tag_zh: "状态胶囊", has_sub_tag: true, row: InspectAgentRow.Header,
        };
    }
    if target_idx == 5 {
        return AgentTargetBox {
            fx: 6.0, fy: 53.0, fw: 44.0, fh: 24.0, pad_px: 4.0,
            gx: 142.0, gy0: 44.0, gy1: 53.0, gap_label: "6px",
            dim_prefix: "W Hug", dim_w: 36.0,
            tag_en: "Tool Chips", tag_zh: "工具图标", has_sub_tag: true, row: InspectAgentRow.Task,
        };
    }
    AgentTargetBox {
        fx: 6.0, fy: 109.0, fw: 104.0, fh: 28.0, pad_px: 4.0,
        gx: 148.0, gy0: 100.0, gy1: 109.0, gap_label: "8px",
        dim_prefix: "W Hug", dim_w: 96.0,
        tag_en: "Cost · Time", tag_zh: "耗时与费用", has_sub_tag: true, row: InspectAgentRow.Meta,
    }
}

// ── 3D Perspective Homography (`TiltTransform` from upstream) ────────────────

struct TiltTransform {
    flat: bool,
    mirror: bool,
    ox: f32,
    oy: f32,
}

fn tilt_new(flat: bool, mirror: bool) -> TiltTransform {
    var ox: f32 = 96.0;
    var oy: f32 = 150.0;
    if flat {
        ox = 58.0;
        oy = 134.0;
    } else if mirror {
        ox = 46.0;
        oy = 150.0;
    }
    TiltTransform { flat: flat, mirror: mirror, ox: ox, oy: oy }
}

fn tilt_scale(tf: TiltTransform) -> f32 {
    if tf.flat { 1.0 } else { PERSP_SCALE }
}

fn tilt_project(tf: TiltTransform, u: f32, v: f32) -> f32, f32 {
    if tf.flat {
        return tf.ox + u, tf.oy + v;
    }
    let s: f32 = PERSP_SCALE;
    if tf.mirror {
        let u_rel = u - CARD_W;
        let xp = 0.963063 * u_rel + 0.118249 * v;
        let yp = 0.014517 * u_rel + 0.874312 * v;
        let wp = max(0.25, 1.0 + 0.000244 * u_rel - 0.000428 * v);
        return tf.ox + CARD_W * s + (xp / wp) * s, tf.oy + (yp / wp) * s;
    }
    let xp = 0.963063 * u - 0.118249 * v;
    let yp = -0.014517 * u + 0.874312 * v;
    let wp = max(0.25, 1.0 - 0.000244 * u - 0.000428 * v);
    return tf.ox + (xp / wp) * s, tf.oy + (yp / wp) * s;
}

fn tilt_unproject(tf: TiltTransform, sx: f32, sy: f32) -> f32, f32 {
    if tf.flat {
        return sx - tf.ox, sy - tf.oy;
    }
    let s: f32 = PERSP_SCALE;
    if tf.mirror {
        let dx = (sx - (tf.ox + CARD_W * s)) / s;
        let dy = (sy - tf.oy) / s;
        let a11 = 0.963063 - 0.000244 * dx;
        let a12 = 0.118249 + 0.000428 * dx;
        let a21 = 0.014517 - 0.000244 * dy;
        let a22 = 0.874312 + 0.000428 * dy;
        let det = a11 * a22 - a12 * a21;
        if abs(det) < 1e-6 { return 0.0, 0.0; }
        return (dx * a22 - dy * a12) / det + CARD_W, (a11 * dy - a21 * dx) / det;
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

fn iac_smoothstep(edge0: f32, edge1: f32, x: f32) -> f32 {
    let t = kui_ui::clamp01((x - edge0) / (edge1 - edge0));
    t * t * (3.0 - 2.0 * t)
}

fn stage_mask_alpha(sx: f32, sy: f32, mirror: bool) -> f32 {
    let sw = STAGE_W as f32;
    let sh = STAGE_H as f32;
    let mx = if mirror {
        iac_smoothstep(8.0, sw * 0.28, sx)
    } else {
        1.0 - iac_smoothstep(sw * 0.65, sw * 0.94, sx)
    };
    let my_bot = 1.0 - iac_smoothstep(sh * 0.62, sh * 0.84, sy);
    let my_top = iac_smoothstep(14.0, sh * 0.25, sy);
    kui_ui::clamp01(mx * my_bot * my_top)
}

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

fn step_timeline(playing: bool, hold_ms: i64, delay_ms: i64, elapsed_ms: i64) -> InspectAgentRow, f32 {
    if !playing || elapsed_ms < delay_ms {
        return InspectAgentRow.Header, 1.0;
    }
    let active_ms = elapsed_ms - delay_ms;
    let enter_ms: i64 = 520;
    let exit_ms: i64 = 180;
    let hold_c = if hold_ms < 400 { 400 } else { hold_ms };
    let cycle_ms = enter_ms + hold_c + exit_ms;
    let row_idx = ((active_ms / cycle_ms) + 1) % 3;
    let within = active_ms % cycle_ms;
    let reveal: f32 = if within < enter_ms {
        (within as f32) / enter_ms
    } else if within < enter_ms + hold_c {
        1.0
    } else {
        1.0 - kui_ui::clamp01(((within - enter_ms - hold_c) as f32) / exit_ms)
    };
    return row_from_index(row_idx), reveal;
}

// ── Cached 504×404 SDF Static Base Plate (Above Card + Shadow + Main Card + Mask) ──

root struct BasePlateCache {
    valid: bool = false,
    dark: bool = false,
    has_above: bool = true,
    mirror: bool = false,
    flat: bool = false,
    pixels: u8[>..] = [],
}

var g_base_plate: BasePlateCache = BasePlateCache {};

fn rasterize_base_plate_into(
    dark: bool,
    has_above: bool,
    mirror: bool,
    flat: bool,
    out: u8[>..]&,
) {
    let total = (STAGE_W as i64) * STAGE_H * 4;
    if out.len != total {
        out.resize(total, 0);
    }

    let tf = tilt_new(flat, mirror);
    let card_r: f32 = if dark { 28.0 / 255.0 } else { 1.0 };
    let card_g: f32 = if dark { 28.0 / 255.0 } else { 1.0 };
    let card_b: f32 = if dark { 31.0 / 255.0 } else { 1.0 };
    let bdr_v: f32 = if dark { 1.0 } else { 0.0 };
    let border_a: f32 = if dark { 0.10 } else { 0.075 };
    let sh_a: f32 = if dark { 0.40 } else { 0.10 };
    let above_u_off: f32 = if mirror { 16.0 } else { -16.0 };
    let above_y0: f32 = -(ABOVE_H + ABOVE_GAP);
    let above_y1: f32 = -ABOVE_GAP;

    let bayer: f32[16] = [
        0.0, 8.0, 2.0, 10.0,
        12.0, 4.0, 14.0, 6.0,
        3.0, 11.0, 1.0, 9.0,
        15.0, 7.0, 13.0, 5.0,
    ];

    var py: i64 = 0;
    while py < STAGE_H {
        let sy: f32 = py + 0.5;
        let row_off = py * STAGE_W;
        var px_i: i64 = 0;
        while px_i < STAGE_W {
            let sx: f32 = px_i + 0.5;
            let dst = (row_off + px_i) * 4;
            let mask = stage_mask_alpha(sx, sy, mirror);
            if mask <= 0.002 {
                out[dst] = 0;
                out[dst + 1] = 0;
                out[dst + 2] = 0;
                out[dst + 3] = 0;
                px_i += 1;
                continue;
            }

            let u, v = tilt_unproject(tf, sx, sy);
            var cr: f32 = 0.0;
            var cg: f32 = 0.0;
            var cb: f32 = 0.0;
            var ca: f32 = 0.0;

            // 1) Optional faded predecessor card above main card (ABOVE_H = 112, smoothstep vertical fade)
            if has_above {
                let au = u - above_u_off;
                let above_fade = iac_smoothstep(above_y0 + 8.0, above_y1 - 8.0, v);
                if above_fade > 0.005 {
                    let d_above = sd_round_rect(au, v, 0.0, above_y0, CARD_W, above_y1, 8.0);
                    let cov_ab = kui_ui::clamp01(0.5 - d_above) * above_fade;
                    if cov_ab > 0.00001 {
                        let inv = 1.0 - cov_ab;
                        cr = card_r * cov_ab + cr * inv;
                        cg = card_g * cov_ab + cg * inv;
                        cb = card_b * cov_ab + cb * inv;
                        ca = cov_ab + ca * inv;

                        let b_cov = kui_ui::clamp01(0.5 - (abs(d_above + 0.5) - 0.5)) * above_fade * border_a;
                        if b_cov > 0.00001 {
                            let binv = 1.0 - b_cov;
                            cr = bdr_v * b_cov + cr * binv;
                            cg = bdr_v * b_cov + cg * binv;
                            cb = bdr_v * b_cov + cb * binv;
                            ca = b_cov + ca * binv;
                        }
                    }
                }
            }

            // 2) Soft quadratic SDF elevation shadow beneath main card
            let d_sh = sd_round_rect(u, v - 10.0, 4.0, 4.0, CARD_W - 4.0, MAIN_H - 4.0, 8.0);
            if d_sh < 24.0 {
                let sh_t = 1.0 - max(0.0, d_sh) / 24.0;
                let s_cov = sh_t * sh_t * sh_a;
                if s_cov > 0.00001 {
                    let sinv = 1.0 - s_cov;
                    cr *= sinv;
                    cg *= sinv;
                    cb *= sinv;
                    ca = s_cov + ca * sinv;
                }
            }

            // 3) Foreground main agent card surface + 1px border (`320 x 176, r = 8`)
            let d_main = sd_round_rect(u, v, 0.0, 0.0, CARD_W, MAIN_H, 8.0);
            let cov_main = kui_ui::clamp01(0.5 - d_main);
            if cov_main > 0.00001 {
                let minv = 1.0 - cov_main;
                cr = card_r * cov_main + cr * minv;
                cg = card_g * cov_main + cg * minv;
                cb = card_b * cov_main + cb * minv;
                ca = cov_main + ca * minv;

                let b_cov = kui_ui::clamp01(0.5 - (abs(d_main + 0.5) - 0.5)) * border_a;
                if b_cov > 0.00001 {
                    let binv = 1.0 - b_cov;
                    cr = bdr_v * b_cov + cr * binv;
                    cg = bdr_v * b_cov + cg * binv;
                    cb = bdr_v * b_cov + cb * binv;
                    ca = b_cov + ca * binv;
                }
            }

            let out_a = kui_ui::clamp01(ca * mask);
            if out_a > 0.0001 {
                let dither = (bayer[(py & 3) * 4 + (px_i & 3)] / 16.0 - 0.5) / 255.0;
                let inv_a = 1.0 / max(0.0001, ca);
                let rf = kui_ui::clamp01(cr * inv_a + dither);
                let gf = kui_ui::clamp01(cg * inv_a + dither);
                let bf = kui_ui::clamp01(cb * inv_a + dither);
                out[dst] = round(rf * 255.0) as u8;
                out[dst + 1] = round(gf * 255.0) as u8;
                out[dst + 2] = round(bf * 255.0) as u8;
                out[dst + 3] = round(out_a * 255.0) as u8;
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

    // 8-neighbor RGB edge bleed into transparent border pixels (prevents bilinear dark fringe)
    let dxs: i64[8] = [-1, 1, 0, 0, -1, 1, -1, 1];
    let dys: i64[8] = [0, 0, -1, 1, -1, -1, 1, 1];
    var by: i64 = 1;
    while by < STAGE_H - 1 {
        let brow = by * STAGE_W;
        var bx: i64 = 1;
        while bx < STAGE_W - 1 {
            let idx = (brow + bx) * 4;
            if out[idx + 3] == 0 {
                var best_a: u8 = 0;
                var br: u8 = 0;
                var bg: u8 = 0;
                var bb: u8 = 0;
                var ni: i64 = 0;
                while ni < 8 {
                    let nidx = ((by + dys[ni]) * STAGE_W + (bx + dxs[ni])) * 4;
                    let na = out[nidx + 3];
                    if na > best_a {
                        best_a = na;
                        br = out[nidx];
                        bg = out[nidx + 1];
                        bb = out[nidx + 2];
                    }
                    ni += 1;
                }
                if best_a > 0 {
                    out[idx] = br;
                    out[idx + 1] = bg;
                    out[idx + 2] = bb;
                }
            }
            bx += 1;
        }
        by += 1;
    }
}

fn ensure_base_plate(dark: bool, has_above: bool, mirror: bool, flat: bool) -> const u8[:] {
    let expected = (STAGE_W as i64) * STAGE_H * 4;
    if !g_base_plate.valid
        || g_base_plate.dark != dark
        || g_base_plate.has_above != has_above
        || g_base_plate.mirror != mirror
        || g_base_plate.flat != flat
        || g_base_plate.pixels.len != expected
    {
        rasterize_base_plate_into(dark, has_above, mirror, flat, g_base_plate.pixels);
        g_base_plate.valid = true;
        g_base_plate.dark = dark;
        g_base_plate.has_above = has_above;
        g_base_plate.mirror = mirror;
        g_base_plate.flat = flat;
    }
    g_base_plate.pixels
}

// ── Retina Projected Vector Chrome (Hatch, r=3 Dashed Inner, Tilted 5x5 Handles, Dashed Red Guide) ──

fn stroke_projected_line(
    pb: kui_ui::PathBuilder&,
    dl: kui_ui::DrawList&,
    tf: TiltTransform,
    u0: f32,
    v0: f32,
    u1: f32,
    v1: f32,
    w: f32,
    col: kgpui::Hsla,
) {
    let x0, y0 = tilt_project(tf, u0, v0);
    let x1, y1 = tilt_project(tf, u1, v1);
    pb.reset();
    pb.move_to(kui_ui::point(x0, y0));
    pb.line_to(kui_ui::point(x1, y1));
    pb.stroke_into(dl, w, col, false);
}

// Pure 45-degree diagonal hatch (`u + v = k`, exact Rust spacing `3.8 / 0.85 = 4.4706`) with ZERO solid background tint.
fn draw_diagonal_hatch_strip(
    pb: kui_ui::PathBuilder&,
    dl: kui_ui::DrawList&,
    tf: TiltTransform,
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
    col: kgpui::Hsla,
) {
    if x1 <= x0 + 0.25 || y1 <= y0 + 0.25 { return; }
    let step: f32 = 3.8 / 0.85;
    let phase_off: f32 = 0.45 / 0.85;
    let k_min = x0 + y0;
    let k_max = x1 + y1;
    let n0 = floor((k_min - phase_off) / step) - 1.0;
    var k = phase_off + n0 * step;
    while k <= k_max + step {
        let u_a = max(x0, k - y1);
        let u_b = min(x1, k - y0);
        if u_b > u_a + 0.25 {
            stroke_projected_line(pb, dl, tf, u_a, k - u_a, u_b, k - u_b, 0.90, col);
        }
        k += step;
    }
}

// Emit dashed projected polyline with exact period `5.0` (dash `2.7`, gap `2.3`) matching Rust's `r = 3` inner contour.
fn draw_dashed_uv_segment(
    pb: kui_ui::PathBuilder&,
    dl: kui_ui::DrawList&,
    tf: TiltTransform,
    u0: f32,
    v0: f32,
    u1: f32,
    v1: f32,
    dist_ref: f32&,
    w: f32,
    col: kgpui::Hsla,
) {
    let du = u1 - u0;
    let dv = v1 - v0;
    let seg_len = sqrt(du * du + dv * dv);
    if seg_len <= 0.001 { return; }
    let period: f32 = 5.0;
    let dash_len: f32 = 2.7;
    var cur: f32 = 0.0;
    while cur < seg_len {
        let pos = dist_ref + cur;
        let phase = pos - floor(pos / period) * period;
        if phase < dash_len {
            let step = min(seg_len - cur, dash_len - phase);
            if step > 0.15 {
                let t0 = cur / seg_len;
                let t1 = (cur + step) / seg_len;
                stroke_projected_line(
                    pb, dl, tf,
                    u0 + du * t0, v0 + dv * t0,
                    u0 + du * t1, v0 + dv * t1,
                    w, col,
                );
            }
            cur += max(step, 0.1);
        } else {
            cur += max(period - phase, 0.1);
        }
    }
    dist_ref += seg_len;
}

fn draw_projected_dashed_round_rect(
    pb: kui_ui::PathBuilder&,
    dl: kui_ui::DrawList&,
    tf: TiltTransform,
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
    rad: f32,
    col: kgpui::Hsla,
) {
    let iw = x1 - x0;
    let ih = y1 - y0;
    if iw <= 1.0 || ih <= 1.0 { return; }
    let r = min(rad, min(iw * 0.5, ih * 0.5));
    let pi_f = PI as f32;
    let cxs: f32[4] = [x1 - r, x1 - r, x0 + r, x0 + r];
    let cys: f32[4] = [y0 + r, y1 - r, y1 - r, y0 + r];
    let a0s: f32[4] = [-pi_f * 0.5, 0.0, pi_f * 0.5, pi_f];

    var pts_u: f32[..32] = [];
    var pts_v: f32[..32] = [];
    var ci: i64 = 0;
    while ci < 4 {
        var si: i64 = 0;
        while si < 5 {
            let ang = a0s[ci] + pi_f * 0.5 * (si / 4.0);
            pts_u.push(cxs[ci] + cos(ang) * r);
            pts_v.push(cys[ci] + sin(ang) * r);
            si += 1;
        }
        ci += 1;
    }

    var dist: f32 = 0.0;
    let n = pts_u.len;
    var pi: i64 = 0;
    while pi < n {
        let nxt = (pi + 1) % n;
        draw_dashed_uv_segment(pb, dl, tf, pts_u[pi], pts_v[pi], pts_u[nxt], pts_v[nxt], dist, 0.90, col);
        pi += 1;
    }
}

fn push_subdivided_uv_edge(
    pb: kui_ui::PathBuilder&,
    tf: TiltTransform,
    u0: f32,
    v0: f32,
    u1: f32,
    v1: f32,
    first_ref: bool&,
) {
    let du = u1 - u0;
    let dv = v1 - v0;
    let dist = sqrt(du * du + dv * dv);
    let steps = max(1, (ceil(dist / 12.0)) as i64);
    var si: i64 = if first_ref { 0 } else { 1 };
    while si <= steps {
        let t = (si as f32) / steps;
        let sx, sy = tilt_project(tf, u0 + du * t, v0 + dv * t);
        if first_ref {
            pb.move_to(kui_ui::point(sx, sy));
            first_ref = false;
        } else {
            pb.line_to(kui_ui::point(sx, sy));
        }
        si += 1;
    }
}

fn fill_projected_quad(
    pb: kui_ui::PathBuilder&,
    dl: kui_ui::DrawList&,
    tf: TiltTransform,
    u0: f32,
    v0: f32,
    u1: f32,
    v1: f32,
    col: kgpui::Hsla,
) {
    let x0, y0 = tilt_project(tf, u0, v0);
    let x1, y1 = tilt_project(tf, u1, v0);
    let x2, y2 = tilt_project(tf, u1, v1);
    let x3, y3 = tilt_project(tf, u0, v1);
    pb.reset();
    pb.move_to(kui_ui::point(x0, y0));
    pb.line_to(kui_ui::point(x1, y1));
    pb.line_to(kui_ui::point(x2, y2));
    pb.line_to(kui_ui::point(x3, y3));
    pb.close();
    pb.fill_into(dl, col);
}

fn build_overlay_drawlist(
    dl: kui_ui::DrawList&,
    tf: TiltTransform,
    dark: bool,
    mirror: bool,
    cur_fx: f32,
    cur_ft: f32,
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

    var pb = kui_ui::PathBuilder { .. };
    let fr = cur_fx + cur_fw;
    let fb = cur_ft + cur_fh;

    // 1) Pure diagonal hatch (NO solid blue tint) + r=3 rounded inner dashed contour + solid outer border
    if box_alpha > 0.005 {
        let hcol = blue_c.with_alpha(hatch_a * box_alpha);
        draw_diagonal_hatch_strip(pb, dl, tf, cur_fx, cur_ft, fr, cur_ft + cur_pad, hcol);
        draw_diagonal_hatch_strip(pb, dl, tf, cur_fx, fb - cur_pad, fr, fb, hcol);
        draw_diagonal_hatch_strip(pb, dl, tf, cur_fx, cur_ft + cur_pad, cur_fx + cur_pad, fb - cur_pad, hcol);
        draw_diagonal_hatch_strip(pb, dl, tf, fr - cur_pad, cur_ft + cur_pad, fr, fb - cur_pad, hcol);

        draw_projected_dashed_round_rect(
            pb, dl, tf,
            cur_fx + cur_pad, cur_ft + cur_pad,
            fr - cur_pad, fb - cur_pad,
            3.0,
            blue_c.with_alpha(0.86 * box_alpha),
        );

        // Subdivided closed outer selection box so per-vertex `stage_mask_alpha` fades smoothly across full width
        pb.reset();
        var first = true;
        push_subdivided_uv_edge(pb, tf, cur_fx, cur_ft, fr, cur_ft, first);
        push_subdivided_uv_edge(pb, tf, fr, cur_ft, fr, fb, first);
        push_subdivided_uv_edge(pb, tf, fr, fb, cur_fx, fb, first);
        push_subdivided_uv_edge(pb, tf, cur_fx, fb, cur_fx, cur_ft, first);
        pb.close();
        pb.stroke_into(dl, 1.15, blue_c.with_alpha(box_alpha), false);
    }

    // 2) 4 perspective-tilted 5x5 corner resize handles (TL, TR, BR, BL)
    if handle_alpha > 0.005 {
        let h_u: f32[4] = [cur_fx, fr, fr, cur_fx];
        let h_v: f32[4] = [cur_ft, cur_ft, fb, fb];
        var hi: i64 = 0;
        while hi < 4 {
            let hx = h_u[hi];
            let hy = h_v[hi];
            fill_projected_quad(pb, dl, tf, hx - 2.55, hy - 2.55, hx + 2.55, hy + 2.55, blue_c.with_alpha(handle_alpha));
            fill_projected_quad(pb, dl, tf, hx - 1.55, hy - 1.55, hx + 1.55, hy + 1.55, handle_fill.with_alpha(handle_alpha));
            hi += 1;
        }
    }

    // 3) Animated DASHED red `#ff3b30` spacing guide + 7px (`±3.5`) top & bottom T-caps
    if guide_alpha > 0.005 && cur_gy1 > cur_gy0 {
        let g_end = cur_gy0 + (cur_gy1 - cur_gy0) * guide_alpha;
        let gcol = red_c.with_alpha(guide_alpha);
        var dv: f32 = cur_gy0;
        while dv < g_end - 0.1 {
            let dv2 = min(g_end, dv + 3.0);
            stroke_projected_line(pb, dl, tf, cur_gx, dv, cur_gx, dv2, 1.15, gcol);
            dv += 5.0;
        }
        stroke_projected_line(pb, dl, tf, cur_gx - 3.5, cur_gy0, cur_gx + 3.5, cur_gy0, 1.15, gcol);
        stroke_projected_line(pb, dl, tf, cur_gx - 3.5, g_end, cur_gx + 3.5, g_end, 1.15, gcol);
    }

    // 4) Per-vertex `stage_mask_alpha` edge fade (works over ANY background for both `mirror=false` and `mirror=true`)
    var vi: i64 = 0;
    while vi < dl.vertices.len {
        let m = stage_mask_alpha(dl.vertices[vi].x, dl.vertices[vi].y, mirror);
        dl.vertices[vi].a *= m;
        vi += 1;
    }
}

// ── State Struct, Constructors, Builders & Runtime Methods ───────────────────

struct InspectAgentCard {
    id_str: const u8[:] = "inspect-agent-card",
    agent: InspectAgent = InspectAgent {},
    has_above: bool = true,
    above: InspectAgent = InspectAgent {},
    playing: bool = true,
    hold_ms: i64 = 1600,
    delay_ms: i64 = 600,
    mirror: bool = false,
    flat: bool = false,
    manual_target: i64 = -1,
    pinned_target: i64 = -1,
    has_pinned_row: bool = false,
    pinned_row_val: InspectAgentRow = InspectAgentRow.Header,
    fx_slide: kui_ui::Slide = kui_ui::slide_new(0.0),
    ft_slide: kui_ui::Slide = kui_ui::slide_new(0.0),
    fw_slide: kui_ui::Slide = kui_ui::slide_new(320.0),
    fh_slide: kui_ui::Slide = kui_ui::slide_new(46.0),
    pad_slide: kui_ui::Slide = kui_ui::slide_new(10.0),
    gx_slide: kui_ui::Slide = kui_ui::slide_new(218.0),
    gy0_slide: kui_ui::Slide = kui_ui::slide_new(-16.0),
    gy1_slide: kui_ui::Slide = kui_ui::slide_new(0.0),
    press_slide: kui_ui::Slide = kui_ui::slide_snappy(0.0),
    loading: bool = false,
    empty: bool = false,
    clock_start: f64 = 0.0,
    inited: bool = false,
    has_rendered: bool = false,
    events: InspectAgentCardEvent[..16] = [],
}

fn init_card(st: InspectAgentCard&, id_str: const u8[:]) {
    let t0 = agent_target_box(0, false);
    st.id_str = id_str;
    st.agent = default_main_agent();
    st.has_above = true;
    st.above = default_above_agent();
    st.playing = true;
    st.hold_ms = 1600;
    st.delay_ms = 600;
    st.mirror = false;
    st.flat = false;
    st.manual_target = -1;
    st.pinned_target = -1;
    st.has_pinned_row = false;
    st.pinned_row_val = InspectAgentRow.Header;
    st.fx_slide = kui_ui::slide_new(t0.fx);
    st.ft_slide = kui_ui::slide_new(t0.fy);
    st.fw_slide = kui_ui::slide_new(t0.fw);
    st.fh_slide = kui_ui::slide_new(t0.fh);
    st.pad_slide = kui_ui::slide_new(t0.pad_px);
    st.gx_slide = kui_ui::slide_new(t0.gx);
    st.gy0_slide = kui_ui::slide_new(t0.gy0);
    st.gy1_slide = kui_ui::slide_new(t0.gy1);
    st.press_slide = kui_ui::slide_snappy(0.0);
    st.loading = false;
    st.empty = false;
    st.clock_start = kui_ui::now_secs();
    st.inited = true;
    st.has_rendered = false;
    st.events.resize(0);
}

fn new(id: const u8[:] = "inspect-agent-card") -> InspectAgentCard {
    var st = InspectAgentCard {};
    init_card(st, id);
    st
}

fn ensure_init(st: InspectAgentCard&, now: f64) {
    if !st.inited {
        let t0 = agent_target_box(0, st.mirror);
        if st.agent.name.len == 0 && st.agent.model.len == 0 && st.agent.task.len == 0 {
            st.agent = default_main_agent();
        }
        if st.has_above && st.above.name.len == 0 && st.above.model.len == 0 && st.above.task.len == 0 {
            st.above = default_above_agent();
        }
        st.fx_slide = kui_ui::slide_new(t0.fx);
        st.ft_slide = kui_ui::slide_new(t0.fy);
        st.fw_slide = kui_ui::slide_new(t0.fw);
        st.fh_slide = kui_ui::slide_new(t0.fh);
        st.pad_slide = kui_ui::slide_new(t0.pad_px);
        st.gx_slide = kui_ui::slide_new(t0.gx);
        st.gy0_slide = kui_ui::slide_new(t0.gy0);
        st.gy1_slide = kui_ui::slide_new(t0.gy1);
        st.press_slide = kui_ui::slide_snappy(0.0);
        st.clock_start = now;
        st.inited = true;
    }
}

fn with_agent(c: InspectAgentCard, agent: InspectAgent) -> InspectAgentCard {
    var out = c;
    out.agent = agent;
    out
}

fn with_above(c: InspectAgentCard, above: InspectAgent) -> InspectAgentCard {
    var out = c;
    out.has_above = true;
    out.above = above;
    out
}

fn with_above(c: InspectAgentCard, show: bool) -> InspectAgentCard {
    var out = c;
    out.has_above = show;
    if show && out.above.name.len == 0 && out.above.model.len == 0 && out.above.task.len == 0 {
        out.above = default_above_agent();
    }
    out
}

fn with_above(c: InspectAgentCard, show: bool, above: InspectAgent) -> InspectAgentCard {
    var out = c;
    out.has_above = show;
    if show { out.above = above; }
    out
}

fn without_above(c: InspectAgentCard) -> InspectAgentCard {
    var out = c;
    out.has_above = false;
    out
}

fn with_playing(c: InspectAgentCard, playing: bool) -> InspectAgentCard {
    var out = c;
    out.playing = playing;
    out
}

fn with_hold(c: InspectAgentCard, hold_ms: i64) -> InspectAgentCard {
    var out = c;
    out.hold_ms = if hold_ms < 400 { 400 } else { hold_ms };
    out
}

fn with_delay(c: InspectAgentCard, delay_ms: i64) -> InspectAgentCard {
    var out = c;
    out.delay_ms = if delay_ms < 0 { 0 } else { delay_ms };
    out
}

fn with_mirror(c: InspectAgentCard, mirror: bool) -> InspectAgentCard {
    var out = c;
    out.mirror = mirror;
    if !out.has_rendered {
        let t0 = agent_target_box(0, mirror);
        out.gx_slide = kui_ui::slide_new(t0.gx);
    }
    out
}

fn with_flat(c: InspectAgentCard, flat: bool) -> InspectAgentCard {
    var out = c;
    out.flat = flat;
    out
}

fn with_loading(c: InspectAgentCard, loading: bool) -> InspectAgentCard {
    var out = c;
    out.loading = loading;
    out
}

fn with_empty(c: InspectAgentCard, empty: bool) -> InspectAgentCard {
    var out = c;
    out.empty = empty;
    out
}

fn emit(st: InspectAgentCard&, ev: InspectAgentCardEvent) {
    if st.events.len >= MAX_EVENTS {
        var i: i64 = 1;
        while i < st.events.len {
            st.events[i - 1] = st.events[i];
            i += 1;
        }
        st.events[st.events.len - 1] = ev;
        return;
    }
    st.events.push(ev);
}

fn events(st: const InspectAgentCard&) -> const InspectAgentCardEvent[:] {
    st.events
}

fn clear_events(st: InspectAgentCard&) {
    st.events.resize(0);
}

fn is_playing(st: const InspectAgentCard&) -> bool {
    st.playing
}

fn set_playing(st: InspectAgentCard&, playing: bool) {
    if st.playing != playing {
        st.playing = playing;
        st.clock_start = kui_ui::now_secs();
        st.emit(InspectAgentCardEvent.PlayingChanged { playing: playing });
    }
}

fn pinned_row(st: const InspectAgentCard&) -> InspectAgentRow, bool {
    return st.pinned_row_val, st.has_pinned_row;
}

fn has_pinned_row(st: const InspectAgentCard&) -> bool {
    st.has_pinned_row
}

fn set_pinned_row(st: InspectAgentCard&, has_row: bool, row: InspectAgentRow = InspectAgentRow.Header) {
    let target_idx: i64 = if has_row { row_index(row) } else { -1 };
    let changed = (st.has_pinned_row != has_row)
        || (has_row && st.pinned_row_val != row)
        || (st.pinned_target != target_idx);
    if changed {
        st.has_pinned_row = has_row;
        st.pinned_row_val = row;
        st.pinned_target = target_idx;
        st.emit(InspectAgentCardEvent.PinRow { has_row: has_row, row: row });
    }
}

fn set_pinned_row(st: InspectAgentCard&, row: InspectAgentRow) {
    set_pinned_row(st, true, row);
}

fn is_mirror(st: const InspectAgentCard&) -> bool {
    st.mirror
}

fn is_flat(st: const InspectAgentCard&) -> bool {
    st.flat
}

fn is_loading(st: const InspectAgentCard&) -> bool {
    st.loading
}

fn set_loading(st: InspectAgentCard&, loading: bool) {
    if st.loading != loading {
        st.loading = loading;
    }
}

fn is_empty(st: const InspectAgentCard&) -> bool {
    st.empty
}

fn set_empty(st: InspectAgentCard&, empty: bool) {
    if st.empty != empty {
        st.empty = empty;
    }
}

// Hit test in card-local `(u, v)` coordinates. Guards target `5` (Tool Chips) on `agent.tools.len > 0`.
fn hit_target_uv(st: const InspectAgentCard&, u: f32, v: f32) -> i64 {
    if u < 0.0 || u > CARD_W || v < 0.0 || v > MAIN_H { return -1; }
    if u >= 184.0 && u <= 252.0 && v >= 4.0 && v <= 34.0 { return 4; }
    if u >= 6.0 && u <= 168.0 && v >= 4.0 && v <= 40.0 { return 3; }
    if st.agent.tools.len > 0 && u >= 6.0 && u <= 52.0 && v >= 48.0 && v <= 80.0 { return 5; }
    if u >= 6.0 && u <= 114.0 && v >= 104.0 && v <= 140.0 { return 6; }
    if v < 48.0 { return 0; }
    if v < 104.0 { return 1; }
    2
}

// ── UI Sub-Component Builders (Extracted Helpers for libtcc Safety) ──────────

fn render_status_pill(
    ui: kui_ui::Ui&,
    status: InspectAgentStatus,
    spin_turn: f32,
    s_ui: f32,
    dark: bool,
) -> kui_ui::El {
    match status {
        Running => {
            let bg = if dark {
                kgpui::hsla(217.0 / 360.0, 0.91, 0.60, 0.18)
            } else {
                kgpui::hsla(205.0 / 360.0, 1.0, 0.48, 0.10)
            };
            let fg = if dark { kui_ui::rgb(0x7ab4ff) } else { kui_ui::rgb(0x006dcb) };
            let csz = 12.0 * s_ui;
            let rad = 4.3 * s_ui;
            var dl = kui_ui::DrawList { .. };
            var pb = kui_ui::PathBuilder { .. };
            pb.add_circle(csz * 0.5, csz * 0.5, rad, 16);
            pb.stroke_into(dl, 1.5 * s_ui, fg.with_alpha(0.26));
            pb.reset();
            var si: i64 = 0;
            while si <= 8 {
                let a: f32 = (spin_turn + si / 24.0) * TAU;
                let pt = kui_ui::point(csz * 0.5 + cos(a) * rad, csz * 0.5 + sin(a) * rad);
                if si == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
                si += 1;
            }
            pb.stroke_into(dl, 1.6 * s_ui, fg);

            return kui_ui::div(ui)
                .h(19.0 * s_ui)
                .pl(5.5 * s_ui)
                .pr(6.5 * s_ui)
                .rounded(4.5 * s_ui)
                .bg(bg)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(4.0 * s_ui)
                .child(kui_ui::canvas_el(ui, csz, csz, dl.vertices).flex_none())
                .child(
                    kui_ui::text_el(ui, "Running")
                        .text_size(11.0 * s_ui)
                        .line_height(16.0 * s_ui)
                        .font_medium()
                        .text_color(fg)
                        .whitespace_nowrap()
                );
        },
        Done => {
            let bg = if dark {
                kgpui::hsla(142.0 / 360.0, 0.71, 0.45, 0.16)
            } else {
                kgpui::hsla(139.0 / 360.0, 1.0, 0.32, 0.10)
            };
            let fg = if dark { kui_ui::rgb(0x5fd38a) } else { kui_ui::rgb(0x007d2e) };
            return kui_ui::div(ui)
                .h(19.0 * s_ui)
                .pl(4.5 * s_ui)
                .pr(6.5 * s_ui)
                .rounded(4.5 * s_ui)
                .bg(bg)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(3.5 * s_ui)
                .child(kui_ui::svg_el(ui, CHECK_DONE_SVG, 11.0 * s_ui, 24.0, fg).flex_none())
                .child(
                    kui_ui::text_el(ui, "Done")
                        .text_size(11.0 * s_ui)
                        .line_height(16.0 * s_ui)
                        .font_medium()
                        .text_color(fg)
                        .whitespace_nowrap()
                );
        },
    }
}

fn render_avatar_tile(
    ui: kui_ui::Ui&,
    avatar_key: const u8[:],
    agent_name: const u8[:],
    s_ui: f32,
    tile_bg: kgpui::Hsla,
    tile_bdr: kgpui::Hsla,
    ink_c: kgpui::Hsla,
) -> kui_ui::El {
    let art_sz = round(13.5 * s_ui);
    let trimmed = trim_ascii(avatar_key);
    let art = kui::pro_app_artwork(trimmed);
    let bm, has_bm = kui::infer_app_brand(trimmed);
    let mark = if art.len > 0 {
        kui_ui::svg_el(ui, art, art_sz, 24.0, ink_c)
    } else if has_bm {
        kui::brand_mark_el(ui, bm, art_sz, ink_c)
    } else {
        let initial: const u8[:] = if agent_name.len > 0 {
            let _, nxt = kui_ui::utf8_next(agent_name, 0);
            agent_name[0..min(nxt, agent_name.len)]
        } else {
            "A"
        };
        kui_ui::text_el(ui, initial)
            .text_size(10.0 * s_ui)
            .font_semibold()
            .text_color(ink_c)
            .whitespace_nowrap()
    };

    kui_ui::div(ui)
        .size(23.0 * s_ui)
        .rounded(6.0 * s_ui)
        .bg(tile_bg)
        .border_1()
        .border_color(tile_bdr)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .child(mark)
}

fn render_tool_strip(
    ui: kui_ui::Ui&,
    tools: const ToolKey[:],
    s_ui: f32,
    tile_bg: kgpui::Hsla,
    tile_bdr: kgpui::Hsla,
    ink_c: kgpui::Hsla,
) -> kui_ui::El {
    let chip_sz = 16.5 * s_ui;
    let chip_rad = 4.2 * s_ui;
    let inner_sz = round(10.5 * s_ui);
    var strip = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(3.5 * s_ui)
        .mr(6.5 * s_ui)
        .flex_none();

    var ti: i64 = 0;
    while ti < tools.len {
        let raw_key: const u8[:] = tools[ti].buf;
        let trimmed = trim_ascii(raw_key);
        let art = kui::pro_app_artwork(trimmed);
        if eq_ci(trimmed, "stripe") && art.len > 0 {
            strip = strip.child(
                kui_ui::div(ui)
                    .size(chip_sz)
                    .rounded(chip_rad)
                    .overflow_hidden()
                    .flex_none()
                    .child(kui_ui::svg_el(ui, art, chip_sz, 24.0, ink_c))
            );
        } else {
            let bm, has_bm = kui::infer_app_brand(trimmed);
            let inner = if art.len > 0 {
                kui_ui::svg_el(ui, art, inner_sz, 24.0, ink_c)
            } else if has_bm {
                kui::brand_mark_el(ui, bm, inner_sz, ink_c)
            } else {
                kui_ui::text_el(ui, "•")
                    .text_size(8.0 * s_ui)
                    .text_color(ink_c)
                    .whitespace_nowrap()
            };
            strip = strip.child(
                kui_ui::div(ui)
                    .size(chip_sz)
                    .rounded(chip_rad)
                    .bg(tile_bg)
                    .border_1()
                    .border_color(tile_bdr)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(inner)
            );
        }
        ti += 1;
    }
    strip
}

fn append_card_rows(
    scene: kui_ui::El,
    ui: kui_ui::Ui&,
    agent: const InspectAgent&,
    tf: TiltTransform,
    u_offset: f32,
    v_offset: f32,
    spin_turn: f32,
    dark: bool,
    mirror: bool,
    extra_fade: f32,
) -> kui_ui::El {
    var out = scene;
    let s_ui = tilt_scale(tf);
    let strong_c = if dark { kgpui::white() } else { kgpui::black() };
    let ink_c = if dark { kgpui::white().with_alpha(0.92) } else { kgpui::black().with_alpha(0.88) };
    let text_c = if dark { kgpui::white().with_alpha(0.62) } else { kgpui::black().with_alpha(0.61) };
    let muted_c = if dark { kgpui::white().with_alpha(0.45) } else { kgpui::black().with_alpha(0.45) };
    let tile_bg = if dark { kui_ui::rgb(0x27272b) } else { kgpui::white() };
    let tile_bdr = if dark { kgpui::white().with_alpha(0.10) } else { kgpui::black().with_alpha(0.08) };

    // Row 0: Header (`u = 10..252, v = 9`)
    let hx, hy = tilt_project(tf, 10.0 + u_offset, 9.0 + v_offset);
    let h_alpha = stage_mask_alpha(hx + 80.0 * s_ui, hy + 14.0 * s_ui, mirror) * extra_fade;
    if h_alpha > 0.02 {
        out = out.child(
            kui_ui::div(ui)
                .absolute()
                .left(hx)
                .top(hy)
                .w(242.0 * s_ui)
                .flex_row()
                .items_center()
                .gap(8.5 * s_ui)
                .opacity(h_alpha)
                .child(render_avatar_tile(ui, agent.avatar, agent.name, s_ui, tile_bg, tile_bdr, ink_c))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .child(
                            kui_ui::text_el(ui, agent.name)
                                .text_size(13.0 * s_ui)
                                .line_height(16.0 * s_ui)
                                .font_medium()
                                .text_color(strong_c)
                                .whitespace_nowrap()
                                .truncate()
                        )
                        .child(
                            kui_ui::text_el(ui, agent.model)
                                .text_size(11.0 * s_ui)
                                .line_height(14.0 * s_ui)
                                .text_color(muted_c)
                                .whitespace_nowrap()
                                .truncate()
                        )
                )
                .child(render_status_pill(ui, agent.status, spin_turn, s_ui, dark))
        );
    }

    // Row 1: Task (`u = 10..252, v = 56` on main, `v = 45` on compact above card)
    let task_v: f32 = if v_offset < 0.0 { 45.0 } else { 56.0 };
    let tx, ty = tilt_project(tf, 10.0 + u_offset, task_v + v_offset);
    let t_alpha = stage_mask_alpha(tx + 80.0 * s_ui, ty + 14.0 * s_ui, mirror) * extra_fade;
    if t_alpha > 0.02 {
        var task_row = kui_ui::div(ui)
            .absolute()
            .left(tx)
            .top(ty)
            .w(236.0 * s_ui)
            .flex_row()
            .items_start()
            .opacity(t_alpha);
        if agent.tools.len > 0 {
            task_row = task_row.child(render_tool_strip(ui, agent.tools, s_ui, tile_bg, tile_bdr, ink_c));
        }
        task_row = task_row.child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .child(
                    kui_ui::text_el(ui, agent.task)
                        .text_size(12.0 * s_ui)
                        .line_height(16.5 * s_ui)
                        .text_color(text_c)
                )
        );
        out = out.child(task_row);
    }

    // Row 2: Meta (`u = 10..252, v = 113` on main, `v = 84` on compact above card)
    let meta_v: f32 = if v_offset < 0.0 { 84.0 } else { 113.0 };
    let mx, my = tilt_project(tf, 10.0 + u_offset, meta_v + v_offset);
    let m_alpha = stage_mask_alpha(mx + 40.0 * s_ui, my + 8.0 * s_ui, mirror) * extra_fade;
    if m_alpha > 0.02 {
        var meta_time: u8[..40] = [];
        meta_time.append("· ");
        meta_time.append(agent.time);
        out = out.child(
            kui_ui::div(ui)
                .absolute()
                .left(mx)
                .top(my)
                .w(236.0 * s_ui)
                .h(20.0 * s_ui)
                .flex_row()
                .items_center()
                .gap(4.0 * s_ui)
                .opacity(m_alpha)
                .child(
                    kui_ui::text_el(ui, agent.cost)
                        .text_size(11.5 * s_ui)
                        .line_height(16.0 * s_ui)
                        .font_medium()
                        .text_color(ink_c)
                        .whitespace_nowrap()
                )
                .child(
                    kui_ui::text_el(ui, meta_time[..])
                        .text_size(11.5 * s_ui)
                        .line_height(16.0 * s_ui)
                        .text_color(muted_c)
                        .whitespace_nowrap()
                )
        );
    }
    out
}

fn push_i64_str(buf: u8[..48]&, val: i64) {
    var n = val;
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

fn append_figma_pills(
    scene_in: kui_ui::El,
    ui: kui_ui::Ui&,
    base: u64,
    tf: TiltTransform,
    tb: AgentTargetBox,
    dark: bool,
    mirror: bool,
    is_pinned: bool,
    cur_fx: f32,
    cur_ft: f32,
    cur_fw: f32,
    cur_fh: f32,
    cur_pad: f32,
    cur_gx: f32,
    cur_gy0: f32,
    cur_gy1: f32,
    press_t: f32,
    reveal: f32,
) -> kui_ui::El {
    var scene = scene_in;
    let blue_pill = if dark { kui_ui::rgb(0x3b82f6) } else { kui_ui::rgb(0x0190fe) };
    let red_pill = kui_ui::rgb(0xff3b30);
    let white_ink = kgpui::white();

    let tag_a = kui::pro_ease(kui_ui::clamp01((reveal - 0.30) / 0.45));
    let pad_a = kui::pro_ease(kui_ui::clamp01((reveal - 0.38) / 0.45));
    let dim_a = kui::pro_ease(kui_ui::clamp01((reveal - 0.48) / 0.45));
    let cur_a = kui::pro_ease(kui_ui::clamp01(reveal / 0.38));

    // 1) Layer tag pill cleanly ABOVE-LEFT of the selection frame (`cur_ft - 18.0`)
    let tag_u: f32 = if mirror {
        max(cur_fx, min(cur_fx + cur_fw - 68.0, cur_fx + 42.0))
    } else if cur_ft > 12.0 {
        cur_fx - 16.0
    } else {
        cur_fx
    };
    let _, tag_top_y = tilt_project(tf, tag_u, cur_ft);
    let tag_x, _ = tilt_project(tf, tag_u, cur_ft - 18.0);
    let tag_y = tag_top_y - 18.0 + press_t * 1.0;

    var tag_buf: u8[..48] = [];
    tag_buf.append(target_box_tag_label(tb, ui));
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
            .opacity(tag_a * stage_mask_alpha(tag_x + 24.0, tag_y + 7.0, mirror))
            .child(kui_ui::svg_el(ui, LAYER_TAG_SVG, 9.0, 12.0, white_ink).flex_none())
            .child(kui::pro_swap_label(ui, kui_ui::eid_child(base, "layer-tag"), tag_buf[..], 9.0, white_ink, true))
    );

    // 2) Padding badge numbers (`10` / `4`)
    var pad_str: u8[..48] = [];
    push_i64_str(pad_str, round(cur_pad) as i64);

    if cur_fw >= 90.0 {
        let pt_x, pt_edge_y = tilt_project(tf, cur_fx + cur_fw * 0.46, cur_ft);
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
                .opacity(pad_a * stage_mask_alpha(pt_x, pt_y + 6.0, mirror))
                .child(
                    kui_ui::text_el(ui, pad_str[..])
                        .text_size(8.5)
                        .line_height(13.0)
                        .font_medium()
                        .text_color(white_ink)
                        .whitespace_nowrap()
                )
        );
    }

    let pad_side_u = if mirror { cur_fx + cur_fw + 5.0 } else { cur_fx - 20.0 };
    let ps_x, ps_mid_y = tilt_project(tf, pad_side_u, cur_ft + cur_fh * 0.5);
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
            .opacity(pad_a * stage_mask_alpha(ps_x + 12.0, ps_y + 6.0, mirror))
            .child(
                kui_ui::text_el(ui, pad_str[..])
                    .text_size(8.5)
                    .line_height(13.0)
                    .font_medium()
                    .text_color(white_ink)
                    .whitespace_nowrap()
            )
    );

    // 3) Red spacing guide badge (`16px` / `12px` / `8px` / `6px`)
    let red_u = if mirror { max(16.0, cur_gx - 34.0) } else { cur_gx + 6.0 };
    let rx, r_mid_y = tilt_project(tf, red_u, (cur_gy0 + cur_gy1) * 0.5);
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
            .opacity(dim_a * stage_mask_alpha(rx, ry + 6.0, mirror))
            .child(kui::pro_swap_label(ui, kui_ui::eid_child(base, "gap-tag"), tb.gap_label, 8.5, white_ink, true))
    );

    // 4) Dimension callout (`W Fill 300 × 46 px` / `W Hug 60 × 26 px`)
    let size_u = if mirror {
        max(cur_fx, min(cur_fx + cur_fw - 96.0, cur_fx + 44.0))
    } else {
        cur_fx + max(0.0, cur_fw - 106.0)
    };
    let sz_x, sz_bot_y = tilt_project(tf, size_u, cur_ft + cur_fh);
    let sz_y = sz_bot_y + 6.0;
    let inner_w = cur_fw - cur_pad * 2.0;
    let dim_w_val = min(max(16.0, inner_w), max(tb.dim_w, inner_w));
    var dim_buf: u8[..48] = [];
    push_i64_str(dim_buf, round(dim_w_val) as i64);
    dim_buf.append(" × ");
    push_i64_str(dim_buf, round(cur_fh) as i64);
    dim_buf.append(" px");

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
            .opacity(dim_a * stage_mask_alpha(sz_x + 25.0, sz_y, mirror))
            .child(
                kui_ui::text_el(ui, tb.dim_prefix)
                    .text_size(9.0)
                    .line_height(14.0)
                    .text_color(white_ink.opacity(0.76))
                    .whitespace_nowrap()
            )
            .child(kui::pro_swap_label(ui, kui_ui::eid_child(base, "dim-px"), dim_buf[..], 9.0, white_ink, true))
    );

    // 5) Crisp white/black hand pointer hovering over the selected region
    let cur_u = cur_fx + cur_fw * 0.68;
    let cx_p, cy_p = tilt_project(tf, cur_u, cur_ft + cur_fh - 16.0 + press_t * 1.5);
    let cur_slide = (1.0 - cur_a) * 6.0;
    scene = scene.child(
        kui_ui::div(ui)
            .absolute()
            .left(cx_p + cur_slide)
            .top(cy_p + cur_slide)
            .size(19.0)
            .opacity(cur_a * stage_mask_alpha(cx_p, cy_p, mirror))
            .child(kui_ui::svg_el(ui, HAND_CURSOR_SVG, 19.0, 24.0, white_ink))
    );

    scene
}

// ── Input & Focus Handling ───────────────────────────────────────────────────

fn point_in_bounds(b: kui_ui::Bounds, x: f32, y: f32) -> bool {
    b.size.width > 2.0
        && b.size.height > 2.0
        && x >= b.origin.x
        && x <= b.origin.x + b.size.width
        && y >= b.origin.y
        && y <= b.origin.y + b.size.height
}

fn hit_stage_pos(st: const InspectAgentCard&, tf: TiltTransform, hb: kui_ui::Bounds, x: f32, y: f32) -> i64 {
    if !point_in_bounds(hb, x, y) { return -1; }
    let sx = x - hb.origin.x;
    let sy = y - hb.origin.y;
    let u, v = tilt_unproject(tf, sx, sy);
    st.hit_target_uv(u, v)
}

fn handle_input(
    st: InspectAgentCard&,
    ui: kui_ui::Ui&,
    base: u64,
    scene_id: u64,
    tf: TiltTransform,
    now: f64,
    reduced: bool,
) {
    let focused = ui.is_focused(base);
    let hb = ui.bounds_of(scene_id);
    let has_hb = hb.size.width > 2.0 && hb.size.height > 2.0;

    var ei: i64 = 0;
    while ei < ui.events.len {
        let ev = ui.events[ei];
        match ev.kind {
            KeyDown => {
                if focused {
                    let k = ui.event_key_name(ev);
                    if k == "Down" || k == "Right" || k == "j" || k == "J" || k == "ArrowDown" || k == "ArrowRight" {
                        let cur = if st.pinned_target >= 0 {
                            st.pinned_target
                        } else if st.has_pinned_row {
                            row_index(st.pinned_row_val)
                        } else {
                            0
                        };
                        let next_idx = (cur + 1) % 7;
                        let next_row = agent_target_box(next_idx, st.mirror).row;
                        st.pinned_target = next_idx;
                        st.has_pinned_row = true;
                        st.pinned_row_val = next_row;
                        st.emit(InspectAgentCardEvent.PinRow { has_row: true, row: next_row });
                    } else if k == "Up" || k == "Left" || k == "k" || k == "K" || k == "ArrowUp" || k == "ArrowLeft" {
                        let cur = if st.pinned_target >= 0 {
                            st.pinned_target
                        } else if st.has_pinned_row {
                            row_index(st.pinned_row_val)
                        } else {
                            0
                        };
                        let next_idx = (cur + 6) % 7;
                        let next_row = agent_target_box(next_idx, st.mirror).row;
                        st.pinned_target = next_idx;
                        st.has_pinned_row = true;
                        st.pinned_row_val = next_row;
                        st.emit(InspectAgentCardEvent.PinRow { has_row: true, row: next_row });
                    } else if k == "Escape" {
                        st.pinned_target = -1;
                        st.has_pinned_row = false;
                        st.manual_target = -1;
                        st.clock_start = now;
                        st.emit(InspectAgentCardEvent.PinRow { has_row: false, row: InspectAgentRow.Header });
                    } else if k == "Return" || k == "Enter" || k == "Space" || k == " " {
                        st.playing = !st.playing;
                        st.clock_start = now;
                        st.emit(InspectAgentCardEvent.PlayingChanged { playing: st.playing });
                    }
                }
            },
            MouseMove => {
                if has_hb {
                    if point_in_bounds(hb, ev.x, ev.y) {
                        let hit = hit_stage_pos(st, tf, hb, ev.x, ev.y);
                        if st.manual_target != hit {
                            let was_some = st.manual_target >= 0;
                            st.manual_target = hit;
                            if hit < 0 && was_some && st.pinned_target < 0 && !st.has_pinned_row {
                                st.clock_start = now;
                            }
                        }
                    } else if st.manual_target >= 0 {
                        st.manual_target = -1;
                        st.press_slide.duration(0.0, 0.12, reduced);
                        if st.pinned_target < 0 && !st.has_pinned_row {
                            st.clock_start = now;
                        }
                    }
                }
            },
            MouseDown => {
                if has_hb && ev.button == 1 && point_in_bounds(hb, ev.x, ev.y) {
                    st.press_slide.duration(1.0, 0.08, reduced);
                    let hit = hit_stage_pos(st, tf, hb, ev.x, ev.y);
                    let next_target = if st.pinned_target == hit { -1 } else { hit };
                    let has_next = next_target >= 0;
                    let next_row = if has_next {
                        agent_target_box(next_target, st.mirror).row
                    } else {
                        InspectAgentRow.Header
                    };
                    st.pinned_target = next_target;
                    st.has_pinned_row = has_next;
                    st.pinned_row_val = next_row;
                    if !has_next && st.manual_target < 0 {
                        st.clock_start = now;
                    }
                    st.emit(InspectAgentCardEvent.PinRow { has_row: has_next, row: next_row });
                }
            },
            MouseUp => {
                if ev.button == 1 {
                    st.press_slide.duration(0.0, 0.14, reduced);
                }
            },
            _ => {},
        }
        ei += 1;
    }

    // Handle pointer leave when hovered element shifts off the stage without a MouseMove event
    if !ui.is_hovered(scene_id) && st.manual_target >= 0 {
        st.manual_target = -1;
        st.press_slide.duration(0.0, 0.12, reduced);
        if st.pinned_target < 0 && !st.has_pinned_row {
            st.clock_start = now;
        }
    }
}

fn slide_sample(s: kui_ui::Slide&, ui: kui_ui::Ui&, reduced: bool) -> f32 {
    let val, active = s.value(reduced);
    if active { ui.request_animation_frame(); }
    val
}

// ── Main Render ──────────────────────────────────────────────────────────────

fn render(st: InspectAgentCard&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let dark = p.dark || ui.dark_mode;
    let reduced = kui::disabled_motion() || ui.reduced_motion;
    let now = kui_ui::now_secs();
    ensure_init(st, now);
    st.has_rendered = true;

    let base = kui_ui::eid_hash(st.id_str);

    // 1) Loading shimmer skeleton state (exact match to Rust lines 1368-1398)
    if st.loading {
        let phase: f32 = if reduced {
            0.0
        } else {
            ui.request_animation_frame();
            let cyc = (max(0.0, (now - st.clock_start) as f32)) / 1.4;
            cyc - floor(cyc)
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
                    .rounded(8.0)
                    .bg(p.card)
                    .border_1()
                    .border_color(p.line)
                    .flex_col()
                    .gap(12.0)
                    .child(kui::pro_skeleton_bar_shimmer(ui, 196.0, 22.0, 6.0, phase))
                    .child(kui::pro_skeleton_bar_shimmer(ui, 236.0, 32.0, 6.0, phase))
                    .child(kui::pro_skeleton_bar_shimmer(ui, 92.0, 14.0, 4.0, phase))
            );
    }

    // 2) Empty state (exact match to Rust lines 1400-1416)
    if st.empty {
        return kui_ui::div(ui)
            .id_u64(kui_ui::eid_child(base, "empty"))
            .w_full()
            .child(kui::pro_empty_state(
                ui,
                kui::ProIcon.Sliders,
                kui::tr(ui, "No agent card to inspect", "暂无可检视的智能体卡片"),
                kui::tr(
                    ui,
                    "Provide an InspectAgent to render the pixel-inspection scene.",
                    "配置 InspectAgent 后即可渲染设计工具像素检视场景。",
                ),
            ));
    }

    let scene_id = kui_ui::eid_child(base, "scene");
    let tf = tilt_new(st.flat, st.mirror);
    handle_input(st, ui, base, scene_id, tf, now, reduced);

    let elapsed_s = max(0.0, now - st.clock_start);
    let elapsed_ms = (elapsed_s * 1000.0) as i64;
    let spin_turn: f32 = if reduced { 0.0 } else { (elapsed_ms % 900) / 900.0 };

    let interactive_override: i64 = if st.manual_target >= 0 {
        st.manual_target
    } else if st.pinned_target >= 0 {
        st.pinned_target
    } else if st.has_pinned_row {
        row_index(st.pinned_row_val)
    } else {
        -1
    };

    let auto_animate = !reduced
        && ((st.playing && interactive_override < 0)
            || st.agent.status == InspectAgentStatus.Running);
    if auto_animate {
        ui.request_animation_frame();
    }

    var active_target_idx: i64 = 0;
    var reveal: f32 = 1.0;
    if interactive_override >= 0 {
        active_target_idx = interactive_override;
        reveal = 1.0;
    } else if reduced || !st.playing {
        active_target_idx = 0;
        reveal = 1.0;
    } else {
        let row, rev = step_timeline(st.playing, st.hold_ms, st.delay_ms, elapsed_ms);
        active_target_idx = row_index(row);
        reveal = rev;
    }

    let tb = agent_target_box(active_target_idx, st.mirror);
    st.fx_slide.duration(tb.fx, 0.24, reduced);
    st.ft_slide.duration(tb.fy, 0.24, reduced);
    st.fw_slide.duration(tb.fw, 0.24, reduced);
    st.fh_slide.duration(tb.fh, 0.24, reduced);
    st.pad_slide.duration(tb.pad_px, 0.22, reduced);
    st.gx_slide.duration(tb.gx, 0.24, reduced);
    st.gy0_slide.duration(tb.gy0, 0.24, reduced);
    st.gy1_slide.duration(tb.gy1, 0.24, reduced);

    let cur_fx = if reduced { tb.fx } else { slide_sample(st.fx_slide, ui, reduced) };
    let cur_ft = if reduced { tb.fy } else { slide_sample(st.ft_slide, ui, reduced) };
    let cur_fw = if reduced { tb.fw } else { slide_sample(st.fw_slide, ui, reduced) };
    let cur_fh = if reduced { tb.fh } else { slide_sample(st.fh_slide, ui, reduced) };
    let cur_pad = if reduced { tb.pad_px } else { slide_sample(st.pad_slide, ui, reduced) };
    let cur_gx = if reduced { tb.gx } else { slide_sample(st.gx_slide, ui, reduced) };
    let cur_gy0 = if reduced { tb.gy0 } else { slide_sample(st.gy0_slide, ui, reduced) };
    let cur_gy1 = if reduced { tb.gy1 } else { slide_sample(st.gy1_slide, ui, reduced) };
    let press_t = if reduced { 0.0 } else { slide_sample(st.press_slide, ui, reduced) };

    // Layer 0: Cached 504×404 SDF base plate (above card + shadow + main card + per-pixel stage_mask_alpha)
    let plate_pixels = ensure_base_plate(dark, st.has_above, st.mirror, st.flat);

    // Layer 1: Retina projected vector overlay with per-vertex stage_mask_alpha
    var overlay_dl = kui_ui::DrawList { .. };
    build_overlay_drawlist(
        overlay_dl, tf, dark, st.mirror,
        cur_fx, cur_ft, cur_fw, cur_fh, cur_pad,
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
            kui_ui::raster_el(ui, STAGE_W, STAGE_H, STAGE_W, STAGE_H, plate_pixels)
                .absolute()
                .left(0.0)
                .top(0.0)
        )
        .child(
            kui_ui::canvas_el(ui, STAGE_W, STAGE_H, overlay_dl.vertices)
                .absolute()
                .left(0.0)
                .top(0.0)
        );

    // Layer 2: Optional faded predecessor card rows + foreground main card rows
    if st.has_above {
        let above_u_off: f32 = if st.mirror { 16.0 } else { -16.0 };
        scene = append_card_rows(
            scene, ui, st.above, tf,
            above_u_off, -(ABOVE_H + ABOVE_GAP),
            spin_turn, dark, st.mirror, 0.56,
        );
    }

    scene = append_card_rows(
        scene, ui, st.agent, tf,
        0.0, 0.0,
        spin_turn, dark, st.mirror, 1.0,
    );

    // Layer 3: Figma inspection pills & hand pointer cursor
    let is_pinned = st.pinned_target >= 0 || st.has_pinned_row;
    scene = append_figma_pills(
        scene, ui, base, tf, tb,
        dark, st.mirror, is_pinned,
        cur_fx, cur_ft, cur_fw, cur_fh, cur_pad,
        cur_gx, cur_gy0, cur_gy1, press_t, reveal,
    );

    let a11y = kui::tr(
        ui,
        "Design-tool pixel inspection of a tilted autonomous agent card",
        "三维透视倾斜智能体卡片的像素间距检视场景",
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
        .border_color(if fv { p.focus } else { kgpui::transparent_black() })
        .child(scene);
    if fv { root = root.rounded(14.0); }
    root
}

// ── Session-Isolated Preview Demo (host.k wraps in AffectProStage) ───────────

var previews: InspectAgentCard[16] = [InspectAgentCard {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let st .= previews[slot];
    if kui_ui::begin_demo(ui, "inspect-agent-card:preview") {
        init_card(st, "inspect-agent-card");
    }
    st.render(ui)
}
