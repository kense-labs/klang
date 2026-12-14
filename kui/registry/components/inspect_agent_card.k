// InspectAgentCard — Isometric design-tool pixel inspection scene of an autonomous agent card.
// Source-to-source pure-K translation of upstream `registry/src/components/inspect_agent_card.rs`.

namespace kui_inspect_agent_card;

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

// ── Upstream Types & Constants ───────────────────────────────────────────────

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
    let m = idx % 3;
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

fn row_label(ui: kui_ui::Ui&, row: InspectAgentRow) -> const u8[:] {
    match row {
        Header => kui::tr(ui, "Header", "顶栏"),
        Task => kui::tr(ui, "Task", "任务"),
        Meta => kui::tr(ui, "Meta", "统计"),
    }
}

struct InspectAgent {
    name: const u8[:],
    model: const u8[:],
    avatar: const u8[:],
    tool0: const u8[:],
    tool1: const u8[:],
    task: const u8[:],
    status: InspectAgentStatus,
    cost: const u8[:],
    time_str: const u8[:],
}

fn default_main_agent() -> InspectAgent {
    InspectAgent {
        name: "Coder",
        model: "GPT-6 Sol",
        avatar: "gpt",
        tool0: "github",
        tool1: "stripe",
        task: "Build the page and wire up checkout",
        status: InspectAgentStatus.Running,
        cost: "$0.42",
        time_str: "48s",
    }
}

