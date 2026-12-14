// AgentGraph — Living orbital network topology of agents, tools, bidirectional call pulses, and link heat.
// Exact source-to-source pure-K port of KUI registry/src/components/agent_graph.rs.

namespace kui_agent_graph;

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
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

let NETWORK_MARK_SVG: const u8[:] = "<path d=\"M8 8.4 3.2 4M8 8.4l5-4.2M8 8.4l4.4 4\" stroke=\"currentColor\" stroke-width=\"1.3\" stroke-linecap=\"round\" opacity=\"0.55\"/><circle cx=\"8\" cy=\"8.4\" r=\"2.4\" fill=\"currentColor\"/><circle cx=\"3.2\" cy=\"4\" r=\"1.6\" fill=\"currentColor\"/><circle cx=\"13\" cy=\"4.2\" r=\"1.6\" fill=\"currentColor\"/><circle cx=\"12.4\" cy=\"12.4\" r=\"1.6\" fill=\"currentColor\"/>";
let OPERATOR_MARK_SVG: const u8[:] = "<rect x=\"9.2\" y=\"4.2\" width=\"5.4\" height=\"5.4\" rx=\"1.1\" fill=\"currentColor\"/><rect x=\"4.8\" y=\"8.8\" width=\"5.6\" height=\"5.6\" rx=\"1.1\" stroke=\"currentColor\" stroke-width=\"1.7\" fill=\"none\"/>";

enum GraphNodeKind {
    Agent,
    Tool,
    User,
}

enum GraphNodeStatus {
    Idle,
    Working,
    Waiting,
    Error,
    Done,
}

enum GraphCallStatus {
    Pending,
    Ok,
    NeedsYou,
    Error,
}

enum PulseKind {
    Call,
    Answer,
    NeedsYou,
    Failed,
}

enum AgentGraphEvent {
    NodeSelected,
    CallDispatched,
    Approved,
}

struct GraphNode {
    id: const u8[:] = "",
    name: const u8[:] = "",
    short_name: const u8[:] = "",
    kind: GraphNodeKind = GraphNodeKind.Agent,
    detail: const u8[:] = "",
    status: GraphNodeStatus = GraphNodeStatus.Working,
    doing: const u8[:] = "",
    ask: const u8[:] = "",
    cost_cents: i64 = 0,
    lead: bool = false,
    nx: f32 = 0.50,
    ny: f32 = 0.50,
}

struct GraphCall {
    id: const u8[:] = "",
    from: const u8[:] = "",
    to: const u8[:] = "",
    status: GraphCallStatus = GraphCallStatus.Pending,
    label: const u8[:] = "",
    ms: i64 = -1,
}

struct GraphEdge {
    a: const u8[:] = "",
    b: const u8[:] = "",
    heat: f32 = 0.0,
}

struct LivePulse {
    from: const u8[:] = "",
    to: const u8[:] = "",
    kind: PulseKind = PulseKind.Call,
    phase: f32 = 0.0,
}

struct NodeRipple {
    node_id: const u8[:] = "",
    kind: PulseKind = PulseKind.Call,
    progress: f32 = 0.0,
}

root struct AgentGraph {
    id_str: const u8[:] = "agent-graph",
    nodes: GraphNode[>..] = [],
    edges: GraphEdge[>..] = [],
    calls: GraphCall[>..] = [],
    pulses: LivePulse[>..] = [],
    ripples: NodeRipple[>..] = [],
    selected_idx: i64 = -1,
    hovered_idx: i64 = -1,
    burst_count: i64 = 0,
    writer_decision: i64 = 0, // 0=Waiting, 1=Approved (Working), 2=Declined (Idle)
    auto_traffic: bool = true,
    loading: bool = false,
    empty: bool = false,
    toast_kind: i64 = 0, // 0=none, 1=approved, 2=declined
    toast_started: f32 = -10.0,
}

fn status_label(ui: const kui_ui::Ui&, st: GraphNodeStatus) -> const u8[:] {
    match st {
        Idle => kui::tr(ui, "Idle", "空闲"),
        Working => kui::tr(ui, "Working", "运行中"),
        Waiting => kui::tr(ui, "Needs you", "待确认"),
        Error => kui::tr(ui, "Failed", "失败"),
        Done => kui::tr(ui, "Done", "已完成"),
    }
}

fn tr_graph_name(ui: const kui_ui::Ui&, id: const u8[:], fallback: const u8[:]) -> const u8[:] {
    if id == "lead" { return kui::tr(ui, "Orchestrator", "主控编排器"); }
    if id == "research" { return kui::tr(ui, "Researcher", "调研智能体"); }
    if id == "analyst" { return kui::tr(ui, "Analyst", "分析智能体"); }
    if id == "coder" { return kui::tr(ui, "Coder", "编码智能体"); }
    if id == "writer" { return kui::tr(ui, "Writer", "文案智能体"); }
    if id == "web" { return kui::tr(ui, "Web search", "网页检索"); }
    if id == "db" { return kui::tr(ui, "Database", "数据库"); }
    if id == "you" { return kui::tr(ui, "You", "你"); }
    fallback
}

fn format_usd_cents(cents: i64) -> u8[..24] {
    let dollars = cents / 100;
    let rem = cents % 100;
    var out: u8[..24] = [];
    out.append(str("$", dollars, ".", if rem < 10 { "0" } else { "" }, rem));
    out
}

