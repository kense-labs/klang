// AgentTree — Hierarchical orchestrator and sub-agent tree with rolled-up branch costs and folding.
// Exact source-to-source pure-K port of KUI registry/src/components/agent_tree.rs.

namespace kui_agent_tree;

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

let SPIN_ARC_SVG: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"8.5\" stroke=\"currentColor\" stroke-opacity=\"0.25\" stroke-width=\"2.5\" fill=\"none\"/><path d=\"M12 3.5A8.5 8.5 0 0 1 20.5 12\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"2.5\" fill=\"none\"/>";

enum TreeStatus {
    Queued,
    Running,
    Waiting,
    Done,
    Failed,
    Stopped,
}

enum TreeResolveAction {
    Approve,
    Reject,
    Retry,
    Dismiss,
}

enum AgentTreeEvent {
    Selected,
    CollapsedChanged,
    Resolved,
}

enum HeaderFilterPopover {
    None,
    Waiting,
    Failed,
}

struct TreeAgent {
    id: const u8[:] = "",
    name: const u8[:] = "",
    model: const u8[:] = "",
    task: const u8[:] = "",
    status: TreeStatus = TreeStatus.Running,
    tool0: const u8[:] = "",
    tool1: const u8[:] = "",
    tool2: const u8[:] = "",
    cost_cents: i64 = 8,
    elapsed_secs: i64 = 45,
    ask: const u8[:] = "",
    error: const u8[:] = "",
    parent_idx: i64 = -1, // -1 for root
    depth: i64 = 0,
}

root struct AgentTree {
    id_str: const u8[:] = "agent-tree",
    nodes: TreeAgent[>..] = [],
    collapsed_mask: i64 = 0, // bit i = node i branch folded
    selected_idx: i64 = -1,
    hovered_idx: i64 = -1,
    header_pop: HeaderFilterPopover = HeaderFilterPopover.None,
    spawn_counter: i64 = 0,
    writer_decision: i64 = 0, // 0=Waiting, 1=Approved, 2=Rejected
    toast_kind: i64 = 0,      // 0=none, 1=approved, 2=rejected
    toast_started: f32 = -10.0,
}

fn tree_status_label(ui: const kui_ui::Ui&, st: TreeStatus) -> const u8[:] {
    match st {
        Queued => kui::tr(ui, "Queued", "排队中"),
        Running => kui::tr(ui, "Running", "运行中"),
        Waiting => kui::tr(ui, "Needs you", "待确认"),
        Done => kui::tr(ui, "Done", "已完成"),
        Failed => kui::tr(ui, "Failed", "失败"),
        Stopped => kui::tr(ui, "Stopped", "已停止"),
    }
}

fn tree_status_is_muted(st: TreeStatus) -> bool {
    st == TreeStatus.Queued || st == TreeStatus.Stopped
}

fn tr_tree_name(ui: const kui_ui::Ui&, id: const u8[:], fallback: const u8[:]) -> const u8[:] {
    if id == "orchestrator" { return kui::tr(ui, "Orchestrator", "主控编排器"); }
    if id == "researcher" { return kui::tr(ui, "Researcher", "竞品调研员"); }
    if id == "scraper" { return kui::tr(ui, "Scraper", "网页抓取器"); }
    if id == "analyst" { return kui::tr(ui, "Analyst", "数据分析师"); }
    if id == "writer" { return kui::tr(ui, "Writer", "文案撰写员"); }
    if id == "coder" { return kui::tr(ui, "Coder", "前端编码员"); }
    if id == "checkout-sub" { return kui::tr(ui, "Stripe verifier", "支付校验器"); }
    if id == "sub-test-1" || id == "sub-test-2" { return kui::tr(ui, "Test verifier", "回归校验器"); }
    fallback
}

fn format_usd_cents(cents: i64) -> u8[..24] {
    let d = cents / 100;
    let r = cents % 100;
    var buf: u8[..24] = [];
    buf.append(str("$", d, ".", if r < 10 { "0" } else { "" }, r));
    buf
}

fn format_elapsed(secs: i64) -> u8[..24] {
    var buf: u8[..24] = [];
    if secs >= 3600 {
        let h = secs / 3600;
        let m = (secs % 3600) / 60;
        buf.append(str(h, "h ", if m < 10 { "0" } else { "" }, m, "m"));
    } else if secs >= 60 {
        let m = secs / 60;
        let s = secs % 60;
        buf.append(str(m, "m ", if s < 10 { "0" } else { "" }, s, "s"));
    } else {
        buf.append(str(secs, "s"));
    }
    buf
}

