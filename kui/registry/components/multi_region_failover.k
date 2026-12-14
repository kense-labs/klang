// MultiRegionFailover — Isometric 3D region failover topology diagram, live health checks & 6-stage simulator.
// Direct pure-K port of upstream KUI `registry/src/components/multi_region_failover.rs`
// and `apps/story/src/extra_story/charts.rs` ("multi-region-failover").

namespace kui_multi_region_failover;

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
import primitives.ops_surface;
import components.pro_chrome;

enum RegionHealth {
    Healthy,
    Degraded,
    Unhealthy,
    Recovering,
}

enum FailoverPhase {
    Balanced,
    Degraded,
    Shifting,
    Secondary,
    Recovering,
    Rebalancing,
}

struct FailoverSnapshot {
    phase: FailoverPhase,
    primary_health: RegionHealth,
    secondary_health: RegionHealth,
    primary_share: f32,
    requests_per_second: f32,
    failed_checks: i64,
    passed_checks: i64,
}

struct FailoverRequest {
    id: i64,
    phase: FailoverPhase,
}

struct MultiRegionFailover {
    id_str: const u8[:],
    phase_idx: i64 = 0,
    pending_phase: i64 = -1,
    pending_start: f64 = -1.0,
    failed_phase: i64 = -1,
    failed_once: bool = false,
    motion: bool = true,
    weight: kui_ui::Slide,
}

fn int_to_str(v: i64) -> u8[..24] {
    var b: u8[..24] = [];
    format(b, v);
    b
}

fn eid_ci(p: u64, name: const u8[:], i: i64) -> u64 {
    kui_ui::eid_index(kui_ui::eid_child(p, name), i)
}

fn new(id_str: const u8[:]) -> MultiRegionFailover {
    MultiRegionFailover {
        id_str: id_str,
        phase_idx: 0,
        pending_phase: -1,
        pending_start: -1.0,
        failed_phase: -1,
        failed_once: false,
        motion: true,
        weight: kui_ui::slide_new(0.5),
    }
}

fn phase_from_i64(i: i64) -> FailoverPhase {
    match i {
        1 => FailoverPhase.Degraded,
        2 => FailoverPhase.Shifting,
        3 => FailoverPhase.Secondary,
        4 => FailoverPhase.Recovering,
        5 => FailoverPhase.Rebalancing,
        _ => FailoverPhase.Balanced,
    }
}

fn snapshot_for(phase_idx: i64) -> FailoverSnapshot {
    match phase_idx {
        1 => FailoverSnapshot {
            phase: FailoverPhase.Degraded,
            primary_health: RegionHealth.Degraded,
            secondary_health: RegionHealth.Healthy,
            primary_share: 0.50,
            requests_per_second: 12000.0,
            failed_checks: 1,
            passed_checks: 0,
        },
        2 => FailoverSnapshot {
            phase: FailoverPhase.Shifting,
            primary_health: RegionHealth.Unhealthy,
            secondary_health: RegionHealth.Healthy,
            primary_share: 0.15,
            requests_per_second: 12000.0,
            failed_checks: 3,
            passed_checks: 0,
        },
        3 => FailoverSnapshot {
            phase: FailoverPhase.Secondary,
            primary_health: RegionHealth.Unhealthy,
            secondary_health: RegionHealth.Healthy,
            primary_share: 0.0,
            requests_per_second: 12000.0,
            failed_checks: 3,
            passed_checks: 0,
        },
        4 => FailoverSnapshot {
            phase: FailoverPhase.Recovering,
            primary_health: RegionHealth.Recovering,
            secondary_health: RegionHealth.Healthy,
            primary_share: 0.0,
            requests_per_second: 12000.0,
            failed_checks: 0,
            passed_checks: 2,
        },
        5 => FailoverSnapshot {
            phase: FailoverPhase.Rebalancing,
            primary_health: RegionHealth.Recovering,
            secondary_health: RegionHealth.Healthy,
            primary_share: 0.38,
            requests_per_second: 12000.0,
            failed_checks: 0,
            passed_checks: 3,
        },
        _ => FailoverSnapshot {
            phase: FailoverPhase.Balanced,
            primary_health: RegionHealth.Healthy,
            secondary_health: RegionHealth.Healthy,
            primary_share: 0.50,
            requests_per_second: 12000.0,
            failed_checks: 0,
            passed_checks: 0,
        },
    }
}

