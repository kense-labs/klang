// DataFlow — Host-driven streaming pipeline diagram with animated Bezier packets, node inspection & live counter.
// Direct pure-K port of upstream KUI `registry/src/components/data_flow.rs`
// and `apps/story/src/extra_story/charts.rs` ("data-flow").

namespace kui_data_flow;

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
import primitives.brand_mark;
import primitives.ops_surface;
import components.pro_chrome;

struct DataFlowNode {
    id: const u8[:],
    label: const u8[:],
    meta: const u8[:],
    detail: const u8[:],
    share: f32,
}

enum DataFlowStatus {
    Running,
    Paused,
    Error,
}

struct DataFlowSnapshot {
    processed: i64,
    status: DataFlowStatus,
    message: const u8[:],
}

struct DataFlowInspect {
    node_idx: i64,
}

struct DataFlowPlaybackChanged {
    paused: bool,
}

struct DataFlow {
    id_str: const u8[:],
    processed: i64 = 12480,
    paused: bool = false,
    simulated_error: bool = false,
    selected: i64 = -1,
    elapsed: f32 = 1.2,
    last_secs: f64 = -1.0,
}

fn int_to_comma_str(v: i64) -> u8[..24] {
    var raw: u8[..24] = [];
    format(raw, v);
    var out: u8[..24] = [];
    let n = raw.len;
    for i in 0..n {
        if i > 0 && ((n - i) % 3) == 0 {
            out.push(',');
        }
        out.push(raw[i]);
    }
    out
}

fn eid_ci(p: u64, name: const u8[:], i: i64) -> u64 {
    kui_ui::eid_index(kui_ui::eid_child(p, name), i)
}

fn new(id_str: const u8[:]) -> DataFlow {
    DataFlow {
        id_str: id_str,
        processed: 12480,
        paused: false,
        simulated_error: false,
        selected: -1,
        elapsed: 1.2,
        last_secs: -1.0,
    }
}

// 7 nodes: 0..2 sources (App, Database, Events), 3 core (Transform), 4..6 destinations (Warehouse, Dashboard, Alerts)
fn node_label(ui: kui_ui::Ui&, idx: i64) -> const u8[:] {
    match idx {
        0 => kui::tr(ui, "App", "应用"),
        1 => kui::tr(ui, "Database", "数据库"),
        2 => kui::tr(ui, "Events", "事件"),
        3 => kui::tr(ui, "Transform", "处理"),
        4 => kui::tr(ui, "Warehouse", "数据仓库"),
        5 => kui::tr(ui, "Dashboard", "仪表盘"),
        _ => kui::tr(ui, "Alerts", "告警"),
    }
}

fn node_detail(ui: kui_ui::Ui&, idx: i64) -> const u8[:] {
    match idx {
        0 => kui::tr(ui, "Application events", "应用事件"),
        1 => kui::tr(ui, "Database changes", "数据库变更"),
        2 => kui::tr(ui, "Incoming events", "外部事件"),
        3 => kui::tr(ui, "Transform & enrich stream", "数据转换与清洗枢纽"),
        4 => kui::tr(ui, "Warehouse (100% routed)", "数据仓库（全量写入）"),
        5 => kui::tr(ui, "Dashboard (real-time metrics)", "仪表盘（实时指标）"),
        _ => kui::tr(ui, "Alerts (34% anomaly share)", "告警（34% 异常分流）"),
    }
}

fn node_share(idx: i64) -> f32 {
    if idx == 6 { return 0.34; }
    1.0
}

fn node_mark(ui: kui_ui::Ui&, idx: i64, col: kgpui::Hsla) -> kui_ui::El {
    match idx {
        0 => kui::glyph_icon(ui, kui::Glyph.Monitor, 16.0, col),
        1 => kui::brand_mark_el(ui, kui::BrandMark.Supabase, 16.0, col),
        2 => kui::brand_mark_el(ui, kui::BrandMark.Stripe, 16.0, col),
        3 => kui::glyph_icon(ui, kui::Glyph.Settings, 16.0, col),
        4 => kui::glyph_icon(ui, kui::Glyph.Folder, 16.0, col),
        5 => kui::glyph_icon(ui, kui::Glyph.FolderKanban, 16.0, col),
        _ => kui::brand_mark_el(ui, kui::BrandMark.Slack, 16.0, col),
    }
}

