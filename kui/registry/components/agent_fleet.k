// AgentFleet — Side-by-side fleet of parallel lead agents whose sub-agent trees unfold to the right.
// Exact source-to-source pure-K port of KUI registry/src/components/agent_fleet.rs.

namespace kui_agent_fleet;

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

enum FleetStatus {
    Queued,
    Running,
    Waiting,
    Done,
    Failed,
    Stopped,
}

enum FleetResolveAction {
    Approve,
    Reject,
    Retry,
    Dismiss,
}

enum AgentFleetEvent {
    OpenChanged,
    SubAgentSelected,
    Resolved,
}

struct FleetStep {
    agent_idx: i64 = -1,
    title: const u8[:] = "",
    status: FleetStatus = FleetStatus.Done,
    tool: const u8[:] = "",
    took: const u8[:] = "",
}

struct FleetAgent {
    id: const u8[:] = "",
    name: const u8[:] = "",
    model: const u8[:] = "",
    task: const u8[:] = "",
    status: FleetStatus = FleetStatus.Running,
    tool0: const u8[:] = "",
    tool1: const u8[:] = "",
    tool2: const u8[:] = "",
    cost_cents: i64 = 15,
    elapsed_secs: i64 = 240,
    ask: const u8[:] = "",
    error: const u8[:] = "",
    parent_idx: i64 = -1, // -1 = lead agent
    depth: i64 = 0,
}

root struct AgentFleet {
    id_str: const u8[:] = "agent-fleet",
    title: const u8[:] = "",
    agents: FleetAgent[>..] = [],
    steps: FleetStep[>..] = [],
    open_lead_idx: i64 = 0,     // lead index in 0..3 or -1
    open_sub_idx: i64 = -1,     // agent index in agents[] or -1
    focused_lead_idx: i64 = 0,
    hovered_lead_idx: i64 = -1,
    hovered_sub_idx: i64 = -1,
    writer_res: i64 = 0,        // 0=Waiting, 1=Approved, 2=Rejected
    ios_res: i64 = 0,           // 0=Failed, 1=Retried, 2=Dismissed
    toast_kind: i64 = 0,        // 0=none, 1=Approve, 2=Reject, 3=Retry, 4=Dismiss
    toast_started: f32 = -10.0,
    loading: bool = false,
    empty: bool = false,
}

fn status_is_terminal(s: FleetStatus) -> bool {
    match s {
        Done => true,
        Failed => true,
        Stopped => true,
        _ => false,
    }
}

fn status_is_muted(s: FleetStatus) -> bool {
    match s {
        Queued => true,
        Stopped => true,
        _ => false,
    }
}

fn status_label(ui: const kui_ui::Ui&, s: FleetStatus) -> const u8[:] {
    match s {
        Queued => kui::tr(ui, "Queued", "排队中"),
        Running => kui::tr(ui, "Running", "运行中"),
        Waiting => kui::tr(ui, "Needs you", "待确认"),
        Done => kui::tr(ui, "Done", "已完成"),
        Failed => kui::tr(ui, "Failed", "失败"),
        Stopped => kui::tr(ui, "Stopped", "已停止"),
    }
}

fn tr_fleet_name(ui: const kui_ui::Ui&, id: const u8[:], fallback: const u8[:]) -> const u8[:] {
    if id == "launch" { return kui::tr(ui, "Launch lead", "发布负责人"); }
    if id == "support" { return kui::tr(ui, "Support lead", "工单负责人"); }
    if id == "release" { return kui::tr(ui, "Release manager", "发版管理员"); }
    if id == "analyst" { return kui::tr(ui, "Market analyst", "市场分析师"); }
    if id == "l-research" { return kui::tr(ui, "Researcher", "竞品调研员"); }
    if id == "l-writer" { return kui::tr(ui, "Writer", "文案撰写员"); }
    if id == "l-coder" { return kui::tr(ui, "Coder", "前端编码员"); }
    if id == "l-qa" { return kui::tr(ui, "QA verifier", "视觉验收员"); }
    if id == "s-triage" { return kui::tr(ui, "Triage bot", "工单分拣器"); }
    if id == "s-billing" { return kui::tr(ui, "Billing responder", "账单回复员"); }
    if id == "s-repro" { return kui::tr(ui, "Bug reproducer", "故障复现员"); }
    if id == "s-router" { return kui::tr(ui, "Escalation router", "升级路由员"); }
    if id == "r-notes" { return kui::tr(ui, "Changelog writer", "变更日志撰写"); }
    if id == "r-ios" { return kui::tr(ui, "iOS build runner", "iOS 构建器"); }
    if id == "r-tf" { return kui::tr(ui, "TestFlight uploader", "TestFlight 上传"); }
    if id == "m-prices" { return kui::tr(ui, "Pricing tracker", "价格追踪员"); }
    if id == "m-changes" { return kui::tr(ui, "Changelog reader", "动态抓取员"); }
    if id == "m-deck" { return kui::tr(ui, "Deck synthesizer", "周报合成器"); }
    fallback
}

fn tr_fleet_task(ui: const kui_ui::Ui&, en: const u8[:]) -> const u8[:] {
    if en == "Launch the new pricing page by Friday" {
        return kui::tr(ui, "Launch the new pricing page by Friday", "周五前上线新版定价页面");
    }
    if en == "Answer the 48 open tickets in the queue" {
        return kui::tr(ui, "Answer the 48 open tickets in the queue", "回复队列中 48 张待处理工单");
    }
    if en == "Ship version 2.4 to the App Store" {
        return kui::tr(ui, "Ship version 2.4 to the App Store", "将 2.4 版本提交至 App Store");
    }
    if en == "Write the weekly competitor report" {
        return kui::tr(ui, "Write the weekly competitor report", "撰写本周竞品动态分析报告");
    }
    if en == "Compare five competitors" {
        return kui::tr(ui, "Compare five competitors", "对比五家竞品定价方案");
    }
    if en == "Write the plan copy" {
        return kui::tr(ui, "Write the plan copy", "撰写套餐卡片与主标题文案");
    }
    if en == "Build billing toggle & tiers" {
        return kui::tr(ui, "Build billing toggle & tiers", "构建计费周期切换与档位表");
    }
    if en == "Verify mobile Safari & dark mode" {
        return kui::tr(ui, "Verify mobile Safari & dark mode", "验收移动端与深色模式表现");
    }
    en
}

