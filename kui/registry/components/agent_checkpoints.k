// AgentCheckpoints — Git-like checkpoint rail for an autonomous agent run with non-destructive branch rewind.
// Exact source-to-source pure-K port of KUI registry/src/components/agent_checkpoints.rs.

namespace kui_agent_checkpoints;

import std;
import math;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

let ROW_H: f32 = 30.0;
let RAIL_X0: f32 = 22.0;
let LANE_STEP: f32 = 14.0;
let BASE_GUTTER: f32 = 38.0;

let HEADER_BRANCH_SVG: const u8[:] = "<path d=\"M5 2.5v11\" stroke=\"currentColor\" stroke-width=\"1.5\" stroke-linecap=\"round\" opacity=\"0.45\" fill=\"none\"/><path d=\"M5 8c0 2 1.6 2.6 3.2 2.6H9\" stroke=\"currentColor\" stroke-width=\"1.5\" stroke-linecap=\"round\" opacity=\"0.45\" fill=\"none\"/><circle cx=\"5\" cy=\"5\" r=\"2.25\" fill=\"currentColor\"/><circle cx=\"11.25\" cy=\"10.6\" r=\"2.25\" fill=\"currentColor\"/>";
let REWIND_ICON_SVG: const u8[:] = "<path d=\"M2.6 3.6A4 4 0 1 1 2 6.4\" stroke=\"currentColor\" stroke-width=\"1.4\" stroke-linecap=\"round\" fill=\"none\"/><path d=\"M2.2 1.6v2.4h2.4\" stroke=\"currentColor\" stroke-width=\"1.4\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>";
let FOLDER_META_SVG: const u8[:] = "<path d=\"M1.4 3.1c0-.72.58-1.3 1.3-1.3h1.72c.38 0 .73.19.94.5l.6.9h3.34c.72 0 1.3.58 1.3 1.3V6H1.4Z\" fill=\"currentColor\"/><path d=\"M1 6.95C.86 6.3 1.36 5.7 2.02 5.7h7.96c.66 0 1.16.6 1.02 1.25l-.5 2.4a1.3 1.3 0 0 1-1.27 1.05H2.77A1.3 1.3 0 0 1 1.5 9.35Z\" fill=\"currentColor\" opacity=\"0.45\"/>";

enum CheckpointStatus {
    Done,
    Running,
    Failed,
    Stopped,
}

enum AgentCheckpointsEvent {
    Rewind,
}

struct Checkpoint {
    id: const u8[:] = "",
    title: const u8[:] = "",
    title_zh: const u8[:] = "",
    icon: const u8[:] = "",
    parent_idx: i64 = -1,
    status: CheckpointStatus = CheckpointStatus.Done,
    at_ms: i64 = 0,
    files: i64 = 0,
    cost_cents: i64 = 0,
}

struct ComputedCheckpointNode {
    lane: i64 = 0,
    parent_idx: i64 = -1,
    attempt_badge: i64 = 0, // 0 = none, >= 2 = Attempt N
    is_live: bool = false,
    is_head: bool = false,
}

root struct ComputedCheckpointGraph {
    nodes: ComputedCheckpointNode[>..] = [],
    num_lanes: i64 = 1,
    head_idx: i64 = -1,
}

root struct AgentCheckpoints {
    id_str: const u8[:] = "pricing-run",
    title: const u8[:] = "",
    task: const u8[:] = "",
    checkpoints: Checkpoint[>..] = [],
    head_idx: i64 = 3,
    rewind_count: i64 = 0,
    rewind_parents_packed: i64 = 0, // 4 bits per rewind parent (up to 4 rewinds)
    expanded_idx: i64 = -1,
    last_added_at: f32 = -10.0,
    loading: bool = false,
    empty: bool = false,
}

fn format_checkpoint_ms(ms: i64) -> u8[..32] {
    var out: u8[..32] = [];
    let total_secs = ms / 1000;
    let hours = total_secs / 3600;
    let mins = (total_secs % 3600) / 60;
    let secs = total_secs % 60;
    if hours > 0 {
        out.append(str(hours, ":"));
        if mins < 10 { out.push('0'); }
        out.append(str(mins, ":"));
        if secs < 10 { out.push('0'); }
        out.append(str(secs));
    } else {
        out.append(str(mins, ":"));
        if secs < 10 { out.push('0'); }
        out.append(str(secs));
    }
    out
}