fn populate_default_tree(t: AgentTree&, id: const u8[:], spawn_counter: i64, writer_decision: i64, ui: const kui_ui::Ui&) {
    t.id_str = id;
    t.spawn_counter = spawn_counter;
    t.writer_decision = writer_decision;

    let odd_ticks = (spawn_counter + 1) / 2;
    let even_ticks = spawn_counter / 2;
    let extra_subs = min(even_ticks, 2);
    let extra_coder_cents = if even_ticks > 2 { (even_ticks - 2) * 8 } else { 0 };

    let w_st = if writer_decision == 1 {
        TreeStatus.Running
    } else if writer_decision == 2 {
        TreeStatus.Stopped
    } else {
        TreeStatus.Waiting
    };
    let w_cost = 16 + (if writer_decision == 1 { 6 } else { 0 });
    let w_ask = if writer_decision == 0 {
        kui::tr(
            ui,
            "Approve enterprise SLA guarantee line (\"99.99% uptime backed by service credits\") before publishing?",
            "发布前是否批准企业版 SLA 承诺文案（“99.99% 可用性及服务积分赔付保障”）？",
        )
    } else {
        ""
    };

    // idx 0: root orchestrator
    t.nodes.push(TreeAgent {
        id: "orchestrator", name: "Orchestrator", model: "Opus 5.5",
        task: kui::tr(ui, "Launch the new pricing page by Friday", "周五前完成新版定价页上线"),
        status: TreeStatus.Running,
        tool0: "Slack", tool1: "Notion", tool2: "GitHub",
        cost_cents: 14, elapsed_secs: 105, parent_idx: -1, depth: 0,
    });
    // idx 1: researcher
    t.nodes.push(TreeAgent {
        id: "researcher", name: "Researcher", model: "Sonnet 5.5",
        task: kui::tr(ui, "Compare the pricing of five competitors", "对比五家竞品的定价档位"),
        status: TreeStatus.Running,
        tool0: "Notion", tool1: "HubSpot",
        cost_cents: 12, elapsed_secs: 92, parent_idx: 0, depth: 1,
    });
    // idx 2: scraper (child of researcher)
    t.nodes.push(TreeAgent {
        id: "scraper", name: "Scraper", model: "Haiku 4.5",
        task: kui::tr(ui, "Scrape public pricing tables & annual tiers", "抓取公开定价表与年付折扣"),
        status: TreeStatus.Done,
        tool0: "GitHub",
        cost_cents: 9 + odd_ticks * 7, elapsed_secs: 48, parent_idx: 1, depth: 2,
    });
    // idx 3: analyst (child of researcher)
    t.nodes.push(TreeAgent {
        id: "analyst", name: "Analyst", model: "Gemini 3.8 Pro",
        task: kui::tr(ui, "Synthesize seat-tier elasticity table", "整理席位阶梯价格对比矩阵"),
        status: TreeStatus.Running,
        tool0: "Notion",
        cost_cents: 11, elapsed_secs: 64, parent_idx: 1, depth: 2,
    });
    // idx 4: writer
    t.nodes.push(TreeAgent {
        id: "writer", name: "Writer", model: "Opus 5.5",
        task: kui::tr(ui, "Write the copy for the three plans", "撰写三档套餐标题与权益文案"),
        status: w_st,
        tool0: "Notion", tool1: "Figma",
        cost_cents: w_cost, elapsed_secs: 78, ask: w_ask, parent_idx: 0, depth: 1,
    });
    // idx 5: coder
    t.nodes.push(TreeAgent {
        id: "coder", name: "Coder", model: "GPT-6 Sol",
        task: kui::tr(ui, "Build the page and wire up checkout", "开发定价页面并接入结账流程"),
        status: TreeStatus.Running,
        tool0: "GitHub", tool1: "Figma", tool2: "Stripe",
        cost_cents: 19 + extra_coder_cents, elapsed_secs: 86, parent_idx: 0, depth: 1,
    });
    // idx 6: checkout-sub (child of coder)
    t.nodes.push(TreeAgent {
        id: "checkout-sub", name: "Stripe verifier", model: "Sonnet 5.5",
        task: kui::tr(ui, "Verify Stripe webhook & annual coupon IDs", "校验 Stripe 回调与年付优惠码"),
        status: TreeStatus.Running,
        tool0: "Stripe",
        cost_cents: 8, elapsed_secs: 39, parent_idx: 5, depth: 2,
    });

    // Dynamically spawned sub-agents from `+ Step spend`
    for si in 0..extra_subs {
        t.nodes.push(TreeAgent {
            id: if si == 0 { "sub-test-1" } else { "sub-test-2" },
            name: "Test verifier",
            model: "Haiku 4.5",
            task: kui::tr(ui, "Verify responsive checkout layout", "校验响应式结账页面布局"),
            status: TreeStatus.Running,
            tool0: "GitHub",
            cost_cents: 9, elapsed_secs: 12, parent_idx: 5, depth: 2,
        });
    }
}

fn is_descendant(t: const AgentTree&, anc: i64, idx: i64) -> bool {
    var cur = t.nodes[idx].parent_idx;
    var hops: i64 = 0;
    while cur >= 0 && hops < 8 {
        if cur == anc { return true; }
        cur = t.nodes[cur].parent_idx;
        hops += 1;
    }
    false
}

fn rollup_cost_cents(t: const AgentTree&, idx: i64) -> i64 {
    var sum = t.nodes[idx].cost_cents;
    for i in 0..t.nodes.len {
        if i != idx && is_descendant(t, idx, i) {
            sum += t.nodes[i].cost_cents;
        }
    }
    sum
}

fn descendant_count(t: const AgentTree&, idx: i64) -> i64 {
    var cnt: i64 = 0;
    for i in 0..t.nodes.len {
        if i != idx && is_descendant(t, idx, i) { cnt += 1; }
    }
    cnt
}

fn direct_child_count(t: const AgentTree&, idx: i64) -> i64 {
    var cnt: i64 = 0;
    for i in 0..t.nodes.len {
        if t.nodes[i].parent_idx == idx { cnt += 1; }
    }
    cnt
}

