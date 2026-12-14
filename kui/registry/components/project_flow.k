// ProjectFlow — Animated product workflow scene of a client task branching into subtasks, notes, and roles.
// Source-to-source pure-K translation of upstream `registry/src/components/project_flow.rs`.

namespace kui_project_flow;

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
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

let STAGE_W: f32 = 2312.0;
let STAGE_H: f32 = 1644.0;
let INTRO_TOTAL_SECS: f32 = 5.60;
let PULSE_CYCLE_SECS: f32 = 3.20;

// ── Upstream Domain Types ────────────────────────────────────────────────────

enum ProjectFlowNode {
    Client,
    Task,
    Notes,
    Subtasks,
    ProjectManager,
    UxDesigner,
}

fn node_from_index(idx: i64) -> ProjectFlowNode {
    if idx == 0 { return ProjectFlowNode.Client; }
    if idx == 1 { return ProjectFlowNode.Task; }
    if idx == 2 { return ProjectFlowNode.Notes; }
    if idx == 3 { return ProjectFlowNode.Subtasks; }
    if idx == 4 { return ProjectFlowNode.ProjectManager; }
    ProjectFlowNode.UxDesigner
}

fn node_index(node: ProjectFlowNode) -> i64 {
    match node {
        Client => 0,
        Task => 1,
        Notes => 2,
        Subtasks => 3,
        ProjectManager => 4,
        UxDesigner => 5,
    }
}

fn node_slug(node: ProjectFlowNode) -> const u8[:] {
    match node {
        Client => "client",
        Task => "task",
        Notes => "notes",
        Subtasks => "subtasks",
        ProjectManager => "project-manager",
        UxDesigner => "ux-designer",
    }
}

fn node_label(ui: kui_ui::Ui&, node: ProjectFlowNode) -> const u8[:] {
    match node {
        Client => kui::tr(ui, "Client", "客户"),
        Task => kui::tr(ui, "Web Design Task", "网页设计任务"),
        Notes => kui::tr(ui, "Client Notes", "客户备注"),
        Subtasks => kui::tr(ui, "Subtasks", "子任务组"),
        ProjectManager => kui::tr(ui, "Project Manager", "项目经理"),
        UxDesigner => kui::tr(ui, "UX Designer", "交互设计师"),
    }
}

enum TechTool {
    Slack,
    Gmail,
    Figma,
    Framer,
    ClickUp,
}

fn tool_glow_color(tool: TechTool, dark: bool) -> kgpui::Hsla {
    if dark {
        match tool {
            Slack => kgpui::hsla(0.833, 0.58, 0.25, 0.45),
            Gmail => kgpui::hsla(0.0, 0.0, 0.0, 0.45),
            Figma => kgpui::hsla(0.0, 0.0, 0.0, 0.45),
            Framer => kgpui::hsla(0.575, 0.92, 0.50, 0.40),
            ClickUp => kgpui::hsla(0.976, 0.90, 0.62, 0.32),
        }
    } else {
        match tool {
            Slack => kgpui::hsla(0.833, 0.58, 0.19, 0.34),
            Gmail => kgpui::hsla(0.0, 0.0, 0.47, 0.24),
            Figma => kgpui::hsla(0.0, 0.0, 0.27, 0.30),
            Framer => kgpui::hsla(0.633, 0.91, 0.51, 0.34),
            ClickUp => kgpui::hsla(0.976, 1.0, 0.70, 0.30),
        }
    }
}

fn tool_backdrop_tint(tool: TechTool, dark: bool) -> kgpui::Hsla {
    if dark {
        match tool {
            Slack => kgpui::hsla(0.833, 0.52, 0.16, 0.28),
            Gmail => kgpui::hsla(0.0, 0.0, 1.0, 0.035),
            Figma => kgpui::hsla(0.0, 0.0, 1.0, 0.035),
            Framer => kgpui::hsla(0.576, 0.88, 0.46, 0.20),
            ClickUp => kgpui::hsla(0.95, 0.60, 0.40, 0.10),
        }
    } else {
        match tool {
            Slack => kgpui::hsla(0.833, 0.58, 0.19, 0.10),
            Gmail => kui_ui::rgb(0xf6f6f6),
            Figma => kgpui::hsla(0.0, 0.0, 0.10, 0.10),
            Framer => kgpui::hsla(0.595, 0.85, 0.52, 0.12),
            ClickUp => kgpui::hsla(0.97, 0.92, 0.68, 0.13),
        }
    }
}

let FRAMER_SVG: const u8[:] = "<svg viewBox=\"0 0 54 54\" xmlns=\"http://www.w3.org/2000/svg\"><path d=\"M16 11.5H38V22H27L16 11.5ZM16 22H27L38 32.5H16V22ZM16 32.5H27V43L16 32.5Z\" fill=\"#FFFFFF\"/></svg>";
let CLICKUP_SVG: const u8[:] = "<svg viewBox=\"0 0 54 54\" xmlns=\"http://www.w3.org/2000/svg\"><path d=\"M13.5 35.608L18.476 31.815C21.137 35.219 23.945 36.824 27.049 36.824C30.153 36.824 32.912 35.268 35.425 31.863L40.5 35.559C36.854 40.422 32.321 43 27.049 43C21.827 43 17.245 40.422 13.5 35.608Z\" fill=\"#7B68EE\"/><path d=\"M27.049 19.219L18.181 26.757L14.091 22.04L27.099 11L40.007 22.04L35.869 26.708L27.049 19.219Z\" fill=\"#FF26D8\"/></svg>";

let HAND_OPEN_SVG: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 32 32\" fill=\"none\"><path fill=\"#FFFFFF\" stroke=\"#000000\" stroke-width=\"0.75\" d=\"M12.6 16.6c-0.1-0.4-0.2-0.8-0.4-1.6c-0.2-0.6-0.3-0.9-0.5-1.2c-0.2-0.5-0.3-0.7-0.5-1.2c-0.1-0.3-0.4-1-0.5-1.4c-0.1-0.5 0-0.9 0.2-1.2c0.3-0.3 1-0.5 1.4-0.4c0.4 0.1 0.7 0.5 0.9 0.8c0.3 0.5 0.4 0.6 0.7 1.5c0.4 1 0.6 1.9 0.6 2.2l0.1 0.5c0 0 0-1.1 0-1.2c0-1-0.1-1.8 0-2.9c0-0.1 0.1-0.6 0.1-0.7c0.1-0.5 0.3-0.8 0.7-1c0.4-0.2 0.9-0.2 1.4 0c0.4 0.2 0.6 0.5 0.7 1c0 0.1 0.1 1 0.1 1.1c0 1 0 1.6 0 2.2c0 0.2 0 1.6 0 1.5c0.1-0.7 0.1-3.2 0.3-3.9c0.1-0.4 0.4-0.7 0.8-0.9c0.4-0.2 1.1-0.1 1.4 0.2c0.3 0.3 0.4 0.7 0.5 1.2c0 0.4 0 0.9 0 1.2c0 0.9 0 1.3 0 2.1c0 0 0 0.3 0 0.2c0.1-0.3 0.2-0.5 0.3-0.7c0-0.1 0.2-0.6 0.4-0.9c0.1-0.2 0.2-0.4 0.4-0.7c0.2-0.3 0.4-0.4 0.7-0.6c0.5-0.2 1.1 0.1 1.3 0.6c0.1 0.2 0 0.7 0 1.1c-0.1 0.6-0.3 1.3-0.4 1.6c-0.1 0.4-0.3 1.2-0.3 1.6c-0.1 0.4-0.2 1.4-0.4 1.8c-0.1 0.3-0.4 1-0.7 1.4c0 0-1.1 1.2-1.2 1.8c-0.1 0.6-0.1 0.6-0.1 1c0 0.4 0.1 0.9 0.1 0.9s-0.8 0.1-1.2 0c-0.4-0.1-0.9-0.8-1-1.1c-0.2-0.3-0.5-0.3-0.7 0c-0.2 0.4-0.7 1.1-1.1 1.1c-0.7 0.1-2.1 0-3.1 0c0 0 0.2-1-0.2-1.4c-0.3-0.3-0.8-0.8-1.1-1.1l-0.8-0.9c-0.3-0.4-0.6-1.1-1.2-2c-0.3-0.5-1-1.1-1.3-1.6c-0.2-0.4-0.3-1-0.2-1.3c0.2-0.6 0.7-0.9 1.4-0.8c0.5 0 0.8 0.2 1.2 0.5c0.2 0.2 0.6 0.5 0.8 0.7c0.2 0.2 0.2 0.3 0.4 0.5C12.6 16.8 12.6 16.9 12.6 16.6z\"/><line stroke=\"#000000\" stroke-width=\"0.75\" x1=\"19.6\" y1=\"20.7\" x2=\"19.6\" y2=\"17.3\"/><line stroke=\"#000000\" stroke-width=\"0.75\" x1=\"17.6\" y1=\"20.7\" x2=\"17.5\" y2=\"17.3\"/><line stroke=\"#000000\" stroke-width=\"0.75\" x1=\"15.6\" y1=\"17.3\" x2=\"15.6\" y2=\"20.7\"/></svg>";
let HAND_GRAB_SVG: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 167 167\" fill=\"none\"><path d=\"M65.756 67.844C68.365 66.8 73.062 67.322 74.627 70.454C75.671 73.063 76.715 76.716 76.715 76.194C76.715 74.107 76.715 69.932 77.237 67.844C77.759 66.279 78.802 64.713 80.89 64.191C82.456 63.669 84.021 63.669 85.587 63.669C87.152 64.191 88.718 65.235 89.762 66.279C91.849 69.41 91.849 76.194 91.849 75.672C92.371 74.107 92.371 69.41 93.415 67.322C93.937 66.279 96.024 65.235 97.068 64.713C98.634 64.191 100.721 64.191 102.287 64.713C103.331 64.713 105.418 66.279 105.94 67.322C106.984 68.888 107.506 74.107 108.027 76.194C108.027 76.716 108.549 74.107 109.593 72.541C111.681 69.41 118.987 68.366 119.509 75.672C119.509 79.325 119.509 78.804 119.509 81.413C119.509 84.022 119.509 85.588 119.509 87.675C119.509 89.763 118.987 94.46 118.465 96.547C117.943 98.113 116.377 101.766 114.812 103.853C114.812 103.853 109.071 110.116 108.549 113.247C108.027 116.378 108.027 116.378 108.027 118.466C108.027 120.553 108.549 123.163 108.549 123.163C108.549 123.163 104.374 123.685 102.287 123.163C100.199 122.641 97.59 118.988 97.068 117.422C96.024 115.857 94.459 115.857 93.415 117.422C92.371 119.51 89.762 123.163 88.196 123.163C84.543 123.685 77.237 123.163 72.018 123.163C72.018 123.163 73.062 117.944 70.974 115.857C69.409 114.291 66.799 111.682 65.234 110.116L61.059 105.419C59.493 103.332 55.84 100.722 54.796 94.982C53.752 90.285 53.752 87.675 54.796 85.588C55.84 83.5 58.449 82.457 59.493 82.457C60.537 82.457 63.146 82.457 64.19 82.979C65.234 83.5 65.756 84.022 66.799 85.066C67.843 86.632 68.365 87.675 67.843 85.588C67.321 84.022 66.277 82.457 65.756 80.369C65.234 78.282 63.668 75.672 63.668 72.541C61.059 72.541 61.581 69.41 65.756 67.844Z\" fill=\"#FFFFFF\" stroke=\"#000000\" stroke-width=\"3.914\"/><path d=\"M102.287 108.028V90.284M91.85 108.028L91.328 90.284M81.412 90.284V108.028\" stroke=\"#000000\" stroke-width=\"3.914\"/></svg>";