fn format_cents(cents: i64) -> u8[..32] {
    var out: u8[..32] = [];
    let dollars = cents / 100;
    let rem = cents % 100;
    out.append(str("$", dollars, "."));
    if rem < 10 { out.push('0'); }
    out.append(str(rem));
    out
}

fn unpack_rw_parent(packed: i64, slot: i64) -> i64 {
    (packed >> (slot * 4)) & 15
}

fn pack_rw_parent(packed: i64, slot: i64, parent: i64) -> i64 {
    let shift = slot * 4;
    let mask = ~(15 << shift);
    (packed & mask) | ((parent & 15) << shift)
}

fn populate_default_checkpoints(ac: AgentCheckpoints&) {
    ac.checkpoints.clear();

    // Baseline 4 checkpoints (0..3)
    ac.checkpoints.push(Checkpoint {
        id: "c1", title: "Read the brief", title_zh: "阅读需求简报",
        icon: "Slack", parent_idx: -1, status: CheckpointStatus.Done,
        at_ms: 9000, files: 0, cost_cents: 3,
    });
    ac.checkpoints.push(Checkpoint {
        id: "c2", title: "Scaffolded the pricing page", title_zh: "搭建定价页骨架",
        icon: "GitHub", parent_idx: 0, status: CheckpointStatus.Done,
        at_ms: 30000, files: 4, cost_cents: 6,
    });
    ac.checkpoints.push(Checkpoint {
        id: "c3", title: "Wrote the plan copy", title_zh: "撰写套餐方案文案",
        icon: "Notion", parent_idx: 1, status: CheckpointStatus.Done,
        at_ms: 47000, files: 1, cost_cents: 4,
    });
    ac.checkpoints.push(Checkpoint {
        id: "c4", title: "Built the pricing table", title_zh: "构建定价对比表格",
        icon: "Figma", parent_idx: 2,
        status: if ac.rewind_count > 0 { CheckpointStatus.Stopped } else { CheckpointStatus.Running },
        at_ms: 81000, files: 3, cost_cents: 11,
    });

    // Apply up to 4 non-destructive branch rewinds
    let rw_n = min(ac.rewind_count, 4);
    var cur_at: i64 = 81000;
    for r in 0..rw_n {
        let p_idx = unpack_rw_parent(ac.rewind_parents_packed, r);
        let safe_p = max(0, min(p_idx, ac.checkpoints.len - 1));
        cur_at += 19000;
        let is_last = r == rw_n - 1;
        let st = if is_last { CheckpointStatus.Running } else { CheckpointStatus.Stopped };
        let tpl = r % 4;
        if tpl == 0 {
            ac.checkpoints.push(Checkpoint {
                id: "c-rw-1", title: "Switched to Stripe Elements", title_zh: "切换至 Stripe Elements 组件",
                icon: "Stripe", parent_idx: safe_p, status: st, at_ms: cur_at, files: 3, cost_cents: 8,
            });
        } else if tpl == 1 {
            ac.checkpoints.push(Checkpoint {
                id: "c-rw-2", title: "Rebuilt plan toggle & annual math", title_zh: "重构年付切换与折扣计费",
                icon: "GitHub", parent_idx: safe_p, status: st, at_ms: cur_at, files: 2, cost_cents: 6,
            });
        } else if tpl == 2 {
            ac.checkpoints.push(Checkpoint {
                id: "c-rw-3", title: "Aligned enterprise FAQ copy", title_zh: "对齐企业版常见问题文案",
                icon: "Notion", parent_idx: safe_p, status: st, at_ms: cur_at, files: 2, cost_cents: 5,
            });
        } else {
            ac.checkpoints.push(Checkpoint {
                id: "c-rw-4", title: "Verified responsive tier cards", title_zh: "校验响应式套餐卡片布局",
                icon: "Figma", parent_idx: safe_p, status: st, at_ms: cur_at, files: 4, cost_cents: 7,
            });
        }
    }
    ac.head_idx = ac.checkpoints.len - 1;
}