fn is_in_focus_chain(t: const AgentTree&, focus_idx: i64, idx: i64) -> bool {
    if focus_idx < 0 || focus_idx >= t.nodes.len { return true; }
    if focus_idx == idx { return true; }
    is_descendant(t, focus_idx, idx) || is_descendant(t, idx, focus_idx)
}

fn is_folded(mask: i64, idx: i64) -> bool {
    (mask & (1 << idx)) != 0
}

fn render_status_pill(ui: kui_ui::Ui&, p: kui::ProPalette, st: TreeStatus) -> kui_ui::El {
    let bg = match st {
        Running => p.accent_soft,
        Waiting => p.amber_soft,
        Done => p.green_soft,
        Failed => p.red_soft,
        _ => p.chip,
    };
    let fg = match st {
        Running => p.blue,
        Waiting => p.amber_ink,
        Done => p.green_ink,
        Failed => p.red_ink,
        _ => p.muted,
    };
    var pill = kui_ui::div(ui).h(20.0).px_pad(7.0).flex_none().rounded(5.0).bg(bg)
        .flex_row().items_center().gap(4.0);
    if st == TreeStatus.Running {
        pill = pill.child(kui_ui::svg_el(ui, SPIN_ARC_SVG, 11.5, 24.0, fg));
    } else if st == TreeStatus.Done {
        let chk_svg = "<circle cx=\"12\" cy=\"12\" r=\"9\" fill=\"currentColor\"/><path d=\"M8.5 12.2l2.3 2.3 4.8-5\" stroke=\"#0e1116\" stroke-width=\"2.2\" fill=\"none\"/>";
        pill = pill.child(kui_ui::svg_el(ui, chk_svg, 11.5, 24.0, p.green));
    } else if st == TreeStatus.Waiting {
        pill = pill.child(kui::pro_icon(ui, kui::ProIcon.Clock, 11.0, fg));
    } else if st == TreeStatus.Failed {
        pill = pill.child(kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 11.0, fg));
    }
    pill.child(kui_ui::text_el(ui, tree_status_label(ui, st)).text_size(10.5).font_medium().text_color(fg).whitespace_nowrap())
}

