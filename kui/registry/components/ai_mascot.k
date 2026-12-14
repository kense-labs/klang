// AiMascot — Kense assistant mark with host-controlled organic cubic-Bezier poses,
// pointer-tracking eye gaze, blinking, orbiting companion dot, sparkle, and interactive showcase.
// Exact 1:1 pure-K source-to-source port of KUI registry/src/components/ai_mascot.rs
// and apps/story/src/extra_story/ai_mascot.rs.

namespace kui_ai_mascot;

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
import primitives.glyph;
import components.pro_chrome;

enum MascotStatus {
    Idle,
    Listening,
    Thinking,
    Writing,
    Done,
    Error,
}

/// Selects the role of the mascot's body and eye colors.
enum MascotTone {
    Accent,
    Ink,
    Soft,
}

/// Defines which mouse movements steer the idle or listening gaze.
enum MascotPointerFollow {
    None,
    Hover,
    Page,
}

struct Pose {
    scale: f32 = 1.0,
    x: f32 = 0.0,
    y: f32 = 0.0,
    dot_x: f32 = 0.80,
    dot_y: f32 = 0.24,
    dot_size: f32 = 0.07,
    line: f32 = 0.0,
    sparkle: f32 = 0.0,
    eye_x: f32 = 0.0,
    eye_y: f32 = 0.0,
    eye_open: f32 = 1.0,
    smile: f32 = 0.0,
    brows: f32 = 0.0,
}

fn lerp_f(a: f32, b: f32, t: f32) -> f32 {
    a + (b - a) * t
}

fn rem_euclid(v: f32, m: f32) -> f32 {
    if m <= 0.0 { return 0.0; }
    let q = floor(v / m);
    let r = v - q * m;
    if r < 0.0 { return r + m; }
    r
}

fn pose_mix(a: Pose, to: Pose, t: f32) -> Pose {
    Pose {
        scale: lerp_f(a.scale, to.scale, t),
        x: lerp_f(a.x, to.x, t),
        y: lerp_f(a.y, to.y, t),
        dot_x: lerp_f(a.dot_x, to.dot_x, t),
        dot_y: lerp_f(a.dot_y, to.dot_y, t),
        dot_size: lerp_f(a.dot_size, to.dot_size, t),
        line: lerp_f(a.line, to.line, t),
        sparkle: lerp_f(a.sparkle, to.sparkle, t),
        eye_x: lerp_f(a.eye_x, to.eye_x, t),
        eye_y: lerp_f(a.eye_y, to.eye_y, t),
        eye_open: lerp_f(a.eye_open, to.eye_open, t),
        smile: lerp_f(a.smile, to.smile, t),
        brows: lerp_f(a.brows, to.brows, t),
    }
}

fn target_pose(status: MascotStatus, time_s: f32, age: f32, reduced: bool) -> Pose {
    let wave: f32 = if reduced { 0.0 } else { sin(time_s * 1.6) };
    var pose = Pose {
        scale: 1.0,
        x: 0.0,
        y: 0.0,
        dot_x: 0.80,
        dot_y: 0.24,
        dot_size: 0.07,
        line: 0.0,
        sparkle: 0.0,
        eye_x: 0.0,
        eye_y: 0.0,
        eye_open: 1.0,
        smile: 0.0,
        brows: 0.0,
    };
    match status {
        Idle => {
            pose.scale = 1.0 + wave * 0.025;
            pose.y = wave * 0.015;
            pose.dot_y += wave * 0.02;
            pose.eye_x = wave * 0.037;
            if !reduced {
                let cycle = rem_euclid(time_s, 12.4);
                let blinks: f32[4] = [2.8, 6.7, 11.4, 11.62];
                for i in 0..4 {
                    let blink = kui_ui::clamp01(1.0 - abs(cycle - blinks[i]) / 0.08);
                    pose.eye_open *= 1.0 - blink * 0.94;
                }
            }
        },
        Listening => {
            pose.scale = 1.04 + wave * 0.012;
            pose.y = 0.025;
            pose.dot_size = 0.07 + max(0.0, wave) * 0.025;
            pose.eye_open = 1.15;
        },
        Thinking => {
            let angle: f32 = if reduced { -(PI as f32) * 0.5 } else { time_s * 1.5 };
            pose.x = wave * 0.015;
            pose.dot_x = 0.5 + cos(angle) * 0.38;
            pose.dot_y = 0.42 + sin(angle) * 0.34;
            pose.eye_x = cos(angle) * 0.048;
            pose.eye_y = -0.065;
        },
        Writing => {
            let cycle: f32 = if reduced { 0.5 } else { rem_euclid(time_s * 0.7, 1.0) };
            pose.y = 0.025 + wave * 0.012;
            pose.dot_x = 0.22 + cycle * 0.56;
            pose.dot_y = 0.84;
            let envelope = max(0.0, sin(cycle * PI));
            pose.dot_size *= envelope;
            pose.line = if reduced { 0.5 } else { envelope };
            pose.eye_x = (cycle - 0.5) * envelope * 0.13;
            pose.eye_y = 0.058;
            pose.eye_open = 0.76;
        },
        Done => {
            pose.scale = 1.03;
            pose.dot_x = 0.82;
            pose.dot_y = 0.20;
            pose.dot_size = 0.0;
            pose.sparkle = 1.0;
            pose.eye_open = 0.0;
            pose.smile = 1.0;
        },
        Error => {
            var decay: f32 = 0.0;
            if !reduced {
                let d = kui_ui::clamp01(1.0 - age / 0.7);
                decay = d * d;
            }
            pose.x = sin(age * 27.0) * 0.06 * decay;
            pose.dot_x = 0.82;
            pose.dot_y = 0.22;
            pose.eye_open = 0.8;
            pose.brows = 1.0;
        },
    }
    pose
}