fn compute_checkpoint_graph(cps: const Checkpoint[:], head_idx: i64, out: ComputedCheckpointGraph&) {
    out.nodes.clear();
    let n = cps.len;
    if n <= 0 {
        out.num_lanes = 1;
        out.head_idx = -1;
        return;
    }
    let resolved_head = if head_idx >= 0 && head_idx < n { head_idx } else { n - 1 };

    // Mark live ancestor chain from head
    var live: bool[16] = [false; 16];
    var cur = resolved_head;
    var hops: i64 = 0;
    while cur >= 0 && cur < n && hops < 16 {
        live[cur] = true;
        let p = cps[cur].parent_idx;
        if p >= 0 && p < cur { cur = p; } else { break; }
        hops += 1;
    }

    var child_counts: i64[16] = [0; 16];
    var lanes: i64[16] = [0; 16];
    var next_lane: i64 = 0;

    for i in 0..n {
        let p = cps[i].parent_idx;
        var lane: i64 = 0;
        var badge: i64 = 0;
        if p < 0 || p >= i {
            lane = next_lane;
            next_lane += 1;
            if i > 0 { badge = lane + 1; }
        } else {
            child_counts[p] += 1;
            if child_counts[p] == 1 {
                lane = lanes[p];
                badge = 0;
            } else {
                lane = next_lane;
                next_lane += 1;
                badge = child_counts[p];
            }
        }
        lanes[i] = lane;
        out.nodes.push(ComputedCheckpointNode {
            lane: lane,
            parent_idx: if p >= 0 && p < i { p } else { -1 },
            attempt_badge: badge,
            is_live: live[i],
            is_head: i == resolved_head,
        });
    }
    out.num_lanes = max(1, next_lane);
    out.head_idx = resolved_head;
}

fn stroke_checkpoint_edge(dl: kui_ui::DrawList&, x0: f32, y0: f32, x1: f32, y1: f32, col: kgpui::Hsla) {
    var pb = kui_ui::PathBuilder { .. };
    pb.move_to(kui_ui::point(x0, y0));
    if abs(x1 - x0) < 0.5 {
        pb.line_to(kui_ui::point(x1, y1));
    } else {
        let bend_h = clamp(y1 - y0, 12.0, 24.0);
        let y_turn = y0 + bend_h;
        pb.cubic_to(
            kui_ui::point(x0, y0 + bend_h * 0.55),
            kui_ui::point(x1, y_turn - bend_h * 0.55),
            kui_ui::point(x1, y_turn),
        );
        if y1 > y_turn + 0.5 {
            pb.line_to(kui_ui::point(x1, y1));
        }
    }
    pb.stroke_into(dl, 1.55, col, true);
}

fn paint_cp_dot(dl: kui_ui::DrawList&, cx: f32, cy: f32, r: f32, fill_c: kgpui::Hsla, stroke_c: kgpui::Hsla, sw: f32) {
    var pb = kui_ui::PathBuilder { .. };
    pb.add_circle(cx, cy, r, 20);
    pb.fill_into(dl, fill_c);
    if sw > 0.1 {
        pb.reset();
        pb.add_circle(cx, cy, r, 20);
        pb.stroke_into(dl, sw, stroke_c, true);
    }
}

fn u64_btn(ui: kui_ui::Ui&, eid: u64, label: const u8[:], primary: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let bg_c = if primary { p.primary } else { p.card };
    let hov_c = if primary { kui::pro_mix_color(p.primary, p.on_primary, 0.12) } else { p.chip_hover };
    let fg_c = if primary { p.on_primary } else { p.ink };
    var d = kui_ui::div(ui).id_u64(eid).h(26.0).px_pad(9.0).rounded(6.5)
        .bg(bg_c).hover_bg(hov_c).cursor_pointer().flex_none()
        .flex_row().items_center().justify_center().gap(4.5);
    if !primary { d = d.border_1().border_color(p.line_strong); }
    d.child(kui_ui::text_el(ui, label).text_size(11.5).font_medium().text_color(fg_c).whitespace_nowrap())
}