fn fleet_avatar_seed(model: const u8[:], name: const u8[:], id: const u8[:]) -> const u8[:] {
    if kui::contains_ci(model, "claude") || kui::contains_ci(model, "opus")
        || kui::contains_ci(model, "sonnet") || kui::contains_ci(model, "haiku") {
        return "claude";
    }
    if kui::contains_ci(model, "gpt") || kui::contains_ci(model, "openai") || kui::contains_ci(model, "codex") {
        return "gpt";
    }
    if kui::contains_ci(model, "gemini") { return "gemini"; }
    if kui::contains_ci(model, "deepseek") { return "deepseek"; }
    if kui::contains_ci(model, "mistral") { return "mistral"; }
    if kui::contains_ci(model, "qwen") { return "qwen"; }
    if kui::contains_ci(name, "writer") || kui::contains_ci(name, "research")
        || kui::contains_ci(name, "billing") || kui::contains_ci(name, "notes")
        || kui::contains_ci(name, "change") || kui::contains_ci(id, "launch")
        || kui::contains_ci(id, "support") {
        return "claude";
    }
    if kui::contains_ci(name, "qa") || kui::contains_ci(name, "triage")
        || kui::contains_ci(name, "router") || kui::contains_ci(name, "analyst")
        || kui::contains_ci(name, "price") || kui::contains_ci(name, "deck") {
        return "gemini";
    }
    "gpt"
}

fn format_cents(cents: i64) -> u8[..32] {
    var out: u8[..32] = [];
    let dollars = cents / 100;
    let rem = cents % 100;
    let d_str = str("$", dollars, ".");
    out.append(d_str);
    if rem < 10 {
        out.push('0');
    }
    out.append(str(rem));
    out
}

fn format_duration_secs(secs: i64) -> u8[..32] {
    var out: u8[..32] = [];
    let mins = secs / 60;
    let rem = secs % 60;
    if mins >= 60 {
        let hrs = mins / 60;
        let m = mins % 60;
        out.append(str(hrs, "h "));
        if m < 10 { out.push('0'); }
        out.append(str(m, "m"));
    } else {
        out.append(str(mins, "m "));
        if rem < 10 { out.push('0'); }
        out.append(str(rem, "s"));
    }
    out
}