// ── Upstream Polyline Connectors & Bezier Guide Geometry ─────────────────────

struct Pt2 {
    x: f32,
    y: f32,
}

fn cubic_pt(p0: Pt2, p1: Pt2, p2: Pt2, p3: Pt2, t: f32) -> Pt2 {
    let u = 1.0 - t;
    let b0 = u * u * u;
    let b1 = 3.0 * u * u * t;
    let b2 = 3.0 * u * t * t;
    let b3 = t * t * t;
    Pt2 {
        x: b0 * p0.x + b1 * p1.x + b2 * p2.x + b3 * p3.x,
        y: b0 * p0.y + b1 * p1.y + b2 * p2.y + b3 * p3.y,
    }
}

struct PolyConnector {
    pts: Pt2[..32] = [],
    cum: f32[..32] = [],
    total_len: f32 = 1.0,
    has_anchor: bool = false,
    anchor_x: f32 = 0.0,
    anchor_y: f32 = 0.0,
    anchor_delay: f32 = 0.0,
    draw_delay: f32 = 0.0,
    draw_dur: f32 = 0.3,
    from_idx: i64 = 0,
    to_idx: i64 = 0,
    pulse_offset: f32 = 0.0,
}

fn finalize_connector(c: PolyConnector&) {
    c.cum.resize(0);
    var total: f32 = 0.0;
    c.cum.push(0.0);
    for i in 1..c.pts.len {
        let dx = c.pts[i].x - c.pts[i - 1].x;
        let dy = c.pts[i].y - c.pts[i - 1].y;
        total += sqrt(dx * dx + dy * dy);
        c.cum.push(total);
    }
    c.total_len = max(0.001, total);
}

fn build_sbend_connector(
    x_start: f32,
    y_start: f32,
    y_mid: f32,
    x_end: f32,
    y_end: f32,
    has_anchor: bool,
    ax: f32,
    ay: f32,
    adelay: f32,
    draw_delay: f32,
    draw_dur: f32,
    from_idx: i64,
    to_idx: i64,
    pulse_offset: f32,
) -> PolyConnector {
    var c = PolyConnector {
        has_anchor: has_anchor,
        anchor_x: ax,
        anchor_y: ay,
        anchor_delay: adelay,
        draw_delay: draw_delay,
        draw_dur: draw_dur,
        from_idx: from_idx,
        to_idx: to_idx,
        pulse_offset: pulse_offset,
        ..
    };
    let r: f32 = 40.0;
    let dir: f32 = if x_end >= x_start { 1.0 } else { -1.0 };
    c.pts.push(Pt2 { x: x_start, y: y_start });
    c.pts.push(Pt2 { x: x_start, y: y_mid - r });
    let k = 0.5522848 * r;
    let a0 = Pt2 { x: x_start, y: y_mid - r };
    let a1 = Pt2 { x: x_start, y: y_mid - r + k };
    let a2 = Pt2 { x: x_start + dir * (r - k), y: y_mid };
    let a3 = Pt2 { x: x_start + dir * r, y: y_mid };
    for step in 1..13 {
        c.pts.push(cubic_pt(a0, a1, a2, a3, (step as f32) / 12.0));
    }
    c.pts.push(Pt2 { x: x_end - dir * r, y: y_mid });
    let b0 = Pt2 { x: x_end - dir * r, y: y_mid };
    let b1 = Pt2 { x: x_end - dir * (r - k), y: y_mid };
    let b2 = Pt2 { x: x_end, y: y_mid + r - k };
    let b3 = Pt2 { x: x_end, y: y_mid + r };
    for step in 1..13 {
        c.pts.push(cubic_pt(b0, b1, b2, b3, (step as f32) / 12.0));
    }
    c.pts.push(Pt2 { x: x_end, y: y_end });
    finalize_connector(c);
    c
}

fn build_line_connector(
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
    adelay: f32,
    draw_delay: f32,
    draw_dur: f32,
    from_idx: i64,
    to_idx: i64,
    pulse_offset: f32,
) -> PolyConnector {
    var c = PolyConnector {
        has_anchor: true,
        anchor_x: x0,
        anchor_y: y0,
        anchor_delay: adelay,
        draw_delay: draw_delay,
        draw_dur: draw_dur,
        from_idx: from_idx,
        to_idx: to_idx,
        pulse_offset: pulse_offset,
        ..
    };
    c.pts.push(Pt2 { x: x0, y: y0 });
    c.pts.push(Pt2 { x: x1, y: y1 });
    finalize_connector(c);
    c
}

fn build_flow_connectors() -> PolyConnector[5] {
    [
        // 0: Client -> Task
        build_line_connector(1133.5, 290.0, 1133.5, 359.0, 0.45, 0.60, 0.30, 0, 1, 0.00),
        // 1: Task -> Client Notes
        build_line_connector(1425.0, 499.0, 1493.0, 499.0, 1.30, 1.50, 0.30, 1, 2, 0.22),
        // 2: Task -> Assigned Roles -> Project Manager
        build_sbend_connector(1133.0, 640.0, 722.0, 1635.5, 911.0, true, 1133.0, 640.0, 1.30, 1.50, 0.60, 1, 4, 0.38),
        // 3: Project Manager -> UX Designer
        build_line_connector(1627.5, 1191.0, 1627.5, 1235.0, 2.50, 2.65, 0.25, 4, 5, 0.66),
        // 4: Task -> Subtasks
        build_sbend_connector(1133.0, 640.0, 722.0, 615.75, 816.85, false, 0.0, 0.0, 0.0, 5.05, 0.45, 1, 3, 0.50),
    ]
}