fn flow_canvas(
    ui: kui_ui::Ui&,
    w: f32,
    h: f32,
    age: f32,
    observed: i64,
    p: kui::Paint,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    let chip_w: f32 = 152.0;
    let core_w: f32 = 136.0;
    let core_h: f32 = 76.0;
    let center_y = h * 0.5 - 14.0;
    let core_x0 = (w - core_w) * 0.5;
    let core_x1 = core_x0 + core_w;
    let spread: f32 = 90.0;

    // 3 source curves + 3 destination curves
    for side in 0..2 {
        for i in 0..3 {
            let offset = (i - 1) * spread;
            let fan = (i - 1) * 14.0;
            let ey = center_y + offset;
            let ax = if side == 0 { chip_w + 1.0 } else { core_x1 };
            let ay = if side == 0 { ey } else { center_y + fan };
            let zx = if side == 0 { core_x0 } else { w - chip_w - 1.0 };
            let zy = if side == 0 { center_y + fan } else { ey };
            let node_idx = if side == 0 { i } else { 4 + i };
            let highlighted = observed < 0 || observed == node_idx || observed == 3;
            let alpha: f32 = if highlighted { 0.62 } else { 0.16 };

            var pb = kui_ui::PathBuilder { .. };
            for step in 0..31 {
                let t = step / 30.0;
                let k = t * t * (3.0 - 2.0 * t);
                let qx = ax + (zx - ax) * t;
                let qy = ay + (zy - ay) * k;
                if step == 0 {
                    pb.move_to(kgpui::Point { x: qx, y: qy });
                } else {
                    pb.line_to(kgpui::Point { x: qx, y: qy });
                }
            }
            pb.stroke_into(dl, 1.35, kui_ui::mix_color(p.line, p.bright, alpha), true);

            // Endpoint socket ring
            let end_x = if side == 0 { ax } else { zx };
            let end_y = if side == 0 { ay } else { zy };
            var sock = kui_ui::PathBuilder { .. };
            sock.add_circle(end_x, end_y, 3.2, 14);
            sock.stroke_into(dl, 1.4, p.secondary.opacity(0.40), true);

            // Flowing packets with glow halo
            for pkt in 0..6 {
                let raw = age / 5.4 + pkt / 6.0;
                let phase = raw - floor(raw);
                let serial = (floor(age / 5.4) as i64) * 6 + pkt;
                if side == 0 && phase < 0.5 && (serial % 3) == i {
                    let local = phase * 2.0;
                    let env1 = if local * 5.0 < 1.0 { local * 5.0 } else { 1.0 };
                    let env2 = if (1.0 - local) * 5.0 < 1.0 { (1.0 - local) * 5.0 } else { 1.0 };
                    let env = env1 * env2;
                    let k = local * local * (3.0 - 2.0 * local);
                    let px = ax + (zx - ax) * local;
                    let py = ay + (zy - ay) * k;
                    var halo = kui_ui::PathBuilder { .. };
                    halo.add_circle(px, py, 6.2, 14);
                    halo.fill_into(dl, p.bright.opacity(alpha * 0.22 * env));
                    var dot = kui_ui::PathBuilder { .. };
                    dot.add_circle(px, py, 3.1, 12);
                    dot.fill_into(dl, p.bright.opacity(alpha * 0.90 * env));
                }
                if side == 1 && phase >= 0.5 {
                    let share = node_share(4 + i);
                    let bucket = ((serial * 37 + i * 13) % 100) / 100.0;
                    if bucket < share {
                        let local = (phase - 0.5) * 2.0;
                        let env1 = if local * 5.0 < 1.0 { local * 5.0 } else { 1.0 };
                        let env2 = if (1.0 - local) * 5.0 < 1.0 { (1.0 - local) * 5.0 } else { 1.0 };
                        let env = env1 * env2;
                        let k = local * local * (3.0 - 2.0 * local);
                        let px = ax + (zx - ax) * local;
                        let py = ay + (zy - ay) * k;
                        var halo = kui_ui::PathBuilder { .. };
                        halo.add_circle(px, py, 6.2, 14);
                        halo.fill_into(dl, p.bright.opacity(alpha * 0.22 * env));
                        var dot = kui_ui::PathBuilder { .. };
                        dot.add_circle(px, py, 3.1, 12);
                        dot.fill_into(dl, p.bright.opacity(alpha * env));
                    }
                }
            }
        }
    }

    let _ = core_h;
    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn render(d: DataFlow&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let rad = kui::theme_global().tokens.radius.md;
    let sid = kui_ui::eid_hash(d.id_str);
    let now = kui_ui::now_secs();

    // Advance flow clock & live counter when running
    let running = !d.paused && !d.simulated_error;
    if running {
        if d.last_secs >= 0.0 {
            var dt = (now - d.last_secs) as f32;
            if dt < 0.0 { dt = 0.0; }
            if dt > 0.1 { dt = 0.1; }
            let prev_tick = floor(d.elapsed / 1.5) as i64;
            d.elapsed = d.elapsed + dt;
            let next_tick = floor(d.elapsed / 1.5) as i64;
            if next_tick > prev_tick {
                d.processed = d.processed + (next_tick - prev_tick);
            }
        }
        d.last_secs = now;
    } else {
        d.last_secs = now;
    }

    // Handle node clicks
    for i in 0..7 {
        let nid = eid_ci(sid, "data-flow-node", i);
        if ui.was_clicked(nid) {
            d.selected = if d.selected == i { -1 } else { i };
        }
    }

    let pause_id = kui_ui::eid_child(sid, "data-flow-pause");
    if ui.was_clicked(pause_id) {
        d.paused = !d.paused;
    }
    let sim_id = kui_ui::eid_child(sid, "flow-simulate");
    if ui.was_clicked(sim_id) {
        d.simulated_error = !d.simulated_error;
    }

    let status_enum = if d.simulated_error {
        DataFlowStatus.Error
    } else if d.paused {
        DataFlowStatus.Paused
    } else {
        DataFlowStatus.Running
    };
    let status_lbl: const u8[:] = match status_enum {
        Running => kui::tr(ui, "Running", "运行中"),
        Paused => kui::tr(ui, "Paused", "已暂停"),
        Error => kui::tr(ui, "Error", "异常"),
    };
    let dot_tone = match status_enum {
        Running => p.success,
        Paused => p.faint,
        Error => p.danger,
    };

    let stage_w: f32 = 680.0;
    let stage_h: f32 = 286.0;
    let chip_w: f32 = 152.0;
    let chip_h: f32 = 50.0;
    let core_w: f32 = 136.0;
    let core_h: f32 = 76.0;
    let center_y = stage_h * 0.5 - 14.0;
    let spread: f32 = 90.0;

    let proc_str = int_to_comma_str(d.processed);

    var stage = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(sid, "data-flow-figure"))
        .role(kgpui::Role.Group)
        .relative()
        .w(stage_w)
        .h(stage_h)
        .child(flow_canvas(ui, stage_w, stage_h, d.elapsed, d.selected, p));

    // Mount 7 interactive node chips positioned identically to upstream chip_rect
    for idx in 0..7 {
        let is_core = idx == 3;
        let is_sel = d.selected == idx;
        let dimmed = d.selected >= 0 && !is_sel;
        var nx: f32 = 0.0;
        var ny: f32 = 0.0;
        var nw: f32 = chip_w;
        var nh: f32 = chip_h;
        if idx < 3 {
            nx = 1.0;
            ny = center_y + (idx - 1) * spread - chip_h * 0.5;
        } else if idx == 3 {
            nx = (stage_w - core_w) * 0.5;
            ny = center_y - core_h * 0.5;
            nw = core_w;
            nh = core_h;
        } else {
            nx = stage_w - chip_w - 1.0;
            ny = center_y + (idx - 5) * spread - chip_h * 0.5;
        }

        let bdr_c = if is_sel {
            kui_ui::mix_color(p.line, p.bright, 0.65)
        } else if is_core {
            kui_ui::mix_color(p.line, p.bright, 0.25)
        } else {
            p.line
        };

        var node_box = kui_ui::div(ui)
            .id_u64(eid_ci(sid, "data-flow-node", idx))
            .role(kgpui::Role.Button)
            .absolute()
            .left(nx)
            .top(ny)
            .w(nw)
            .h(nh)
            .rounded(rad)
            .bg(if is_core { kui_ui::mix_color(p.panel, p.bright, 0.03) } else { p.panel })
            .border_1()
            .border_color(bdr_c)
            .opacity(if dimmed { 0.50 } else { 1.0 })
            .cursor_pointer()
            .items_center()
            .justify_center();

        if is_core {
            node_box = node_box
                .flex_col()
                .gap(5.0)
                .px_pad(12.0)
                .child(node_mark(ui, idx, p.secondary))
                .child(kui_ui::div(ui).text_size(13.5).font_semibold().text_color(p.ink).whitespace_nowrap().child(kui_ui::text_el(ui, node_label(ui, idx))));
        } else {
            node_box = node_box
                .flex_row()
                .justify_start()
                .gap(10.0)
                .px_pad(12.0)
                .child(kui_ui::div(ui).flex_none().child(node_mark(ui, idx, p.secondary)))
                .child(kui_ui::div(ui).flex_1().min_w(0.0).text_size(13.5).font_medium().text_color(p.ink).truncate().child(kui_ui::text_el(ui, node_label(ui, idx))));
        }

        stage = stage.child(node_box);
    }

    // Live processed counter pill below Transform hub
    stage = stage.child(
        kui_ui::div(ui)
            .absolute()
            .left((stage_w - 170.0) * 0.5)
            .top(center_y + core_h * 0.5 + 12.0)
            .w(170.0)
            .flex_row()
            .justify_center()
            .child(
                kui_ui::div(ui)
                    .h(26.0)
                    .px_pad(10.0)
                    .rounded(rad)
                    .bg(p.tray)
                    .border_1()
                    .border_color(p.line)
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(kui_ui::div(ui).size(6.0).flex_none().rounded_full().bg(dot_tone))
                    .child(kui_ui::div(ui).text_size(12.5).font_semibold().text_color(p.ink).whitespace_nowrap().child(kui_ui::text_el(ui, proc_str)))
                    .child(kui_ui::div(ui).text_size(11.5).text_color(p.secondary).whitespace_nowrap().child(kui_ui::text_el(ui, kui::tr(ui, "processed", "条已处理"))))
            )
    );

    let details_str: const u8[:] = if d.selected >= 0 {
        node_detail(ui, d.selected)
    } else {
        kui::tr(ui, "Select a node to inspect", "选择节点查看说明")
    };

    var card = kui_ui::div(ui)
        .w_full()
        .max_w(740.0)
        .p(16.0)
        .rounded(rad)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(kui_ui::div(ui).text_size(15.0).font_medium().text_color(p.ink).child(kui_ui::text_el(ui, kui::tr(ui, "Data flow", "数据流"))))
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(kui_ui::div(ui).size(6.0).rounded_full().bg(dot_tone))
                        .child(kui_ui::div(ui).text_size(12.0).text_color(if d.simulated_error { p.danger } else { p.secondary }).child(kui_ui::text_el(ui, status_lbl)))
                )
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .justify_center()
                .child(stage)
        )
        .child(
            kui_ui::div(ui)
                .flex_row()
                .flex_wrap()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .text_size(13.0)
                        .text_color(p.secondary)
                        .child(kui_ui::text_el(ui, details_str))
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(pause_id)
                        .role(kgpui::Role.Button)
                        .h(32.0)
                        .px_pad(10.0)
                        .flex_none()
                        .rounded(rad)
                        .border_1()
                        .border_color(p.line)
                        .bg(p.stage)
                        .flex_row()
                        .items_center()
                        .text_size(12.5)
                        .text_color(p.ink)
                        .cursor_pointer()
                        .whitespace_nowrap()
                        .child(kui_ui::text_el(
                            ui,
                            if d.paused { kui::tr(ui, "Resume animation", "继续动画") } else { kui::tr(ui, "Pause animation", "暂停动画") }
                        ))
                )
        );

    if d.simulated_error {
        card = card.child(
            kui_ui::div(ui)
                .text_size(12.0)
                .text_color(p.danger)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Simulated source error", "模拟来源异常")))
        );
    }

    kui_ui::div(ui)
        .w_full()
        .max_w(740.0)
        .flex_col()
        .gap(10.0)
        .child(card)
        .child(
            kui_ui::div(ui)
                .id_u64(sim_id)
                .role(kgpui::Role.Button)
                .h(30.0)
                .px_pad(10.0)
                .rounded(rad)
                .border_1()
                .border_color(p.line)
                .bg(p.panel)
                .flex_row()
                .items_center()
                .text_size(12.0)
                .text_color(if d.simulated_error { p.danger } else { p.secondary })
                .cursor_pointer()
                .whitespace_nowrap()
                .child(kui_ui::text_el(
                    ui,
                    if d.simulated_error {
                        kui::tr(ui, "Clear simulated error", "恢复正常运行")
                    } else {
                        kui::tr(ui, "Simulate source error", "模拟来源异常")
                    }
                ))
        )
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("data-flow-demo");
    var d = new("data-flow-demo");

    {
        let st .= ui.state_of(sid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = 12480;  // processed
            st.bool_val = false; // paused
            st.float_val = 1.2;  // elapsed
            st.float_val2 = -1.0; // selected + error flag in upper bits
            st.clock.start_secs = -1.0;
        } else {
            d.processed = st.int_val;
            d.paused = st.bool_val;
            d.elapsed = st.float_val;
            let raw = st.float_val2 as i64;
            d.simulated_error = raw >= 100;
            d.selected = if d.simulated_error { raw - 101 } else { raw };
            d.last_secs = st.clock.start_secs;
        }
    }

    let out = render(d, ui);

    {
        let st .= ui.state_of(sid);
        st.int_val = d.processed;
        st.bool_val = d.paused;
        st.float_val = d.elapsed;
        st.float_val2 = if d.simulated_error { d.selected + 101 } else { d.selected };
        st.clock.start_secs = d.last_secs;
    }

    out
}