fn populate_default_fleet(f: AgentFleet&) {
    f.agents.clear();
    f.steps.clear();

    // 0: Launch lead (children: 4, 5, 6; grandchild under 6: 7)
    f.agents.push(FleetAgent {
        id: "launch", name: "Launch lead", model: "Opus 5.5",
        task: "Launch the new pricing page by Friday",
        status: FleetStatus.Running,
        tool0: "Figma", tool1: "Slack", tool2: "GitHub",
        cost_cents: 42, elapsed_secs: 843, parent_idx: -1, depth: 0,
    });
    // 1: Support lead (children: 8, 9, 10, 11)
    f.agents.push(FleetAgent {
        id: "support", name: "Support lead", model: "Sonnet 5.5",
        task: "Answer the 48 open tickets in the queue",
        status: FleetStatus.Running,
        tool0: "Slack", tool1: "Notion",
        cost_cents: 12, elapsed_secs: 1563, parent_idx: -1, depth: 0,
    });
    // 2: Release manager (children: 12, 13, 14)
    f.agents.push(FleetAgent {
        id: "release", name: "Release manager", model: "GPT-6 Sol",
        task: "Ship version 2.4 to the App Store",
        status: FleetStatus.Running,
        tool0: "GitHub", tool1: "Linear",
        cost_cents: 18, elapsed_secs: 2283, parent_idx: -1, depth: 0,
    });
    // 3: Market analyst (children: 15, 16, 17)
    f.agents.push(FleetAgent {
        id: "analyst", name: "Market analyst", model: "Gemini 3.8 Pro",
        task: "Write the weekly competitor report",
        status: FleetStatus.Done,
        tool0: "Google Drive", tool1: "Stripe",
        cost_cents: 15, elapsed_secs: 2520, parent_idx: -1, depth: 0,
    });

    // Launch children
    // 4: l-research
    f.agents.push(FleetAgent {
        id: "l-research", name: "Researcher",
        task: "Compare five competitors", status: FleetStatus.Done,
        cost_cents: 31, elapsed_secs: 420, parent_idx: 0, depth: 1,
    });
    f.steps.push(FleetStep { agent_idx: 4, title: "Scrape competitor tier tables", status: FleetStatus.Done, tool: "Globe", took: "2m 10s" });
    f.steps.push(FleetStep { agent_idx: 4, title: "Normalize annual billing discounts", status: FleetStatus.Done, took: "1m 55s" });
    f.steps.push(FleetStep { agent_idx: 4, title: "Publish matrix to shared doc", status: FleetStatus.Done, tool: "Notion", took: "2m 55s" });

    // 5: l-writer
    let writer_st = if f.writer_res == 1 {
        FleetStatus.Done
    } else if f.writer_res == 2 {
        FleetStatus.Stopped
    } else {
        FleetStatus.Waiting
    };
    let writer_cost: i64 = if f.writer_res == 1 { 46 } else { 42 };
    let writer_ask: const u8[:] = if f.writer_res == 0 {
        "Approve hero headline \"Simple pricing that scales with every team\" before staging publish?"
    } else {
        ""
    };
    f.agents.push(FleetAgent {
        id: "l-writer", name: "Writer",
        task: "Write the plan copy", status: writer_st,
        cost_cents: writer_cost, elapsed_secs: 723,
        ask: writer_ask, parent_idx: 0, depth: 1,
    });
    f.steps.push(FleetStep { agent_idx: 5, title: "Draft Pro & Enterprise card bullets", status: FleetStatus.Done, took: "3m 40s" });
    f.steps.push(FleetStep { agent_idx: 5, title: "Check Kense tone & terminology guide", status: FleetStatus.Done, took: "1m 20s" });
    f.steps.push(FleetStep {
        agent_idx: 5,
        title: "Await headline sign-off",
        status: if f.writer_res == 1 { FleetStatus.Done } else { FleetStatus.Waiting },
        took: if f.writer_res == 1 { "0m 18s" } else { "" },
    });

    // 6: l-coder
    f.agents.push(FleetAgent {
        id: "l-coder", name: "Coder",
        task: "Build billing toggle & tiers", status: FleetStatus.Running,
        cost_cents: 48, elapsed_secs: 680, parent_idx: 0, depth: 1,
    });
    f.steps.push(FleetStep { agent_idx: 6, title: "Scaffold responsive tier grid", status: FleetStatus.Done, tool: "GitHub", took: "4m 12s" });
    f.steps.push(FleetStep { agent_idx: 6, title: "Wire live Stripe price IDs", status: FleetStatus.Running, tool: "Stripe" });
    f.steps.push(FleetStep { agent_idx: 6, title: "Run visual regression suite", status: FleetStatus.Queued });

    // 7: l-qa (child of l-coder)
    f.agents.push(FleetAgent {
        id: "l-qa", name: "QA verifier",
        task: "Verify mobile Safari & dark mode", status: FleetStatus.Running,
        cost_cents: 12, elapsed_secs: 255, parent_idx: 6, depth: 2,
    });
    f.steps.push(FleetStep { agent_idx: 7, title: "Desktop 1440px contrast audit", status: FleetStatus.Done, took: "1m 48s" });
    f.steps.push(FleetStep { agent_idx: 7, title: "iPhone 390px viewport sweep", status: FleetStatus.Running });

    // Support children (8..11)
    f.agents.push(FleetAgent {
        id: "s-triage", name: "Triage bot",
        task: "Cluster tickets by topic & SLA", status: FleetStatus.Done,
        cost_cents: 18, elapsed_secs: 310, parent_idx: 1, depth: 1,
    });
    f.steps.push(FleetStep { agent_idx: 8, title: "Classify 48 open threads", status: FleetStatus.Done, took: "2m 05s" });
    f.steps.push(FleetStep { agent_idx: 8, title: "Tag enterprise priority accounts", status: FleetStatus.Done, took: "1m 05s" });

    f.agents.push(FleetAgent {
        id: "s-billing", name: "Billing responder",
        task: "Draft invoice & refund replies", status: FleetStatus.Running,
        cost_cents: 29, elapsed_secs: 640, parent_idx: 1, depth: 1,
    });
    f.steps.push(FleetStep { agent_idx: 9, title: "Verify Stripe invoice webhooks", status: FleetStatus.Done, tool: "Stripe", took: "3m 10s" });
    f.steps.push(FleetStep { agent_idx: 9, title: "Drafting 14 customer replies", status: FleetStatus.Running });

    f.agents.push(FleetAgent {
        id: "s-repro", name: "Bug reproducer",
        task: "Reproduce SSO callback timeout", status: FleetStatus.Running,
        cost_cents: 24, elapsed_secs: 590, parent_idx: 1, depth: 1,
    });
    f.steps.push(FleetStep { agent_idx: 10, title: "Replay SAML assertion trace", status: FleetStatus.Running });

    f.agents.push(FleetAgent {
        id: "s-router", name: "Escalation router",
        task: "Notify on-call engineer for P1s", status: FleetStatus.Queued,
        cost_cents: 4, elapsed_secs: 0, parent_idx: 1, depth: 1,
    });

    // Release children (12..14)
    f.agents.push(FleetAgent {
        id: "r-notes", name: "Changelog writer",
        task: "Compile 34 merged PRs into notes", status: FleetStatus.Done,
        cost_cents: 14, elapsed_secs: 380, parent_idx: 2, depth: 1,
    });
    f.steps.push(FleetStep { agent_idx: 12, title: "Summarize customer-facing fixes", status: FleetStatus.Done, took: "3m 50s" });

    let ios_st = if f.ios_res == 1 {
        FleetStatus.Running
    } else if f.ios_res == 2 {
        FleetStatus.Stopped
    } else {
        FleetStatus.Failed
    };
    let ios_cost: i64 = if f.ios_res == 1 { 25 } else { 22 };
    let ios_err: const u8[:] = if f.ios_res == 0 {
        "Provisioning profile expired for com.kense.app.release (exit code 65)."
    } else {
        ""
    };
    f.agents.push(FleetAgent {
        id: "r-ios", name: "iOS build runner",
        task: "Archive & sign release ipa", status: ios_st,
        cost_cents: ios_cost, elapsed_secs: 810,
        error: ios_err, parent_idx: 2, depth: 1,
    });
    f.steps.push(FleetStep { agent_idx: 13, title: "Compile Release arm64 targets", status: FleetStatus.Done, took: "9m 40s" });
    f.steps.push(FleetStep {
        agent_idx: 13,
        title: "CodeSign release archive",
        status: if f.ios_res == 1 { FleetStatus.Running } else { FleetStatus.Failed },
    });

    f.agents.push(FleetAgent {
        id: "r-tf", name: "TestFlight uploader",
        task: "Upload signed build to App Store Connect", status: FleetStatus.Stopped,
        cost_cents: 5, elapsed_secs: 45, parent_idx: 2, depth: 1,
    });

    // Market analyst children (15..17)
    f.agents.push(FleetAgent {
        id: "m-prices", name: "Pricing tracker",
        task: "Diff public pricing changes", status: FleetStatus.Done,
        cost_cents: 24, elapsed_secs: 780, parent_idx: 3, depth: 1,
    });
    f.steps.push(FleetStep { agent_idx: 15, title: "Compare 12 tracked SKUs", status: FleetStatus.Done, took: "6m 20s" });

    f.agents.push(FleetAgent {
        id: "m-changes", name: "Changelog reader",
        task: "Summarize shipped competitor features", status: FleetStatus.Done,
        cost_cents: 21, elapsed_secs: 840, parent_idx: 3, depth: 1,
    });
    f.steps.push(FleetStep { agent_idx: 16, title: "Extract 9 product launches", status: FleetStatus.Done, took: "7m 10s" });

    f.agents.push(FleetAgent {
        id: "m-deck", name: "Deck synthesizer",
        task: "Publish executive summary brief", status: FleetStatus.Done,
        cost_cents: 22, elapsed_secs: 900, parent_idx: 3, depth: 1,
    });
    f.steps.push(FleetStep { agent_idx: 17, title: "Share weekly digest to Slack", status: FleetStatus.Done, took: "4m 05s" });
}

fn is_descendant_of(agents: const FleetAgent[:], idx: i64, ancestor: i64) -> bool {
    var cur = agents[idx].parent_idx;
    var hops: i64 = 0;
    while cur >= 0 && hops < 8 {
        if cur == ancestor { return true; }
        cur = agents[cur].parent_idx;
        hops += 1;
    }
    false
}

fn branch_cost_cents(agents: const FleetAgent[:], lead_idx: i64) -> i64 {
    var sum: i64 = agents[lead_idx].cost_cents;
    let n = agents.len;
    for i in 0..n {
        if is_descendant_of(agents, i, lead_idx) {
            sum += agents[i].cost_cents;
        }
    }
    sum
}