fn u64_btn_icon(ui: kui_ui::Ui&, eid: u64, icon: kui::ProIcon, label: const u8[:], primary: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let bg_c = if primary { p.primary } else { p.card };
    let hov_c = if primary { kui::pro_mix_color(p.primary, p.on_primary, 0.12) } else { p.chip_hover };
    let fg_c = if primary { p.on_primary } else { p.ink };
    var d = kui_ui::div(ui).id_u64(eid).h(26.0).px_pad(9.0).rounded(6.5)
        .bg(bg_c).hover_bg(hov_c).cursor_pointer().flex_none()
        .flex_row().items_center().justify_center().gap(4.5);
    if !primary { d = d.border_1().border_color(p.line_strong); }
    d.child(kui::pro_icon(ui, icon, 12.0, fg_c).flex_none())
     .child(kui_ui::text_el(ui, label).text_size(11.5).font_medium().text_color(fg_c).whitespace_nowrap())
}

fn u64_icon_btn(ui: kui_ui::Ui&, eid: u64, icon: kui::ProIcon, sz: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    kui_ui::div(ui).id_u64(eid).size(sz).rounded(6.0).hover_bg(p.hover).cursor_pointer().flex_none()
        .flex_row().items_center().justify_center()
        .child(kui::pro_icon(ui, icon, max(12.0, sz * 0.54), p.muted))
}