struct AiMascot {
    id_str: u8[..48] = [],
    name: u8[..48] = [],
    status: MascotStatus = MascotStatus.Idle,
    size: f32 = 96.0,
    has_color: bool = false,
    color: kgpui::Hsla = kgpui::Hsla { .. },
    has_eye_color: bool = false,
    eye_color: kgpui::Hsla = kgpui::Hsla { .. },
    tone: MascotTone = MascotTone.Accent,
    companion: bool = true,
    visible: bool = true,
    in_view: bool = true,
    paused: bool = false,
    elapsed: f32 = 0.0,
    phase_start: f32 = 0.0,
    blend: f32 = 1.0,
    from: Pose = Pose {},
    current: Pose = Pose {},
    has_last_frame: bool = false,
    last_frame_secs: f64 = 0.0,
    follow_pointer: MascotPointerFollow = MascotPointerFollow.Hover,
}

fn set_str48(dst: u8[..48]&, s: const u8[:]) {
    dst.resize(0);
    let n = min(s.len, 48);
    for i in 0..n { dst.push(s[i]); }
}

fn mascot_new(id: const u8[:], name: const u8[:], size_px: f32, follow: MascotPointerFollow) -> AiMascot {
    let pose = target_pose(MascotStatus.Idle, 0.0, 0.0, true);
    var m = AiMascot {
        status: MascotStatus.Idle,
        size: kui_ui::clampf(size_px, 24.0, 160.0),
        tone: MascotTone.Accent,
        companion: true,
        visible: true,
        in_view: true,
        paused: false,
        elapsed: 0.0,
        phase_start: 0.0,
        blend: 1.0,
        from: pose,
        current: pose,
        has_last_frame: false,
        last_frame_secs: 0.0,
        follow_pointer: follow,
        ..
    };
    set_str48(m.id_str, id);
    set_str48(m.name, name);
    m
}

fn mascot_set_status(m: AiMascot&, status: MascotStatus) {
    if m.status != status {
        m.from = m.current;
        m.status = status;
        m.phase_start = m.elapsed;
        m.blend = 0.0;
    }
}

fn status_aria_label(ui: const kui_ui::Ui&, status: MascotStatus) -> const u8[:] {
    match status {
        Idle => kui::tr(ui, "idle", "空闲"),
        Listening => kui::tr(ui, "listening", "聆听中"),
        Thinking => kui::tr(ui, "thinking", "思考中"),
        Writing => kui::tr(ui, "writing", "生成中"),
        Done => kui::tr(ui, "done", "已完成"),
        Error => kui::tr(ui, "error", "出错"),
    }
}