fn health_label(ui: kui_ui::Ui&, h: RegionHealth) -> const u8[:] {
    match h {
        Healthy => kui::tr(ui, "Healthy", "正常"),
        Degraded => kui::tr(ui, "Degraded", "性能下降"),
        Unhealthy => kui::tr(ui, "Unavailable", "不可用"),
        Recovering => kui::tr(ui, "Recovering", "恢复中"),
    }
}

fn phase_label(ui: kui_ui::Ui&, i: i64) -> const u8[:] {
    match i {
        0 => kui::tr(ui, "Balanced", "均衡"),
        1 => kui::tr(ui, "Degraded", "降级"),
        2 => kui::tr(ui, "Fail over", "故障切换"),
        3 => kui::tr(ui, "One region", "单区域"),
        4 => kui::tr(ui, "Recover", "恢复"),
        _ => kui::tr(ui, "Rebalance", "重新均衡"),
    }
}

fn draw_iso_cube(dl: kui_ui::DrawList&, cx: f32, cy: f32, width: f32, tint: kgpui::Hsla, p: kui::Paint) {
    let nx = cx;                let ny = cy - 0.25 * width;
    let wx = cx - 0.5 * width;  let wy = cy;
    let sx = cx;                let sy = cy + 0.25 * width;
    let ex = cx + 0.5 * width;  let ey = cy;
    let bwx = cx - 0.5 * width; let bwy = cy + 0.24 * width;
    let bsx = cx;               let bsy = cy + 0.49 * width;
    let bex = cx + 0.5 * width; let bey = cy + 0.24 * width;
    let stroke_c = kui_ui::mix_color(p.line, tint, 0.36);

    // Left face
    var f1 = kui_ui::PathBuilder { .. };
    f1.move_to(kgpui::Point { x: wx, y: wy });
    f1.line_to(kgpui::Point { x: sx, y: sy });
    f1.line_to(kgpui::Point { x: bsx, y: bsy });
    f1.line_to(kgpui::Point { x: bwx, y: bwy });
    f1.close();
    f1.fill_into(dl, kui_ui::mix_color(p.tray, tint, 0.16));
    f1.stroke_into(dl, 1.0, stroke_c, true);

    // Right face
    var f2 = kui_ui::PathBuilder { .. };
    f2.move_to(kgpui::Point { x: sx, y: sy });
    f2.line_to(kgpui::Point { x: ex, y: ey });
    f2.line_to(kgpui::Point { x: bex, y: bey });
    f2.line_to(kgpui::Point { x: bsx, y: bsy });
    f2.close();
    f2.fill_into(dl, kui_ui::mix_color(p.panel, tint, 0.23));
    f2.stroke_into(dl, 1.0, stroke_c, true);

    // Top face
    var f3 = kui_ui::PathBuilder { .. };
    f3.move_to(kgpui::Point { x: nx, y: ny });
    f3.line_to(kgpui::Point { x: ex, y: ey });
    f3.line_to(kgpui::Point { x: sx, y: sy });
    f3.line_to(kgpui::Point { x: wx, y: wy });
    f3.close();
    f3.fill_into(dl, kui_ui::mix_color(p.panel, tint, 0.08));
    f3.stroke_into(dl, 1.0, stroke_c, true);

    // Center beacon dot
    var dot = kui_ui::PathBuilder { .. };
    dot.add_circle(cx, cy, 3.6, 14);
    dot.fill_into(dl, tint);
}

fn draw_curve_edge(
    dl: kui_ui::DrawList&,
    ax: f32, ay: f32,
    bx: f32, by: f32,
    color: kgpui::Hsla,
    line_c: kgpui::Hsla,
    moving: bool,
    age: f32,
) {
    var pb = kui_ui::PathBuilder { .. };
    for i in 0..37 {
        let t = i / 36.0;
        let f = t * t * (3.0 - 2.0 * t);
        let qx = ax + (bx - ax) * t;
        let qy = ay + (by - ay) * f;
        if i == 0 {
            pb.move_to(kgpui::Point { x: qx, y: qy });
        } else {
            pb.line_to(kgpui::Point { x: qx, y: qy });
        }
    }
    pb.stroke_into(dl, 1.5, kui_ui::mix_color(line_c, color, 0.45), true);

    if moving {
        for i in 0..5 {
            let raw = age * 0.24 + i / 5.0;
            let t = raw - floor(raw);
            let f = t * t * (3.0 - 2.0 * t);
            let qx = ax + (bx - ax) * t;
            let qy = ay + (by - ay) * f;
            var dot = kui_ui::PathBuilder { .. };
            dot.add_circle(qx, qy, 2.7, 12);
            dot.fill_into(dl, color);
        }
    }
}