fn render_pie_ring(ui: kui_ui::Ui&, ratio: f32, color: kgpui::Hsla) -> kui_ui::El {
    let sz: f32 = 12.0;
    let cx: f32 = 6.0;
    let cy: f32 = 6.0;
    var dl = kui_ui::DrawList { .. };
    var ring = kui_ui::PathBuilder { .. };
    ring.add_circle(cx, cy, 4.4, 24);
    ring.stroke_into(dl, 1.35, color.with_alpha(0.85), true);

    let r_clamped = kui_ui::clamp01(ratio);
    if r_clamped > 0.02 {
        var wedge = kui_ui::PathBuilder { .. };
        let steps: i64 = max(4, (r_clamped * 20.0) as i64);
        let start_a: f32 = -1.5707963;
        wedge.move_to(kui_ui::point(cx, cy));
        for i in 0..(steps + 1) {
            let fi: f32 = i;
            let fs: f32 = steps;
            let frac = (fi / fs) * r_clamped;
            let ang = start_a + frac * 6.2831853;
            wedge.line_to(kui_ui::point(cx + 2.7 * cos(ang), cy + 2.7 * sin(ang)));
        }
        wedge.close();
        wedge.fill_into(dl, color);
    }
    kui_ui::canvas_el(ui, sz, sz, dl.vertices).flex_none()
}

fn render_status_pill(ui: kui_ui::Ui&, p: kui::ProPalette, st: FleetStatus, now_s: f32) -> kui_ui::El {
    let bg_c = match st {
        Running => p.accent_soft,
        Waiting => p.amber_soft,
        Done => p.green_soft,
        Failed => p.red_soft,
        _ => p.chip,
    };
    let fg_c = match st {
        Running => p.blue,
        Waiting => p.amber_ink,
        Done => p.green_ink,
        Failed => p.red_ink,
        _ => p.muted,
    };

    var pill = kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(4.0).bg(bg_c).flex_none()
        .flex_row().items_center().gap(4.0);
    if st == FleetStatus.Running {
        var dl = kui_ui::DrawList { .. };
        var pb = kui_ui::PathBuilder { .. };
        pb.add_circle(5.5, 5.5, 4.0, 16);
        pb.stroke_into(dl, 1.35, fg_c.with_alpha(0.25), true);
        pb.reset();
        let a0 = -1.57 + now_s * 4.2;
        pb.add_arc(5.5, 5.5, 4.0, a0, a0 + 1.85, 10);
        pb.stroke_into(dl, 1.45, fg_c, true);
        pill = pill.child(kui_ui::canvas_el(ui, 11.0, 11.0, dl.vertices).flex_none());
    } else if st == FleetStatus.Done {
        pill = pill.child(kui::pro_icon(ui, kui::ProIcon.Check, 10.5, p.green).flex_none());
    } else if st == FleetStatus.Waiting {
        pill = pill.child(kui::pro_icon(ui, kui::ProIcon.Clock, 10.5, fg_c).flex_none());
    } else if st == FleetStatus.Failed {
        pill = pill.child(kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 10.5, fg_c).flex_none());
    }
    pill.child(
        kui_ui::text_el(ui, status_label(ui, st))
            .text_size(10.5).font_medium().text_color(fg_c).whitespace_nowrap()
    )
}

fn paint_ring_dot(dl: kui_ui::DrawList&, cx: f32, cy: f32, r: f32, fill_c: kgpui::Hsla, stroke_c: kgpui::Hsla) {
    var pb = kui_ui::PathBuilder { .. };
    pb.add_circle(cx, cy, r + 0.75, 14);
    pb.fill_into(dl, stroke_c);
    pb.reset();
    pb.add_circle(cx, cy, max(1.2, r - 0.75), 12);
    pb.fill_into(dl, fill_c);
}

fn stroke_rounded_bridge(
    dl: kui_ui::DrawList&,
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
    c: kgpui::Hsla,
    w: f32,
    pulse_frac: f32,
    pulse_c: kgpui::Hsla,
) {
    let mid_x = (x0 + x1) * 0.5;
    let dy = y1 - y0;
    let r = min(8.0, abs(dy) * 0.45);
    var pb = kui_ui::PathBuilder { .. };
    pb.move_to(kui_ui::point(x0, y0));
    if abs(dy) < 2.0 {
        pb.line_to(kui_ui::point(x1, y1));
    } else {
        let sy: f32 = if dy > 0.0 { 1.0 } else { -1.0 };
        pb.line_to(kui_ui::point(mid_x - r, y0));
        pb.quad_to(kui_ui::point(mid_x, y0), kui_ui::point(mid_x, y0 + sy * r));
        pb.line_to(kui_ui::point(mid_x, y1 - sy * r));
        pb.quad_to(kui_ui::point(mid_x, y1), kui_ui::point(mid_x + r, y1));
        pb.line_to(kui_ui::point(x1, y1));
    }
    pb.stroke_into(dl, w, c, true);

    if pulse_frac >= 0.0 {
        let t = kui_ui::clamp01(pulse_frac);
        var px: f32 = x0;
        var py: f32 = y0;
        if t < 0.35 {
            let u = t / 0.35;
            px = x0 + (mid_x - x0) * u;
            py = y0;
        } else if t < 0.65 {
            let u = (t - 0.35) / 0.30;
            px = mid_x;
            py = y0 + (y1 - y0) * u;
        } else {
            let u = (t - 0.65) / 0.35;
            px = mid_x + (x1 - mid_x) * u;
            py = y1;
        }
        var dot = kui_ui::PathBuilder { .. };
        dot.add_circle(px, py, 2.8, 12);
        dot.fill_into(dl, pulse_c);
    }
}

fn render_connector_canvas(
    ui: kui_ui::Ui&,
    p: kui::ProPalette,
    open_lead_idx: i64,
    sub_count: i64,
    open_sub_pos: i64,
    has_grand: bool,
    now_s: f32,
) -> kui_ui::El {
    let w: f32 = 44.0;
    let h: f32 = 456.0;
    var dl = kui_ui::DrawList { .. };
    if open_lead_idx < 0 || open_lead_idx > 3 || sub_count <= 0 {
        return kui_ui::canvas_el(ui, w, h, dl.vertices).flex_none();
    }

    let lead_ys: f32[4] = [56.0, 174.0, 292.0, 410.0];
    let y0 = lead_ys[open_lead_idx];
    let link_blue = if p.dark { p.blue.with_alpha(0.72) } else { kui_ui::rgb(0x83c7fe) };
    let pulse_t = fract(now_s * 0.55);

    var cur_y: f32 = 46.0;
    for i in 0..sub_count {
        let is_hot = i == open_sub_pos || open_sub_pos < 0;
        let col = if is_hot { p.blue } else { link_blue.with_alpha(0.55) };
        let sw: f32 = if i == open_sub_pos { 1.85 } else { 1.4 };
        let pf: f32 = if is_hot { fract(pulse_t + i * 0.22) } else { -1.0 };
        stroke_rounded_bridge(dl, 2.0, y0, w - 2.0, cur_y, col, sw, pf, p.blue);
        paint_ring_dot(dl, w - 2.5, cur_y, 2.5, p.card, col);
        cur_y += 98.0;
        if i == open_sub_pos {
            cur_y += 148.0;
        }
        if has_grand && i == 2 {
            cur_y += 98.0;
        }
    }
    paint_ring_dot(dl, 2.5, y0, 3.0, p.card, p.blue);
    kui_ui::canvas_el(ui, w, h, dl.vertices).flex_none()
}