fn populate_default_graph(g: AgentGraph&, id: const u8[:], burst_count: i64, writer_decision: i64, ui: const kui_ui::Ui&) {
    g.id_str = id;
    g.burst_count = burst_count;
    g.writer_decision = writer_decision;

    let w_status = if writer_decision == 1 {
        GraphNodeStatus.Working
    } else if writer_decision == 2 {
        GraphNodeStatus.Idle
    } else {
        GraphNodeStatus.Waiting
    };
    let w_doing = if writer_decision == 1 {
        kui::tr(ui, "Publishing approved enterprise copy to Notion", "正在将已批准的企业版文案同步至 Notion")
    } else if writer_decision == 2 {
        kui::tr(ui, "Paused awaiting revised wording", "已暂停，等待修订文案")
    } else {
        kui::tr(ui, "Drafting enterprise tier SLA & security copy.", "正在起草企业版 SLA 与安全合规文案。")
    };
    let w_ask = if writer_decision == 0 {
        kui::tr(
            ui,
            "Approve publishing the 99.99% enterprise SLA commitment to the Notion launch spec?",
            "是否批准将 99.99% 企业版 SLA 承诺发布到 Notion 上线规格文档？",
        )
    } else {
        ""
    };

    // Exact upstream 12-node orbital layout (5 agents + 6 tools + 1 human operator)
    g.nodes.push(GraphNode {
        id: "lead", name: "Orchestrator", short_name: "Lead",
        kind: GraphNodeKind.Agent, detail: "Opus 5.5",
        status: GraphNodeStatus.Working,
        doing: kui::tr(ui, "Coordinating four specialist agents across the pricing launch.", "正在协调四个专职智能体推进新版定价页上线。"),
        cost_cents: 8 + (burst_count / 5),
        lead: true, nx: 0.50, ny: 0.50,
    });
    g.nodes.push(GraphNode {
        id: "research", name: "Researcher", short_name: "Research",
        kind: GraphNodeKind.Agent, detail: "Sonnet 5.5",
        status: GraphNodeStatus.Working,
        doing: kui::tr(ui, "Reading the pricing pages of five competitors.", "正在采集并对比五家竞品的公开定价页面。"),
        cost_cents: 4 + ((burst_count + 4) / 5) + ((burst_count + 3) / 5),
        lead: false, nx: 0.64, ny: 0.35,
    });
    g.nodes.push(GraphNode {
        id: "analyst", name: "Analyst", short_name: "Analyst",
        kind: GraphNodeKind.Agent, detail: "Gemini 3.8 Pro",
        status: GraphNodeStatus.Working,
        doing: kui::tr(ui, "Counting seats and upgrades per plan in warehouse.", "正在统计数仓中各套餐档位的席位与升级转化。"),
        cost_cents: 3 + ((burst_count + 1) / 5),
        lead: false, nx: 0.64, ny: 0.66,
    });
    g.nodes.push(GraphNode {
        id: "coder", name: "Coder", short_name: "Coder",
        kind: GraphNodeKind.Agent, detail: "GPT-6 Sol",
        status: GraphNodeStatus.Working,
        doing: kui::tr(ui, "Building the pricing page on a feature branch.", "正在特性分支上构建新版定价页面与结账交互。"),
        cost_cents: 3 + ((burst_count + 2) / 5),
        lead: false, nx: 0.36, ny: 0.66,
    });
    g.nodes.push(GraphNode {
        id: "writer", name: "Writer", short_name: "Writer",
        kind: GraphNodeKind.Agent, detail: "Opus 5.5",
        status: w_status,
        doing: w_doing,
        ask: w_ask,
        cost_cents: 2 + (if writer_decision != 0 { 2 } else { 0 }),
        lead: false, nx: 0.36, ny: 0.35,
    });
    g.nodes.push(GraphNode {
        id: "web", name: "Web search", short_name: "Search",
        kind: GraphNodeKind.Tool, detail: kui::tr(ui, "Search tool", "网页检索工具"),
        status: GraphNodeStatus.Idle,
        doing: kui::tr(ui, "Live web indexing & competitor page extraction.", "实时网页索引与竞品定价页面结构提取。"),
        nx: 0.85, ny: 0.35,
    });
    g.nodes.push(GraphNode {
        id: "notion", name: "Notion", short_name: "Notion",
        kind: GraphNodeKind.Tool, detail: kui::tr(ui, "Workspace docs", "协作文档库"),
        status: GraphNodeStatus.Idle,
        doing: kui::tr(ui, "Launch spec & tier matrix documents.", "维护上线规格文档与套餐对比矩阵。"),
        nx: 0.64, ny: 0.14,
    });
    g.nodes.push(GraphNode {
        id: "hubspot", name: "HubSpot", short_name: "HubSpot",
        kind: GraphNodeKind.Tool, detail: "CRM",
        status: GraphNodeStatus.Idle,
        doing: kui::tr(ui, "Enterprise pipeline & deal stage lookups.", "查询企业客户商机阶段与年框报价记录。"),
        nx: 0.85, ny: 0.66,
    });
    g.nodes.push(GraphNode {
        id: "db", name: "Database", short_name: "DB",
        kind: GraphNodeKind.Tool, detail: kui::tr(ui, "Analytics SQL", "分析数据库"),
        status: GraphNodeStatus.Idle,
        doing: kui::tr(ui, "Read-only billing & seat telemetry replica.", "只读计费与席位遥测分析副本。"),
        nx: 0.64, ny: 0.86,
    });
    g.nodes.push(GraphNode {
        id: "github", name: "GitHub", short_name: "GitHub",
        kind: GraphNodeKind.Tool, detail: kui::tr(ui, "Repository", "代码仓库"),
        status: GraphNodeStatus.Idle,
        doing: kui::tr(ui, "Pull requests, checks, and preview deploys.", "拉取请求、自动化检查与预览环境部署。"),
        nx: 0.28, ny: 0.84,
    });
    g.nodes.push(GraphNode {
        id: "slack", name: "Slack", short_name: "Slack",
        kind: GraphNodeKind.Tool, detail: "#launch-pricing",
        status: GraphNodeStatus.Idle,
        doing: kui::tr(ui, "Team release channel notifications.", "发布频道团队通知与评审提醒。"),
        nx: 0.11, ny: 0.35,
    });
    g.nodes.push(GraphNode {
        id: "you", name: "You", short_name: "You",
        kind: GraphNodeKind.User, detail: kui::tr(ui, "Operator", "负责人"),
        status: GraphNodeStatus.Idle,
        doing: kui::tr(ui, "Requested the pricing page launch and approves external commits.", "发起了定价页改版任务，负责审批对外发布动作。"),
        nx: 0.28, ny: 0.16,
    });

    // Exact upstream 14 undirected circuit edges with initial heat
    let extra_heat = min(1.8, (burst_count as f32) * 0.25);
    g.edges.push(GraphEdge { a: "you", b: "lead", heat: 0.0 });
    g.edges.push(GraphEdge { a: "lead", b: "research", heat: 2.4 + extra_heat * 0.4 });
    g.edges.push(GraphEdge { a: "lead", b: "analyst", heat: 0.2 + extra_heat * 0.3 });
    g.edges.push(GraphEdge { a: "lead", b: "coder", heat: 0.2 });
    g.edges.push(GraphEdge { a: "lead", b: "writer", heat: 0.0 });
    g.edges.push(GraphEdge { a: "lead", b: "slack", heat: 0.0 });
    g.edges.push(GraphEdge { a: "research", b: "web", heat: 3.2 + extra_heat });
    g.edges.push(GraphEdge { a: "research", b: "notion", heat: 0.0 });
    g.edges.push(GraphEdge { a: "analyst", b: "hubspot", heat: 0.0 });
    g.edges.push(GraphEdge { a: "analyst", b: "db", heat: 1.8 + extra_heat * 0.5 });
    g.edges.push(GraphEdge { a: "coder", b: "github", heat: 2.0 + extra_heat * 0.5 });
    g.edges.push(GraphEdge { a: "writer", b: "notion", heat: 0.0 });
    g.edges.push(GraphEdge { a: "writer", b: "slack", heat: 0.0 });
    g.edges.push(GraphEdge { a: "writer", b: "you", heat: 0.0 });

    // Exact upstream 9 initial calls + burst calls
    g.calls.push(GraphCall { id: "c1", from: "you", to: "lead", status: GraphCallStatus.Ok, label: "Launch pricing page", ms: 120 });
    g.calls.push(GraphCall { id: "c2", from: "lead", to: "research", status: GraphCallStatus.Ok, label: "Compare 5 competitors", ms: 340 });
    g.calls.push(GraphCall { id: "c3", from: "research", to: "web", status: GraphCallStatus.Ok, label: "pricing linear.app", ms: 820 });
    g.calls.push(GraphCall { id: "c4", from: "research", to: "web", status: GraphCallStatus.Ok, label: "pricing vercel.com", ms: 760 });
    g.calls.push(GraphCall { id: "c5", from: "lead", to: "analyst", status: GraphCallStatus.Ok, label: "Count seats per tier", ms: 280 });
    g.calls.push(GraphCall { id: "c6", from: "analyst", to: "db", status: GraphCallStatus.Ok, label: "SELECT seats, plan", ms: 195 });
    g.calls.push(GraphCall { id: "c7", from: "lead", to: "coder", status: GraphCallStatus.Ok, label: "Scaffold pricing grid", ms: 310 });
    g.calls.push(GraphCall { id: "c8", from: "coder", to: "github", status: GraphCallStatus.Ok, label: "open PR #418", ms: 450 });
    g.calls.push(GraphCall {
        id: "c9", from: "writer", to: "you",
        status: if writer_decision == 1 { GraphCallStatus.Ok } else if writer_decision == 2 { GraphCallStatus.Error } else { GraphCallStatus.NeedsYou },
        label: "Approve enterprise SLA?",
        ms: if writer_decision == 1 { 210 } else { -1 },
    });

    let b_cap = min(burst_count, 15);
    for bi in 0..b_cap {
        let m = bi % 5;
        if m == 0 {
            g.calls.push(GraphCall { id: "b0", from: "research", to: "web", status: GraphCallStatus.Pending, label: "pricing figma.com/enterprise", ms: -1 });
        } else if m == 1 {
            g.calls.push(GraphCall { id: "b1", from: "research", to: "web", status: GraphCallStatus.Ok, label: "200 OK · 5 tiers parsed", ms: 640 });
        } else if m == 2 {
            g.calls.push(GraphCall { id: "b2", from: "coder", to: "github", status: GraphCallStatus.Ok, label: "push feat/pricing-grid", ms: 410 });
        } else if m == 3 {
            g.calls.push(GraphCall { id: "b3", from: "analyst", to: "db", status: GraphCallStatus.Ok, label: "SELECT plan, seats FROM orgs", ms: 190 });
        } else {
            g.calls.push(GraphCall { id: "b4", from: "lead", to: "analyst", status: GraphCallStatus.Pending, label: "Validate annual ARPU lift", ms: -1 });
        }
    }
}