fn diagram_canvas(
    ui: kui_ui::Ui&,
    w: f32,
    h: f32,
    weight: f32,
    h0: RegionHealth,
    h1: RegionHealth,
    moving: bool,
    age: f32,
    p: kui::Paint,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    let ux = 0.10 * w; let uy = 0.46 * h;
    let bx = 0.38 * w; let by = 0.46 * h;
    let ax = 0.78 * w; let ay = 0.24 * h;
    let zx = 0.78 * w; let zy = 0.70 * h;

    draw_curve_edge(dl, ux, uy, bx, by, p.bright, p.line, moving, age);
    draw_curve_edge(dl, bx, by, ax, ay, if weight > 0.01 { p.bright } else { p.line }, p.line, moving && weight > 0.01, age);
    draw_curve_edge(dl, bx, by, zx, zy, if weight < 0.99 { p.bright } else { p.line }, p.line, moving && weight < 0.99, age);

    let c0 = match h0 {
        Unhealthy => p.danger,
        Degraded => p.faint,
        Recovering => p.faint,
        Healthy => p.success,
    };
    let c1 = match h1 {
        Unhealthy => p.danger,
        Degraded => p.faint,
        Recovering => p.faint,
        Healthy => p.success,
    };

    draw_iso_cube(dl, ux, uy, 84.0, p.bright, p);
    draw_iso_cube(dl, bx, by, 88.0, p.bright, p);
    draw_iso_cube(dl, ax, ay, 108.0, c0, p);
    draw_iso_cube(dl, zx, zy, 108.0, c1, p);

    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn render(f: MultiRegionFailover&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let rad = kui::theme_global().tokens.radius.md;
    let sid = kui_ui::eid_hash(f.id_str);
    let now = kui_ui::now_secs();

    // Advance pending confirmation (0.45s simulated host confirmation)
    if f.pending_phase >= 0 && f.pending_start >= 0.0 {
        if now - f.pending_start >= 0.45 {
            let target = f.pending_phase;
            f.pending_phase = -1;
            f.pending_start = -1.0;
            if target == 2 && !f.failed_once {
                f.failed_once = true;
                f.failed_phase = target;
            } else {
                f.phase_idx = target;
                f.failed_phase = -1;
            }
        }
    }

    // Handle clicks on 6 phase steps, Retry, and Motion toggle
    let busy = f.pending_phase >= 0;
    for i in 0..6 {
        let step_id = eid_ci(sid, "failover-step", i);
        if ui.was_clicked(step_id) && !busy && (f.phase_idx != i || f.failed_phase >= 0) {
            f.pending_phase = i;
            f.pending_start = now;
            f.failed_phase = -1;
        }
    }
    let retry_id = kui_ui::eid_child(sid, "failover-retry");
    if ui.was_clicked(retry_id) && f.failed_phase >= 0 {
        f.pending_phase = f.failed_phase;
        f.pending_start = now;
        f.failed_phase = -1;
    }
    let motion_id = kui_ui::eid_child(sid, "failover-motion");
    if ui.was_clicked(motion_id) {
        f.motion = !f.motion;
    }

    let snap = snapshot_for(f.phase_idx);
    f.weight.duration(snap.primary_share, 0.55, false);
    let w_raw, _, _ = f.weight.sample(now);
    let weight = kui_ui::clamp01(w_raw);
    let age = (now - floor(now / 100.0) * 100.0) as f32;

    let primary_name = kui::tr(ui, "East region", "东部区域");
    let secondary_name = kui::tr(ui, "West region", "西部区域");
    let h0_str = health_label(ui, snap.primary_health);
    let h1_str = health_label(ui, snap.secondary_health);

    let cw: f32 = 640.0;
    let ch: f32 = 300.0;

    let diagram = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(sid, "failover-diagram"))
        .role(kgpui::Role.Image)
        .relative()
        .w(cw)
        .h(ch)
        .child(diagram_canvas(ui, cw, ch, weight, snap.primary_health, snap.secondary_health, f.motion, age, p))
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(12.0)
                .w(104.0)
                .top(186.0)
                .text_center()
                .text_size(12.0)
                .text_color(p.secondary)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Users", "用户")))
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(182.0)
                .w(124.0)
                .top(186.0)
                .text_center()
                .text_size(12.0)
                .text_color(p.secondary)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Balancer", "负载均衡")))
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(426.0)
                .w(148.0)
                .top(122.0)
                .flex_col()
                .items_center()
                .text_size(12.0)
                .child(kui_ui::div(ui).font_medium().text_color(p.ink).child(kui_ui::text_el(ui, primary_name)))
                .child(kui_ui::div(ui).text_color(p.secondary).child(kui_ui::text_el(ui, h0_str)))
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(426.0)
                .w(148.0)
                .top(260.0)
                .flex_col()
                .items_center()
                .text_size(12.0)
                .child(kui_ui::div(ui).font_medium().text_color(p.ink).child(kui_ui::text_el(ui, secondary_name)))
                .child(kui_ui::div(ui).text_color(p.secondary).child(kui_ui::text_el(ui, h1_str)))
        );

    // Region traffic split strings
    let p_pct = int_to_str(((weight * 100.0) + 0.5) as i64);
    let s_pct = int_to_str((((1.0 - weight) * 100.0) + 0.5) as i64);
    let p_rps = int_to_str(((snap.requests_per_second * weight) + 0.5) as i64);
    let s_rps = int_to_str(((snap.requests_per_second * (1.0 - weight)) + 0.5) as i64);

    var p_pct_s: u8[..16] = [];
    for ch in p_pct { p_pct_s.push(ch); }
    p_pct_s.push('%');

    var s_pct_s: u8[..16] = [];
    for ch in s_pct { s_pct_s.push(ch); }
    s_pct_s.push('%');

    var p_rps_s: u8[..24] = [];
    for ch in p_rps { p_rps_s.push(ch); }
    p_rps_s.push('/'); p_rps_s.push('s');

    var s_rps_s: u8[..24] = [];
    for ch in s_rps { s_rps_s.push(ch); }
    s_rps_s.push('/'); s_rps_s.push('s');

    // Health checks line
    let fc_b = int_to_str(snap.failed_checks);
    let pc_b = int_to_str(snap.passed_checks);
    var checks_buf: u8[..96] = [];
    let fw = kui::tr(ui, "Failed checks", "失败检查");
    for ch in fw { checks_buf.push(ch); }
    checks_buf.push(' ');
    for ch in fc_b { checks_buf.push(ch); }
    checks_buf.push('/'); checks_buf.push('3');
    checks_buf.push(' '); checks_buf.push(0xC2); checks_buf.push(0xB7); checks_buf.push(' ');
    let pw = kui::tr(ui, "Passed checks", "通过检查");
    for ch in pw { checks_buf.push(ch); }
    checks_buf.push(' ');
    for ch in pc_b { checks_buf.push(ch); }
    checks_buf.push('/'); checks_buf.push('3');

    // 6-stage interactive step buttons
    var steps_row = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(sid, "failover-steps"))
        .role(kgpui::Role.Group)
        .flex_row()
        .flex_wrap()
        .gap(6.0)
        .w_full();
    for i in 0..6 {
        let cur = f.phase_idx == i;
        let nb = int_to_str(i + 1);
        var slbl: u8[..48] = [];
        for ch in nb { slbl.push(ch); }
        slbl.push(' ');
        let pl = phase_label(ui, i);
        for ch in pl { slbl.push(ch); }

        steps_row = steps_row.child(
            kui_ui::div(ui)
                .id_u64(eid_ci(sid, "failover-step", i))
                .role(kgpui::Role.Button)
                .h(34.0)
                .px_pad(10.0)
                .rounded(rad)
                .border_1()
                .border_color(if cur { p.bright } else { p.line })
                .bg(if cur { p.bright.opacity(0.10) } else { p.stage })
                .flex_row()
                .items_center()
                .opacity(if busy { 0.5 } else { 1.0 })
                .text_size(12.0)
                .font_weight(if cur { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                .text_color(if cur { p.ink } else { p.secondary })
                .cursor_pointer()
                .whitespace_nowrap()
                .child(kui_ui::text_el(ui, slbl))
        );
    }

    var card = kui_ui::div(ui)
        .w_full()
        .max_w(720.0)
        .p(16.0)
        .rounded(rad)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(2.0)
                        .child(kui_ui::div(ui).text_size(15.0).font_medium().text_color(p.ink).child(kui_ui::text_el(ui, kui::tr(ui, "Multi-region failover", "多区域故障切换"))))
                        .child(kui_ui::div(ui).text_size(12.0).text_color(p.secondary).child(kui_ui::text_el(ui, kui::tr(ui, "Host-provided region status", "区域状态由宿主提供"))))
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(motion_id)
                        .role(kgpui::Role.Button)
                        .size(34.0)
                        .flex_none()
                        .rounded_full()
                        .border_1()
                        .border_color(p.line)
                        .bg(p.panel)
                        .hover_bg(p.tray)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .text_size(11.0)
                        .text_color(p.secondary)
                        .cursor_pointer()
                        .child(kui_ui::text_el(ui, if f.motion { "❚❚" } else { "▶" }))
                )
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .justify_center()
                .child(diagram)
        )
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(12.0)
                .w_full()
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(kui_ui::div(ui).text_size(13.0).text_color(p.secondary).child(kui_ui::text_el(ui, primary_name)))
                        .child(kui_ui::div(ui).text_size(13.0).font_medium().text_color(p.ink).child(kui_ui::text_el(ui, p_pct_s)))
                        .child(kui_ui::div(ui).text_size(12.0).text_color(p.faint).child(kui_ui::text_el(ui, p_rps_s)))
                )
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(kui_ui::div(ui).text_size(12.0).text_color(p.faint).child(kui_ui::text_el(ui, s_rps_s)))
                        .child(kui_ui::div(ui).text_size(13.0).font_medium().text_color(p.ink).child(kui_ui::text_el(ui, s_pct_s)))
                        .child(kui_ui::div(ui).text_size(13.0).text_color(p.secondary).child(kui_ui::text_el(ui, secondary_name)))
                )
        )
        .child(
            kui_ui::div(ui)
                .w(200.0)
                .h(4.0)
                .rounded(2.0)
                .bg(p.line)
                .child(kui_ui::div(ui).h_full().w_pct(weight).rounded(2.0).bg(p.bright))
        )
        .child(
            kui_ui::div(ui)
                .text_size(12.0)
                .text_color(p.secondary)
                .child(kui_ui::text_el(ui, checks_buf))
        )
        .child(steps_row);

    if busy {
        card = card.child(
            kui_ui::div(ui)
                .text_size(12.0)
                .text_color(p.secondary)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Waiting for host confirmation…", "等待宿主确认…")))
        );
    }

    if f.failed_phase >= 0 {
        card = card.child(
            kui_ui::div(ui)
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .text_size(13.0)
                        .text_color(p.danger)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Simulated failure — retry to continue", "模拟失败，可重试继续")))
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(retry_id)
                        .role(kgpui::Role.Button)
                        .h(30.0)
                        .px_pad(10.0)
                        .rounded(rad)
                        .border_1()
                        .border_color(p.line)
                        .bg(p.stage)
                        .flex_row()
                        .items_center()
                        .text_size(12.5)
                        .text_color(p.ink)
                        .cursor_pointer()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Retry", "重试")))
                )
        );
    }

    card
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("multi-region-failover-demo");
    var f = new("multi-region-failover-demo");

    {
        let st .= ui.state_of(sid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = 0;       // phase_idx
            st.bool_val = true;   // motion
            st.float_val = -1.0;  // pending_phase
            st.float_val2 = -1.0; // failed_phase (bit4 = failed_once)
            st.clock.start_secs = -1.0;
            st.primary_slide = kui_ui::slide_new(0.5);
        } else {
            f.phase_idx = st.int_val & 7;
            f.failed_once = (st.int_val & 8) != 0;
            f.motion = st.bool_val;
            f.pending_phase = st.float_val as i64;
            f.failed_phase = st.float_val2 as i64;
            f.pending_start = st.clock.start_secs;
            f.weight = st.primary_slide;
        }
    }

    let out = render(f, ui);

    {
        let st .= ui.state_of(sid);
        var packed = f.phase_idx & 7;
        if f.failed_once { packed = packed | 8; }
        st.int_val = packed;
        st.bool_val = f.motion;
        st.float_val = f.pending_phase;
        st.float_val2 = f.failed_phase;
        st.clock.start_secs = f.pending_start;
        st.primary_slide = f.weight;
    }

    out
}