fn build_drag_guide_pts() -> Pt2[..60] {
    var pts: Pt2[..60] = [];
    let ox: f32 = 662.0;
    let oy: f32 = 686.0;
    let p0 = Pt2 { x: ox + 471.088, y: oy + 0.101 };
    let p1 = Pt2 { x: ox + 473.088, y: oy + 39.601 };
    let p2 = Pt2 { x: ox + 401.588, y: oy + 67.101 };
    let p3 = Pt2 { x: ox + 343.088, y: oy + 69.601 };
    for i in 0..25 {
        pts.push(cubic_pt(p0, p1, p2, p3, (i as f32) / 24.0));
    }
    let q1 = Pt2 { x: ox + 284.588, y: oy + 72.101 };
    let q2 = Pt2 { x: ox + 224.588, y: oy + 22.601 };
    let q3 = Pt2 { x: ox + 147.588, y: oy + 20.101 };
    for i in 1..17 {
        pts.push(cubic_pt(p3, q1, q2, q3, (i as f32) / 16.0));
    }
    let r1 = Pt2 { x: ox + 70.588, y: oy + 17.601 };
    let r2 = Pt2 { x: ox + 10.588, y: oy + 55.601 };
    let r3 = Pt2 { x: ox + 9.588, y: oy + 96.101 };
    for i in 1..17 {
        pts.push(cubic_pt(q3, r1, r2, r3, (i as f32) / 16.0));
    }
    pts
}

fn paint_poly_window(
    dl: kui_ui::DrawList&,
    pb: kui_ui::PathBuilder&,
    conn: PolyConnector,
    u_start: f32,
    u_end: f32,
    stroke_px: f32,
    col: kgpui::Hsla,
    sc: f32,
) {
    let a = kui_ui::clamp01(u_start) * conn.total_len;
    let b = kui_ui::clamp01(u_end) * conn.total_len;
    if b - a <= 0.25 || conn.pts.len < 2 { return; }
    pb.reset();
    var started = false;
    for i in 0..(conn.pts.len - 1) {
        let sa = conn.cum[i];
        let sb = conn.cum[i + 1];
        if sb <= a || sa >= b { continue; }
        let seg = max(0.0001, sb - sa);
        let t0 = kui_ui::clamp01((a - sa) / seg);
        let t1 = kui_ui::clamp01((b - sa) / seg);
        let x0 = conn.pts[i].x + (conn.pts[i + 1].x - conn.pts[i].x) * t0;
        let y0 = conn.pts[i].y + (conn.pts[i + 1].y - conn.pts[i].y) * t0;
        let x1 = conn.pts[i].x + (conn.pts[i + 1].x - conn.pts[i].x) * t1;
        let y1 = conn.pts[i].y + (conn.pts[i + 1].y - conn.pts[i].y) * t1;
        if !started {
            pb.move_to(kui_ui::point(x0 * sc, y0 * sc));
            started = true;
        }
        pb.line_to(kui_ui::point(x1 * sc, y1 * sc));
    }
    if started {
        pb.stroke_into(dl, stroke_px, col, true);
    }
}

// ── Upstream 5.6s Intro & Subtask Drag Timeline ──────────────────────────────

fn ease_card(u: f32) -> f32 {
    let t = kui_ui::clamp01(u);
    let inv = 1.0 - t;
    1.0 - inv * inv * inv
}

struct IntroFrame {
    client_alpha: f32,
    client_dy: f32,
    task_alpha: f32,
    task_dy: f32,
    notes_alpha: f32,
    notes_dy: f32,
    roles_alpha: f32,
    pm_alpha: f32,
    pm_dy: f32,
    ux_alpha: f32,
    ux_dy: f32,
    sub_alpha: f32,
    sub_dx: f32,
    sub_dy: f32,
    sub_scale: f32,
    hand_alpha: f32,
    hand_dx: f32,
    hand_dy: f32,
    hand_open: bool,
    guide_head: f32,
    guide_tail: f32,
    arrow_alpha: f32,
    steady: bool,
}

fn eval_intro_frame(has_intro: bool, t: f32) -> IntroFrame {
    if !has_intro {
        return IntroFrame {
            client_alpha: 1.0, client_dy: 0.0,
            task_alpha: 1.0, task_dy: 0.0,
            notes_alpha: 1.0, notes_dy: 0.0,
            roles_alpha: 1.0,
            pm_alpha: 1.0, pm_dy: 0.0,
            ux_alpha: 1.0, ux_dy: 0.0,
            sub_alpha: 1.0, sub_dx: 0.0, sub_dy: 0.0, sub_scale: 1.0,
            hand_alpha: 0.0, hand_dx: 0.0, hand_dy: 0.0, hand_open: true,
            guide_head: 0.0, guide_tail: 0.0, arrow_alpha: 0.0,
            steady: true,
        };
    }
    let c_u = ease_card((t - 0.0) / 0.55);
    let t_u = ease_card((t - 0.85) / 0.45);
    let n_u = ease_card((t - 1.75) / 0.45);
    let r_u = kui_ui::clamp01((t - 1.80) / 0.40);
    let pm_u = ease_card((t - 2.10) / 0.45);
    let ux_u = ease_card((t - 2.90) / 0.45);

    let drag_raw = kui_ui::clamp01((t - 3.40) / 0.75);
    let drag_eased = ease_card(drag_raw);
    let sub_alpha = kui_ui::clamp01(drag_raw / 0.20);
    let sub_dx = -300.0 * (1.0 - drag_eased);
    let sub_dy = 340.0 * (1.0 - drag_eased);
    let drop_u = kui_ui::clamp01((t - 4.18) / 0.45);
    var sub_scale: f32 = 1.0;
    if drop_u > 0.0 && drop_u < 1.0 {
        if drop_u < 0.35 {
            sub_scale = 1.0 - 0.045 * (drop_u / 0.35);
        } else if drop_u < 0.70 {
            sub_scale = 0.955 + 0.065 * ((drop_u - 0.35) / 0.35);
        } else {
            sub_scale = 1.02 - 0.02 * ((drop_u - 0.70) / 0.30);
        }
    }

    let away_u = kui_ui::clamp01((t - 4.63) / 0.45);
    let hand_alpha = if t < 3.40 || t >= 5.08 { 0.0 } else { sub_alpha * (1.0 - away_u * away_u) };
    let hand_dx = sub_dx - 150.0 * (away_u * away_u);
    let hand_dy = sub_dy + 170.0 * (away_u * away_u);
    let hand_open = t >= 4.33;

    let guide_head = ease_card((t - 3.40) / 0.75);
    let g_tail_raw = kui_ui::clamp01((t - 4.80) / 0.50);
    let guide_tail = g_tail_raw * g_tail_raw;
    let arrow_in = kui_ui::clamp01((t - 4.05) / 0.15);
    let arrow_out = 1.0 - kui_ui::clamp01((t - 5.15) / 0.25);

    IntroFrame {
        client_alpha: c_u,
        client_dy: -34.0 * (1.0 - c_u),
        task_alpha: t_u,
        task_dy: 18.0 * (1.0 - t_u),
        notes_alpha: n_u,
        notes_dy: 18.0 * (1.0 - n_u),
        roles_alpha: r_u,
        pm_alpha: pm_u,
        pm_dy: 18.0 * (1.0 - pm_u),
        ux_alpha: ux_u,
        ux_dy: 18.0 * (1.0 - ux_u),
        sub_alpha: sub_alpha,
        sub_dx: sub_dx,
        sub_dy: sub_dy,
        sub_scale: sub_scale,
        hand_alpha: hand_alpha,
        hand_dx: hand_dx,
        hand_dy: hand_dy,
        hand_open: hand_open,
        guide_head: guide_head,
        guide_tail: guide_tail,
        arrow_alpha: arrow_in * arrow_out,
        steady: t >= INTRO_TOTAL_SECS,
    }
}

// ── Upstream Sub-Renderers: Avatars, Client Mark Tile, Tech-Stack Row ────────