fn render_node_card(
    ui: kui_ui::Ui&,
    t: const AgentTree&,
    idx: i64,
    p: kui::ProPalette,
    base: u64,
    card_w: f32,
    dimmed: bool,
) -> kui_ui::El {
    let node = t.nodes[idx];
    let disp_name = tr_tree_name(ui, node.id, node.name);
    let has_kids = direct_child_count(t, idx) > 0;
    let desc_cnt = descendant_count(t, idx);
    let folded = is_folded(t.collapsed_mask, idx);
    let branch_cents = rollup_cost_cents(t, idx);
    let branch_buf = format_usd_cents(branch_cents);
    let own_buf = format_usd_cents(node.cost_cents);
    let elap_buf = format_elapsed(node.elapsed_secs);

    let card_eid = kui_ui::eid_index(base, 20 + idx);
    let fold_eid = kui_ui::eid_index(base, 40 + idx);
    let unfold_eid = kui_ui::eid_index(base, 60 + idx);
    let is_sel = t.selected_idx == idx;

    // Overlapping tool tiles (16x16)
    var tools_strip = kui_ui::div(ui).flex_none().mt(1.0).flex_row().items_center();
    if node.tool0.len > 0 {
        tools_strip = tools_strip.child(kui::pro_app_tile(ui, node.tool0, 17.0));
    }
    if node.tool1.len > 0 {
        tools_strip = tools_strip.child(kui_ui::div(ui).ml(-3.0).child(kui::pro_app_tile(ui, node.tool1, 17.0)));
    }
    if node.tool2.len > 0 {
        tools_strip = tools_strip.child(kui_ui::div(ui).ml(-3.0).child(kui::pro_app_tile(ui, node.tool2, 17.0)));
    }

    var cost_row = kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(4.0)
        .child(kui_ui::text_el(ui, branch_buf).text_size(11.5).font_mono().font_semibold().text_color(p.ink).whitespace_nowrap());
    if has_kids {
        cost_row = cost_row.child(kui_ui::text_el(ui, str("(", own_buf, ")")).text_size(10.5).font_mono().text_color(p.faint).whitespace_nowrap());
    }
    cost_row = cost_row.child(kui_ui::text_el(ui, str("· ", elap_buf)).text_size(11.0).font_mono().text_color(p.muted).truncate());

    var foot = kui_ui::div(ui).w_full().h(20.0).flex_row().items_center().justify_between().gap(4.0)
        .child(cost_row);

    if has_kids {
        foot = foot.child(
            kui_ui::div(ui).id_u64(fold_eid).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Toggle branch", "折叠或展开分支")).tab_index(0)
                .h(20.0).pl(6.0).pr(4.0).rounded(5.0).bg(if folded { p.chip } else { kgpui::transparent_black() }).hover_bg(p.chip_hover).cursor_pointer().flex_none()
                .flex_row().items_center().gap(2.0)
                .child(kui_ui::text_el(ui, str(desc_cnt)).text_size(11.0).font_mono().font_medium().text_color(p.muted).whitespace_nowrap())
                .child(kui::pro_icon(ui, if folded { kui::ProIcon.ChevronRight } else { kui::ProIcon.ChevronDown }, 11.5, p.muted))
        );
    }

    var card = kui_ui::div(ui).id_u64(card_eid).role(kgpui::Role.TreeItem).aria_label(disp_name).tab_index(0)
        .w(card_w).p(10.0).pb(8.0).rounded(10.0).bg(p.card).border_1().border_color(if is_sel { p.blue } else { p.line }).shadow_sm()
        .hover_bg(kui::pro_mix_color(p.card, p.hover, 0.72)).cursor_pointer()
        .flex_col().gap(6.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0).min_w(0.0)
                .child(kui::pro_agent_avatar(ui, node.model, 24.0))
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, disp_name).text_size(12.5).font_semibold().text_color(p.strong).truncate())
                        .child(kui_ui::text_el(ui, node.model).text_size(10.5).text_color(p.muted).truncate())
                )
                .child(render_status_pill(ui, p, node.status))
        )
        .child(
            kui_ui::div(ui).w_full().min_h(30.0).flex_row().items_start().gap(6.0).min_w(0.0)
                .child(tools_strip)
                .child(kui_ui::text_el(ui, node.task).flex_1().min_w(0.0).text_size(11.5).text_color(p.text))
        )
        .child(foot);

    if dimmed {
        card = card.opacity(0.32);
    } else if tree_status_is_muted(node.status) {
        card = card.opacity(0.60);
    }

    if has_kids && folded {
        var sub_cents: i64 = 0;
        var sub_run: i64 = 0;
        var sub_wait: i64 = 0;
        for j in 0..t.nodes.len {
            if j != idx && is_descendant(t, idx, j) {
                sub_cents += t.nodes[j].cost_cents;
                if t.nodes[j].status == TreeStatus.Running { sub_run += 1; }
                if t.nodes[j].status == TreeStatus.Waiting { sub_wait += 1; }
            }
        }
        let sub_cost_buf = format_usd_cents(sub_cents);
        var sum_buf: u8[..64] = [];
        if sub_wait > 0 {
            sum_buf.append(str(desc_cnt, " ", kui::tr(ui, "folded", "个已折叠"), " · ", sub_wait, " ", kui::tr(ui, "needs you", "待确认")));
        } else if sub_run > 0 {
            sum_buf.append(str(desc_cnt, " ", kui::tr(ui, "folded", "个已折叠"), " · ", sub_run, " ", kui::tr(ui, "running", "运行中")));
        } else {
            sum_buf.append(str(desc_cnt, " ", kui::tr(ui, "sub-agents folded", "个子智能体已折叠")));
        }
        let summary_line = kui_ui::div(ui).id_u64(unfold_eid).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Unfold branch", "展开已折叠分支")).tab_index(0)
            .w(card_w).h(26.0).px_pad(9.0).rounded(6.0).bg(p.chip).border_1().border_color(p.line).hover_bg(p.chip_hover).cursor_pointer()
            .flex_row().items_center().justify_between().gap(6.0)
            .child(kui_ui::text_el(ui, sum_buf).flex_1().min_w(0.0).text_size(11.0).text_color(p.muted).truncate())
            .child(kui_ui::text_el(ui, sub_cost_buf).flex_none().text_size(11.0).font_mono().font_medium().text_color(p.ink).whitespace_nowrap());
        return kui_ui::div(ui).w(card_w).flex_col().gap(5.0).child(card).child(summary_line);
    }

    card
}

fn root_branch_connector(ui: kui_ui::Ui&, p: kui::ProPalette, row_w: f32, col_w: f32) -> kui_ui::El {
    let h: f32 = 34.0;
    let mid = row_w * 0.5;
    let lx = col_w * 0.5;
    let rx = row_w - col_w * 0.5;
    let y_bar: f32 = 17.0;
    let r: f32 = 8.0;
    var dl = kui_ui::DrawList { .. };
    let c = if p.dark { p.blue.opacity(0.76) } else { kui_ui::rgb(0x83c7fe) };

    var pb = kui_ui::PathBuilder { .. };
    pb.move_to(kui_ui::point(mid, 0.0));
    pb.line_to(kui_ui::point(mid, h));
    pb.stroke_into(dl, 1.5, c, false);

    pb.reset();
    pb.move_to(kui_ui::point(mid, 0.0));
    pb.line_to(kui_ui::point(mid, y_bar - r));
    pb.quad_to(kui_ui::point(mid, y_bar), kui_ui::point(mid - r, y_bar));
    pb.line_to(kui_ui::point(lx + r, y_bar));
    pb.quad_to(kui_ui::point(lx, y_bar), kui_ui::point(lx, y_bar + r));
    pb.line_to(kui_ui::point(lx, h));
    pb.stroke_into(dl, 1.5, c, false);

    pb.reset();
    pb.move_to(kui_ui::point(mid, 0.0));
    pb.line_to(kui_ui::point(mid, y_bar - r));
    pb.quad_to(kui_ui::point(mid, y_bar), kui_ui::point(mid + r, y_bar));
    pb.line_to(kui_ui::point(rx - r, y_bar));
    pb.quad_to(kui_ui::point(rx, y_bar), kui_ui::point(rx, y_bar + r));
    pb.line_to(kui_ui::point(rx, h));
    pb.stroke_into(dl, 1.5, c, false);

    // Anchor ring dot at root exit
    pb.reset();
    pb.add_circle(mid, 3.0, 3.4, 14);
    pb.fill_into(dl, c);
    pb.reset();
    pb.add_circle(mid, 3.0, 1.9, 12);
    pb.fill_into(dl, p.card);

    kui_ui::canvas_el(ui, row_w, h, dl.vertices)
}