fn render(ui: kui_ui::Ui&, ac: AgentCheckpoints&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base_eid = kui_ui::eid_hash(ac.id_str);
    let now_s = kui_ui::now_secs() as f32;

    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1f) } else { kui_ui::rgb(0xffffff) };
    let card_border = if p.dark { kui_ui::hsla(0.0, 0.0, 1.0, 0.10) } else { kui_ui::hsla(0.0, 0.0, 0.0, 0.075) };
    let rail_live = kui_ui::rgb(0x82bcff);
    let rail_dim = if p.dark { kui_ui::hsla(0.0, 0.0, 1.0, 0.16) } else { kui_ui::hsla(0.0, 0.0, 0.0, 0.13) };
    let head_dot = if p.dark { kui_ui::rgb(0x4fb0fe) } else { kui_ui::rgb(0x0070d6) };

    let card_w = clamp(ui.viewport_w - 40.0, 460.0, 520.0);
    let n = ac.checkpoints.len;
    var total_cost_cents: i64 = 0;
    for i in 0..n { total_cost_cents += ac.checkpoints[i].cost_cents; }

    let heading_txt: const u8[:] = if ac.title.len > 0 { ac.title } else { kui::tr(ui, "Checkpoints", "检查点") };
    let task_txt: const u8[:] = if ac.task.len > 0 { ac.task } else { kui::tr(ui, "Ship the pricing page", "上线定价页面") };
    let cnt_suffix: const u8[:] = if n == 1 { kui::tr(ui, "checkpoint", "个检查点") } else { kui::tr(ui, "checkpoints", "个检查点") };

    let reset_id = kui_ui::eid_index(base_eid, 2);
    if ac.rewind_count > 0 && ui.was_clicked(reset_id) {
        ac.rewind_count = 0;
        ac.rewind_parents_packed = 0;
        ac.expanded_idx = -1;
        populate_default_checkpoints(ac);
    }

    var hdr_right = kui_ui::div(ui).flex_none().flex_row().items_center().gap(4.0)
        .child(kui_ui::text_el(ui, str(n)).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
        .child(kui_ui::text_el(ui, cnt_suffix).text_size(12.0).text_color(p.muted).whitespace_nowrap())
        .child(kui_ui::text_el(ui, "·").text_size(12.0).text_color(p.muted))
        .child(kui_ui::text_el(ui, format_cents(total_cost_cents)).text_size(12.0).text_color(p.muted).whitespace_nowrap());
    if ac.rewind_count > 0 {
        hdr_right = hdr_right.child(u64_icon_btn(ui, reset_id, kui::ProIcon.Refresh, 20.0));
    }

    let header = kui_ui::div(ui).w_full().pt(12.0).pr(14.0).pb(6.0).pl(14.0)
        .flex_row().items_center().gap(8.0)
        .child(kui_ui::svg_el(ui, HEADER_BRANCH_SVG, 16.0, 16.0, p.muted).flex_none())
        .child(kui_ui::text_el(ui, heading_txt).text_size(13.0).font_medium().text_color(p.strong).whitespace_nowrap().flex_none())
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0)
                .child(kui_ui::text_el(ui, task_txt).text_size(12.5).text_color(p.muted))
        )
        .child(hdr_right);

    if ac.empty || n == 0 {
        return kui_ui::div(ui).w(card_w).rounded(12.0).bg(card_bg).border_1().border_color(card_border)
            .flex_col()
            .child(header)
            .child(kui::pro_empty_state(
                ui, kui::ProIcon.GitBranch,
                kui::tr(ui, "No checkpoints yet", "暂无检查点"),
                kui::tr(ui, "State snapshots appear here as the agent completes each step.", "智能体完成每一步后，状态快照会依次记录于此。"),
            ));
    }

    var graph = ComputedCheckpointGraph { .. };
    compute_checkpoint_graph(ac.checkpoints, ac.head_idx, graph);
    let extra_lanes: f32 = max(0, graph.num_lanes - 1);
    let gutter = BASE_GUTTER + extra_lanes * LANE_STEP;
    let rail_w = gutter + 8.0;
    let nf: f32 = n;
    let rail_h = nf * ROW_H + 6.0;

    // Paint rail canvas: pass 0 dim edges, pass 1 live blue edges, then checkpoint dots
    var rail_dl = kui_ui::DrawList { .. };
    for pass in 0..2 {
        let want_live = pass == 1;
        for i in 0..n {
            let nd = graph.nodes[i];
            if nd.is_live != want_live || nd.parent_idx < 0 { continue; }
            let p_idx = nd.parent_idx;
            let p_lane: f32 = graph.nodes[p_idx].lane;
            let c_lane: f32 = nd.lane;
            let pf: f32 = p_idx;
            let cf: f32 = i;
            let x0 = RAIL_X0 + p_lane * LANE_STEP;
            let y0 = pf * ROW_H + ROW_H * 0.5;
            let x1 = RAIL_X0 + c_lane * LANE_STEP;
            let y1 = cf * ROW_H + ROW_H * 0.5;
            stroke_checkpoint_edge(rail_dl, x0, y0, x1, y1, if want_live { rail_live } else { rail_dim });
        }
    }
    for i in 0..n {
        let nd = graph.nodes[i];
        let lf: f32 = nd.lane;
        let cf: f32 = i;
        let cx = RAIL_X0 + lf * LANE_STEP;
        let cy = cf * ROW_H + ROW_H * 0.5;
        if nd.is_head {
            let pulse = 0.5 + 0.5 * sin(now_s * 3.0);
            paint_cp_dot(rail_dl, cx, cy, 5.5 + 2.5 * pulse, kui_ui::hsla(0.0, 0.0, 0.0, 0.0), head_dot.with_alpha(0.32 * (1.0 - pulse * 0.5)), 1.2);
            paint_cp_dot(rail_dl, cx, cy, 4.3, head_dot, card_bg, 1.5);
        } else if nd.is_live {
            paint_cp_dot(rail_dl, cx, cy, 3.3, rail_live, card_bg, 1.4);
        } else {
            paint_cp_dot(rail_dl, cx, cy, 3.1, card_bg, rail_dim, 1.4);
        }
    }

    var rows_wrap = kui_ui::div(ui).w_full().pb(8.0).relative().flex_col()
        .child(kui_ui::canvas_el(ui, rail_w, rail_h, rail_dl.vertices).absolute().top(0.0).left(0.0));

    let is_zh = kui::tr(ui, "en", "zh") == "zh";

    for i in 0..n {
        let cp = ac.checkpoints[i];
        let nd = graph.nodes[i];
        let row_id = kui_ui::eid_index(base_eid, 20 + i);
        let files_id = kui_ui::eid_index(base_eid, 60 + i);
        let rw_id = kui_ui::eid_index(base_eid, 100 + i);

        let files_clicked = cp.files > 0 && ui.was_clicked(files_id);
        let rw_clicked = !nd.is_head && ui.was_clicked(rw_id);
        let row_clicked = ui.was_clicked(row_id);

        if files_clicked {
            if ac.expanded_idx == i { ac.expanded_idx = -1; } else { ac.expanded_idx = i; }
        } else if rw_clicked || (row_clicked && !nd.is_head) {
            if ac.rewind_count < 4 {
                ac.rewind_parents_packed = pack_rw_parent(ac.rewind_parents_packed, ac.rewind_count, i);
                ac.rewind_count += 1;
                ac.last_added_at = now_s;
            }
        } else if row_clicked && nd.is_head {
            if ac.expanded_idx == i { ac.expanded_idx = -1; } else { ac.expanded_idx = i; }
        }

        let is_hov = ui.is_hovered(row_id) || ui.is_hovered(rw_id);
        let is_exp = ac.expanded_idx == i;
        let show_rw = !nd.is_head && is_hov;
        let op: f32 = if nd.is_live { 1.0 } else if is_hov { 0.80 } else { 0.48 };

        let disp_title = if is_zh && cp.title_zh.len > 0 { cp.title_zh } else { cp.title };
        let title_col = match cp.status {
            Stopped => p.muted,
            Running => kui::pro_mix_color(p.ink, p.blue, 0.25 + 0.25 * sin(now_s * 3.5)),
            _ => p.ink,
        };

        var left_content = kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(7.0).opacity(op);
        if cp.icon.len > 0 {
            left_content = left_content.child(kui::pro_app_tile(ui, cp.icon, 18.0));
        }
        left_content = left_content.child(
            kui_ui::div(ui).flex_1().min_w(0.0)
                .child(kui_ui::text_el(ui, disp_title).text_size(12.5).text_color(title_col))
        );
        if nd.attempt_badge >= 2 {
            let att_txt = if is_zh { str("第 ", nd.attempt_badge, " 次尝试") } else { str("Attempt ", nd.attempt_badge) };
            left_content = left_content.child(
                kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(5.0).bg(p.chip).flex_none().flex_row().items_center()
                    .child(kui_ui::text_el(ui, att_txt).text_size(10.5).font_medium().text_color(p.text).whitespace_nowrap())
            );
        }
        if cp.status == CheckpointStatus.Failed {
            left_content = left_content.child(
                kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(5.0).bg(p.red_soft).flex_none().flex_row().items_center()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Failed", "失败")).text_size(10.5).font_medium().text_color(p.red_ink).whitespace_nowrap())
            );
        } else if cp.status == CheckpointStatus.Stopped {
            left_content = left_content.child(
                kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(5.0).bg(p.chip).flex_none().flex_row().items_center()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Stopped", "已停止")).text_size(10.5).font_medium().text_color(p.muted).whitespace_nowrap())
            );
        }

        var right_el = kui_ui::div(ui).flex_none().flex_row().items_center().gap(8.0);
        if show_rw {
            right_el = right_el.child(
                kui_ui::div(ui).id_u64(rw_id).h(22.0).pl(7.0).pr(8.0).rounded(6.0)
                    .bg(card_bg).hover_bg(p.chip_hover).border_1().border_color(p.line_strong)
                    .cursor_pointer().flex_none().flex_row().items_center().gap(4.5)
                    .child(kui_ui::svg_el(ui, REWIND_ICON_SVG, 11.0, 12.0, p.muted).flex_none())
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Rewind", "回退")).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap())
            );
        } else {
            var meta = kui_ui::div(ui).flex_none().flex_row().items_center().gap(7.0).opacity(op);
            if cp.files > 0 {
                let fsuf: const u8[:] = if is_zh { " 个文件" } else if cp.files == 1 { " file" } else { " files" };
                meta = meta.child(
                    kui_ui::div(ui).id_u64(files_id).h(20.0).px_pad(5.0).rounded(5.0)
                        .bg(if is_exp { p.chip } else { kui_ui::hsla(0.0, 0.0, 0.0, 0.0) })
                        .hover_bg(p.hover).cursor_pointer().flex_none()
                        .flex_row().items_center().gap(3.0)
                        .child(kui_ui::svg_el(ui, FOLDER_META_SVG, 11.0, 12.0, p.muted).flex_none())
                        .child(kui_ui::text_el(ui, str(cp.files, fsuf)).text_size(11.0).text_color(if is_exp { p.ink } else { p.faint }).whitespace_nowrap())
                );
            }
            meta = meta.child(
                kui_ui::text_el(ui, format_checkpoint_ms(cp.at_ms))
                    .text_size(11.5).text_color(p.muted).whitespace_nowrap()
            );
            right_el = right_el.child(meta);
        }

        let row = kui_ui::div(ui).id_u64(row_id).w_full().h(ROW_H).pl(gutter).pr(14.0)
            .rounded(7.0)
            .bg(if is_hov || is_exp { p.hover } else { kui_ui::hsla(0.0, 0.0, 0.0, 0.0) })
            .cursor_pointer().flex_row().items_center().gap(8.0)
            .child(left_content)
            .child(right_el);
        rows_wrap = rows_wrap.child(row);
    }

    var card = kui_ui::div(ui).w(card_w).rounded(12.0).bg(card_bg)
        .border_1().border_color(card_border).overflow_hidden().flex_col()
        .child(header)
        .child(rows_wrap);

    // Checkpoint snapshot disclosure drawer
    if ac.expanded_idx >= 0 && ac.expanded_idx < n {
        let ecp = ac.checkpoints[ac.expanded_idx];
        let close_id = kui_ui::eid_index(base_eid, 200);
        if ui.was_clicked(close_id) { ac.expanded_idx = -1; }
        let sample_files: const u8[:][4] = [
            "src/pricing/page.tsx",
            "src/pricing/tiers.ts",
            "src/pricing/faq.md",
            "tests/pricing.spec.ts",
        ];
        let show_n = max(1, min(ecp.files, 4));
        var chips = kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(5.0);
        for fi in 0..show_n {
            chips = chips.child(
                kui_ui::div(ui).h(20.0).px_pad(6.0).rounded(5.0).bg(p.chip).flex_row().items_center()
                    .child(kui_ui::text_el(ui, sample_files[fi]).text_size(10.5).text_color(p.text).whitespace_nowrap())
            );
        }
        let insp = kui_ui::div(ui).w_full().px_pad(14.0).py_pad(9.0)
            .border_t_1().border_color(card_border).bg(p.subtle).flex_col().gap(6.0)
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().gap(6.0)
                    .child(kui_ui::text_el(ui, str("#", ecp.id)).text_size(11.5).font_medium().text_color(p.ink))
                    .child(kui_ui::text_el(ui, "·").text_size(11.5).text_color(p.muted))
                    .child(kui_ui::text_el(ui, str("+", format_cents(ecp.cost_cents))).text_size(11.5).font_medium().text_color(p.ink))
                    .child(kui_ui::text_el(ui, "·").text_size(11.5).text_color(p.muted))
                    .child(kui_ui::text_el(ui, format_checkpoint_ms(ecp.at_ms)).text_size(11.5).text_color(p.muted))
                    .child(kui_ui::div(ui).flex_1())
                    .child(u64_icon_btn(ui, close_id, kui::ProIcon.Close, 20.0))
            )
            .child(chips);
        card = card.child(insp);
    }

    kui_ui::div(ui).w_full().flex_row().justify_center().child(card)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let st_base = kui_ui::eid_hash("agent-checkpoints-st");
    let st0 = kui_ui::eid_index(st_base, 0);

    var ac = AgentCheckpoints { .. };
    {
        let r0 .= ui.state_of(st0);
        if r0.initialized {
            ac.rewind_count = r0.int_val;
            ac.rewind_parents_packed = r0.scroll_x as i64;
            ac.expanded_idx = (r0.scroll_y as i64) - 1;
            ac.last_added_at = r0.float_val;
        }
    }

    populate_default_checkpoints(ac);
    let el = render(ui, ac);

    {
        let r0 .= ui.state_of(st0);
        r0.initialized = true;
        r0.int_val = ac.rewind_count;
        r0.scroll_x = ac.rewind_parents_packed;
        r0.scroll_y = ac.expanded_idx + 1;
        r0.float_val = ac.last_added_at;
    }
    el
}