fn render_avatar_badge(
    ui: kui_ui::Ui&,
    index: i64,
    is_agent: bool,
    bg_kind: i64,
    diameter: f32,
    dark: bool,
    pulse_phase: f32,
) -> kui_ui::El {
    let ring_bg = if dark {
        if bg_kind == 0 { kui_ui::rgb(0x3a2e1a) }
        else if bg_kind == 1 { kui_ui::rgb(0x2d2440) }
        else { kui_ui::rgb(0x3a212a) }
    } else {
        if bg_kind == 0 { kui_ui::rgb(0xfff1dc) }
        else if bg_kind == 1 { kui_ui::rgb(0xf0e9ff) }
        else { kui_ui::rgb(0xffe6ee) }
    };
    let inner_sz = max(10.0, diameter * 0.72);
    var inner = kui_ui::div(ui);
    if is_agent {
        let cells = kui::agent_pixel_cells(if index == 1 { "Web Design Agent" } else { "Subtask Agent" });
        let tone = if dark { kui_ui::rgb(0xc4b5fd) } else { kui_ui::rgb(0x6d28d9) };
        let sq = max(2.0, inner_sz * 0.22);
        let gap = max(0.8, inner_sz * 0.08);
        var grid = kui_ui::div(ui).flex_col().gap(gap);
        for r in 0..3 {
            var row_el = kui_ui::div(ui).flex_row().items_center().gap(gap);
            for c in 0..3 {
                let idx_cell = r * 3 + c;
                let wave = 0.62 + 0.38 * cos(((pulse_phase * 1000.0 + kui::AGENT_WAVE_MS[idx_cell]) / 1200.0) * (TAU as f32));
                let a = if cells[idx_cell] { wave } else { 0.14 * wave };
                row_el = row_el.child(
                    kui_ui::div(ui).size(sq).rounded(max(0.6, sq * 0.28)).bg(tone.opacity(a))
                );
            }
            grid = grid.child(row_el);
        }
        inner = grid;
    } else {
        let m = index % 5;
        let initials = if m == 0 { "AM" } else if m == 1 { "SL" } else if m == 2 { "PM" } else if m == 3 { "UX" } else { "JD" };
        let fg = if dark {
            if bg_kind == 0 { kui_ui::rgb(0xfbbf24) }
            else if bg_kind == 1 { kui_ui::rgb(0xc4b5fd) }
            else { kui_ui::rgb(0xfda4af) }
        } else {
            if bg_kind == 0 { kui_ui::rgb(0x9a6412) }
            else if bg_kind == 1 { kui_ui::rgb(0x5b21b6) }
            else { kui_ui::rgb(0xbe123c) }
        };
        inner = kui_ui::div(ui)
            .size(inner_sz)
            .rounded_full()
            .flex_row()
            .items_center()
            .justify_center()
            .child(
                kui_ui::text_el(ui, initials)
                    .text_size(max(7.5, inner_sz * 0.42))
                    .font_semibold()
                    .text_color(fg)
                    .whitespace_nowrap()
            );
    }
    kui_ui::div(ui)
        .size(diameter)
        .rounded_full()
        .bg(ring_bg)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .child(inner)
}

fn render_client_mark_tile(ui: kui_ui::Ui&, s: f32, dark: bool) -> kui_ui::El {
    let outer_sz = max(14.0, 61.6 * s);
    let tile_sz = max(12.0, 53.8 * s);
    let logo_sz = max(8.0, 24.0 * s);
    let backdrop_col = if dark { kgpui::hsla(0.0, 0.0, 0.85, 0.20) } else { kgpui::hsla(0.0, 0.0, 0.74, 0.22) };
    let face_bg = if dark { kui_ui::rgb(0x292929) } else { kui_ui::rgb(0xfcfcfc) };
    let glow_col = if dark { kgpui::hsla(0.0, 0.0, 0.0, 0.50) } else { kgpui::hsla(0.0, 0.0, 0.72, 0.36) };
    let face_border = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kui_ui::rgb(0xefefef) };
    let mark_ink = if dark { kui_ui::rgb(0xf5f5f5) } else { kui_ui::rgb(0x171717) };
    kui_ui::div(ui)
        .relative()
        .w(outer_sz)
        .h(max(14.5, 63.6 * s))
        .flex_none()
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(4.6 * s)
                .top(51.0 * s)
                .w(tile_sz)
                .h(max(2.5, 10.6 * s))
                .rounded(12.7 * s)
                .bg(glow_col)
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(0.0)
                .top(0.0)
                .size(outer_sz)
                .rounded(max(4.0, 15.0 * s))
                .bg(backdrop_col)
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(3.9 * s)
                .top(3.9 * s)
                .size(tile_sz)
                .rounded(max(3.5, 12.7 * s))
                .bg(face_bg)
                .border_1()
                .border_color(face_border)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::brand_mark_el(ui, kui::BrandMark.Kense, logo_sz, mark_ink))
        )
}

fn render_tech_tool_tile(ui: kui_ui::Ui&, tool: TechTool, tile_sz: f32, tile_r: f32, dark: bool) -> kui_ui::El {
    let icon_sz = max(8.0, tile_sz * 0.58);
    let bdr = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.05) };
    var face = kui_ui::div(ui)
        .size(tile_sz)
        .rounded(tile_r)
        .overflow_hidden()
        .border_1()
        .border_color(bdr)
        .flex_row()
        .items_center()
        .justify_center();
    match tool {
        Slack => {
            face = face
                .bg(kui_ui::rgb(0x4b144b))
                .child(kui::brand_mark_el(ui, kui::BrandMark.Slack, icon_sz, kui_ui::rgb(0xffffff)));
        },
        Gmail => {
            let bg_c = if dark { kui_ui::rgb(0x26262a) } else { kui_ui::rgb(0xffffff) };
            face = face
                .bg(bg_c)
                .child(kui::brand_mark_el(ui, kui::BrandMark.Gmail, icon_sz, kui_ui::rgb(0xea4335)));
        },
        Figma => {
            face = face
                .bg_gradient(kui_ui::rgb(0x292c2e), kui_ui::rgb(0x050505), (PI as f32) * 0.5)
                .child(kui::brand_mark_el(ui, kui::BrandMark.Figma, icon_sz, kui_ui::rgb(0xa259ff)));
        },
        Framer => {
            face = face
                .bg_gradient(kui_ui::rgb(0x23cffd), kui_ui::rgb(0x204ed7), (PI as f32) * 0.5)
                .child(kui_ui::svg_el(ui, FRAMER_SVG, tile_sz, 54.0, kui_ui::rgb(0xffffff)));
        },
        ClickUp => {
            let bg_c = if dark { kui_ui::rgb(0x26262a) } else { kui_ui::rgb(0xffffff) };
            face = face
                .bg(bg_c)
                .child(kui_ui::svg_el(ui, CLICKUP_SVG, tile_sz, 54.0, kui_ui::rgb(0x7b68ee)));
        },
    }
    face
}

fn render_tech_stack_row(ui: kui_ui::Ui&, tools: const TechTool[:], s: f32, dark: bool) -> kui_ui::El {
    let pill_bg = if dark { kui_ui::rgb(0x352d19) } else { kui_ui::rgb(0xfdf7e8) };
    let pill_border = if dark { kgpui::hsla(0.119, 0.85, 0.55, 0.22) } else { kui_ui::rgb(0xffebb9) };
    let pill_fg = if dark { kui_ui::rgb(0xeeb629) } else { kui_ui::rgb(0xbf9221) };

    let pill = kui_ui::div(ui)
        .px_pad(max(5.0, 15.5 * s))
        .py_pad(max(3.0, 11.4 * s))
        .rounded_full()
        .bg(pill_bg)
        .border_1()
        .border_color(pill_border)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Tech-Stack", "技术栈"))
                .text_size(max(7.5, 20.67 * s))
                .line_height(max(8.5, 20.67 * s))
                .font_medium()
                .text_color(pill_fg)
                .whitespace_nowrap()
        );

    let tile_sz = max(13.0, 53.8 * s);
    let ring_pad = max(1.5, 5.0 * s);
    let outer_sz = tile_sz + ring_pad * 2.0;
    let icon_gap = max(3.0, if dark { 8.0 * s } else { 14.0 * s });
    let tile_r = max(3.5, 12.7 * s);

    var icons_row = kui_ui::div(ui).flex_row().items_center().gap(icon_gap);
    for tool in tools {
        let icon_wrap = kui_ui::div(ui)
            .relative()
            .w(outer_sz)
            .h(outer_sz + max(1.5, 4.5 * s))
            .flex_none()
            .child(
                kui_ui::div(ui)
                    .absolute()
                    .left(ring_pad)
                    .top(tile_sz - 2.0 * s)
                    .w(tile_sz)
                    .h(max(2.5, 10.0 * s))
                    .rounded(max(3.0, 10.0 * s))
                    .bg(tool_glow_color(tool, dark))
            )
            .child(
                kui_ui::div(ui)
                    .absolute()
                    .left(0.0)
                    .top(0.0)
                    .size(outer_sz)
                    .rounded(max(4.5, 17.5 * s))
                    .bg(tool_backdrop_tint(tool, dark))
            )
            .child(
                kui_ui::div(ui)
                    .absolute()
                    .left(ring_pad)
                    .top(ring_pad)
                    .child(render_tech_tool_tile(ui, tool, tile_sz, tile_r, dark))
            );
        icons_row = icons_row.child(icon_wrap);
    }

    kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(max(3.0, 10.0 * s))
        .child(pill)
        .child(icons_row)
}