fn render_sub_drawer(
    ui: kui_ui::Ui&,
    f: AgentFleet&,
    sub_idx: i64,
    p: kui::ProPalette,
    base_eid: u64,
    now_s: f32,
) -> kui_ui::El {
    let sub = f.agents[sub_idx];
    var box_el = kui_ui::div(ui).w_full().p(10.0).rounded(8.0).bg(p.card)
        .border_1().border_color(p.line_strong).flex_col().gap(8.0);

    // Waiting ask prompt
    if sub.status == FleetStatus.Waiting && sub.ask.len > 0 {
        let rej_id = kui_ui::eid_index(base_eid, 600 + sub_idx);
        let app_id = kui_ui::eid_index(base_eid, 650 + sub_idx);
        if ui.was_clicked(rej_id) {
            f.writer_res = 2;
            f.open_sub_idx = -1;
            f.toast_kind = 2;
            f.toast_started = now_s;
        }
        if ui.was_clicked(app_id) {
            f.writer_res = 1;
            f.open_sub_idx = -1;
            f.toast_kind = 1;
            f.toast_started = now_s;
        }
        let ask_box = kui_ui::div(ui).w_full().p(8.0).rounded(6.0).bg(p.amber_soft)
            .border_1().border_color(p.amber.with_alpha(0.32)).flex_col().gap(7.0)
            .child(
                kui_ui::text_el(ui, sub.ask)
                    .text_size(11.5).line_height(16.0).text_color(p.amber_ink)
            )
            .child(
                kui_ui::div(ui).w_full().flex_row().justify_end().gap(6.0)
                    .child(u64_btn(ui, rej_id, kui::tr(ui, "Reject", "拒绝"), false))
                    .child(u64_btn_icon(ui, app_id, kui::ProIcon.Check, kui::tr(ui, "Approve", "批准"), true))
            );
        box_el = box_el.child(ask_box);
    }

    // Failed error prompt
    if sub.status == FleetStatus.Failed && sub.error.len > 0 {
        let dis_id = kui_ui::eid_index(base_eid, 700 + sub_idx);
        let ret_id = kui_ui::eid_index(base_eid, 750 + sub_idx);
        if ui.was_clicked(dis_id) {
            f.ios_res = 2;
            f.open_sub_idx = -1;
            f.toast_kind = 4;
            f.toast_started = now_s;
        }
        if ui.was_clicked(ret_id) {
            f.ios_res = 1;
            f.open_sub_idx = -1;
            f.toast_kind = 3;
            f.toast_started = now_s;
        }
        let err_box = kui_ui::div(ui).w_full().p(8.0).rounded(6.0).bg(p.red_soft)
            .border_1().border_color(p.red.with_alpha(0.32)).flex_col().gap(7.0)
            .child(
                kui_ui::text_el(ui, sub.error)
                    .text_size(11.5).line_height(16.0).text_color(p.red_ink)
            )
            .child(
                kui_ui::div(ui).w_full().flex_row().justify_end().gap(6.0)
                    .child(u64_btn(ui, dis_id, kui::tr(ui, "Dismiss", "忽略"), false))
                    .child(u64_btn_icon(ui, ret_id, kui::ProIcon.Refresh, kui::tr(ui, "Retry", "重试"), true))
            );
        box_el = box_el.child(err_box);
    }

    // Steps list
    var done_steps: i64 = 0;
    var total_steps: i64 = 0;
    let sn = f.steps.len;
    for i in 0..sn {
        if f.steps[i].agent_idx == sub_idx {
            total_steps += 1;
            if f.steps[i].status == FleetStatus.Done {
                done_steps += 1;
            }
        }
    }
    if total_steps > 0 {
        let done_f: f32 = done_steps;
        let tot_f: f32 = total_steps;
        let step_ratio = done_f / max(1.0, tot_f);
        let cnt_txt = str(done_steps, "/", total_steps);
        box_el = box_el
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Tasks", "任务步骤")).text_size(11.5).font_medium().text_color(p.ink))
                    .child(kui_ui::text_el(ui, cnt_txt).text_size(11.5).text_color(p.muted).whitespace_nowrap())
            )
            .child(kui::pro_spring_bar(ui, step_ratio, p.green, 3.0));

        var list = kui_ui::div(ui).w_full().flex_col().gap(4.0);
        for i in 0..sn {
            let st = f.steps[i];
            if st.agent_idx != sub_idx { continue; }
            let right_txt: const u8[:] = match st.status {
                Done => if st.took.len > 0 { st.took } else { kui::tr(ui, "Done", "已完成") },
                Running => kui::tr(ui, "Running", "运行中"),
                Waiting => kui::tr(ui, "Needs you", "待确认"),
                Failed => kui::tr(ui, "Failed", "失败"),
                _ => kui::tr(ui, "Queued", "排队中"),
            };
            let right_col = match st.status {
                Done => p.muted,
                Running => p.blue,
                Waiting => p.amber_ink,
                Failed => p.red_ink,
                _ => p.faint,
            };
            let title_col = if status_is_muted(st.status) {
                p.faint
            } else if st.status == FleetStatus.Running || st.status == FleetStatus.Waiting || st.status == FleetStatus.Failed {
                p.strong
            } else {
                p.text
            };
            let chk_el = if st.status == FleetStatus.Done {
                kui::pro_icon(ui, kui::ProIcon.Check, 11.5, p.green).flex_none()
            } else if st.status == FleetStatus.Running {
                kui::pro_icon(ui, kui::ProIcon.Play, 10.0, p.blue).flex_none()
            } else if st.status == FleetStatus.Waiting {
                kui::pro_icon(ui, kui::ProIcon.Clock, 10.5, p.amber_ink).flex_none()
            } else if st.status == FleetStatus.Failed {
                kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 10.5, p.red_ink).flex_none()
            } else {
                kui_ui::div(ui).size(10.0).rounded(5.0).border_1().border_color(p.line_strong).flex_none()
            };
            list = list.child(
                kui_ui::div(ui).w_full().py_pad(2.0).flex_row().items_center().justify_between().gap(8.0)
                    .child(
                        kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(6.0)
                            .child(chk_el)
                            .child(kui_ui::text_el(ui, st.title).text_size(11.5).text_color(title_col))
                    )
                    .child(kui_ui::text_el(ui, right_txt).text_size(10.5).font_medium().text_color(right_col).whitespace_nowrap().flex_none())
            );
        }
        box_el = box_el.child(list);
    }

    box_el
}