fn sub_branch_elbow(ui: kui_ui::Ui&, p: kui::ProPalette, child_count: i64) -> kui_ui::El {
    let w: f32 = 22.0;
    let step_h: f32 = 114.0;
    let first_y: f32 = 54.0;
    let last_y = first_y + (max(1, child_count) - 1) * step_h;
    let h = last_y + 18.0;
    let x0: f32 = 8.0;
    let r: f32 = 6.0;
    var dl = kui_ui::DrawList { .. };
    let c = if p.dark { p.blue.opacity(0.76) } else { kui_ui::rgb(0x83c7fe) };

    var pb = kui_ui::PathBuilder { .. };
    pb.move_to(kui_ui::point(x0, 0.0));
    pb.line_to(kui_ui::point(x0, last_y - r));
    pb.quad_to(kui_ui::point(x0, last_y), kui_ui::point(x0 + r, last_y));
    pb.line_to(kui_ui::point(w, last_y));
    pb.stroke_into(dl, 1.5, c, false);

    for k in 0..(child_count - 1) {
        let yk = first_y + k * step_h;
        pb.reset();
        pb.move_to(kui_ui::point(x0, yk));
        pb.line_to(kui_ui::point(w, yk));
        pb.stroke_into(dl, 1.5, c, false);
    }

    pb.reset();
    pb.add_circle(x0, 3.0, 3.2, 14);
    pb.fill_into(dl, c);
    pb.reset();
    pb.add_circle(x0, 3.0, 1.7, 12);
    pb.fill_into(dl, p.card);

    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn render_node_modal(ui: kui_ui::Ui&, t: const AgentTree&, idx: i64, p: kui::ProPalette, base: u64) -> kui_ui::El {
    let node = t.nodes[idx];
    let disp_name = tr_tree_name(ui, node.id, node.name);
    let own_buf = format_usd_cents(node.cost_cents);
    let br_buf = format_usd_cents(rollup_cost_cents(t, idx));
    let elap_buf = format_elapsed(node.elapsed_secs);
    let desc_cnt = descendant_count(t, idx);
    let folded = is_folded(t.collapsed_mask, idx);

    let eid_scrim = kui_ui::eid_index(base, 80);
    let eid_card = kui_ui::eid_index(base, 81);
    let eid_close = kui_ui::eid_index(base, 82);
    let eid_mfold = kui_ui::eid_index(base, 83);
    let eid_rej = kui_ui::eid_index(base, 84);
    let eid_app = kui_ui::eid_index(base, 85);

    var dialog = kui_ui::div(ui).id_u64(eid_card).role(kgpui::Role.Dialog).aria_label(disp_name)
        .w(332.0).max_w(340.0).rounded(10.0).bg(p.card).border_1().border_color(p.line_strong).shadow_lg().p(12.0)
        .flex_col().gap(10.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(8.0).min_w(0.0).flex_1()
                        .child(kui::pro_agent_avatar(ui, node.model, 26.0))
                        .child(
                            kui_ui::div(ui).flex_col().min_w(0.0)
                                .child(kui_ui::text_el(ui, disp_name).text_size(13.5).font_semibold().text_color(p.strong).truncate())
                                .child(kui_ui::text_el(ui, node.model).text_size(11.5).text_color(p.muted).truncate())
                        )
                )
                .child(
                    kui_ui::div(ui).id_u64(eid_close).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Close details", "关闭详情")).tab_index(0)
                        .size(24.0).rounded(6.0).hover_bg(p.hover).cursor_pointer().flex_none()
                        .flex_row().items_center().justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.Close, 13.0, p.muted))
                )
        )
        .child(kui_ui::text_el(ui, node.task).text_size(12.5).text_color(p.text))
        .child(
            kui_ui::div(ui).w_full().py_pad(8.0).border_t_1().border_b_1().border_color(p.line).flex_row().items_center().gap(8.0)
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Own cost", "自身花费")).text_size(11.0).text_color(p.muted))
                        .child(kui_ui::text_el(ui, own_buf).text_size(12.5).font_mono().font_semibold().text_color(p.ink))
                )
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Branch total", "分支总计")).text_size(11.0).text_color(p.muted))
                        .child(kui_ui::text_el(ui, br_buf).text_size(12.5).font_mono().font_semibold().text_color(p.ink))
                )
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Elapsed", "耗时")).text_size(11.0).text_color(p.muted))
                        .child(kui_ui::text_el(ui, elap_buf).text_size(12.5).font_mono().font_medium().text_color(p.ink))
                )
        );

    if desc_cnt > 0 {
        dialog = dialog.child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                .child(kui_ui::text_el(ui, str(desc_cnt, " ", kui::tr(ui, "sub-agents in branch", "个分支子智能体"))).text_size(12.0).text_color(p.muted))
                .child(
                    kui_ui::div(ui).id_u64(eid_mfold).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Fold branch", "折叠分支")).tab_index(0)
                        .h(27.0).px_pad(10.0).rounded(7.0).bg(p.panel).border_1().border_color(p.line_strong).hover_bg(p.hover).cursor_pointer().flex_none()
                        .flex_row().items_center().justify_center()
                        .child(kui_ui::text_el(ui, if folded { kui::tr(ui, "Unfold branch", "展开分支") } else { kui::tr(ui, "Fold branch", "折叠分支") }).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap())
                )
        );
    }

    if node.status == TreeStatus.Waiting && node.ask.len > 0 {
        dialog = dialog
            .child(
                kui_ui::div(ui).w_full().p(8.0).rounded(7.0).bg(p.amber_soft)
                    .child(kui_ui::text_el(ui, node.ask).text_size(12.0).text_color(p.amber_ink))
            )
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_end().gap(6.0)
                    .child(
                        kui_ui::div(ui).id_u64(eid_rej).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Reject", "拒绝")).tab_index(0)
                            .h(28.0).px_pad(10.0).rounded(7.0).bg(p.panel).border_1().border_color(p.line_strong).hover_bg(p.hover).cursor_pointer()
                            .flex_row().items_center().justify_center()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Reject", "拒绝")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                    )
                    .child(
                        kui_ui::div(ui).id_u64(eid_app).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Approve", "批准")).tab_index(0)
                            .h(28.0).px_pad(11.0).rounded(7.0).bg(p.primary).cursor_pointer()
                            .flex_row().items_center().justify_center().gap(5.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Check, 12.0, p.on_primary))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Approve", "批准")).text_size(12.0).font_medium().text_color(p.on_primary).whitespace_nowrap())
                    )
            );
    }

    let scrim_a: f32 = if p.dark { 0.48 } else { 0.22 };
    kui_ui::div(ui).id_u64(eid_scrim).absolute().inset_0().z_index(20)
        .bg(kgpui::hsla(0.0, 0.0, 0.0, scrim_a))
        .flex_row().items_center().justify_center().p(16.0)
        .child(dialog)
}