// ── ProjectFlow State & Component ────────────────────────────────────────────

fn slide_val(s: kui_ui::Slide&, ui: kui_ui::Ui&) -> f32 {
    let v, act = s.value(ui.reduced_motion);
    if act { ui.request_animation_frame(); }
    v
}

struct ProjectFlow {
    id: u64,
    selected_idx: i64 = -1,
    hovered_idx: i64 = -1,
    node_hover: kui_ui::Slide[6] = [
        kui_ui::slide_snappy(0.0), kui_ui::slide_snappy(0.0), kui_ui::slide_snappy(0.0),
        kui_ui::slide_snappy(0.0), kui_ui::slide_snappy(0.0), kui_ui::slide_snappy(0.0),
    ],
    node_press: kui_ui::Slide[6] = [
        kui_ui::slide_snappy(0.0), kui_ui::slide_snappy(0.0), kui_ui::slide_snappy(0.0),
        kui_ui::slide_snappy(0.0), kui_ui::slide_snappy(0.0), kui_ui::slide_snappy(0.0),
    ],
    conn_illum: kui_ui::Slide[5] = [
        kui_ui::slide_snappy(0.0), kui_ui::slide_snappy(0.0), kui_ui::slide_snappy(0.0),
        kui_ui::slide_snappy(0.0), kui_ui::slide_snappy(0.0),
    ],
    packet_started: f64[5] = [-10.0, -10.0, -10.0, -10.0, -10.0],
    started_at: f64 = 0.0,
    intro_started_at: f64 = -100.0,
    show_replay: bool = true,
    playing: bool = true,
}

var pf_state: ProjectFlow = ProjectFlow { id: 0, .. };
var pf_init: bool = false;
var pf_conns: PolyConnector[5] = [
    PolyConnector { .. }, PolyConnector { .. }, PolyConnector { .. },
    PolyConnector { .. }, PolyConnector { .. },
];
var pf_guide: Pt2[..60] = [];
var pf_geom_init: bool = false;

fn ensure_geom() {
    if !pf_geom_init {
        pf_conns = build_flow_connectors();
        pf_guide = build_drag_guide_pts();
        pf_geom_init = true;
    }
}

fn fire_incident_packets(st: ProjectFlow&, node_i: i64, now: f64) {
    for ci in 0..5 {
        if pf_conns[ci].from_idx == node_i || pf_conns[ci].to_idx == node_i {
            st.packet_started[ci] = now;
        }
    }
}