fn render_sub_card(
    ui: kui_ui::Ui&,
    f: AgentFleet&,
    sub_idx: i64,
    wide: bool,
    live_secs: i64,
    p: kui::ProPalette,
    base_eid: u64,
    now_s: f32,
) -> kui_ui::El {
    let sub = f.agents[sub_idx];
    let card_id = kui_ui::eid_index(base_eid, 200 + sub_idx);
    if ui.was_clicked(card_id) {
        if f.open_sub_idx == sub_idx {
            f.open_sub_idx = -1;
        } else {
            f.open_sub_idx = sub_idx;
        }
    }
    let is_popped = f.open_sub_idx == sub_idx;
    let disp_name = tr_fleet_name(ui, sub.id, sub.name);
    let disp_task = tr_fleet_task(ui, sub.task);
    let elapsed = if sub.status == FleetStatus.Running { sub.elapsed_secs + live_secs } else { sub.elapsed_secs };

    let needs_decision = sub.status == FleetStatus.Waiting && sub.ask.len > 0;
    let needs_resolve = sub.status == FleetStatus.Failed && sub.error.len > 0;

    var done_n: i64 = 0;
    var step_n: i64 = 0;
    let sn = f.steps.len;
    for i in 0..sn {
        if f.steps[i].agent_idx == sub_idx {
            step_n += 1;
            if f.steps[i].status == FleetStatus.Done {
                done_n += 1;
            }
        }
    }

    let action_lbl: const u8[:] = if needs_decision {
        kui::tr(ui, "Answer", "处理")
    } else if needs_resolve {
        kui::tr(ui, "Resolve", "解决")
    } else if step_n > 0 {
        kui::tr(ui, "Steps", "步骤")
    } else {
        ""
    };

    let av_accent = match sub.status {
        Waiting => p.amber,
        Failed => p.red,
        _ => p.blue,
    };

    let border_c = if is_popped { p.line_strong } else { p.line };
    let cost_s = format_cents(sub.cost_cents);
    let dur_s = format_duration_secs(elapsed);
    let dur_lbl = str("· ", dur_s);

    var footer = kui_ui::div(ui).w_full().h(20.0).flex_row().items_center().justify_between().gap(6.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(3.0)
                .child(kui_ui::text_el(ui, cost_s).text_size(11.0).font_medium().text_color(p.ink).whitespace_nowrap())
                .child(kui_ui::text_el(ui, dur_lbl).text_size(11.0).text_color(p.muted).whitespace_nowrap())
        );
    if action_lbl.len > 0 {
        footer = footer.child(
            kui_ui::div(ui).h(20.0).px_pad(7.0).rounded(5.0)
                .bg(if is_popped { p.chip_hover } else { p.chip })
                .border_1().border_color(p.line).flex_none()
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, action_lbl).text_size(10.5).font_medium().text_color(p.ink).whitespace_nowrap())
        );
    }

    var body = kui_ui::div(ui).id_u64(card_id).w_full().p(10.0).pb(8.0)
        .rounded(8.0).bg(p.card).hover_bg(p.subtle).border_1().border_color(border_c)
        .cursor_pointer().flex_col().gap(6.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0).min_w(0.0)
                .child(kui::pro_agent_avatar(ui, fleet_avatar_seed(sub.model, sub.name, sub.id), 22.0))
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0)
                        .child(kui_ui::text_el(ui, disp_name).text_size(12.5).font_medium().text_color(p.strong))
                )
                .child(render_status_pill(ui, p, sub.status, now_s))
        )
        .child(kui_ui::text_el(ui, disp_task).text_size(11.5).line_height(16.0).text_color(p.text));

    if step_n > 0 {
        let df: f32 = done_n;
        let sf: f32 = step_n;
        let bar_col = match sub.status {
            Failed => p.red,
            Waiting => p.amber,
            Done => p.green,
            _ => p.blue,
        };
        body = body.child(kui::pro_spring_bar(ui, df / max(1.0, sf), bar_col, 2.5));
    }
    body = body.child(footer);

    if status_is_muted(sub.status) {
        body = body.opacity(0.68);
    }

    var wrap = kui_ui::div(ui).flex_col().gap(6.0);
    if wide {
        wrap = wrap.w(248.0);
    } else {
        wrap = wrap.w_full();
    }
    wrap = wrap.child(body);
    if is_popped {
        wrap = wrap.child(render_sub_drawer(ui, f, sub_idx, p, base_eid, now_s));
    }
    wrap
}