fn add_body_curve(pb: kui_ui::PathBuilder&, ox: f32, oy: f32, width: f32, height: f32) {
    // Exact organic silhouette from upstream ai_mascot.rs `paint_body`.
    // Note: GPUI cubic_bezier_to(to, c1, c2) maps to KUI cubic_to(c1, c2, to).
    pb.move_to(kui_ui::point(ox + 0.51 * width, oy));
    pb.cubic_to(
        kui_ui::point(ox + 0.82 * width, oy),
        kui_ui::point(ox + 1.0 * width, oy + 0.23 * height),
        kui_ui::point(ox + 1.0 * width, oy + 0.57 * height),
    );
    pb.cubic_to(
        kui_ui::point(ox + 1.0 * width, oy + 0.86 * height),
        kui_ui::point(ox + 0.8 * width, oy + 1.0 * height),
        kui_ui::point(ox + 0.51 * width, oy + 1.0 * height),
    );
    pb.cubic_to(
        kui_ui::point(ox + 0.19 * width, oy + 1.0 * height),
        kui_ui::point(ox + 0.0 * width, oy + 0.83 * height),
        kui_ui::point(ox + 0.0 * width, oy + 0.57 * height),
    );
    pb.cubic_to(
        kui_ui::point(ox + 0.0 * width, oy + 0.24 * height),
        kui_ui::point(ox + 0.19 * width, oy),
        kui_ui::point(ox + 0.51 * width, oy),
    );
    pb.close();
}