fn find_node_idx(g: const AgentGraph&, id: const u8[:]) -> i64 {
    for i in 0..g.nodes.len {
        if g.nodes[i].id == id { return i; }
    }
    -1
}

fn is_neighbor(g: const AgentGraph&, focus_idx: i64, node_idx: i64) -> bool {
    if focus_idx < 0 || focus_idx >= g.nodes.len { return true; }
    if focus_idx == node_idx { return true; }
    let fid = g.nodes[focus_idx].id;
    let nid = g.nodes[node_idx].id;
    for e in g.edges {
        if (e.a == fid && e.b == nid) || (e.b == fid && e.a == nid) { return true; }
    }
    false
}

// Build single clean L-bend circuit polyline with quadratic rounded corner (vertical first, horizontal out)
fn build_circuit_polyline(x0: f32, y0: f32, x1: f32, y1: f32, radius: f32) -> kgpui::Point[>..] {
    var pts: kgpui::Point[>..] = [];
    let dx = x1 - x0;
    let dy = y1 - y0;
    if abs(dx) < 2.5 || abs(dy) < 2.5 {
        for i in 0..17 {
            let t = (i as f32) / 16.0;
            pts.push(kui_ui::point(x0 + dx * t, y0 + dy * t));
        }
        return pts;
    }
    let r = max(1.0, min(radius, min(abs(dx) * 0.45, abs(dy) * 0.45)));
    let sx: f32 = if dx > 0.0 { 1.0 } else { -1.0 };
    let sy: f32 = if dy > 0.0 { 1.0 } else { -1.0 };
    let bx = x0;
    let by = y1 - sy * r;
    let dxp = x0 + sx * r;
    let dyp = y1;
    for k in 0..9 {
        let u = (k as f32) / 8.0;
        pts.push(kui_ui::point(x0, y0 + (by - y0) * u));
    }
    for k in 1..7 {
        let u = (k as f32) / 6.0;
        let inv = 1.0 - u;
        let px_v = inv * inv * bx + 2.0 * inv * u * x0 + u * u * dxp;
        let py_v = inv * inv * by + 2.0 * inv * u * y1 + u * u * dyp;
        pts.push(kui_ui::point(px_v, py_v));
    }
    for k in 1..11 {
        let u = (k as f32) / 10.0;
        pts.push(kui_ui::point(dxp + (x1 - dxp) * u, dyp));
    }
    pts
}