fn default_above_agent() -> InspectAgent {
    InspectAgent {
        name: "Researcher",
        model: "Sonnet 5.5",
        avatar: "claude",
        tool0: "notion",
        tool1: "slack",
        task: "Compare the pricing of five competitors",
        status: InspectAgentStatus.Done,
        cost: "$0.18",
        time_str: "55s",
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

fn agent_target_box(target_idx: i64, mirror: bool) -> AgentTargetBox {
    let gx_open: f32 = if mirror { 96.0 } else { 218.0 };
    if target_idx == 0 {
        return AgentTargetBox {
            fx: 0.0, fy: 0.0, fw: 320.0, fh: 46.0, pad_px: 10.0,
            gx: gx_open, gy0: -16.0, gy1: 0.0, gap_label: "16px",
            dim_prefix: "W Fill", dim_w: 242.0,
            tag_en: "", tag_zh: "", has_sub_tag: false, row: InspectAgentRow.Header,
        };
    }
    if target_idx == 1 {
        return AgentTargetBox {
            fx: 0.0, fy: 50.0, fw: 320.0, fh: 54.0, pad_px: 10.0,
            gx: gx_open, gy0: 38.0, gy1: 50.0, gap_label: "12px",
            dim_prefix: "W Fill", dim_w: 242.0,
            tag_en: "", tag_zh: "", has_sub_tag: false, row: InspectAgentRow.Task,
        };
    }
    if target_idx == 2 {
        return AgentTargetBox {
            fx: 0.0, fy: 106.0, fw: 320.0, fh: 38.0, pad_px: 10.0,
            gx: gx_open, gy0: 98.0, gy1: 106.0, gap_label: "8px",
            dim_prefix: "W Fill", dim_w: 242.0,
            tag_en: "", tag_zh: "", has_sub_tag: false, row: InspectAgentRow.Meta,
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
    if tf.flat { 1.0 } else { 1.15 }
}

fn tilt_project(tf: TiltTransform, u: f32, v: f32) -> f32, f32 {
    if tf.flat {
        return tf.ox + u, tf.oy + v;
    }
    let s: f32 = 1.15;
    if tf.mirror {
        let u_rel = u - 320.0;
        let xp = 0.963063 * u_rel + 0.118249 * v;
        let yp = 0.014517 * u_rel + 0.874312 * v;
        let wp = max(0.25, 1.0 + 0.000244 * u_rel - 0.000428 * v);
        return tf.ox + 320.0 * s + (xp / wp) * s, tf.oy + (yp / wp) * s;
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
    let s: f32 = 1.15;
    if tf.mirror {
        let dx = (sx - (tf.ox + 320.0 * s)) / s;
        let dy = (sy - tf.oy) / s;
        let a11 = 0.963063 - 0.000244 * dx;
        let a12 = 0.118249 + 0.000428 * dx;
        let a21 = 0.014517 - 0.000244 * dy;
        let a22 = 0.874312 + 0.000428 * dy;
        let det = a11 * a22 - a12 * a21;
        if abs(det) < 1e-6 { return 0.0, 0.0; }
        return (dx * a22 - dy * a12) / det + 320.0, (a11 * dy - a21 * dx) / det;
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

fn iac_smoothstep(e0: f32, e1: f32, x: f32) -> f32 {
    let t = max(0.0, min(1.0, (x - e0) / (e1 - e0)));
    t * t * (3.0 - 2.0 * t)
}

fn stage_mask_alpha(sx: f32, sy: f32, mirror: bool) -> f32 {
    let mx = if mirror {
        iac_smoothstep(8.0, 504.0 * 0.28, sx)
    } else {
        1.0 - iac_smoothstep(504.0 * 0.65, 504.0 * 0.94, sx)
    };
    let my_bot = 1.0 - iac_smoothstep(404.0 * 0.62, 404.0 * 0.84, sy);
    let my_top = iac_smoothstep(14.0, 404.0 * 0.25, sy);
    max(0.0, min(1.0, mx * my_bot * my_top))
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
        (within as f32) / (enter_ms as f32)
    } else if within < enter_ms + hold_c {
        1.0
    } else {
        1.0 - max(0.0, min(1.0, ((within - enter_ms - hold_c) as f32) / (exit_ms as f32)))
    };
    return row_from_index(row_idx), reveal;
}

fn slide_get(s: kui_ui::Slide&, ui: kui_ui::Ui&) -> f32 {
    let v, act = s.value(ui.reduced_motion);
    if act { ui.request_animation_frame(); }
    v
}

// ── Projected Vector Primitives ──────────────────────────────────────────────

fn build_projected_round_rect(
    pb: kui_ui::PathBuilder&,
    tf: TiltTransform,
    u0: f32,
    v0: f32,
    u1: f32,
    v1: f32,
    rad: f32,
) {
    pb.reset();
    let r = min(rad, min((u1 - u0) * 0.5, (v1 - v0) * 0.5));
    let pi_f = PI as f32;
    let cxs: f32[4] = [u1 - r, u1 - r, u0 + r, u0 + r];
    let cys: f32[4] = [v0 + r, v1 - r, v1 - r, v0 + r];
    let a0s: f32[4] = [-pi_f * 0.5, 0.0, pi_f * 0.5, pi_f];
    var first = true;
    for ci in 0..4 {
        for si in 0..5 {
            let ang = a0s[ci] + pi_f * 0.5 * (si / 4.0);
            let pu = cxs[ci] + cos(ang) * r;
            let pv = cys[ci] + sin(ang) * r;
            let sx, sy = tilt_project(tf, pu, pv);
            let pt = kui_ui::point(sx, sy);
            if first { pb.move_to(pt); first = false; } else { pb.line_to(pt); }
        }
    }
    pb.close();
}

fn stroke_projected_line(pb: kui_ui::PathBuilder&, dl: kui_ui::DrawList&, tf: TiltTransform, u0: f32, v0: f32, u1: f32, v1: f32, w: f32, col: kgpui::Hsla) {
    let x0, y0 = tilt_project(tf, u0, v0);
    let x1, y1 = tilt_project(tf, u1, v1);
    pb.reset();
    pb.move_to(kui_ui::point(x0, y0));
    pb.line_to(kui_ui::point(x1, y1));
    pb.stroke_into(dl, w, col);
}

// Clip a 45-degree diagonal `u + v = k` to axis-aligned box `[x0, x1] x [y0, y1]` and stroke projected!
fn draw_diagonal_hatch_box(
    pb: kui_ui::PathBuilder&,
    dl: kui_ui::DrawList&,
    tf: TiltTransform,
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
    step: f32,
    col: kgpui::Hsla,
) {
    if x1 <= x0 + 0.5 || y1 <= y0 + 0.5 { return; }
    let k_min = x0 + y0;
    let k_max = x1 + y1;
    var k = floor(k_min / step) * step;
    while k <= k_max + step {
        let u_a = max(x0, k - y1);
        let u_b = min(x1, k - y0);
        if u_b > u_a + 0.4 {
            stroke_projected_line(pb, dl, tf, u_a, k - u_a, u_b, k - u_b, 0.9, col);
        }
        k += step;
    }
}

fn draw_projected_dashed_rect(
    pb: kui_ui::PathBuilder&,
    dl: kui_ui::DrawList&,
    tf: TiltTransform,
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
    col: kgpui::Hsla,
) {
    let dash: f32 = 4.0;
    let gap: f32 = 3.0;
    let stride = dash + gap;
    var u = x0;
    while u < x1 {
        let u2 = min(x1, u + dash);
        stroke_projected_line(pb, dl, tf, u, y0, u2, y0, 0.95, col);
        stroke_projected_line(pb, dl, tf, u, y1, u2, y1, 0.95, col);
        u += stride;
    }
    var v = y0;
    while v < y1 {
        let v2 = min(y1, v + dash);
        stroke_projected_line(pb, dl, tf, x0, v, x0, v2, 0.95, col);
        stroke_projected_line(pb, dl, tf, x1, v, x1, v2, 0.95, col);
        v += stride;
    }
}

// ── State ────────────────────────────────────────────────────────────────────

struct InspectAgentCard {
    id_str: const u8[:],
    playing: bool = true,
    hold_ms: i64 = 1600,
    delay_ms: i64 = 600,
    mirror: bool = false,
    flat: bool = false,
    manual_target: i64 = -1,
    pinned_target: i64 = -1,
    fx_slide: kui_ui::Slide = kui_ui::slide_new(0.0),
    ft_slide: kui_ui::Slide = kui_ui::slide_new(0.0),
    fw_slide: kui_ui::Slide = kui_ui::slide_new(320.0),
    fh_slide: kui_ui::Slide = kui_ui::slide_new(46.0),
    pad_slide: kui_ui::Slide = kui_ui::slide_new(10.0),
    gx_slide: kui_ui::Slide = kui_ui::slide_new(218.0),
    gy0_slide: kui_ui::Slide = kui_ui::slide_new(-16.0),
    gy1_slide: kui_ui::Slide = kui_ui::slide_new(0.0),
    press_slide: kui_ui::Slide = kui_ui::slide_snappy(0.0),
    clock_start: f64 = 0.0,
    inited: bool = false,
}

var g_inspect_agent: InspectAgentCard = InspectAgentCard { id_str: "inspect-agent-card" };

fn ensure_init(st: InspectAgentCard&, now: f64) {
    if !st.inited {
        let t0 = agent_target_box(0, st.mirror);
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

fn hit_target_uv(u: f32, v: f32) -> i64 {
    if u < 0.0 || u > 320.0 || v < 0.0 || v > 176.0 { return -1; }
    if u >= 184.0 && u <= 252.0 && v >= 4.0 && v <= 34.0 { return 4; }
    if u >= 6.0 && u <= 168.0 && v >= 4.0 && v <= 40.0 { return 3; }
    if u >= 6.0 && u <= 52.0 && v >= 48.0 && v <= 80.0 { return 5; }
    if u >= 6.0 && u <= 114.0 && v >= 104.0 && v <= 140.0 { return 6; }
    if v < 48.0 { return 0; }
    if v < 104.0 { return 1; }
    2
}

// ── Inline SVGs & Card Row Overlay Renderers ─────────────────────────────────

fn render_status_pill(
    ui: kui_ui::Ui&,
    status: InspectAgentStatus,
    spin_turn: f32,
    s_ui: f32,
    dark: bool,
) -> kui_ui::El {
    match status {
        Running => {
            let bg = if dark { kgpui::hsla(217.0 / 360.0, 0.91, 0.60, 0.18) } else { kgpui::hsla(205.0 / 360.0, 1.0, 0.48, 0.10) };
            let fg = if dark { kui_ui::rgb(0x7ab4ff) } else { kui_ui::rgb(0x006dcb) };
            let csz = 12.0 * s_ui;
            let rad = 4.3 * s_ui;
            var dl = kui_ui::DrawList { .. };
            var pb = kui_ui::PathBuilder { .. };
            pb.add_circle(csz * 0.5, csz * 0.5, rad, 16);
            pb.stroke_into(dl, 1.5 * s_ui, fg.with_alpha(0.26));
            pb.reset();
            for i in 0..9 {
                let a: f32 = (spin_turn + i / 24.0) * (TAU as f32);
                let pt = kui_ui::point(csz * 0.5 + cos(a) * rad, csz * 0.5 + sin(a) * rad);
                if i == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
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
                .child(kui_ui::text_el(ui, "Running").text_size(11.0 * s_ui).text_color(fg).whitespace_nowrap());
        },
        Done => {
            let bg = if dark { kgpui::hsla(142.0 / 360.0, 0.71, 0.45, 0.16) } else { kgpui::hsla(139.0 / 360.0, 1.0, 0.32, 0.10) };
            let fg = if dark { kui_ui::rgb(0x5fd38a) } else { kui_ui::rgb(0x007d2e) };
            let chk = "<path d=\"M5 14L8.5 17.5L19 6.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"2.4\"/>";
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
                .child(kui_ui::svg_el(ui, chk, 11.0 * s_ui, 24.0, fg).flex_none())
                .child(kui_ui::text_el(ui, "Done").text_size(11.0 * s_ui).text_color(fg).whitespace_nowrap());
        },
    }
}

fn append_card_rows(
    scene: kui_ui::El,
    ui: kui_ui::Ui&,
    agent: InspectAgent,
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

    // Row 0: Header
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
                .child(kui::pro_app_tile(ui, agent.avatar, 23.0 * s_ui).flex_none())
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_col()
                        .child(kui_ui::text_el(ui, agent.name).text_size(13.0 * s_ui).text_color(strong_c).whitespace_nowrap().truncate())
                        .child(kui_ui::text_el(ui, agent.model).text_size(11.0 * s_ui).text_color(muted_c).whitespace_nowrap().truncate())
                )
                .child(render_status_pill(ui, agent.status, spin_turn, s_ui, dark))
        );
    }

    // Row 1: Task
    let task_v: f32 = if v_offset < 0.0 { 54.0 } else { 56.0 };
    let tx, ty = tilt_project(tf, 10.0 + u_offset, task_v + v_offset);
    let t_alpha = stage_mask_alpha(tx + 80.0 * s_ui, ty + 14.0 * s_ui, mirror) * extra_fade;
    if t_alpha > 0.02 {
        let chip_sz = 16.5 * s_ui;
        let tool_strip = kui_ui::div(ui)
            .flex_row()
            .items_center()
            .gap(3.5 * s_ui)
            .mr(6.5 * s_ui)
            .flex_none()
            .child(kui::pro_app_tile(ui, agent.tool0, chip_sz).flex_none())
            .child(kui::pro_app_tile(ui, agent.tool1, chip_sz).flex_none());

        out = out.child(
            kui_ui::div(ui)
                .absolute()
                .left(tx)
                .top(ty)
                .w(236.0 * s_ui)
                .flex_row()
                .items_start()
                .opacity(t_alpha)
                .child(tool_strip)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .child(kui_ui::text_el(ui, agent.task).text_size(12.0 * s_ui).text_color(text_c))
                )
        );
    }

    // Row 2: Meta (`$0.42 · 48s`)
    let meta_v: f32 = if v_offset < 0.0 { 104.0 } else { 113.0 };
    let mx, my = tilt_project(tf, 10.0 + u_offset, meta_v + v_offset);
    let m_alpha = stage_mask_alpha(mx + 40.0 * s_ui, my + 8.0 * s_ui, mirror) * extra_fade;
    if m_alpha > 0.02 {
        var meta_time: u8[..24] = [];
        meta_time.append("· ");
        meta_time.append(agent.time_str);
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
                .child(kui_ui::text_el(ui, agent.cost).text_size(11.5 * s_ui).text_color(ink_c).whitespace_nowrap())
                .child(kui_ui::text_el(ui, meta_time[..]).text_size(11.5 * s_ui).text_color(muted_c).whitespace_nowrap())
        );
    }
    out
}

fn push_i64_str(buf: u8[..48]&, v: i64) {
    var n = v;
    if n < 0 { buf.push('-'); n = -n; }
    if n == 0 { buf.push('0'); return; }
    var rev: u8[..16] = [];
    while n > 0 {
        rev.push(('0' as i64 + (n % 10)) as u8);
        n = n / 10;
    }
    var i = rev.len - 1;
    while i >= 0 {
        buf.push(rev[i]);
        i -= 1;
    }
}

// ── Main Render ──────────────────────────────────────────────────────────────

fn render(st: InspectAgentCard&, ui: kui_ui::Ui&) -> kui_ui::El {
    let dark = ui.dark_mode;
    let reduced = ui.reduced_motion;
    let now = kui_ui::now_secs();
    ensure_init(st, now);

    let base = kui_ui::eid_hash(st.id_str);
    let scene_id = kui_ui::eid_child(base, "scene");

    // Keyboard navigation (`ArrowDown/Right/j`, `ArrowUp/Left/k`, `Escape`, `Enter/Space`)
    for ev in ui.events {
        match ev.kind {
            KeyDown => {
                let k = ui.event_key_name(ev);
                if k == "ArrowDown" || k == "ArrowRight" || k == "j" {
                    let cur = if st.pinned_target >= 0 { st.pinned_target } else { 0 };
                    st.pinned_target = (cur + 1) % 7;
                } else if k == "ArrowUp" || k == "ArrowLeft" || k == "k" {
                    let cur = if st.pinned_target >= 0 { st.pinned_target } else { 0 };
                    st.pinned_target = (cur + 6) % 7;
                } else if k == "Escape" {
                    st.pinned_target = -1;
                    st.manual_target = -1;
                    st.clock_start = now;
                } else if k == "Enter" || k == "Space" || k == " " {
                    st.playing = !st.playing;
                    st.clock_start = now;
                }
            },
            _ => {},
        }
    }

    // Hover & click pointer unprojection onto the tilted 3D card surface
    let tf = tilt_new(st.flat, st.mirror);
    let is_hov = ui.is_hovered(scene_id);
    if is_hov {
        let hb = ui.bounds_of(scene_id);
        if hb.size.width > 4.0 {
            let sx = ui.mouse_pos.x - hb.origin.x;
            let sy = ui.mouse_pos.y - hb.origin.y;
            let u, v = tilt_unproject(tf, sx, sy);
            st.manual_target = hit_target_uv(u, v);
        }
    } else if st.manual_target >= 0 {
        st.manual_target = -1;
        if st.pinned_target < 0 { st.clock_start = now; }
    }

    st.press_slide.duration(if ui.is_pressed(scene_id) { 1.0 } else { 0.0 }, 0.10, reduced);
    if ui.was_clicked(scene_id) {
        let hit = st.manual_target;
        if hit >= 0 {
            if st.pinned_target == hit { st.pinned_target = -1; } else { st.pinned_target = hit; }
        } else {
            st.pinned_target = -1;
        }
    }

    let elapsed_ms = ((now - st.clock_start) * 1000.0) as i64;
    let spin_turn: f32 = if reduced { 0.0 } else { ((elapsed_ms % 900) as f32) / 900.0 };

    let interactive_override = if st.manual_target >= 0 { st.manual_target } else { st.pinned_target };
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

    if !reduced { ui.request_animation_frame(); }

    let tb = agent_target_box(active_target_idx, st.mirror);
    st.fx_slide.duration(tb.fx, 0.24, reduced);
    st.ft_slide.duration(tb.fy, 0.24, reduced);
    st.fw_slide.duration(tb.fw, 0.24, reduced);
    st.fh_slide.duration(tb.fh, 0.24, reduced);
    st.pad_slide.duration(tb.pad_px, 0.22, reduced);
    st.gx_slide.duration(tb.gx, 0.24, reduced);
    st.gy0_slide.duration(tb.gy0, 0.24, reduced);
    st.gy1_slide.duration(tb.gy1, 0.24, reduced);

    let cur_fx = if reduced { tb.fx } else { slide_get(st.fx_slide, ui) };
    let cur_ft = if reduced { tb.fy } else { slide_get(st.ft_slide, ui) };
    let cur_fw = if reduced { tb.fw } else { slide_get(st.fw_slide, ui) };
    let cur_fh = if reduced { tb.fh } else { slide_get(st.fh_slide, ui) };
    let cur_pad = if reduced { tb.pad_px } else { slide_get(st.pad_slide, ui) };
    let cur_gx = if reduced { tb.gx } else { slide_get(st.gx_slide, ui) };
    let cur_gy0 = if reduced { tb.gy0 } else { slide_get(st.gy0_slide, ui) };
    let cur_gy1 = if reduced { tb.gy1 } else { slide_get(st.gy1_slide, ui) };
    let press_t = if reduced { 0.0 } else { slide_get(st.press_slide, ui) };

    // ── Vector Canvas Plate (Tilted cards + Figma selection frame + diagonal hatch + handles + red guide) ──
    let box_alpha = kui::pro_ease(max(0.0, min(1.0, (reveal - 0.10) / 0.45)));
    let handle_alpha = kui::pro_ease(max(0.0, min(1.0, (reveal - 0.24) / 0.45)));
    let guide_alpha = kui::pro_ease(max(0.0, min(1.0, (reveal - 0.42) / 0.48)));

    let card_c = if dark { kui_ui::rgb(0x1c1c1f) } else { kgpui::white() };
    let border_c = if dark { kgpui::white().with_alpha(0.11) } else { kgpui::black().with_alpha(0.08) };
    let blue_c = if dark { kui_ui::rgb(0x3b82f6) } else { kui_ui::rgb(0x0190fe) };
    let red_c = kui_ui::rgb(0xff3b30);
    let handle_fill = if dark { kui_ui::rgb(0x19191b) } else { kgpui::white() };
    let hatch_a: f32 = if dark { 0.30 } else { 0.26 };

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    // 1) Faded predecessor card (`Researcher`) above the main card
    let above_u_off: f32 = if st.mirror { 16.0 } else { -16.0 };
    let above_y0: f32 = -(136.0 + 22.0);
    let above_y1: f32 = -22.0;
    build_projected_round_rect(pb, tf, above_u_off, above_y0, above_u_off + 320.0, above_y1, 8.0);
    pb.fill_into(dl, card_c.with_alpha(0.54));
    pb.stroke_into(dl, 1.0, border_c.with_alpha(0.55));

    // 2) Soft elevation shadow beneath foreground main card
    for si in 0..4 {
        let frac: f32 = si / 3.0;
        let sp = 2.0 + frac * 10.0;
        let a_sh = (if dark { 0.14 } else { 0.045 }) * (1.0 - frac * 0.65);
        build_projected_round_rect(pb, tf, 2.0 - sp, 8.0 - sp * 0.4, 318.0 + sp, 178.0 + sp, 10.0);
        pb.fill_into(dl, kgpui::black().with_alpha(a_sh));
    }

    // 3) Foreground main card surface (`320 x 176`, `r = 8`)
    build_projected_round_rect(pb, tf, 0.0, 0.0, 320.0, 176.0, 8.0);
    pb.fill_into(dl, card_c);
    pb.stroke_into(dl, 1.0, border_c);

    // 4) `#0190fe` Figma Selection Frame + Diagonal Padding Hatch + Dashed Inner Contour + 4 Corner Handles
    if box_alpha > 0.01 {
        let fr = cur_fx + cur_fw;
        let fb = cur_ft + cur_fh;
        let hcol = blue_c.with_alpha(hatch_a * box_alpha);
        let tint_c = blue_c.with_alpha(0.08 * box_alpha);

        build_projected_round_rect(pb, tf, cur_fx, cur_ft, fr, cur_ft + cur_pad, 0.0);
        pb.fill_into(dl, tint_c);
        build_projected_round_rect(pb, tf, cur_fx, fb - cur_pad, fr, fb, 0.0);
        pb.fill_into(dl, tint_c);
        build_projected_round_rect(pb, tf, cur_fx, cur_ft + cur_pad, cur_fx + cur_pad, fb - cur_pad, 0.0);
        pb.fill_into(dl, tint_c);
        build_projected_round_rect(pb, tf, fr - cur_pad, cur_ft + cur_pad, fr, fb - cur_pad, 0.0);
        pb.fill_into(dl, tint_c);

        draw_diagonal_hatch_box(pb, dl, tf, cur_fx, cur_ft, fr, cur_ft + cur_pad, 5.5, hcol);
        draw_diagonal_hatch_box(pb, dl, tf, cur_fx, fb - cur_pad, fr, fb, 5.5, hcol);
        draw_diagonal_hatch_box(pb, dl, tf, cur_fx, cur_ft + cur_pad, cur_fx + cur_pad, fb - cur_pad, 5.5, hcol);
        draw_diagonal_hatch_box(pb, dl, tf, fr - cur_pad, cur_ft + cur_pad, fr, fb - cur_pad, 5.5, hcol);

        draw_projected_dashed_rect(pb, dl, tf, cur_fx + cur_pad, cur_ft + cur_pad, fr - cur_pad, fb - cur_pad, blue_c.with_alpha(0.52 * box_alpha));

        stroke_projected_line(pb, dl, tf, cur_fx, cur_ft, fr, cur_ft, 1.4, blue_c.with_alpha(0.95 * box_alpha));
        stroke_projected_line(pb, dl, tf, fr, cur_ft, fr, fb, 1.4, blue_c.with_alpha(0.95 * box_alpha));
        stroke_projected_line(pb, dl, tf, fr, fb, cur_fx, fb, 1.4, blue_c.with_alpha(0.95 * box_alpha));
        stroke_projected_line(pb, dl, tf, cur_fx, fb, cur_fx, cur_ft, 1.4, blue_c.with_alpha(0.95 * box_alpha));

        if handle_alpha > 0.01 {
            let h_u: f32[4] = [cur_fx, fr, cur_fx, fr];
            let h_v: f32[4] = [cur_ft, cur_ft, fb, fb];
            for hi in 0..4 {
                let hx_c, hy_c = tilt_project(tf, h_u[hi], h_v[hi]);
                pb.reset();
                pb.add_rect(hx_c - 3.0, hy_c - 3.0, 6.0, 6.0);
                pb.fill_into(dl, handle_fill.with_alpha(handle_alpha));
                pb.stroke_into(dl, 1.3, blue_c.with_alpha(handle_alpha));
            }
        }
    }

    // 5) `#ff3b30` Red vertical spacing guide line + top/bottom horizontal T-ticks
    if guide_alpha > 0.01 {
        let gcol = red_c.with_alpha(0.92 * guide_alpha);
        stroke_projected_line(pb, dl, tf, cur_gx, cur_gy0, cur_gx, cur_gy1, 1.35, gcol);
        stroke_projected_line(pb, dl, tf, cur_gx - 4.5, cur_gy0, cur_gx + 4.5, cur_gy0, 1.25, gcol);
        stroke_projected_line(pb, dl, tf, cur_gx - 4.5, cur_gy1, cur_gx + 4.5, cur_gy1, 1.25, gcol);
    }

    var scene = kui_ui::div(ui)
        .id_u64(scene_id)
        .relative()
        .w(504.0)
        .h(404.0)
        .flex_none()
        .overflow_hidden()
        .cursor_pointer()
        .child(kui_ui::canvas_el(ui, 504.0, 404.0, dl.vertices).absolute().left(0.0).top(0.0));

    // Render faded above card + foreground main card overlays
    scene = append_card_rows(scene, ui, default_above_agent(), tf, above_u_off, -(136.0 + 22.0), spin_turn, dark, st.mirror, 0.56);
    scene = append_card_rows(scene, ui, default_main_agent(), tf, 0.0, 0.0, spin_turn, dark, st.mirror, 1.0);

    // ── Figma Inspection Pills (Layer tag, Top & Side padding, Red spacing gap, Dimension callout, Hand cursor) ──
    let white_ink = kgpui::white();
    let tag_a = kui::pro_ease(max(0.0, min(1.0, (reveal - 0.30) / 0.45)));
    let pad_a = kui::pro_ease(max(0.0, min(1.0, (reveal - 0.38) / 0.45)));
    let dim_a = kui::pro_ease(max(0.0, min(1.0, (reveal - 0.48) / 0.45)));
    let cur_a = kui::pro_ease(max(0.0, min(1.0, reveal / 0.38)));

    let layer_svg = "<rect x=\"1.5\" y=\"2\" width=\"9\" height=\"3\" rx=\"1\" fill=\"currentColor\"/><rect x=\"1.5\" y=\"7\" width=\"6\" height=\"3\" rx=\"1\" fill=\"currentColor\"/>";
    let tag_u: f32 = if st.mirror {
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
    if tb.has_sub_tag {
        tag_buf.append(kui::tr(ui, tb.tag_en, tb.tag_zh));
    } else {
        tag_buf.append(row_label(ui, tb.row));
    }
    if st.pinned_target >= 0 {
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
            .bg(blue_c)
            .flex_row()
            .items_center()
            .gap(3.0)
            .opacity(tag_a * stage_mask_alpha(tag_x + 24.0, tag_y + 7.0, st.mirror))
            .child(kui_ui::svg_el(ui, layer_svg, 9.0, 12.0, white_ink).flex_none())
            .child(kui_ui::text_el(ui, tag_buf[..]).text_size(9.0).text_color(white_ink).whitespace_nowrap())
    );

    // Padding badge number (`10` / `4`)
    var pad_str: u8[..48] = [];
    push_i64_str(pad_str, (cur_pad + 0.5) as i64);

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
                .bg(blue_c)
                .flex_row()
                .items_center()
                .justify_center()
                .opacity(pad_a * stage_mask_alpha(pt_x, pt_y + 6.0, st.mirror))
                .child(kui_ui::text_el(ui, pad_str[..]).text_size(8.5).text_color(white_ink).whitespace_nowrap())
        );
    }

    let pad_side_u = if st.mirror { cur_fx + cur_fw + 5.0 } else { cur_fx - 20.0 };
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
            .bg(blue_c)
            .flex_row()
            .items_center()
            .justify_center()
            .opacity(pad_a * stage_mask_alpha(ps_x + 12.0, ps_y + 6.0, st.mirror))
            .child(kui_ui::text_el(ui, pad_str[..]).text_size(8.5).text_color(white_ink).whitespace_nowrap())
    );

    // Red spacing guide badge (`16px` / `12px` / `8px` / `6px`)
    let red_u = if st.mirror { max(16.0, cur_gx - 34.0) } else { cur_gx + 6.0 };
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
            .bg(red_c)
            .flex_row()
            .items_center()
            .justify_center()
            .opacity(dim_a * stage_mask_alpha(rx, ry + 6.0, st.mirror))
            .child(kui_ui::text_el(ui, tb.gap_label).text_size(8.5).text_color(white_ink).whitespace_nowrap())
    );

    // Dimension callout (`W Fill 242 × 46 px` / `W Hug 60 × 26 px`)
    let size_u = if st.mirror {
        max(cur_fx, min(cur_fx + cur_fw - 96.0, cur_fx + 44.0))
    } else {
        cur_fx + max(0.0, cur_fw - 76.0)
    };
    let sz_x, sz_bot_y = tilt_project(tf, size_u, cur_ft + cur_fh);
    let sz_y = sz_bot_y + 6.0;
    let dim_w_val = max(16.0, min(max(tb.dim_w, cur_fw - cur_pad * 2.0), cur_fw - cur_pad * 2.0));
    var dim_buf: u8[..48] = [];
    push_i64_str(dim_buf, (dim_w_val + 0.5) as i64);
    dim_buf.append(" × ");
    push_i64_str(dim_buf, (cur_fh + 0.5) as i64);
    dim_buf.append(" px");

    scene = scene.child(
        kui_ui::div(ui)
            .absolute()
            .left(sz_x)
            .top(sz_y)
            .h(15.0)
            .px_pad(5.0)
            .rounded(3.0)
            .bg(blue_c)
            .flex_row()
            .items_center()
            .gap(4.0)
            .opacity(dim_a * stage_mask_alpha(sz_x + 25.0, sz_y, st.mirror))
            .child(kui_ui::text_el(ui, tb.dim_prefix).text_size(9.0).text_color(white_ink.with_alpha(0.76)).whitespace_nowrap())
            .child(kui_ui::text_el(ui, dim_buf[..]).text_size(9.0).text_color(white_ink).whitespace_nowrap())
    );

    // Hand pointer cursor
    let cur_u = cur_fx + cur_fw * 0.68;
    let cx_p, cy_p = tilt_project(tf, cur_u, cur_ft + cur_fh - 16.0 + press_t * 1.5);
    let cur_slide = (1.0 - cur_a) * 6.0;
    let hand_fill_svg = "<path d=\"M9 11V4.5a1.5 1.5 0 0 1 3 0V10m0-1.5a1.5 1.5 0 0 1 3 0V11m0-1a1.5 1.5 0 0 1 3 0v1.5m0 0a1.5 1.5 0 0 1 3 0V15a7 7 0 0 1-7 7h-1.2a6 6 0 0 1-4.6-2.2L4.6 16.4a1.6 1.6 0 0 1 2.4-2.1L9 16V11\" fill=\"currentColor\"/>";
    let hand_stroke_svg = "<path d=\"M9 11V4.5a1.5 1.5 0 0 1 3 0V10m0-1.5a1.5 1.5 0 0 1 3 0V11m0-1a1.5 1.5 0 0 1 3 0v1.5m0 0a1.5 1.5 0 0 1 3 0V15a7 7 0 0 1-7 7h-1.2a6 6 0 0 1-4.6-2.2L4.6 16.4a1.6 1.6 0 0 1 2.4-2.1L9 16V11\" stroke=\"currentColor\" stroke-width=\"1.45\" stroke-linejoin=\"round\"/>";

    scene = scene.child(
        kui_ui::div(ui)
            .absolute()
            .left(cx_p + cur_slide)
            .top(cy_p + cur_slide)
            .size(19.0)
            .opacity(cur_a * stage_mask_alpha(cx_p, cy_p, st.mirror))
            .child(kui_ui::svg_el(ui, hand_fill_svg, 19.0, 24.0, kgpui::white()).absolute().left(0.0).top(0.0))
            .child(kui_ui::svg_el(ui, hand_stroke_svg, 19.0, 24.0, kui_ui::rgb(0x111111)).absolute().left(0.0).top(0.0))
    );

    // Soft top / right / bottom edge dissolve matching upstream `stage_mask_alpha`
    let fade_bg = if dark { kui_ui::rgb(0x0c0c0e) } else { kui_ui::rgb(0xf8f8fa) };
    scene = scene
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(0.0)
                .top(0.0)
                .w(504.0)
                .h(72.0)
                .bg_gradient(fade_bg, fade_bg.with_alpha(0.0), 1.5708)
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(0.0)
                .bottom(0.0)
                .w(504.0)
                .h(92.0)
                .bg_gradient(fade_bg.with_alpha(0.0), fade_bg, 1.5708)
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .right(0.0)
                .top(0.0)
                .w(118.0)
                .h(404.0)
                .bg_gradient(fade_bg.with_alpha(0.0), fade_bg, 0.0)
        );

    let a11y = kui::tr(
        ui,
        "Design-tool pixel inspection of a tilted autonomous agent card",
        "三维透视倾斜智能体卡片的像素间距检视场景",
    );

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Image)
        .aria_label(a11y)
        .w_full()
        .min_h(404.0)
        .flex_row()
        .items_center()
        .justify_center()
        .child(scene)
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
        .child(render(g_inspect_agent, ui))
}