fn render_mascot(m: AiMascot&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let reduced = kui::disabled_motion();
    let can_move = m.visible && m.in_view && !m.paused && !reduced;
    let now = kui_ui::now_secs();
    if can_move {
        if m.has_last_frame {
            var dt = (now - m.last_frame_secs) as f32;
            if dt < 0.0 { dt = 0.0; }
            if dt > 0.1 { dt = 0.1; }
            m.elapsed += dt;
            m.blend = min(1.0, m.blend + dt / 0.42);
        }
        m.last_frame_secs = now;
        m.has_last_frame = true;
    } else {
        m.has_last_frame = false;
        if reduced {
            m.blend = 1.0;
        }
    }

    let age = max(0.0, m.elapsed - m.phase_start);
    let tgt = target_pose(m.status, m.elapsed, age, reduced);
    let t = kui_ui::clamp01(m.blend);
    let ease = t * t * (3.0 - 2.0 * t);
    m.current = pose_mix(m.from, tgt, ease);

    let loop_active = m.status == MascotStatus.Idle
        || m.status == MascotStatus.Listening
        || m.status == MascotStatus.Thinking
        || m.status == MascotStatus.Writing;
    if can_move && (loop_active || m.blend < 1.0 || (m.status == MascotStatus.Error && age < 0.7)) {
        ui.request_animation_frame();
    }

    var pose = m.current;
    let side = m.size;
    let compact = side < 56.0;
    let eid = kui_ui::eid_hash(m.id_str);
    let b = ui.bounds_of(eid);

    // Pointer-tracking gaze for Idle and Listening poses.
    if can_move && (m.status == MascotStatus.Idle || m.status == MascotStatus.Listening) && b.size.width > 1.0 {
        let rel_x = ui.mouse_pos.x - b.origin.x;
        let rel_y = ui.mouse_pos.y - b.origin.y;
        let over = rel_x >= 0.0 && rel_x <= b.size.width && rel_y >= 0.0 && rel_y <= b.size.height;
        let should_track = match m.follow_pointer {
            None => false,
            Hover => over,
            Page => ui.mouse_pos.x > -500.0,
        };
        if should_track {
            pose.eye_x += kui_ui::clampf(rel_x / side - 0.5, -0.5, 0.5) * 0.13;
            pose.eye_y += kui_ui::clampf(rel_y / side - 0.5, -0.5, 0.5) * 0.12;
        }
    }

    var base_col = p.ink;
    var base_eyes = p.panel;
    match m.tone {
        Accent => {
            let tint: f32 = if p.panel.l > 0.5 { 0.13 } else { 0.23 };
            base_col = p.bright.blend(p.panel.opacity(tint));
            base_eyes = p.inverse;
        },
        Ink => {
            base_col = p.ink;
            base_eyes = p.panel;
        },
        Soft => {
            base_col = p.tray;
            base_eyes = p.ink;
        },
    }
    let color = if m.has_color { m.color } else { base_col };
    let eyes = if m.has_eye_color {
        m.eye_color
    } else if m.has_color {
        m.color.blend(kgpui::black().opacity(0.78))
    } else {
        base_eyes
    };
    let has_outline = m.tone == MascotTone.Soft && !m.has_color;

    let body_w = side * (if compact { 0.78 } else { 0.64 }) * pose.scale;
    let body_h = body_w * 0.945;
    let body_x = side * (0.5 + pose.x) - body_w * 0.5;
    let body_y = side * (0.49 + pose.y) - body_h * 0.5;

    let min_dot: f32 = if compact && pose.dot_size > 0.0 { 3.0 } else { 0.0 };
    let dot_size = max(side * pose.dot_size, min_dot);
    let dot_x = side * pose.dot_x - dot_size * 0.5;
    let dot_y = side * pose.dot_y - dot_size * 0.5;
    let back = m.status == MascotStatus.Thinking && !reduced && cos(m.elapsed * 1.5) < 0.0;

    let dot_col = if m.status == MascotStatus.Thinking
        && !reduced
        && dot_y < body_y + body_h * 0.48
        && dot_x > body_x
        && dot_x < body_x + body_w {
        eyes
    } else {
        color
    };

    // Compose exact vector canvas (shadow, organic body, eyes, happy squints, error brows, sparkle).
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    // Ground shadow oval (non-compact)
    if !compact {
        pb.reset();
        pb.add_rounded_rect(side * 0.24, side * 0.84, side * 0.52, side * 0.035, side * 0.0175, side * 0.0175);
        pb.fill_into(dl, p.ink.opacity(0.08));
    }

    // Companion dot behind body (Thinking back half of orbit)
    if m.companion && back && dot_size > 0.01 {
        pb.reset();
        pb.add_circle(dot_x + dot_size * 0.5, dot_y + dot_size * 0.5, dot_size * 0.5, 18);
        pb.fill_into(dl, dot_col);
    }

    // Subtle offset depth shadow behind body
    let shade = color.blend(kgpui::black().opacity(0.16));
    pb.reset();
    add_body_curve(pb, body_x + body_w * 0.03, body_y + body_h * 0.035, body_w, body_h);
    pb.fill_into(dl, shade);

    // Main organic mascot body
    pb.reset();
    add_body_curve(pb, body_x, body_y, body_w, body_h);
    pb.fill_into(dl, color);
    if has_outline {
        pb.stroke_into(dl, 1.0, p.line, true);
    }

    // Eyes, Done smile squints, Error angled brows
    let eye_w = body_w * (if compact { 0.13 } else { 0.105 });
    let eye_h = body_h * 0.24 * max(pose.eye_open, 0.055);
    let eye_xs: f32[2] = [0.35, 0.70];
    for i in 0..2 {
        let ex_norm = eye_xs[i] + pose.eye_x;
        let ey_norm = 0.53 + pose.eye_y;
        let ex = body_x + ex_norm * body_w;
        let ey = body_y + ey_norm * body_h;
        let open_alpha = kui_ui::clamp01(1.0 - pose.smile);
        if open_alpha > 0.01 {
            pb.reset();
            pb.add_rounded_rect(
                ex - eye_w * 0.5,
                ey - eye_h * 0.5,
                eye_w,
                eye_h,
                eye_w * 0.5,
                eye_w * 0.5,
            );
            pb.fill_into(dl, eyes.opacity(open_alpha));
        }
        if pose.smile > 0.001 {
            pb.reset();
            pb.move_to(kui_ui::point(body_x + (ex_norm - 0.082) * body_w, body_y + (ey_norm + 0.015) * body_h));
            pb.cubic_to(
                kui_ui::point(body_x + (ex_norm - 0.042) * body_w, body_y + (ey_norm - 0.085) * body_h),
                kui_ui::point(body_x + (ex_norm + 0.042) * body_w, body_y + (ey_norm - 0.085) * body_h),
                kui_ui::point(body_x + (ex_norm + 0.082) * body_w, body_y + (ey_norm + 0.015) * body_h),
            );
            pb.stroke_into(dl, max(1.4, eye_w * 0.62), eyes.opacity(pose.smile), true);
        }
        if pose.brows > 0.001 {
            let slope: f32 = if i == 0 { -0.055 } else { 0.055 };
            pb.reset();
            pb.move_to(kui_ui::point(body_x + (ex_norm - 0.075) * body_w, body_y + (ey_norm - 0.17 - slope) * body_h));
            pb.line_to(kui_ui::point(body_x + (ex_norm + 0.075) * body_w, body_y + (ey_norm - 0.17 + slope) * body_h));
            pb.stroke_into(dl, max(1.2, eye_w * 0.38), eyes.opacity(pose.brows), true);
        }
    }

    // Companion dot in front of body
    if m.companion && !back && dot_size > 0.01 {
        pb.reset();
        pb.add_circle(dot_x + dot_size * 0.5, dot_y + dot_size * 0.5, dot_size * 0.5, 18);
        pb.fill_into(dl, dot_col);
    }

    // Writing progress line beneath mascot
    if pose.line > 0.01 && !compact {
        pb.reset();
        pb.add_rounded_rect(side * 0.22, side * 0.86, side * 0.56 * pose.line, 2.0, 1.0, 1.0);
        pb.fill_into(dl, color.opacity(0.65));
    }

    // 4-point star sparkle for Done pose
    if m.companion && pose.sparkle > 0.001 {
        let radius = side * 0.077 * pose.sparkle;
        let sx = side * pose.dot_x;
        let sy = side * pose.dot_y;
        pb.reset();
        pb.move_to(kui_ui::point(sx, sy - radius));
        pb.line_to(kui_ui::point(sx + 0.26 * radius, sy - 0.26 * radius));
        pb.line_to(kui_ui::point(sx + 1.0 * radius, sy));
        pb.line_to(kui_ui::point(sx + 0.26 * radius, sy + 0.26 * radius));
        pb.line_to(kui_ui::point(sx, sy + 1.0 * radius));
        pb.line_to(kui_ui::point(sx - 0.26 * radius, sy + 0.26 * radius));
        pb.line_to(kui_ui::point(sx - 1.0 * radius, sy));
        pb.line_to(kui_ui::point(sx - 0.26 * radius, sy - 0.26 * radius));
        pb.close();
        pb.fill_into(dl, color.opacity(pose.sparkle));
    }

    let lbl = status_aria_label(ui, m.status);
    let aria = str(m.name, ", ", lbl);

    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Image)
        .aria_label(aria)
        .relative()
        .size(side)
        .flex_none()
        .child(kui_ui::canvas_el(ui, side, side, dl.vertices))
}