fn paint_polyline_streak(
    dl: kui_ui::DrawList&,
    pts: const kgpui::Point[:],
    u: f32,
    col: kgpui::Hsla,
    hollow_head: bool,
    card_bg: kgpui::Hsla,
) {
    if pts.len < 2 { return; }
    let n = (pts.len - 1) as f32;
    let head = u * n;
    let tail_span = max(3.0, n * 0.28);
    var seg = kui_ui::PathBuilder { .. };
    for i in 0..(pts.len - 1) {
        let pos = (i as f32) + 0.5;
        let behind = head - pos;
        if behind >= -0.6 && behind <= tail_span {
            let falloff = if behind < 0.0 {
                kui_ui::clamp01(1.0 + behind / 0.6)
            } else {
                kui_ui::clamp01(1.0 - behind / tail_span)
            };
            let alpha = falloff * falloff;
            seg.reset();
            seg.move_to(pts[i]);
            seg.line_to(pts[i + 1]);
            seg.stroke_into(dl, 2.2 + 1.0 * alpha, col.opacity(alpha), true);
        }
    }
    var idx = floor(head) as i64;
    if idx < 0 { idx = 0; }
    if idx > pts.len - 2 { idx = pts.len - 2; }
    let frac = kui_ui::clamp01(head - idx);
    let hx = pts[idx].x + (pts[idx + 1].x - pts[idx].x) * frac;
    let hy = pts[idx].y + (pts[idx + 1].y - pts[idx].y) * frac;
    let r: f32 = if hollow_head { 3.6 } else { 3.1 };
    seg.reset();
    seg.add_circle(hx, hy, r, 14);
    seg.fill_into(dl, col);
    if hollow_head {
        seg.reset();
        seg.add_circle(hx, hy, 1.8, 12);
        seg.fill_into(dl, card_bg);
    }
}

fn render_node_glyph(ui: kui_ui::Ui&, node: const GraphNode&, side: f32, p: kui::ProPalette) -> kui_ui::El {
    match node.kind {
        User => kui_ui::svg_el(ui, OPERATOR_MARK_SVG, side, 20.0, p.on_primary),
        Agent => {
            if kui::contains_ci(node.detail, "opus") || kui::contains_ci(node.detail, "sonnet") || kui::contains_ci(node.detail, "claude") {
                return kui::brand_mark_el(ui, kui::BrandMark.Claude, side, p.ink);
            }
            if kui::contains_ci(node.detail, "gemini") {
                return kui::brand_mark_el(ui, kui::BrandMark.Gemini, side, p.ink);
            }
            kui::brand_mark_el(ui, kui::BrandMark.OpenAi, side, p.ink)
        },
        Tool => {
            if node.id == "web" || kui::contains_ci(node.name, "search") {
                return kui::pro_icon(ui, kui::ProIcon.Search, side, p.blue);
            }
            if node.id == "db" || kui::contains_ci(node.name, "database") {
                return kui::pro_icon(ui, kui::ProIcon.Database, side, p.teal);
            }
            let bm, ok = kui::infer_app_brand(node.name);
            if ok { return kui::brand_mark_el(ui, bm, side, p.ink); }
            kui::pro_icon(ui, kui::ProIcon.Terminal, side, p.ink)
        },
    }
}

fn render_network_canvas(
    ui: kui_ui::Ui&,
    g: const AgentGraph&,
    p: kui::ProPalette,
    stage_w: f32,
    stage_h: f32,
    focus_idx: i64,
    now_s: f32,
    reduced: bool,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let fid = if focus_idx >= 0 && focus_idx < g.nodes.len { g.nodes[focus_idx].id } else { "" };

    for e in g.edges {
        let ia = find_node_idx(g, e.a);
        let ib = find_node_idx(g, e.b);
        if ia < 0 || ib < 0 { continue; }
        let na = g.nodes[ia];
        let nb = g.nodes[ib];
        let x0 = na.nx * stage_w;
        let y0 = na.ny * stage_h;
        let x1 = nb.nx * stage_w;
        let y1 = nb.ny * stage_h;
        let pts = build_circuit_polyline(x0, y0, x1, y1, 8.0);
        let near = fid.len == 0 || e.a == fid || e.b == fid;
        let vis: f32 = if near { 1.0 } else { 0.22 };
        let spot: f32 = if fid.len > 0 && near { 1.0 } else { 0.0 };
        let stroke_w = clamp(1.25 + e.heat * 0.42 + 0.48 * spot, 1.25, 3.4);

        let is_ask = na.status == GraphNodeStatus.Waiting || nb.status == GraphNodeStatus.Waiting;
        let is_err = na.status == GraphNodeStatus.Error || nb.status == GraphNodeStatus.Error;
        let rest_col = if is_err {
            p.red.opacity(0.76 * vis)
        } else if is_ask {
            p.amber.opacity(0.68 * vis)
        } else if e.heat > 0.3 {
            p.blue.opacity(clamp(0.24 + e.heat * 0.11, 0.24, 0.66) * vis)
        } else {
            p.line_strong.opacity(0.92 * vis)
        };
        let spot_col = if is_err {
            p.red.opacity(0.90)
        } else if is_ask {
            p.amber.opacity(0.86)
        } else {
            p.blue.opacity(0.82)
        };
        let edge_col = kui::pro_mix_color(rest_col, spot_col, spot * 0.65);

        pb.reset();
        for i in 0..pts.len {
            if i == 0 { pb.move_to(pts[i]); } else { pb.line_to(pts[i]); }
        }
        pb.stroke_into(dl, stroke_w + 1.2, edge_col.opacity(edge_col.a * 0.20), false);
        pb.stroke_into(dl, stroke_w, edge_col, false);
    }

    if !reduced && g.auto_traffic {
        // Traveling pulses (Call, Answer, NeedsYou) along live circuit links
        let p_a = (now_s * 0.88 - floor(now_s * 0.88));
        let p_b = ((now_s * 0.78 + 0.36) - floor(now_s * 0.78 + 0.36));
        let p_c = ((now_s * 0.68 + 0.65) - floor(now_s * 0.68 + 0.65));
        let p_d = ((now_s * 0.82 + 0.18) - floor(now_s * 0.82 + 0.18));

        let ia1 = find_node_idx(g, "research");
        let ib1 = find_node_idx(g, "web");
        if ia1 >= 0 && ib1 >= 0 {
            let pts1 = build_circuit_polyline(g.nodes[ia1].nx * stage_w, g.nodes[ia1].ny * stage_h, g.nodes[ib1].nx * stage_w, g.nodes[ib1].ny * stage_h, 8.0);
            paint_polyline_streak(dl, pts1, kui::pro_ease(p_a), p.blue, false, p.card);
        }
        let ia2 = find_node_idx(g, "db");
        let ib2 = find_node_idx(g, "analyst");
        if ia2 >= 0 && ib2 >= 0 {
            let pts2 = build_circuit_polyline(g.nodes[ia2].nx * stage_w, g.nodes[ia2].ny * stage_h, g.nodes[ib2].nx * stage_w, g.nodes[ib2].ny * stage_h, 8.0);
            paint_polyline_streak(dl, pts2, kui::pro_ease(p_b), p.green, true, p.card);
        }
        let ia3 = find_node_idx(g, "coder");
        let ib3 = find_node_idx(g, "github");
        if ia3 >= 0 && ib3 >= 0 {
            let pts3 = build_circuit_polyline(g.nodes[ia3].nx * stage_w, g.nodes[ia3].ny * stage_h, g.nodes[ib3].nx * stage_w, g.nodes[ib3].ny * stage_h, 8.0);
            paint_polyline_streak(dl, pts3, kui::pro_ease(p_d), p.blue, false, p.card);
        }
        let iw = find_node_idx(g, "writer");
        let iy = find_node_idx(g, "you");
        if iw >= 0 && iy >= 0 && g.nodes[iw].status == GraphNodeStatus.Waiting {
            let pts4 = build_circuit_polyline(g.nodes[iw].nx * stage_w, g.nodes[iw].ny * stage_h, g.nodes[iy].nx * stage_w, g.nodes[iy].ny * stage_h, 8.0);
            paint_polyline_streak(dl, pts4, kui::pro_ease(p_c), p.amber, false, p.card);
        }

        // Subtle landing ripple when a pulse completes
        if p_a > 0.85 && ib1 >= 0 {
            let rt = (p_a - 0.85) / 0.15;
            let rad = 18.0 + 14.0 * kui::pro_ease(rt);
            pb.reset();
            pb.add_rounded_rect(g.nodes[ib1].nx * stage_w - rad, g.nodes[ib1].ny * stage_h - rad, rad * 2.0, rad * 2.0, rad * 0.45, rad * 0.45);
            pb.stroke_into(dl, 1.2, p.blue.opacity((1.0 - rt) * 0.45), true);
        }
    }

    kui_ui::canvas_el(ui, stage_w, stage_h, dl.vertices)
}