fn slide_f32(ui: kui_ui::Ui&, id: u64, target: f32, dur: f32) -> f32 {
    let r .= ui.state_of(id);
    if !r.initialized {
        r.initialized = true;
        r.primary_slide = kui_ui::slide_new(target);
        return target;
    }
    r.primary_slide.duration(target, dur, false);
    let v, _, _ = r.primary_slide.sample(kui_ui::now_secs());
    v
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

fn render(ui: kui_ui::Ui&, f: AgentFleet&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base_eid = kui_ui::eid_hash(f.id_str);
    let now_s = kui_ui::now_secs() as f32;
    let live_secs: i64 = (now_s as i64) % 3600;

    let stage_w = clamp(ui.viewport_w - 40.0, 560.0, 920.0);
    let wide = stage_w >= 650.0;

    if f.empty || f.agents.len == 0 {
        return kui::pro_empty_state(
            ui,
            kui::ProIcon.Sparkles,
            kui::tr(ui, "No agents in fleet", "舰队中暂无智能体"),
            kui::tr(ui, "Launch one or more orchestrator agents to compare progress, cost, and sub-agent trees.", "启动一个或多个主控智能体，即可并排查看子智能体进度、待办审批与实时花费。"),
        );
    }

    // Aggregate counts & fleet cost
    let n = f.agents.len;
    var lead_count: i64 = 0;
    var sub_count: i64 = 0;
    var running_count: i64 = 0;
    var waiting_count: i64 = 0;
    var total_cost_cents: i64 = 0;
    for i in 0..n {
        let ag = f.agents[i];
        if ag.parent_idx < 0 { lead_count += 1; } else { sub_count += 1; }
        if ag.status == FleetStatus.Running { running_count += 1; }
        if ag.status == FleetStatus.Waiting { waiting_count += 1; }
        total_cost_cents += ag.cost_cents;
    }

    let title_str: const u8[:] = if f.title.len > 0 { f.title } else { kui::tr(ui, "Fleet", "智能体舰队") };
    let counts_txt = str(lead_count, " ", kui::tr(ui, "agents", "个主智能体"), " / ", sub_count, " ", kui::tr(ui, "sub-agents", "个子智能体"));
    let total_cost_txt = format_cents(total_cost_cents);

    var header_right = kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(10.0)
        .child(kui_ui::text_el(ui, counts_txt).text_size(12.0).text_color(p.muted).whitespace_nowrap());
    if running_count > 0 {
        header_right = header_right.child(
            kui_ui::text_el(ui, str(running_count, " ", kui::tr(ui, "running", "运行中")))
                .text_size(12.0).text_color(p.muted).whitespace_nowrap()
        );
    }
    if waiting_count > 0 {
        header_right = header_right.child(
            kui_ui::text_el(ui, str(waiting_count, " ", kui::tr(ui, "needs you", "待确认")))
                .text_size(12.0).font_medium().text_color(p.amber_ink).whitespace_nowrap()
        );
    }
    header_right = header_right.child(
        kui_ui::text_el(ui, total_cost_txt).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap()
    );

    let header = kui_ui::div(ui).w_full().mb(14.0).flex_row().flex_wrap().items_center().justify_between().gap(8.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(7.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 14.0, p.blue).flex_none())
                .child(kui_ui::text_el(ui, title_str).text_size(13.5).font_medium().text_color(p.strong).whitespace_nowrap())
        )
        .child(header_right);

    // Left column: 4 lead orchestrator cards
    var left_col = kui_ui::div(ui).flex_col().gap(8.0);
    if wide {
        left_col = left_col.w(288.0).flex_none();
    } else {
        left_col = left_col.w_full();
    }

    for li in 0..4 {
        let lead = f.agents[li];
        let lead_id = kui_ui::eid_index(base_eid, 10 + li);
        if ui.was_clicked(lead_id) {
            if f.open_lead_idx == li {
                f.open_lead_idx = -1;
            } else {
                f.open_lead_idx = li;
                f.focused_lead_idx = li;
            }
            f.open_sub_idx = -1;
        }
        let is_open = f.open_lead_idx == li;
        let is_hov = ui.is_hovered(lead_id);
        let dim_target: f32 = if f.open_lead_idx < 0 || is_open { 1.0 } else if is_hov { 0.86 } else { 0.54 };
        let l_op = slide_f32(ui, kui_ui::eid_index(base_eid, 40 + li), dim_target, 0.28);

        let disp_name = tr_fleet_name(ui, lead.id, lead.name);
        let disp_task = tr_fleet_task(ui, lead.task);
        let b_cost = branch_cost_cents(f.agents, li);
        let elapsed = if lead.status == FleetStatus.Running { lead.elapsed_secs + live_secs } else { lead.elapsed_secs };

        // Summarize sub-agents of lead
        var subs_tot: i64 = 0;
        var subs_fin: i64 = 0;
        var subs_wait: i64 = 0;
        var subs_fail: i64 = 0;
        var subs_run: i64 = 0;
        for k in 0..n {
            if is_descendant_of(f.agents, k, li) {
                subs_tot += 1;
                let st = f.agents[k].status;
                if status_is_terminal(st) { subs_fin += 1; }
                if st == FleetStatus.Waiting { subs_wait += 1; }
                if st == FleetStatus.Failed { subs_fail += 1; }
                if st == FleetStatus.Running { subs_run += 1; }
            }
        }
        let fin_f: f32 = subs_fin;
        let tot_f: f32 = max(1, subs_tot);
        let pie_ratio: f32 = if subs_tot == 0 {
            if status_is_terminal(lead.status) { 1.0 } else { 0.35 }
        } else if subs_wait == 0 && subs_fail == 0 && subs_run == 0 {
            1.0
        } else {
            fin_f / tot_f
        };
        let sum_tone = if subs_wait > 0 {
            p.amber_ink
        } else if subs_fail > 0 {
            p.red_ink
        } else {
            p.muted
        };
        let sum_txt = if subs_tot == 0 {
            str(kui::tr(ui, "Solo agent", "独立运行"))
        } else if subs_wait > 0 {
            str(subs_wait, " ", kui::tr(ui, "needs you", "待确认"))
        } else if subs_fail > 0 {
            str(subs_fail, " ", kui::tr(ui, "failed", "已失败"))
        } else if subs_run > 0 {
            str(subs_run, "/", subs_tot, " ", kui::tr(ui, "running", "运行中"))
        } else {
            str(kui::tr(ui, "All", "全部"), " ", subs_tot, " ", kui::tr(ui, "done", "已完成"))
        };

        var task_row = kui_ui::div(ui).w_full().h(18.0).flex_row().items_center().gap(6.0).min_w(0.0);
        if lead.tool0.len > 0 {
            var tools_strip = kui_ui::div(ui).flex_none().flex_row().items_center();
            tools_strip = tools_strip.child(kui::pro_app_tile(ui, lead.tool0, 16.0));
            if lead.tool1.len > 0 {
                tools_strip = tools_strip.child(kui_ui::div(ui).ml(-4.0).child(kui::pro_app_tile(ui, lead.tool1, 16.0)));
            }
            if lead.tool2.len > 0 {
                tools_strip = tools_strip.child(kui_ui::div(ui).ml(-4.0).child(kui::pro_app_tile(ui, lead.tool2, 16.0)));
            }
            task_row = task_row.child(tools_strip);
        }
        task_row = task_row.child(
            kui_ui::div(ui).flex_1().min_w(0.0)
                .child(kui_ui::text_el(ui, disp_task).text_size(11.5).line_height(16.0).text_color(p.text))
        );

        let bar_col = if lead.status == FleetStatus.Done { p.green } else { p.blue };
        let b_cost_s = format_cents(b_cost);
        let dur_s = format_duration_secs(elapsed);

        let card = kui_ui::div(ui).id_u64(lead_id).w_full().p(10.0).pb(8.0)
            .rounded(10.0).bg(p.card).hover_bg(p.subtle)
            .border_1().border_color(if is_open { p.line_strong } else { p.line })
            .opacity(l_op).cursor_pointer().flex_col().gap(6.0)
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0).min_w(0.0)
                    .child(kui::pro_agent_avatar(ui, fleet_avatar_seed(lead.model, lead.name, lead.id), 22.0))
                    .child(
                        kui_ui::div(ui).flex_1().min_w(0.0).flex_col()
                            .child(kui_ui::text_el(ui, disp_name).text_size(13.0).font_medium().text_color(p.strong))
                            .child(kui_ui::text_el(ui, lead.model).text_size(11.0).text_color(p.muted))
                    )
                    .child(render_status_pill(ui, p, lead.status, now_s))
            )
            .child(task_row)
            .child(kui::pro_spring_bar(ui, pie_ratio, bar_col, 2.5))
            .child(
                kui_ui::div(ui).w_full().h(20.0).flex_row().items_center().justify_between().gap(8.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(5.0).min_w(0.0)
                            .child(render_pie_ring(ui, pie_ratio, sum_tone))
                            .child(kui_ui::text_el(ui, sum_txt).text_size(11.0).font_medium().text_color(sum_tone).whitespace_nowrap())
                    )
                    .child(
                        kui_ui::div(ui).flex_none().flex_row().items_center().gap(3.0)
                            .child(kui_ui::text_el(ui, b_cost_s).text_size(11.0).font_medium().text_color(p.ink).whitespace_nowrap())
                            .child(kui_ui::text_el(ui, str("· ", dur_s)).text_size(11.0).text_color(p.muted).whitespace_nowrap())
                    )
            );
        left_col = left_col.child(card);
    }

    // Right column: unfolded sub-agent tree for open_lead_idx
    var body_row = kui_ui::div(ui).w_full();
    if wide {
        body_row = body_row.flex_row().items_start().gap(0.0).child(left_col);
    } else {
        body_row = body_row.flex_col().gap(12.0).child(left_col);
    }

    if f.open_lead_idx >= 0 && f.open_lead_idx < 4 {
        let open_li = f.open_lead_idx;
        var direct_subs: i64[..8] = [];
        for i in 0..n {
            if f.agents[i].parent_idx == open_li {
                direct_subs.push(i);
            }
        }
        var open_sub_pos: i64 = -1;
        var has_grand = false;
        let dlen = direct_subs.len;
        for j in 0..dlen {
            if direct_subs[j] == f.open_sub_idx {
                open_sub_pos = j;
            }
            for k in 0..n {
                if f.agents[k].parent_idx == direct_subs[j] {
                    has_grand = true;
                }
            }
        }

        if wide {
            body_row = body_row.child(render_connector_canvas(ui, p, open_li, dlen, open_sub_pos, has_grand, now_s));
        }

        var right_col = kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(10.0);
        for j in 0..dlen {
            let s_idx = direct_subs[j];
            right_col = right_col.child(render_sub_card(ui, f, s_idx, wide, live_secs, p, base_eid, now_s));

            // Render grandchildren (depth 2, e.g., l-qa under l-coder)
            for k in 0..n {
                if f.agents[k].parent_idx == s_idx {
                    var elbow_dl = kui_ui::DrawList { .. };
                    var epb = kui_ui::PathBuilder { .. };
                    epb.move_to(kui_ui::point(8.0, 0.0));
                    epb.line_to(kui_ui::point(8.0, 34.0));
                    epb.quad_to(kui_ui::point(8.0, 42.0), kui_ui::point(16.0, 42.0));
                    epb.line_to(kui_ui::point(24.0, 42.0));
                    epb.stroke_into(elbow_dl, 1.4, p.blue.with_alpha(0.65), true);
                    paint_ring_dot(elbow_dl, 23.0, 42.0, 2.3, p.card, p.blue);

                    let grand_row = kui_ui::div(ui).w_full().flex_row().items_start().gap(0.0)
                        .child(kui_ui::canvas_el(ui, 26.0, 60.0, elbow_dl.vertices).flex_none())
                        .child(render_sub_card(ui, f, k, wide, live_secs, p, base_eid, now_s));
                    right_col = right_col.child(grand_row);
                }
            }
        }
        body_row = body_row.child(right_col);
    }

    var root_el = kui_ui::div(ui).w(stage_w).p(14.0).rounded(14.0)
        .bg(p.panel).border_1().border_color(p.line).relative().flex_col()
        .child(header)
        .child(body_row);

    let toast_age = now_s - f.toast_started;
    if f.toast_kind > 0 && toast_age >= 0.0 && toast_age < 2.6 {
        let tmsg: const u8[:] = if f.toast_kind == 1 {
            kui::tr(ui, "Approved Writer", "已批准 文案撰写员")
        } else if f.toast_kind == 2 {
            kui::tr(ui, "Rejected Writer", "已拒绝 文案撰写员")
        } else if f.toast_kind == 3 {
            kui::tr(ui, "Retrying iOS build runner", "正在重试 iOS 构建器")
        } else {
            kui::tr(ui, "Dismissed iOS build runner", "已忽略 iOS 构建器")
        };
        root_el = root_el.child(kui::pro_toast_banner(ui, tmsg, p.blue));
    }

    root_el
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let st_base = kui_ui::eid_hash("agent-fleet-st");
    let st0 = kui_ui::eid_index(st_base, 0);
    let st1 = kui_ui::eid_index(st_base, 1);

    var fleet = AgentFleet { .. };
    {
        let r0 .= ui.state_of(st0);
        if r0.initialized {
            fleet.open_lead_idx = r0.int_val;
            fleet.open_sub_idx = (r0.scroll_x as i64) - 1;
            fleet.writer_res = (r0.scroll_y as i64);
        } else {
            fleet.open_lead_idx = 0;
            fleet.open_sub_idx = -1;
            fleet.writer_res = 0;
        }
    }
    {
        let r1 .= ui.state_of(st1);
        if r1.initialized {
            fleet.ios_res = r1.int_val;
            fleet.toast_kind = (r1.scroll_x as i64);
            fleet.toast_started = r1.float_val;
        } else {
            fleet.ios_res = 0;
            fleet.toast_kind = 0;
            fleet.toast_started = -10.0;
        }
    }

    populate_default_fleet(fleet);
    let el = render(ui, fleet);

    {
        let r0 .= ui.state_of(st0);
        r0.initialized = true;
        r0.int_val = fleet.open_lead_idx;
        r0.scroll_x = (fleet.open_sub_idx + 1);
        r0.scroll_y = fleet.writer_res;
    }
    {
        let r1 .= ui.state_of(st1);
        r1.initialized = true;
        r1.int_val = fleet.ios_res;
        r1.scroll_x = fleet.toast_kind;
        r1.float_val = fleet.toast_started;
    }
    el
}