// --- Upstream Story Showcase (`apps/story/src/extra_story/ai_mascot.rs`) ---

struct MascotShowcase {
    initialized: bool = false,
    mascot: AiMascot = AiMascot { .. },
    compact: AiMascot = AiMascot { .. },
    selected: i64 = 0,
    playing: bool = true,
    stage_started_at: f64 = 0.0,
}

fn state_status(idx: i64) -> MascotStatus {
    if idx == 1 { return MascotStatus.Listening; }
    if idx == 2 { return MascotStatus.Thinking; }
    if idx == 3 { return MascotStatus.Writing; }
    if idx == 4 { return MascotStatus.Done; }
    if idx == 5 { return MascotStatus.Error; }
    MascotStatus.Idle
}

fn state_label(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "Idle", "空闲"); }
    if idx == 1 { return kui::tr(ui, "Listening", "聆听"); }
    if idx == 2 { return kui::tr(ui, "Thinking", "思考"); }
    if idx == 3 { return kui::tr(ui, "Writing", "生成"); }
    if idx == 4 { return kui::tr(ui, "Done", "完成"); }
    kui::tr(ui, "Error", "出错")
}

fn state_caption(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "Kense is ready when you are", "Kense 已就绪"); }
    if idx == 1 { return kui::tr(ui, "Listening", "正在聆听"); }
    if idx == 2 { return kui::tr(ui, "Thinking", "正在思考"); }
    if idx == 3 { return kui::tr(ui, "Writing a reply", "正在生成回复"); }
    if idx == 4 { return kui::tr(ui, "Reply ready, 214 words", "回复已就绪 · 214 字"); }
    kui::tr(ui, "Could not finish the reply", "未能完成回复")
}

fn state_duration_secs(idx: i64) -> f64 {
    if idx == 0 { return 2.0; }
    if idx == 1 { return 1.8; }
    if idx == 2 { return 2.3; }
    if idx == 3 { return 2.2; }
    if idx == 4 { return 1.5; }
    1.4
}

fn showcase_select(sc: MascotShowcase&, idx: i64, now: f64) {
    sc.selected = idx;
    sc.stage_started_at = now;
    let status = state_status(idx);
    mascot_set_status(sc.mascot, status);
    mascot_set_status(sc.compact, status);
}