fn legend_streak_item(ui: kui_ui::Ui&, p: kui::ProPalette, label: const u8[:], c: kgpui::Hsla) -> kui_ui::El {
    kui_ui::div(ui).flex_row().items_center().gap(6.0).flex_none()
        .child(
            kui_ui::div(ui).w(18.0).h(2.5).rounded_full()
                .bg_gradient(c.with_alpha(0.12), c, 1.57)
        )
        .child(kui_ui::text_el(ui, label).text_size(11.0).text_color(p.muted).whitespace_nowrap())
}

fn render_node_dialog(
    ui: kui_ui::Ui&,
    g: const AgentGraph&,
    node_idx: i64,
    p: kui::ProPalette,
    base: u64,
) -> kui_ui::El {
    let node = g.nodes[node_idx];
    let disp_name = tr_graph_name(ui, node.id, node.name);
    let eid_scrim = kui_ui::eid_index(base, 80);
    let eid_card = kui_ui::eid_index(base, 81);
    let eid_close = kui_ui::eid_index(base, 82);
    let eid_decline = kui_ui::eid_index(base, 83);
    let eid_approve = kui_ui::eid_index(base, 84);

    let pill_bg = match node.status {
        Working => p.accent_soft,
        Waiting => p.amber_soft,
        Error => p.red_soft,
        Done => p.green_soft,
        Idle => p.chip,
    };
    let pill_fg = match node.status {
        Working => p.blue,
        Waiting => p.amber_ink,
        Error => p.red_ink,
        Done => p.green_ink,
        Idle => p.muted,
    };

    var top_row = kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0)
        .child(
            kui_ui::div(ui).size(30.0).rounded(8.0).bg(p.subtle).border_1().border_color(p.line).flex_none()
                .flex_row().items_center().justify_center()
                .child(render_node_glyph(ui, node, 17.0, p))
        )
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                .child(kui_ui::text_el(ui, disp_name).text_size(13.5).font_semibold().text_color(p.strong).truncate())
                .child(kui_ui::text_el(ui, node.detail).text_size(11.5).text_color(p.muted).truncate())
        );

    if node.kind == GraphNodeKind.Agent {
        top_row = top_row.child(
            kui_ui::div(ui).h(20.0).px_pad(7.0).rounded(5.0).bg(pill_bg).flex_none()
                .flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, status_label(ui, node.status)).text_size(11.0).font_medium().text_color(pill_fg).whitespace_nowrap())
        );
    }

    top_row = top_row.child(
        kui_ui::div(ui).id_u64(eid_close).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Close inspector", "关闭节点详情")).tab_index(0)
            .size(24.0).rounded(6.0).hover_bg(p.hover).cursor_pointer().flex_none()
            .flex_row().items_center().justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.Close, 13.0, p.muted))
    );

    var card = kui_ui::div(ui).id_u64(eid_card).role(kgpui::Role.Dialog).aria_label(disp_name)
        .w(328.0).max_w(340.0).rounded(10.0).bg(p.card).border_1().border_color(p.line_strong).shadow_lg().p(12.0)
        .flex_col().gap(9.0)
        .child(top_row);

    if node.doing.len > 0 {
        card = card.child(kui_ui::text_el(ui, node.doing).text_size(12.0).text_color(p.text));
    }

    if node.status == GraphNodeStatus.Waiting && node.ask.len > 0 {
        card = card
            .child(
                kui_ui::div(ui).w_full().p(8.0).rounded(7.0).bg(p.amber_soft)
                    .child(kui_ui::text_el(ui, node.ask).text_size(12.0).text_color(p.amber_ink))
            )
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_end().gap(6.0)
                    .child(
                        kui_ui::div(ui).id_u64(eid_decline).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Decline", "拒绝")).tab_index(0)
                            .h(28.0).px_pad(10.0).rounded(7.0).bg(p.panel).border_1().border_color(p.line_strong).hover_bg(p.hover).cursor_pointer()
                            .flex_row().items_center().justify_center()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Decline", "拒绝")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                    )
                    .child(
                        kui_ui::div(ui).id_u64(eid_approve).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Approve", "批准")).tab_index(0)
                            .h(28.0).px_pad(11.0).rounded(7.0).bg(p.primary).cursor_pointer()
                            .flex_row().items_center().justify_center().gap(5.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Check, 12.0, p.on_primary))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Approve", "批准")).text_size(12.0).font_medium().text_color(p.on_primary).whitespace_nowrap())
                    )
            );
    }

    // Up to 4 most recent calls involving this node
    var rel_count: i64 = 0;
    var shown: i64 = 0;
    var list = kui_ui::div(ui).w_full().border_t_1().border_b_1().border_color(p.line).flex_col();
    var ci: i64 = g.calls.len - 1;
    while ci >= 0 {
        let c = g.calls[ci];
        if c.from == node.id || c.to == node.id {
            rel_count += 1;
            if shown < 4 {
                let outgoing = c.from == node.id;
                let peer_id = if outgoing { c.to } else { c.from };
                let p_idx = find_node_idx(g, peer_id);
                let peer_name = if p_idx >= 0 { tr_graph_name(ui, g.nodes[p_idx].id, g.nodes[p_idx].name) } else { peer_id };
                var r_buf: u8[..24] = [];
                match c.status {
                    Pending => { r_buf.append(kui::tr(ui, "Calling…", "调用中…")); },
                    Error => { r_buf.append(kui::tr(ui, "Failed", "失败")); },
                    NeedsYou => { r_buf.append(kui::tr(ui, "Needs you", "待确认")); },
                    Ok => {
                        if c.ms >= 0 { r_buf.append(str(c.ms, "ms")); } else { r_buf.append("OK"); }
                    },
                }
                let r_col = match c.status {
                    Pending => p.blue,
                    Error => p.red_ink,
                    NeedsYou => p.amber_ink,
                    Ok => p.muted,
                };
                var row = kui_ui::div(ui).w_full().h(28.0).flex_row().items_center().gap(6.0);
                if shown > 0 { row = row.border_t_1().border_color(p.line_soft); }
                row = row
                    .child(kui::pro_icon(ui, if outgoing { kui::ProIcon.ArrowRight } else { kui::ProIcon.ArrowLeft }, 11.0, p.faint))
                    .child(kui_ui::text_el(ui, peer_name).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap())
                    .child(kui_ui::text_el(ui, c.label).flex_1().min_w(0.0).text_size(11.5).text_color(p.muted).truncate())
                    .child(kui_ui::text_el(ui, r_buf).flex_none().text_size(11.0).font_mono().text_color(r_col).whitespace_nowrap());
                list = list.child(row);
                shown += 1;
            }
        }
        ci -= 1;
    }
    if shown > 0 {
        card = card.child(list);
    }

    var foot = kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
        .child(kui_ui::text_el(ui, str(rel_count, " ", kui::tr(ui, "recent calls", "次近期调用"))).text_size(11.5).text_color(p.muted).whitespace_nowrap());
    if node.cost_cents > 0 {
        let cb = format_usd_cents(node.cost_cents);
        foot = foot.child(kui_ui::text_el(ui, cb).text_size(11.5).font_mono().font_medium().text_color(p.ink).whitespace_nowrap());
    }
    card = card.child(foot);

    let scrim_a: f32 = if p.dark { 0.45 } else { 0.20 };
    kui_ui::div(ui).id_u64(eid_scrim).absolute().inset_0().z_index(20)
        .bg(kgpui::hsla(0.0, 0.0, 0.0, scrim_a))
        .flex_row().items_center().justify_center().p(16.0)
        .child(card)
}