fn render(t: AgentTree&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(t.id_str);
    let eid_spend = kui_ui::eid_index(base, 1);
    let eid_wait_btn = kui_ui::eid_index(base, 2);
    let eid_pop_rej = kui_ui::eid_index(base, 3);
    let eid_pop_app = kui_ui::eid_index(base, 4);
    let eid_scrim = kui_ui::eid_index(base, 80);
    let eid_close = kui_ui::eid_index(base, 82);
    let eid_mfold = kui_ui::eid_index(base, 83);
    let eid_rej = kui_ui::eid_index(base, 84);
    let eid_app = kui_ui::eid_index(base, 85);

    let now_s = (kui_ui::now_secs() - floor(kui_ui::now_secs() / 3600.0) * 3600.0) as f32;

    if ui.key_pressed_named("Escape") {
        t.header_pop = HeaderFilterPopover.None;
        t.selected_idx = -1;
    }
    if ui.was_clicked(eid_spend) { t.spawn_counter += 1; }
    if ui.was_clicked(eid_wait_btn) {
        t.header_pop = if t.header_pop == HeaderFilterPopover.Waiting { HeaderFilterPopover.None } else { HeaderFilterPopover.Waiting };
    }
    if ui.was_clicked(eid_scrim) || ui.was_clicked(eid_close) { t.selected_idx = -1; }
    if ui.was_clicked(eid_mfold) && t.selected_idx >= 0 {
        t.collapsed_mask ^= (1 << t.selected_idx);
    }
    if ui.was_clicked(eid_app) || ui.was_clicked(eid_pop_app) {
        t.writer_decision = 1;
        t.header_pop = HeaderFilterPopover.None;
        t.selected_idx = -1;
        t.toast_kind = 1;
        t.toast_started = now_s;
    }
    if ui.was_clicked(eid_rej) || ui.was_clicked(eid_pop_rej) {
        t.writer_decision = 2;
        t.header_pop = HeaderFilterPopover.None;
        t.selected_idx = -1;
        t.toast_kind = 2;
        t.toast_started = now_s;
    }

    t.hovered_idx = -1;
    for i in 0..t.nodes.len {
        let cid = kui_ui::eid_index(base, 20 + i);
        let fid = kui_ui::eid_index(base, 40 + i);
        let uid = kui_ui::eid_index(base, 60 + i);
        if ui.was_clicked(fid) || ui.was_clicked(uid) {
            t.collapsed_mask ^= (1 << i);
        } else if ui.was_clicked(cid) {
            t.header_pop = HeaderFilterPopover.None;
            t.selected_idx = i;
        }
        if ui.is_hovered(cid) { t.hovered_idx = i; }
    }

    // Apply writer decision immediately for this frame
    if t.writer_decision != 0 && t.nodes.len > 4 {
        t.nodes[4].status = if t.writer_decision == 1 { TreeStatus.Running } else { TreeStatus.Stopped };
        t.nodes[4].ask = "";
    }

    var run_cnt: i64 = 0;
    var wait_cnt: i64 = 0;
    for n in t.nodes {
        if n.status == TreeStatus.Running { run_cnt += 1; }
        if n.status == TreeStatus.Waiting { wait_cnt += 1; }
    }
    let total_cents = rollup_cost_cents(t, 0);
    let total_buf = format_usd_cents(total_cents);

    let stage_w: f32 = clamp(ui.viewport_w - 32.0, 740.0, 860.0);
    let col_w: f32 = clamp((stage_w - 24.0) / 3.0, 232.0, 268.0);
    let sub_w: f32 = col_w - 30.0;
    let row_w: f32 = col_w * 3.0 + 20.0;

    var hdr_right = kui_ui::div(ui).flex_row().items_center().gap(10.0).flex_none()
        .child(
            kui_ui::div(ui).id_u64(eid_spend).role(kgpui::Role.Button).aria_label(kui::tr(ui, "+ Step spend", "+ 模拟计费")).tab_index(0)
                .h(29.0).px_pad(10.0).rounded(7.0).bg(p.card).border_1().border_color(p.line_strong).hover_bg(p.chip_hover).cursor_pointer().flex_none()
                .flex_row().items_center().gap(5.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Coins, 12.5, p.ink))
                .child(kui_ui::text_el(ui, kui::tr(ui, "+ Step spend", "+ 模拟计费")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
        )
        .child(kui_ui::text_el(ui, str(t.nodes.len, " ", kui::tr(ui, "agents", "个智能体"))).text_size(12.0).text_color(p.muted).whitespace_nowrap());

    if run_cnt > 0 {
        hdr_right = hdr_right.child(kui_ui::text_el(ui, str(run_cnt, " ", kui::tr(ui, "running", "运行中"))).text_size(12.0).font_medium().text_color(p.blue).whitespace_nowrap());
    }
    if wait_cnt > 0 {
        let pop_active = t.header_pop == HeaderFilterPopover.Waiting;
        let w_lbl = str(wait_cnt, " ", kui::tr(ui, "needs you", "待确认"));
        hdr_right = hdr_right.child(
            kui_ui::div(ui).id_u64(eid_wait_btn).role(kgpui::Role.Button).aria_label(w_lbl).tab_index(0)
                .h(23.0).px_pad(8.0).rounded(6.0).bg(p.amber_soft).border_1().border_color(if pop_active { p.amber } else { p.amber.opacity(0.26) })
                .hover_bg(p.amber.opacity(0.22)).cursor_pointer().flex_none()
                .flex_row().items_center().gap(3.5)
                .child(kui_ui::text_el(ui, w_lbl).text_size(11.5).font_semibold().text_color(p.amber_ink).whitespace_nowrap())
                .child(kui::pro_icon(ui, if pop_active { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 11.0, p.amber_ink))
        );
    }
    hdr_right = hdr_right.child(kui_ui::text_el(ui, total_buf).text_size(12.5).font_mono().font_semibold().text_color(p.strong).whitespace_nowrap());

    let header = kui_ui::div(ui).w(row_w).flex_row().items_center().justify_between().gap(8.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(7.0).flex_none()
                .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 15.0, p.blue))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Agents", "智能体层级树")).text_size(14.0).font_semibold().text_color(p.strong).whitespace_nowrap())
        )
        .child(hdr_right);

    let focus_idx = if t.hovered_idx >= 0 { t.hovered_idx } else { t.selected_idx };
    let root_folded = is_folded(t.collapsed_mask, 0);
    let root_card = render_node_card(ui, t, 0, p, base, col_w, !is_in_focus_chain(t, focus_idx, 0));

    var stage = kui_ui::div(ui).w(row_w).flex_col().items_center().mt(4.0)
        .child(root_card);

    if !root_folded {
        // Column 1: researcher (idx 1) + scraper (idx 2) + analyst (idx 3)
        var col1 = kui_ui::div(ui).w(col_w).flex_none().flex_col()
            .child(render_node_card(ui, t, 1, p, base, col_w, !is_in_focus_chain(t, focus_idx, 1)));
        if !is_folded(t.collapsed_mask, 1) {
            col1 = col1.child(
                kui_ui::div(ui).flex_row().items_start().pl(8.0)
                    .child(sub_branch_elbow(ui, p, 2))
                    .child(
                        kui_ui::div(ui).pt(10.0).flex_col().gap(10.0)
                            .child(render_node_card(ui, t, 2, p, base, sub_w, !is_in_focus_chain(t, focus_idx, 2)))
                            .child(render_node_card(ui, t, 3, p, base, sub_w, !is_in_focus_chain(t, focus_idx, 3)))
                    )
            );
        }

        // Column 2: writer (idx 4)
        let col2 = kui_ui::div(ui).w(col_w).flex_none().flex_col()
            .child(render_node_card(ui, t, 4, p, base, col_w, !is_in_focus_chain(t, focus_idx, 4)));

        // Column 3: coder (idx 5) + checkout-sub (idx 6) + optional spawned test verifiers (idx 7..)
        var col3 = kui_ui::div(ui).w(col_w).flex_none().flex_col()
            .child(render_node_card(ui, t, 5, p, base, col_w, !is_in_focus_chain(t, focus_idx, 5)));
        if !is_folded(t.collapsed_mask, 5) {
            let coder_kids = direct_child_count(t, 5);
            var c3_kids = kui_ui::div(ui).pt(10.0).flex_col().gap(10.0);
            for k in 6..t.nodes.len {
                if t.nodes[k].parent_idx == 5 {
                    c3_kids = c3_kids.child(render_node_card(ui, t, k, p, base, sub_w, !is_in_focus_chain(t, focus_idx, k)));
                }
            }
            col3 = col3.child(
                kui_ui::div(ui).flex_row().items_start().pl(8.0)
                    .child(sub_branch_elbow(ui, p, coder_kids))
                    .child(c3_kids)
            );
        }

        let level2_row = kui_ui::div(ui).w(row_w).flex_row().items_start().justify_between()
            .child(col1)
            .child(col2)
            .child(col3);

        stage = stage
            .child(root_branch_connector(ui, p, row_w, col_w))
            .child(level2_row);
    }

    var root_el = kui_ui::div(ui).w_full().h_full().bg(p.page).p(14.0).relative().flex_col().items_center().justify_center().gap(10.0)
        .child(header)
        .child(stage);

    // Header Waiting popover
    if t.header_pop == HeaderFilterPopover.Waiting && wait_cnt > 0 && t.nodes.len > 4 {
        let wn = t.nodes[4];
        let pop = kui_ui::div(ui).absolute().top(54.0).right(24.0).z_index(18)
            .w(306.0).p(9.0).rounded(10.0).bg(p.card).border_1().border_color(p.line_strong).shadow_lg()
            .flex_col().gap(8.0)
            .child(
                kui_ui::div(ui).p(8.0).rounded(7.0).bg(p.subtle).flex_col().gap(6.0)
                    .child(kui_ui::text_el(ui, tr_tree_name(ui, wn.id, wn.name)).text_size(12.5).font_semibold().text_color(p.strong))
                    .child(kui_ui::text_el(ui, wn.ask).text_size(11.5).text_color(p.text))
                    .child(
                        kui_ui::div(ui).w_full().flex_row().items_center().justify_end().gap(6.0)
                            .child(
                                kui_ui::div(ui).id_u64(eid_pop_rej).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Reject", "拒绝")).tab_index(0)
                                    .h(26.0).px_pad(9.0).rounded(6.0).bg(p.card).border_1().border_color(p.line_strong).hover_bg(p.hover).cursor_pointer()
                                    .flex_row().items_center().justify_center()
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Reject", "拒绝")).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap())
                            )
                            .child(
                                kui_ui::div(ui).id_u64(eid_pop_app).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Approve", "批准")).tab_index(0)
                                    .h(26.0).px_pad(10.0).rounded(6.0).bg(p.primary).cursor_pointer()
                                    .flex_row().items_center().justify_center().gap(4.0)
                                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 11.5, p.on_primary))
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Approve", "批准")).text_size(11.5).font_medium().text_color(p.on_primary).whitespace_nowrap())
                            )
                    )
            );
        root_el = root_el.child(pop);
    }

    if t.selected_idx >= 0 && t.selected_idx < t.nodes.len {
        root_el = root_el.child(render_node_modal(ui, t, t.selected_idx, p, base));
    }

    if t.toast_kind != 0 && (now_s - t.toast_started) >= 0.0 && (now_s - t.toast_started) < 3.5 {
        let msg = if t.toast_kind == 1 {
            kui::tr(ui, "Approved Writer", "已批准 文案撰写员")
        } else {
            kui::tr(ui, "Rejected Writer", "已拒绝 文案撰写员")
        };
        let col = if t.toast_kind == 1 { p.green } else { p.amber };
        root_el = root_el.child(
            kui_ui::div(ui).absolute().bottom(14.0).right(18.0).z_index(30)
                .child(kui::pro_toast_banner(ui, msg, col))
        );
    }

    root_el
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let st_base = kui_ui::eid_hash("agent-tree-demo-store");
    let s0_id = kui_ui::eid_index(st_base, 0);
    let s1_id = kui_ui::eid_index(st_base, 1);

    var spawn: i64 = 0;
    var cmask: i64 = 0;
    var sel: i64 = -1;
    var wdec: i64 = 0;
    var pop_v: i64 = 0;
    var tk: i64 = 0;
    var ts: f32 = -10.0;
    {
        let s0 .= ui.state_of(s0_id);
        if !s0.initialized {
            s0.initialized = true;
            s0.int_val = 0;
            s0.scroll_x = -1.0;
            s0.scroll_y = 0.0;
            s0.float_val = 0.0;
            s0.float_val2 = 0.0;
        }
        spawn = s0.int_val;
        sel = s0.scroll_x as i64;
        cmask = s0.scroll_y as i64;
        wdec = s0.float_val as i64;
        pop_v = s0.float_val2 as i64;
    }
    {
        let s1 .= ui.state_of(s1_id);
        tk = s1.int_val;
        ts = s1.float_val;
    }

    var tree = AgentTree { .. };
    populate_default_tree(tree, "agent-tree-demo", spawn, wdec, ui);
    tree.collapsed_mask = cmask;
    tree.selected_idx = sel;
    tree.header_pop = if pop_v == 1 { HeaderFilterPopover.Waiting } else if pop_v == 2 { HeaderFilterPopover.Failed } else { HeaderFilterPopover.None };
    tree.toast_kind = tk;
    tree.toast_started = ts;

    let el = render(tree, ui);

    {
        let s0 .= ui.state_of(s0_id);
        s0.int_val = tree.spawn_counter;
        s0.scroll_x = tree.selected_idx;
        s0.scroll_y = tree.collapsed_mask;
        s0.float_val = tree.writer_decision;
        s0.float_val2 = match tree.header_pop { None => 0.0, Waiting => 1.0, Failed => 2.0 };
    }
    {
        let s1 .= ui.state_of(s1_id);
        s1.int_val = tree.toast_kind;
        s1.float_val = tree.toast_started;
    }
    el
}