var g_demo: MascotShowcase = MascotShowcase { .. };

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let radius = kui::surface_radius();
    let reduced = kui::disabled_motion();
    let now = kui_ui::now_secs();

    if !g_demo.initialized {
        g_demo.initialized = true;
        g_demo.mascot = mascot_new("ai-mascot-hero", "Kense", 148.0, MascotPointerFollow.Hover);
        g_demo.compact = mascot_new("ai-mascot-compact", "Kense", 24.0, MascotPointerFollow.None);
        g_demo.selected = 0;
        g_demo.playing = !reduced;
        g_demo.stage_started_at = now;
    }

    // Handle state button clicks & Play/Pause button click
    let base = kui_ui::eid_hash("story-ai-mascot");
    for i in 0..6 {
        let btn_id = kui_ui::eid_index(base, 10 + i);
        if ui.was_clicked(btn_id) {
            g_demo.playing = false;
            showcase_select(g_demo, i, now);
        }
    }
    let play_id = kui_ui::eid_hash("mascot-play");
    if ui.was_clicked(play_id) {
        g_demo.playing = !g_demo.playing;
        g_demo.stage_started_at = now;
    }

    // Auto-cycle through all 6 poses when playing
    if g_demo.playing && !reduced {
        if now - g_demo.stage_started_at >= state_duration_secs(g_demo.selected) {
            showcase_select(g_demo, (g_demo.selected + 1) % 6, now);
        }
        ui.request_animation_frame();
    }

    var states = kui_ui::div(ui)
        .id("mascot-states")
        .flex_1()
        .min_w(0.0)
        .flex_row()
        .flex_wrap()
        .gap(2.0)
        .p(3.0)
        .rounded(radius)
        .bg(p.stage);

    for i in 0..6 {
        let lbl = state_label(ui, i);
        let active = g_demo.selected == i;
        let btn_id = kui_ui::eid_index(base, 10 + i);
        states = states.child(
            kui_ui::div(ui)
                .id_u64(btn_id)
                .role(kgpui::Role.Button)
                .aria_label(lbl)
                .tab_index(0)
                .selected(active)
                .h(36.0)
                .px_pad(8.0)
                .rounded(radius)
                .bg(if active { p.panel } else { kgpui::transparent_black() })
                .hover_bg(if active { p.panel } else { p.hover })
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, lbl).text_size(13.0).font_medium().text_color(if active { p.ink } else { p.secondary }).whitespace_nowrap())
        );
    }

    let is_playing = g_demo.playing && !reduced;
    let play_label = if is_playing { kui::tr(ui, "Pause", "暂停") } else { kui::tr(ui, "Play", "播放") };
    let play_icon = if is_playing { kui::Glyph.Pause } else { kui::Glyph.Play };

    var footer = kui_ui::div(ui)
        .w_full()
        .border_t_1()
        .border_color(p.line)
        .pt(8.0)
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(states);

    if !reduced {
        footer = footer.child(
            kui_ui::div(ui)
                .id_u64(play_id)
                .role(kgpui::Role.Button)
                .aria_label(play_label)
                .tab_index(0)
                .flex_none()
                .h(36.0)
                .px_pad(10.0)
                .rounded(radius)
                .bg(kgpui::transparent_black())
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .justify_center()
                .gap(6.0)
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui::glyph_icon(ui, play_icon, 14.0, p.ink))
                .child(kui_ui::text_el(ui, play_label).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
        );
    }

    let hero_el = render_mascot(g_demo.mascot, ui);
    let compact_el = render_mascot(g_demo.compact, ui);
    let caption = state_caption(ui, g_demo.selected);

    kui_ui::div(ui)
        .w_full()
        .p(16.0)
        .flex_col()
        .justify_center()
        .items_center()
        .child(
            kui_ui::div(ui)
                .w_full()
                .max_w(490.0)
                .rounded(radius)
                .border_1()
                .border_color(p.line)
                .bg(p.panel)
                .p(8.0)
                .flex_col()
                .gap(4.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .h(208.0)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(hero_el)
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .h(48.0)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .gap(8.0)
                        .child(compact_el)
                        .child(kui_ui::text_el(ui, caption).text_size(14.0).text_color(p.secondary).whitespace_nowrap())
                )
                .child(footer)
        )
}