fn render_project_flow(st: ProjectFlow&, ui: kui_ui::Ui&) -> kui_ui::El {
    ensure_geom();
    let p = kui::pro_palette();
    let dark = p.dark;
    let reduced = ui.reduced_motion;
    let now = kui_ui::now_secs();
    let live_elapsed = max(0.0, (now - st.started_at) as f32);

    let stage_id = kui_ui::eid_child(st.id, "stage");
    let replay_id = kui_ui::eid_child(st.id, "replay-btn");
    let node_ids: u64[6] = [
        kui_ui::eid_child(st.id, "node-client"),
        kui_ui::eid_child(st.id, "node-task"),
        kui_ui::eid_child(st.id, "node-notes"),
        kui_ui::eid_child(st.id, "node-subtasks"),
        kui_ui::eid_child(st.id, "node-pm"),
        kui_ui::eid_child(st.id, "node-ux"),
    ];

    // 1. Handle interactions (hover, press, click, replay, keyboard)
    var cur_hov: i64 = -1;
    var clicked_node: i64 = -1;
    for ni in 0..6 {
        if ui.is_hovered(node_ids[ni]) { cur_hov = ni; }
        let pressed = ui.is_pressed(node_ids[ni]);
        st.node_press[ni].duration(if pressed { 1.0 } else { 0.0 }, if pressed { 0.08 } else { 0.14 }, reduced);
        if ui.was_clicked(node_ids[ni]) { clicked_node = ni; }
    }
    if cur_hov != st.hovered_idx {
        if cur_hov >= 0 { fire_incident_packets(st, cur_hov, now); }
        st.hovered_idx = cur_hov;
    }
    if clicked_node >= 0 {
        if st.selected_idx == clicked_node {
            st.selected_idx = -1;
            fire_incident_packets(st, clicked_node, now);
        } else {
            st.selected_idx = clicked_node;
            fire_incident_packets(st, clicked_node, now);
        }
    } else if ui.was_clicked(replay_id) {
        st.intro_started_at = now;
        st.selected_idx = -1;
        ui.request_animation_frame();
    } else if ui.was_clicked(stage_id) && st.selected_idx >= 0 {
        st.selected_idx = -1;
    }

    if ui.key_pressed_named("r") || ui.key_pressed_named("R") {
        st.intro_started_at = now;
        ui.request_animation_frame();
    } else if ui.key_pressed_named("ArrowRight") || ui.key_pressed_named("ArrowDown") || ui.key_pressed_named("right") || ui.key_pressed_named("down") {
        st.selected_idx = if st.selected_idx < 0 { 0 } else { (st.selected_idx + 1) % 6 };
        fire_incident_packets(st, st.selected_idx, now);
    } else if ui.key_pressed_named("ArrowLeft") || ui.key_pressed_named("ArrowUp") || ui.key_pressed_named("left") || ui.key_pressed_named("up") {
        st.selected_idx = if st.selected_idx < 0 { 5 } else { (st.selected_idx + 5) % 6 };
        fire_incident_packets(st, st.selected_idx, now);
    } else if ui.key_pressed_named("Escape") || ui.key_pressed_named("escape") {
        st.selected_idx = -1;
    }

    // 2. Evaluate intro timeline & packet bursts
    var has_intro = false;
    var intro_t: f32 = 0.0;
    if st.intro_started_at >= 0.0 {
        let age = max(0.0, (now - st.intro_started_at) as f32);
        if reduced || age >= INTRO_TOTAL_SECS {
            st.intro_started_at = -100.0;
        } else {
            has_intro = true;
            intro_t = age;
        }
    }
    let intro = eval_intro_frame(has_intro, intro_t);
    let animate_pulses = st.playing && !reduced && intro.steady;

    var packet_active: bool[5] = [false, false, false, false, false];
    var packet_prog: f32[5] = [0.0, 0.0, 0.0, 0.0, 0.0];
    var any_packet = false;
    for ci in 0..5 {
        if st.packet_started[ci] >= 0.0 {
            let age = (now - st.packet_started[ci]) as f32;
            if age >= 0.0 && age < 0.88 && !reduced {
                packet_active[ci] = true;
                packet_prog[ci] = kui::pro_ease(kui_ui::clamp01(age / 0.88));
                any_packet = true;
            } else {
                st.packet_started[ci] = -10.0;
            }
        }
    }
    if has_intro || animate_pulses || any_packet {
        ui.request_animation_frame();
    }

    let raw_cyc = live_elapsed / PULSE_CYCLE_SECS;
    let pulse_phase = if animate_pulses { raw_cyc - floor(raw_cyc) } else { 0.42 };

    // 3. Proportional stage scaling fitting cleanly inside viewport (`800x500` & `1120x680`)
    let avail_w = max(320.0, min(ui.viewport_w - 40.0, 960.0));
    let avail_h = max(240.0, min(ui.viewport_h - 48.0, 620.0));
    let s = max(0.14, min(avail_w / STAGE_W, avail_h / STAGE_H));
    let stage_w_px = STAGE_W * s;
    let stage_h_px = STAGE_H * s;

    let active_focus = if st.hovered_idx >= 0 { st.hovered_idx } else { st.selected_idx };
    let any_focus = active_focus >= 0;

    var node_hovs: f32[6] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0];
    var node_downs: f32[6] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0];
    for ni in 0..6 {
        let tgt = if st.hovered_idx == ni { 1.0 } else if st.selected_idx == ni { 0.75 } else { 0.0 };
        st.node_hover[ni].duration(tgt, 0.18, reduced);
        node_hovs[ni] = kui_ui::clamp01(slide_val(st.node_hover[ni], ui));
        node_downs[ni] = kui_ui::clamp01(slide_val(st.node_press[ni], ui));
    }

    var conn_illums: f32[5] = [0.0, 0.0, 0.0, 0.0, 0.0];
    for ci in 0..5 {
        let touched = any_focus && (pf_conns[ci].from_idx == active_focus || pf_conns[ci].to_idx == active_focus);
        let tgt = if touched { 1.0 } else if packet_active[ci] { 0.75 } else { 0.0 };
        st.conn_illum[ci].duration(tgt, 0.20, reduced);
        conn_illums[ci] = kui_ui::clamp01(slide_val(st.conn_illum[ci], ui));
    }

    let sky = kui_ui::rgb(0x82bcff);
    let sky_bright = if dark { kui_ui::rgb(0xdbeafe) } else { kui_ui::rgb(0x3b82f6) };
    let card_bg = if dark { kui_ui::rgb(0x1a1a1a) } else { kui_ui::rgb(0xffffff) };
    let card_border = if dark { kui_ui::rgb(0x262626) } else { kui_ui::rgb(0xefeeee) };
    let title_col = if dark { kui_ui::rgb(0xffffff) } else { kui_ui::rgb(0x1b1b1b) };
    let sub_col = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.60) } else { kui_ui::rgb(0x989898) };
    let vline_col = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.24) } else { kui_ui::rgb(0xe8e8e8) };
    let dot_col = if dark { kui_ui::rgb(0x272727) } else { kui_ui::rgb(0xececec) };

    // 4. Layer 0 + 1 Canvas: Radial dot-matrix + dashed drag guide + 5 `#82BCFF` rounded connectors + traveling pulses
    var bg_dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    // Subtle radial dot matrix (`38` stage-unit pitch, stepped slightly coarser at tiny scales for crisp speed)
    let pitch: f32 = 46.0;
    let dot_sz = max(1.25, 4.0 * s);
    var gy: f32 = 140.0;
    while gy <= 1520.0 {
        let ny = (gy - STAGE_H * 0.5) / (STAGE_H * 0.46);
        var gx: f32 = 160.0;
        while gx <= 2160.0 {
            let nx = (gx - STAGE_W * 0.5) / (STAGE_W * 0.47);
            let r2 = nx * nx + ny * ny;
            if r2 < 1.0 {
                let base_f: f32 = 1.0 - sqrt(r2);
                let falloff: f32 = pow(base_f, 1.25 as f32);
                pb.reset();
                pb.add_rect(gx * s - dot_sz * 0.5, gy * s - dot_sz * 0.5, dot_sz, dot_sz);
                pb.fill_into(bg_dl, dot_col.opacity(falloff * 0.92));
            }
            gx += pitch;
        }
        gy += pitch;
    }

    // Dashed Bezier drag guide during replay (`3.40s .. 5.30s`)
    if intro.guide_head - intro.guide_tail > 0.01 && pf_guide.len >= 2 {
        let n_seg = pf_guide.len - 1;
        let i_start = max(0, min(n_seg, floor(intro.guide_tail * (n_seg as f32)) as i64));
        let i_end = max(0, min(n_seg, ceil(intro.guide_head * (n_seg as f32)) as i64));
        let dash_w = max(1.2, 4.0 * s);
        var idx = i_start;
        while idx < i_end {
            pb.reset();
            pb.move_to(kui_ui::point(pf_guide[idx].x * s, pf_guide[idx].y * s));
            pb.line_to(kui_ui::point(pf_guide[idx + 1].x * s, pf_guide[idx + 1].y * s));
            pb.stroke_into(bg_dl, dash_w, sky.opacity(0.88), true);
            idx += 2;
        }
    }
    if intro.arrow_alpha > 0.01 {
        pb.reset();
        pb.move_to(kui_ui::point(680.48 * s, 779.10 * s));
        pb.line_to(kui_ui::point(670.76 * s, 791.47 * s));
        pb.line_to(kui_ui::point(663.47 * s, 777.41 * s));
        pb.stroke_into(bg_dl, max(1.1, 3.4 * s), sky.opacity(intro.arrow_alpha), true);
    }

    // 5 `#82BCFF` connectors + traveling pulses
    let base_sw = max(1.5, 5.0 * s);
    for ci in 0..5 {
        let conn = pf_conns[ci];
        let draw_u = if has_intro { ease_card((intro_t - conn.draw_delay) / conn.draw_dur) } else { 1.0 };
        let illum = conn_illums[ci];
        let line_alpha = if any_focus { 0.42 + 0.58 * illum } else { 0.94 + 0.06 * illum };
        let line_col = kui::pro_mix_color(sky, sky_bright, illum * 0.35).opacity(line_alpha);
        paint_poly_window(bg_dl, pb, conn, 0.0, draw_u, base_sw * (1.0 + 0.32 * illum), line_col, s);

        if intro.steady {
            let span: f32 = if conn.total_len > 300.0 { 0.22 } else { 0.38 };
            if animate_pulses {
                let raw_h = pulse_phase + conn.pulse_offset;
                let head = raw_h - floor(raw_h);
                let boost = 1.0 + 0.30 * illum;
                let p_start = kui_ui::clamp01(head - span);
                let p_end = kui_ui::clamp01(head);
                if p_end - p_start > 0.015 {
                    paint_poly_window(bg_dl, pb, conn, p_start, p_end, max(3.2, 12.5 * s), sky.opacity(min(0.62, 0.26 * boost)), s);
                    paint_poly_window(bg_dl, pb, conn, kui_ui::clamp01(head - span * 0.48), p_end, max(2.0, 6.4 * s), kui::pro_mix_color(sky, sky_bright, 0.65).opacity(min(1.0, 0.76 * boost)), s);
                }
            }
            if packet_active[ci] {
                let head = min(1.0 + span, packet_prog[ci] * (1.0 + span));
                let boost: f32 = 1.45;
                let p_start = kui_ui::clamp01(head - span);
                let p_end = kui_ui::clamp01(head);
                if p_end - p_start > 0.015 {
                    paint_poly_window(bg_dl, pb, conn, p_start, p_end, max(3.2, 12.5 * s), sky.opacity(min(0.62, 0.26 * boost)), s);
                    paint_poly_window(bg_dl, pb, conn, kui_ui::clamp01(head - span * 0.48), p_end, max(2.0, 6.4 * s), kui::pro_mix_color(sky, sky_bright, 0.65).opacity(min(1.0, 0.76 * boost)), s);
                }
            }
        }
    }

    let card_r = max(8.0, 37.6 * s);
    let title_sz = max(10.0, 37.6 * s);
    let sub_sz = max(8.0, 26.3 * s);

    fn card_bdr(ni: i64, sel: i64, hovs: f32[6], downs: f32[6], base: kgpui::Hsla, accent: kgpui::Hsla) -> kgpui::Hsla {
        let mix = if sel == ni { 1.0 } else { kui_ui::clamp01(hovs[ni] * 0.72 + downs[ni] * 0.28) };
        kui::pro_mix_color(base, accent, mix)
    }

    fn node_op(ni: i64, base_a: f32, any_f: bool, af: i64, hovs: f32[6]) -> f32 {
        let focus_mul = if any_f && af != ni { 0.78 + 0.22 * hovs[ni] } else { 1.0 };
        kui_ui::clamp01(base_a * focus_mul)
    }

    fn node_dy(ni: i64, hovs: f32[6], downs: f32[6]) -> f32 {
        -4.5 * hovs[ni] * (1.0 - downs[ni]) + 5.0 * downs[ni]
    }

    // 5. Cards (exact upstream coordinates on 2312 x 1644 stage)

    // 1. Client Card `(807, 152, 652 x 138)`
    let client_card = kui_ui::div(ui)
        .id_u64(node_ids[0])
        .cursor_pointer()
        .absolute()
        .left(807.0 * s)
        .top((152.0 + intro.client_dy + node_dy(0, node_hovs, node_downs)) * s)
        .w(652.0 * s)
        .h(138.0 * s)
        .rounded(card_r)
        .bg(card_bg)
        .border_1()
        .border_color(card_bdr(0, st.selected_idx, node_hovs, node_downs, card_border, sky))
        .shadow_sm()
        .opacity(node_op(0, intro.client_alpha, any_focus, active_focus, node_hovs))
        .px_pad(40.0 * s)
        .flex_row()
        .items_center()
        .justify_between()
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(max(3.0, 10.0 * s))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Client:", "客户:"))
                        .text_size(title_sz)
                        .line_height(title_sz * 1.1)
                        .font_medium()
                        .text_color(title_col)
                        .whitespace_nowrap()
                )
                .child(render_client_mark_tile(ui, s, dark))
                .child(
                    kui_ui::text_el(ui, "Unify")
                        .text_size(title_sz)
                        .line_height(title_sz * 1.1)
                        .font_medium()
                        .text_color(title_col)
                        .whitespace_nowrap()
                )
        )
        .child(kui_ui::div(ui).w(max(1.0, 2.0 * s)).h(60.0 * s).bg(vline_col).flex_none())
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Onboarded: 25 Jun", "签约：6月25日"))
                .text_size(sub_sz)
                .line_height(sub_sz * 1.15)
                .text_color(sub_col)
                .whitespace_nowrap()
        );

    // 2. Task Card `(841, 359, 584 x 281)`
    let task_tools: TechTool[5] = [TechTool.Slack, TechTool.Gmail, TechTool.Figma, TechTool.Framer, TechTool.ClickUp];
    let task_card = kui_ui::div(ui)
        .id_u64(node_ids[1])
        .cursor_pointer()
        .absolute()
        .left(841.0 * s)
        .top((359.0 + intro.task_dy + node_dy(1, node_hovs, node_downs)) * s)
        .w(584.0 * s)
        .h(281.0 * s)
        .rounded(card_r)
        .bg(card_bg)
        .border_1()
        .border_color(card_bdr(1, st.selected_idx, node_hovs, node_downs, card_border, sky))
        .shadow_md()
        .opacity(node_op(1, intro.task_alpha, any_focus, active_focus, node_hovs))
        .px_pad(42.0 * s)
        .py_pad(44.0 * s)
        .flex_col()
        .justify_between()
        .child(
            kui_ui::div(ui)
                .flex_col()
                .gap(max(3.0, 12.0 * s))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Task: Web Design", "任务：网页设计"))
                        .text_size(title_sz)
                        .line_height(title_sz * 1.1)
                        .font_medium()
                        .text_color(title_col)
                        .whitespace_nowrap()
                )
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(max(3.0, 10.0 * s))
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Assigned to", "指派给"))
                                .text_size(sub_sz)
                                .line_height(sub_sz * 1.15)
                                .text_color(sub_col)
                                .whitespace_nowrap()
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .items_center()
                                .gap(max(2.0, 6.0 * s))
                                .child(render_avatar_badge(ui, 0, false, 0, 50.3 * s, dark, pulse_phase))
                                .child(render_avatar_badge(ui, 1, true, 1, 50.3 * s, dark, pulse_phase))
                        )
                )
        )
        .child(render_tech_stack_row(ui, task_tools, s, dark));

    // 3. Client Notes Card `(1493, 428, 615 x 138)`
    let notes_card = kui_ui::div(ui)
        .id_u64(node_ids[2])
        .cursor_pointer()
        .absolute()
        .left(1493.0 * s)
        .top((428.0 + intro.notes_dy + node_dy(2, node_hovs, node_downs)) * s)
        .w(615.0 * s)
        .h(138.0 * s)
        .rounded(card_r)
        .bg(card_bg)
        .border_1()
        .border_color(card_bdr(2, st.selected_idx, node_hovs, node_downs, card_border, sky))
        .shadow_sm()
        .opacity(node_op(2, intro.notes_alpha, any_focus, active_focus, node_hovs))
        .px_pad(38.0 * s)
        .flex_row()
        .items_center()
        .justify_between()
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(max(3.0, 12.0 * s))
                .child(render_client_mark_tile(ui, s, dark))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Client Notes", "客户备注"))
                        .text_size(title_sz)
                        .line_height(title_sz * 1.1)
                        .font_medium()
                        .text_color(title_col)
                        .whitespace_nowrap()
                )
        )
        .child(kui_ui::div(ui).w(max(1.0, 2.0 * s)).h(60.0 * s).bg(vline_col).flex_none())
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Updated: Today", "更新：今天"))
                .text_size(sub_sz)
                .line_height(sub_sz * 1.15)
                .text_color(sub_col)
                .whitespace_nowrap()
        );

    // 4. Assigned Roles Label Pill `(1497, 783, 272 x 89, rx 24)`
    let roles_pill = kui_ui::div(ui)
        .absolute()
        .left(1497.0 * s)
        .top(783.0 * s)
        .w(272.0 * s)
        .h(89.0 * s)
        .rounded(max(6.0, 24.0 * s))
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .shadow_sm()
        .opacity(intro.roles_alpha)
        .flex_row()
        .items_center()
        .justify_center()
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Assigned Roles", "指派角色"))
                .text_size(sub_sz)
                .line_height(sub_sz * 1.15)
                .font_medium()
                .text_color(sub_col)
                .whitespace_nowrap()
        );

    // 5. Project Manager Card `(1335, 910, 584 x 281)`
    let pm_tools: TechTool[3] = [TechTool.Slack, TechTool.Gmail, TechTool.ClickUp];
    let pm_card = kui_ui::div(ui)
        .id_u64(node_ids[4])
        .cursor_pointer()
        .absolute()
        .left(1335.0 * s)
        .top((910.0 + intro.pm_dy + node_dy(4, node_hovs, node_downs)) * s)
        .w(584.0 * s)
        .h(281.0 * s)
        .rounded(card_r)
        .bg(card_bg)
        .border_1()
        .border_color(card_bdr(4, st.selected_idx, node_hovs, node_downs, card_border, sky))
        .shadow_md()
        .opacity(node_op(4, intro.pm_alpha, any_focus, active_focus, node_hovs))
        .px_pad(41.5 * s)
        .py_pad(44.0 * s)
        .flex_col()
        .justify_between()
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(max(5.0, 20.0 * s))
                .child(render_avatar_badge(ui, 2, false, 0, 106.2 * s, dark, pulse_phase))
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(max(2.0, 8.0 * s))
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Project Manager", "项目经理"))
                                .text_size(title_sz)
                                .line_height(title_sz * 1.1)
                                .font_medium()
                                .text_color(title_col)
                                .whitespace_nowrap()
                        )
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Managing Project Progress", "统筹项目排期与进度"))
                                .text_size(sub_sz)
                                .line_height(sub_sz * 1.15)
                                .text_color(sub_col)
                                .whitespace_nowrap()
                        )
                )
        )
        .child(render_tech_stack_row(ui, pm_tools, s, dark));

    // 6. UX Designer Card `(1335, 1235, 584 x 281)`
    let ux_tools: TechTool[3] = [TechTool.Slack, TechTool.Figma, TechTool.Framer];
    let ux_card = kui_ui::div(ui)
        .id_u64(node_ids[5])
        .cursor_pointer()
        .absolute()
        .left(1335.0 * s)
        .top((1235.0 + intro.ux_dy + node_dy(5, node_hovs, node_downs)) * s)
        .w(584.0 * s)
        .h(281.0 * s)
        .rounded(card_r)
        .bg(card_bg)
        .border_1()
        .border_color(card_bdr(5, st.selected_idx, node_hovs, node_downs, card_border, sky))
        .shadow_md()
        .opacity(node_op(5, intro.ux_alpha, any_focus, active_focus, node_hovs))
        .px_pad(41.5 * s)
        .py_pad(44.0 * s)
        .flex_col()
        .justify_between()
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(max(5.0, 20.0 * s))
                .child(render_avatar_badge(ui, 3, false, 1, 106.2 * s, dark, pulse_phase))
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(max(2.0, 8.0 * s))
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "UX Designer", "交互设计师"))
                                .text_size(title_sz)
                                .line_height(title_sz * 1.1)
                                .font_medium()
                                .text_color(title_col)
                                .whitespace_nowrap()
                        )
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Designing UX Elements", "设计交互组件与原型"))
                                .text_size(sub_sz)
                                .line_height(sub_sz * 1.15)
                                .text_color(sub_col)
                                .whitespace_nowrap()
                        )
                )
        )
        .child(render_tech_stack_row(ui, ux_tools, s, dark));

    // 7. Subtasks Stacked Cards (`(264.75, 816.85, 702 x 340)` + `(293.34, 973.67, 644.82 x 281)`)
    let sub_sc = s * intro.sub_scale;
    let sub_origin_dx = 615.0 * (s - sub_sc);
    let sub_origin_dy = 1025.0 * (s - sub_sc);
    let sub_border = card_bdr(3, st.selected_idx, node_hovs, node_downs, card_border, sky);
    let sub_tools: TechTool[4] = [TechTool.Slack, TechTool.Gmail, TechTool.Figma, TechTool.Framer];

    let subtasks_group = kui_ui::div(ui)
        .id_u64(node_ids[3])
        .cursor_pointer()
        .absolute()
        .left(sub_origin_dx + (264.75 + intro.sub_dx) * sub_sc)
        .top(sub_origin_dy + (816.85 + intro.sub_dy + node_dy(3, node_hovs, node_downs)) * sub_sc)
        .w(702.0 * sub_sc)
        .h(437.82 * sub_sc)
        .opacity(node_op(3, intro.sub_alpha, any_focus, active_focus, node_hovs))
        // Back card: Subtasks: List Below
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(0.0)
                .top(0.0)
                .w(702.0 * sub_sc)
                .h(340.0 * sub_sc)
                .rounded(max(8.0, 37.6 * sub_sc))
                .bg(card_bg)
                .border_1()
                .border_color(sub_border)
                .shadow_md()
                .px_pad(43.5 * sub_sc)
                .py_pad(44.0 * sub_sc)
                .flex_col()
                .gap(max(3.0, 12.0 * sub_sc))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Subtasks: List Below", "子任务：下方列表"))
                        .text_size(max(10.0, 37.6 * sub_sc))
                        .line_height(max(11.0, 37.6 * sub_sc * 1.1))
                        .font_medium()
                        .text_color(title_col)
                        .whitespace_nowrap()
                )
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(max(3.0, 10.0 * sub_sc))
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Assigned to", "指派给"))
                                .text_size(max(8.0, 26.3 * sub_sc))
                                .line_height(max(9.0, 26.3 * sub_sc * 1.15))
                                .text_color(sub_col)
                                .whitespace_nowrap()
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .items_center()
                                .gap(max(2.0, 6.0 * sub_sc))
                                .child(render_avatar_badge(ui, 0, false, 0, 50.3 * sub_sc, dark, pulse_phase))
                                .child(render_avatar_badge(ui, 1, true, 1, 50.3 * sub_sc, dark, pulse_phase + 0.33))
                                .child(render_avatar_badge(ui, 4, false, 2, 50.3 * sub_sc, dark, pulse_phase))
                        )
                )
        )
        // Front overlapping card: Subtask 1: Create Wireframe
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(28.59 * sub_sc)
                .top(156.82 * sub_sc)
                .w(644.82 * sub_sc)
                .h(281.0 * sub_sc)
                .rounded(max(8.0, 37.6 * sub_sc))
                .bg(card_bg)
                .border_1()
                .border_color(sub_border)
                .shadow_lg()
                .px_pad(42.0 * sub_sc)
                .py_pad(44.0 * sub_sc)
                .flex_col()
                .justify_between()
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(max(3.0, 12.0 * sub_sc))
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Subtask 1: Create Wireframe", "子任务 1：绘制线框图"))
                                .text_size(max(10.0, 37.6 * sub_sc))
                                .line_height(max(11.0, 37.6 * sub_sc * 1.1))
                                .font_medium()
                                .text_color(title_col)
                                .whitespace_nowrap()
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .items_center()
                                .gap(max(3.0, 10.0 * sub_sc))
                                .child(
                                    kui_ui::text_el(ui, kui::tr(ui, "Assigned to", "指派给"))
                                        .text_size(max(8.0, 26.3 * sub_sc))
                                        .line_height(max(9.0, 26.3 * sub_sc * 1.15))
                                        .text_color(sub_col)
                                        .whitespace_nowrap()
                                )
                                .child(render_avatar_badge(ui, 3, false, 1, 50.3 * sub_sc, dark, pulse_phase))
                        )
                )
                .child(render_tech_stack_row(ui, sub_tools, sub_sc, dark))
        );

    // 6. Layer 2 Canvas: Glowing white-centered anchor port rings above card borders
    var ports_dl = kui_ui::DrawList { .. };
    let core_col = if dark { kui_ui::rgb(0xf4fbff) } else { kui_ui::rgb(0xffffff) };
    for ci in 0..5 {
        let conn = pf_conns[ci];
        if !conn.has_anchor { continue; }
        let port_illum = if ci == 2 { max(conn_illums[2], conn_illums[4]) } else { conn_illums[ci] };
        let line_alpha = if any_focus { 0.42 + 0.58 * port_illum } else { 0.96 + 0.04 * port_illum };
        let dot_a = (if has_intro { kui_ui::clamp01((intro_t - conn.anchor_delay) / 0.20) } else { 1.0 }) * line_alpha;
        if dot_a <= 0.01 { continue; }
        let ni = conn.from_idx;
        let hov_dy = node_dy(ni, node_hovs, node_downs);
        let idy = if ni == 0 { intro.client_dy } else if ni == 1 { intro.task_dy } else if ni == 4 { intro.pm_dy } else { 0.0 };
        let px_x = conn.anchor_x * s;
        let px_y = (conn.anchor_y + hov_dy + idy) * s;

        let d_halo = max(12.0, min(15.0, (36.5 + 4.0 * port_illum) * s));
        let halo_a = ((if dark { 0.25 } else { 0.20 }) + 0.14 * port_illum) * dot_a;
        pb.reset();
        pb.add_circle(px_x, px_y, d_halo * 0.5, 20);
        pb.fill_into(ports_dl, sky.opacity(min(0.65, halo_a)));

        let d_ring = max(8.0, min(10.2, (23.5 + 2.0 * port_illum) * s));
        pb.reset();
        pb.add_circle(px_x, px_y, d_ring * 0.5, 20);
        pb.fill_into(ports_dl, sky.opacity(dot_a));

        let d_core = max(5.8, min(6.8, (17.5 + 1.2 * port_illum) * s));
        pb.reset();
        pb.add_circle(px_x, px_y, d_core * 0.5, 16);
        pb.fill_into(ports_dl, core_col.opacity(dot_a));
    }

    var stage_div = kui_ui::div(ui)
        .id_u64(stage_id)
        .relative()
        .w(stage_w_px)
        .h(stage_h_px)
        .flex_none()
        .overflow_hidden()
        .child(
            kui_ui::div(ui)
                .absolute()
                .inset_0()
                .child(kui_ui::canvas_el(ui, stage_w_px, stage_h_px, bg_dl.vertices))
        )
        .child(roles_pill)
        .child(client_card)
        .child(task_card)
        .child(notes_card)
        .child(pm_card)
        .child(ux_card)
        .child(subtasks_group)
        .child(
            kui_ui::div(ui)
                .absolute()
                .inset_0()
                .child(kui_ui::canvas_el(ui, stage_w_px, stage_h_px, ports_dl.vertices))
        );

    if intro.hand_alpha > 0.01 {
        let hand_sz = max(24.0, 168.0 * s);
        let hand_svg = if intro.hand_open { HAND_OPEN_SVG } else { HAND_GRAB_SVG };
        let hand_vb: f32 = if intro.hand_open { 32.0 } else { 167.0 };
        stage_div = stage_div.child(
            kui_ui::div(ui)
                .absolute()
                .left((759.0 + intro.hand_dx) * s)
                .top((762.73 + intro.hand_dy) * s)
                .size(hand_sz)
                .opacity(intro.hand_alpha)
                .child(kui_ui::svg_el(ui, hand_svg, hand_sz, hand_vb, kui_ui::rgb(0x000000)))
        );
    }

    if st.show_replay {
        let rep_bg = if dark { kui_ui::rgb(0x202023) } else { kui_ui::rgb(0xffffff) };
        let rep_border = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kui_ui::rgb(0xe8e8e8) };
        let rep_fg = if dark { kui_ui::rgb(0xd4d4d8) } else { kui_ui::rgb(0x52525b) };
        let rep_hov = ui.is_hovered(replay_id);
        let rep_fill = if rep_hov { kui::pro_mix_color(rep_bg, sky, 0.16) } else { rep_bg };
        let rep_bdr = if rep_hov { sky.opacity(0.65) } else { rep_border };
        let replay_btn = kui_ui::div(ui)
            .id_u64(replay_id)
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Replay workflow animation", "重播流程动画"))
            .cursor_pointer()
            .absolute()
            .right(12.0)
            .top(12.0)
            .h(26.0)
            .px_pad(10.0)
            .rounded_full()
            .bg(rep_fill)
            .border_1()
            .border_color(rep_bdr)
            .flex_row()
            .items_center()
            .gap(5.0)
            .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 12.0, rep_fg))
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Replay", "重播"))
                    .text_size(11.5)
                    .line_height(13.0)
                    .font_medium()
                    .text_color(rep_fg)
                    .whitespace_nowrap()
            );
        stage_div = stage_div.child(replay_btn);
    }

    let stage_bg = if dark { kui_ui::rgb(0x0c0c0e) } else { kui_ui::rgb(0xf8f8fa) };
    kui_ui::div(ui)
        .id_u64(st.id)
        .role(kgpui::Role.Image)
        .aria_label(kui::tr(
            ui,
            "A client task branching into subtasks, client notes, and assigned roles",
            "客户任务分支至子任务、客户备注与指派角色的产品流程图",
        ))
        .size_full()
        .bg(stage_bg)
        .flex_col()
        .items_center()
        .justify_center()
        .p(16.0)
        .child(stage_div)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    if !pf_init {
        pf_state = ProjectFlow {
            id: kui_ui::eid_hash("project-flow"),
            started_at: kui_ui::now_secs(),
            ..
        };
        pf_init = true;
    }
    render_project_flow(pf_state, ui)
}