fn render(g: AgentGraph&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(g.id_str);
    let eid_burst = kui_ui::eid_index(base, 1);
    let eid_wait_chip = kui_ui::eid_index(base, 2);
    let eid_scrim = kui_ui::eid_index(base, 80);
    let eid_close = kui_ui::eid_index(base, 82);
    let eid_decline = kui_ui::eid_index(base, 83);
    let eid_approve = kui_ui::eid_index(base, 84);

    let now_s = (kui_ui::now_secs() - floor(kui_ui::now_secs() / 3600.0) * 3600.0) as f32;

    // Keyboard Escape closes node inspector
    if g.selected_idx >= 0 && ui.key_pressed_named("Escape") {
        g.selected_idx = -1;
    }
    if ui.was_clicked(eid_burst) {
        g.burst_count += 1;
    }
    if ui.was_clicked(eid_wait_chip) {
        let wi = find_node_idx(g, "writer");
        if wi >= 0 { g.selected_idx = wi; }
    }
    if ui.was_clicked(eid_close) || ui.was_clicked(eid_scrim) {
        g.selected_idx = -1;
    }
    if ui.was_clicked(eid_approve) {
        g.writer_decision = 1;
        g.selected_idx = -1;
        g.toast_kind = 1;
        g.toast_started = now_s;
    }
    if ui.was_clicked(eid_decline) {
        g.writer_decision = 2;
        g.selected_idx = -1;
        g.toast_kind = 2;
        g.toast_started = now_s;
    }

    // Check clicks & hover on all 12 nodes
    g.hovered_idx = -1;
    for i in 0..g.nodes.len {
        let nid = kui_ui::eid_index(base, 20 + i);
        if ui.was_clicked(nid) {
            g.selected_idx = if g.selected_idx == i { -1 } else { i };
        }
        if ui.is_hovered(nid) {
            g.hovered_idx = i;
        }
    }

    // Re-sync writer node status if approved/declined this frame
    if g.writer_decision != 0 {
        let wi = find_node_idx(g, "writer");
        if wi >= 0 {
            g.nodes[wi].status = if g.writer_decision == 1 { GraphNodeStatus.Working } else { GraphNodeStatus.Idle };
            g.nodes[wi].ask = "";
        }
    }

    var agent_cnt: i64 = 0;
    var tool_cnt: i64 = 0;
    var wait_cnt: i64 = 0;
    var total_cents: i64 = 0;
    for n in g.nodes {
        if n.kind == GraphNodeKind.Agent { agent_cnt += 1; }
        if n.kind == GraphNodeKind.Tool { tool_cnt += 1; }
        if n.status == GraphNodeStatus.Waiting { wait_cnt += 1; }
        total_cents += n.cost_cents;
    }
    let cost_buf = format_usd_cents(total_cents);
    let cpm = g.calls.len;

    let stage_w: f32 = clamp(ui.viewport_w - 32.0, 740.0, 960.0);
    let narrow = stage_w < 540.0;
    let stage_h: f32 = clamp(ui.viewport_h - 118.0, 340.0, 470.0);

    var hdr_left = kui_ui::div(ui).flex_row().items_center().gap(8.0).flex_none()
        .child(kui_ui::svg_el(ui, NETWORK_MARK_SVG, 16.0, 16.0, p.blue))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Agent graph", "智能体调用拓扑")).text_size(14.0).font_semibold().text_color(p.strong).whitespace_nowrap());

    if wait_cnt > 0 {
        let wait_lbl = str(wait_cnt, " ", kui::tr(ui, "needs you", "待确认"));
        hdr_left = hdr_left.child(
            kui_ui::div(ui).id_u64(eid_wait_chip).role(kgpui::Role.Button).aria_label(wait_lbl).tab_index(0)
                .h(23.0).px_pad(8.0).rounded(6.0).bg(p.amber_soft).border_1().border_color(p.amber.opacity(0.28)).hover_bg(p.amber.opacity(0.22)).cursor_pointer().flex_none()
                .flex_row().items_center().justify_center().gap(4.5)
                .child(kui::pro_icon(ui, kui::ProIcon.Clock, 11.5, p.amber_ink))
                .child(kui_ui::text_el(ui, wait_lbl).text_size(11.5).font_medium().text_color(p.amber_ink).whitespace_nowrap())
        );
    }

    let header = kui_ui::div(ui).w(stage_w).px_pad(2.0).flex_row().items_center().justify_between().gap(8.0)
        .child(hdr_left)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(10.0).flex_none()
                .child(
                    kui_ui::div(ui).id_u64(eid_burst).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Send burst", "发送调用簇")).tab_index(0)
                        .h(29.0).px_pad(10.0).rounded(7.0).bg(p.card).border_1().border_color(p.line_strong).hover_bg(p.chip_hover).cursor_pointer().flex_none()
                        .flex_row().items_center().justify_center().gap(5.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Bolt, 12.5, p.ink))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Send burst", "发送调用簇")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                )
                .child(kui_ui::text_el(ui, str(agent_cnt, " ", kui::tr(ui, "agents", "个智能体"))).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                .child(kui_ui::text_el(ui, str(tool_cnt, " ", kui::tr(ui, "tools", "个工具"))).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                .child(kui_ui::text_el(ui, str(cpm, " ", kui::tr(ui, "calls/min", "次调用/分"))).text_size(12.0).font_mono().text_color(p.ink).whitespace_nowrap())
                .child(kui_ui::text_el(ui, cost_buf).text_size(12.0).font_mono().font_semibold().text_color(p.strong).whitespace_nowrap())
        );

    let breathe: f32 = if rm { 0.5 } else { 0.5 + 0.5 * sin(now_s * 2.2) };
    if !rm && g.auto_traffic { ui.request_animation_frame(); }

    let focus_idx = if g.hovered_idx >= 0 { g.hovered_idx } else { g.selected_idx };

    var canvas_box = kui_ui::div(ui).w(stage_w).h(stage_h).relative()
        .child(
            kui_ui::radial_glow_el(ui, stage_w * 0.44, stage_h * 0.66, kui_ui::rgb(0x4f6dff).with_alpha(if p.dark { 0.14 } else { 0.08 }))
                .absolute().left(stage_w * 0.28).top(stage_h * 0.17)
        )
        .child(render_network_canvas(ui, g, p, stage_w, stage_h, focus_idx, now_s, rm));

    let dark_tile = kui_ui::rgb(0x242428);
    let light_tile = kui_ui::rgb(0xffffff);
    let base_tile_bg = if p.dark { dark_tile } else { light_tile };
    let base_tile_bdr = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.07) };

    for i in 0..g.nodes.len {
        let node = g.nodes[i];
        let nid = kui_ui::eid_index(base, 20 + i);
        let side: f32 = if node.lead {
            if narrow { 40.0 } else { 44.0 }
        } else if node.kind == GraphNodeKind.Agent {
            if narrow { 34.0 } else { 38.0 }
        } else if node.kind == GraphNodeKind.User {
            35.0
        } else {
            34.0
        };
        let tile_r = clamp(side * 0.30, 9.0, 13.0);
        let dimmed = focus_idx >= 0 && !is_neighbor(g, focus_idx, i);
        let is_sel = g.selected_idx == i;
        let disp_name = if narrow && node.short_name.len > 0 { node.short_name } else { tr_graph_name(ui, node.id, node.name) };

        let disc_bg = if node.kind == GraphNodeKind.User {
            p.primary
        } else if node.status == GraphNodeStatus.Waiting {
            if p.dark { kui_ui::rgb(0x2b2419) } else { kui_ui::rgb(0xfff9ee) }
        } else if node.status == GraphNodeStatus.Error {
            if p.dark { kui_ui::rgb(0x2d1b1b) } else { kui_ui::rgb(0xffefed) }
        } else {
            base_tile_bg
        };
        let disc_bdr = if node.kind == GraphNodeKind.User {
            p.primary
        } else if node.status == GraphNodeStatus.Waiting {
            p.amber.opacity(0.65)
        } else if node.status == GraphNodeStatus.Error {
            p.red.opacity(0.65)
        } else if is_sel {
            p.blue
        } else {
            base_tile_bdr
        };

        var tile = kui_ui::div(ui).id_u64(nid).role(kgpui::Role.Button).aria_label(disp_name).tab_index(0)
            .size(side).rounded(tile_r).bg(disc_bg).border_1().border_color(disc_bdr).shadow_sm()
            .hover_bg(kui::pro_mix_color(disc_bg, p.chip_hover, 0.45)).cursor_pointer().relative()
            .flex_row().items_center().justify_center()
            .child(render_node_glyph(ui, node, side * 0.47, p));

        if node.status == GraphNodeStatus.Waiting {
            tile = tile.child(
                kui_ui::div(ui).absolute().top(-4.0).right(-4.0).size(14.0).rounded_full().bg(p.amber)
                    .border_1().border_color(p.panel).flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Clock, 9.5, kui_ui::rgb(0x111113)))
            );
        } else if node.status == GraphNodeStatus.Error {
            tile = tile.child(
                kui_ui::div(ui).absolute().top(-4.0).right(-4.0).size(14.0).rounded_full().bg(p.red)
                    .border_1().border_color(p.panel).flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 9.5, kgpui::white()))
            );
        }

        let is_agent = node.kind == GraphNodeKind.Agent;
        let outer_side = if is_agent { side + 10.0 } else { side };
        let node_tile = if is_agent {
            let halo_bg = if node.status == GraphNodeStatus.Waiting {
                p.amber.opacity(0.08 + 0.04 * breathe)
            } else if node.status == GraphNodeStatus.Error {
                p.red.opacity(0.09)
            } else {
                p.blue.opacity(0.08 + 0.03 * breathe)
            };
            let halo_bdr = if node.status == GraphNodeStatus.Waiting {
                p.amber.opacity(0.24 + 0.10 * breathe)
            } else if node.status == GraphNodeStatus.Error {
                p.red.opacity(0.24)
            } else {
                p.blue.opacity(0.17 + 0.06 * breathe)
            };
            kui_ui::div(ui).size(outer_side).p(5.0).rounded(tile_r + 4.5).bg(halo_bg).border_1().border_color(halo_bdr)
                .flex_row().items_center().justify_center()
                .child(tile)
        } else {
            tile
        };

        var label_box = kui_ui::div(ui).px_pad(5.0).py_pad(1.0).rounded(5.0).bg(p.panel.opacity(0.88))
            .flex_col().items_center()
            .child(
                kui_ui::text_el(ui, disp_name).text_size(12.0)
                    .font_weight(if is_agent { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                    .text_color(if is_agent { p.strong } else { p.text })
                    .whitespace_nowrap()
            );

        if node.status == GraphNodeStatus.Waiting {
            label_box = label_box.child(kui_ui::text_el(ui, kui::tr(ui, "Needs you", "待确认")).text_size(10.5).font_medium().text_color(p.amber_ink).whitespace_nowrap());
        } else if node.status == GraphNodeStatus.Error {
            label_box = label_box.child(kui_ui::text_el(ui, kui::tr(ui, "Failed", "失败")).text_size(10.5).font_medium().text_color(p.red_ink).whitespace_nowrap());
        } else if is_agent && node.detail.len > 0 {
            label_box = label_box.child(kui_ui::text_el(ui, node.detail).text_size(10.5).text_color(p.muted).whitespace_nowrap());
        }

        let label_above = node.ny < 0.23;
        let box_w: f32 = 128.0;
        let cx = node.nx * stage_w;
        let cy = node.ny * stage_h;
        let top_y = cy - (if label_above { 21.0 + outer_side * 0.5 } else { outer_side * 0.5 });

        var node_wrap = kui_ui::div(ui).absolute().left(cx - box_w * 0.5).top(top_y).w(box_w)
            .flex_col().items_center().gap(3.0);
        if dimmed { node_wrap = node_wrap.opacity(0.32); }
        if label_above {
            node_wrap = node_wrap.child(label_box).child(node_tile);
        } else {
            node_wrap = node_wrap.child(node_tile).child(label_box);
        }
        canvas_box = canvas_box.child(node_wrap);
    }

    let legend = kui_ui::div(ui).w_full().pb(10.0).px_pad(12.0).flex_row().items_center().justify_center().gap(18.0)
        .child(legend_streak_item(ui, p, kui::tr(ui, "Call", "发起调用"), p.blue))
        .child(legend_streak_item(ui, p, kui::tr(ui, "Answer", "返回响应"), p.green))
        .child(legend_streak_item(ui, p, kui::tr(ui, "Needs you", "待你确认"), p.amber))
        .child(legend_streak_item(ui, p, kui::tr(ui, "Failed", "调用失败"), p.red));

    var stage_card = kui_ui::div(ui).w(stage_w).rounded(14.0).bg(p.panel).border_1().border_color(p.line).shadow_md().relative().overflow_hidden()
        .flex_col()
        .child(canvas_box)
        .child(legend);

    if g.selected_idx >= 0 && g.selected_idx < g.nodes.len {
        stage_card = stage_card.child(render_node_dialog(ui, g, g.selected_idx, p, base));
    }

    var root_el = kui_ui::div(ui).w_full().h_full().bg(p.page).p(12.0).relative().flex_col().items_center().justify_center().gap(10.0)
        .child(header)
        .child(stage_card);

    if g.toast_kind != 0 && (now_s - g.toast_started) >= 0.0 && (now_s - g.toast_started) < 3.5 {
        let t_msg = if g.toast_kind == 1 {
            kui::tr(ui, "Approved Writer", "已批准 文案智能体")
        } else {
            kui::tr(ui, "Declined Writer", "已拒绝 文案智能体")
        };
        let t_col = if g.toast_kind == 1 { p.green } else { p.amber };
        root_el = root_el.child(
            kui_ui::div(ui).absolute().bottom(14.0).right(18.0).z_index(30)
                .child(kui::pro_toast_banner(ui, t_msg, t_col))
        );
    }

    root_el
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let st_base = kui_ui::eid_hash("agent-graph-demo-store");
    let slot0_id = kui_ui::eid_index(st_base, 0);
    let slot1_id = kui_ui::eid_index(st_base, 1);

    var burst: i64 = 0;
    var sel: i64 = -1;
    var w_dec: i64 = 0;
    var t_kind: i64 = 0;
    var t_start: f32 = -10.0;
    {
        let s0 .= ui.state_of(slot0_id);
        if !s0.initialized {
            s0.initialized = true;
            s0.int_val = 0;
            s0.scroll_x = -1.0;
            s0.scroll_y = 0.0;
        }
        burst = s0.int_val;
        sel = s0.scroll_x as i64;
        w_dec = s0.scroll_y as i64;
    }
    {
        let s1 .= ui.state_of(slot1_id);
        t_kind = s1.int_val;
        t_start = s1.float_val;
    }

    var g = AgentGraph { .. };
    populate_default_graph(g, "agent-graph-demo", burst, w_dec, ui);
    g.selected_idx = sel;
    g.toast_kind = t_kind;
    g.toast_started = t_start;

    let el = render(g, ui);

    {
        let s0 .= ui.state_of(slot0_id);
        s0.int_val = g.burst_count;
        s0.scroll_x = g.selected_idx;
        s0.scroll_y = g.writer_decision;
    }
    {
        let s1 .= ui.state_of(slot1_id);
        s1.int_val = g.toast_kind;
        s1.float_val = g.toast_started;
    }
    el
}
