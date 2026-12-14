// AgentCrew — Persistent multi-agent crew tree with live handoff pulses and steering controls.
// Exact source-to-source pure-K port of KUI registry/src/components/agent_crew.rs.

namespace kui_agent_crew;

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

let CORNER_HANDOFF_SVG: const u8[:] = "<path d=\"M5 5V10.5C5 12.433 6.567 14 8.5 14H19M19 14L15 10M19 14L15 18\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.8\" fill=\"none\"/>";

enum CrewStatus {
    Active,
    Idle,
    Paused,
    Waiting,
    Done,
    Failed,
}

enum CrewSteerAction {
    Pause,
    Resume,
    Stop,
    Approve,
    Decline,
    Retry,
    Message,
}

enum AgentCrewEvent {
    Selected,
    ProjectChanged,
    HandoffTriggered,
    Steered,
}

enum GlowSide {
    Top,
    Left,
}

struct CrewLastHandoff {
    from: const u8[:] = "",
    text: const u8[:] = "",
}

struct CrewHandoff {
    id: const u8[:] = "",
    from: const u8[:] = "",
    to: const u8[:] = "",
    label: const u8[:] = "",
}

struct CrewProject {
    id: const u8[:] = "",
    name: const u8[:] = "",
}

struct ActiveFlight {
    from_idx: i64 = 0,
    to_idx: i64 = 1,
    started: f32 = 0.0,
    label: const u8[:] = "",
}

struct CrewAgent {
    id: const u8[:] = "",
    name: const u8[:] = "",
    model: const u8[:] = "Claude Sonnet",
    status: CrewStatus = CrewStatus.Idle,
    activity: const u8[:] = "",
    context: f32 = 0.18,
    context_limit: i64 = 200000,
    tool0: const u8[:] = "",
    tool1: const u8[:] = "",
    tool2: const u8[:] = "",
    last: CrewLastHandoff = CrewLastHandoff { .. },
    task: const u8[:] = "",
    cost_cents: i64 = 12,
    elapsed_secs: i64 = 140,
    parent_idx: i64 = -1,
    branch_idx: i64 = 0,
    depth: i64 = 0,
}

root struct AgentCrew {
    id_str: const u8[:] = "checkout-crew",
    projects: CrewProject[>..] = [],
    agents: CrewAgent[>..] = [],
    active_project_idx: i64 = 0,
    project_menu_open: bool = false,
    open_agent_idx: i64 = -1,
    inspector_details_open: bool = true,
    handoff_step: i64 = 0,
    steer_override_idx: i64 = -1,
    steer_override_action: i64 = 0, // 0=none, 1=Pause, 2=Resume, 3=Stop, 4=Approve, 5=Decline, 6=Retry, 7=Message
    active_flight: ActiveFlight = ActiveFlight { .. },
    toast_action: i64 = 0,
    toast_started: f32 = -10.0,
    loading: bool = false,
    empty: bool = false,
}

fn crew_status_label(ui: const kui_ui::Ui&, s: CrewStatus) -> const u8[:] {
    match s {
        Active => kui::tr(ui, "Working", "工作中"),
        Idle => kui::tr(ui, "Idle", "空闲"),
        Paused => kui::tr(ui, "Paused", "已暂停"),
        Waiting => kui::tr(ui, "Needs you", "待确认"),
        Done => kui::tr(ui, "Done", "已完成"),
        Failed => kui::tr(ui, "Failed", "失败"),
    }
}

fn tr_project_name(ui: const kui_ui::Ui&, id: const u8[:], fallback: const u8[:]) -> const u8[:] {
    if id == "checkout-crash" { return kui::tr(ui, "Fix the checkout crash", "修复结账崩溃故障"); }
    if id == "pricing-rollout" { return kui::tr(ui, "Q4 pricing rollout", "Q4 定价页上线"); }
    if id == "auth-migration" { return kui::tr(ui, "Auth token migration", "鉴权令牌迁移"); }
    fallback
}

fn tr_agent_name(ui: const kui_ui::Ui&, id: const u8[:], fallback: const u8[:]) -> const u8[:] {
    if id == "lead" || id == "p-lead" || id == "a-lead" || id == "Lead" { return kui::tr(ui, "Lead", "主控智能体"); }
    if id == "research" || id == "Researcher" { return kui::tr(ui, "Researcher", "调研员"); }
    if id == "web-search" || id == "Web search" { return kui::tr(ui, "Web search", "网页检索"); }
    if id == "coder" || id == "Coder" { return kui::tr(ui, "Coder", "编码员"); }
    if id == "linter" || id == "Linter" { return kui::tr(ui, "Linter", "静态检查"); }
    if id == "test-runner" || id == "Test runner" { return kui::tr(ui, "Test runner", "测试执行"); }
    if id == "reviewer" || id == "Reviewer" { return kui::tr(ui, "Reviewer", "代码审查"); }
    if id == "docs-writer" || id == "Docs writer" { return kui::tr(ui, "Docs writer", "文档撰写"); }
    if id == "p-billing" { return kui::tr(ui, "Billing sync", "计费同步"); }
    if id == "p-copy" { return kui::tr(ui, "Copywriter", "文案撰写"); }
    if id == "p-seo" { return kui::tr(ui, "SEO auditor", "SEO 审计"); }
    if id == "p-qa" { return kui::tr(ui, "Stage verifier", "预发验证"); }
    if id == "a-rotator" { return kui::tr(ui, "Key rotator", "密钥轮换"); }
    if id == "a-audit" { return kui::tr(ui, "Audit logger", "审计记录"); }
    fallback
}

fn tr_activity(ui: const kui_ui::Ui&, en: const u8[:]) -> const u8[:] {
    if en == "Delegating" { return kui::tr(ui, "Delegating", "正在分发任务"); }
    if en == "Tracing cart.ts" { return kui::tr(ui, "Tracing cart.ts", "正在追踪 cart.ts"); }
    if en == "Searching docs" { return kui::tr(ui, "Searching docs", "正在检索文档"); }
    if en == "Waiting for work" { return kui::tr(ui, "Waiting for work", "等待分配任务"); }
    if en == "Idle" { return kui::tr(ui, "Idle", "空闲待命"); }
    if en == "Approve Stripe live publish?" { return kui::tr(ui, "Approve Stripe live publish?", "确认发布至 Stripe 生产环境？"); }
    if en == "Syncing annual tiers" { return kui::tr(ui, "Syncing annual tiers", "正在同步年付档位"); }
    if en == "Drafted FAQ table" { return kui::tr(ui, "Drafted FAQ table", "已完成常见问答表格"); }
    if en == "Checking canonical tags" { return kui::tr(ui, "Checking canonical tags", "正在校验规范链接标签"); }
    if en == "Legacy JWT signature mismatch" { return kui::tr(ui, "Legacy JWT signature mismatch", "旧版 JWT 签名校验失败"); }
    en
}

fn crew_avatar_seed(model: const u8[:]) -> const u8[:] {
    if kui::contains_ci(model, "claude") || kui::contains_ci(model, "opus") || kui::contains_ci(model, "sonnet") || kui::contains_ci(model, "haiku") {
        return "claude";
    }
    if kui::contains_ci(model, "gemini") { return "gemini"; }
    "gpt"
}

fn crew_provider_brand(model: const u8[:]) -> kui::BrandMark {
    if kui::contains_ci(model, "claude") || kui::contains_ci(model, "opus") || kui::contains_ci(model, "sonnet") || kui::contains_ci(model, "haiku") {
        return kui::BrandMark.Claude;
    }
    if kui::contains_ci(model, "gemini") { return kui::BrandMark.Gemini; }
    kui::BrandMark.OpenAi
}

fn branch_color_at(bi: i64, p: kui::ProPalette) -> kgpui::Hsla {
    if bi < 0 { return p.blue; }
    let m = bi % 6;
    if m == 0 { return p.purple; }
    if m == 1 { return p.cyan; }
    if m == 2 { return p.green; }
    if m == 3 { return p.orange; }
    if m == 4 { return p.pink; }
    p.teal
}

fn format_cents(cents: i64) -> u8[..32] {
    var out: u8[..32] = [];
    let d = cents / 100;
    let r = cents % 100;
    out.append(str("$", d, "."));
    if r < 10 { out.push('0'); }
    out.append(str(r));
    out
}

fn format_duration_secs(secs: i64) -> u8[..32] {
    var out: u8[..32] = [];
    if secs >= 3600 {
        let h = secs / 3600;
        let m = (secs % 3600) / 60;
        out.append(str(h, "h "));
        if m < 10 { out.push('0'); }
        out.append(str(m, "m"));
    } else if secs >= 60 {
        let m = secs / 60;
        let rem = secs % 60;
        out.append(str(m, "m "));
        if rem < 10 { out.push('0'); }
        out.append(str(rem, "s"));
    } else {
        out.append(str(secs, "s"));
    }
    out
}

fn populate_crew_project(ac: AgentCrew&) {
    ac.projects.clear();
    ac.projects.push(CrewProject { id: "checkout-crash", name: "Fix the checkout crash" });
    ac.projects.push(CrewProject { id: "pricing-rollout", name: "Q4 pricing rollout" });
    ac.projects.push(CrewProject { id: "auth-migration", name: "Auth token migration" });

    ac.agents.clear();
    let pidx = max(0, min(ac.active_project_idx, 2));

    if pidx == 0 {
        // Project 0: Fix the checkout crash (8 agents)
        ac.agents.push(CrewAgent {
            id: "lead", name: "Lead", model: "Claude Opus", status: CrewStatus.Active,
            activity: "Delegating", context: 0.22, context_limit: 200000,
            tool0: "Linear", tool1: "GitHub",
            task: "Investigate the empty-session checkout TypeError and coordinate the patch, tests, and release notes.",
            cost_cents: 48, elapsed_secs: 312, parent_idx: -1, branch_idx: -1, depth: 0,
        });
        ac.agents.push(CrewAgent {
            id: "research", name: "Researcher", model: "Claude Sonnet", status: CrewStatus.Active,
            activity: "Tracing cart.ts", context: 0.31, context_limit: 200000,
            tool0: "GitHub", tool1: "Notion",
            last: CrewLastHandoff { from: "Lead", text: "Trace null session in cart.ts" },
            task: "Locate where guest checkout drops session.cart before coupon calculation.",
            cost_cents: 24, elapsed_secs: 245, parent_idx: 0, branch_idx: 0, depth: 1,
        });
        ac.agents.push(CrewAgent {
            id: "web-search", name: "Web search", model: "Claude Haiku", status: CrewStatus.Active,
            activity: "Searching docs", context: 0.22, context_limit: 200000,
            tool0: "Slack",
            last: CrewLastHandoff { from: "Researcher", text: "Known empty-session issues?" },
            cost_cents: 6, elapsed_secs: 98, parent_idx: 1, branch_idx: 0, depth: 2,
        });
        ac.agents.push(CrewAgent {
            id: "coder", name: "Coder", model: "Claude Sonnet", status: CrewStatus.Idle,
            activity: "Waiting for work", context: 0.06, context_limit: 200000,
            tool0: "GitHub", tool1: "Linear",
            task: "Implement early empty-cart guard in cart.ts and preserve guest promo state.",
            cost_cents: 19, elapsed_secs: 180, parent_idx: 0, branch_idx: 1, depth: 1,
        });
        ac.agents.push(CrewAgent {
            id: "linter", name: "Linter", model: "GPT-5 Mini", status: CrewStatus.Idle,
            activity: "Idle", context: 0.03, context_limit: 200000,
            tool0: "GitHub", cost_cents: 2, elapsed_secs: 42, parent_idx: 3, branch_idx: 1, depth: 2,
        });
        ac.agents.push(CrewAgent {
            id: "test-runner", name: "Test runner", model: "GPT-5 Mini", status: CrewStatus.Idle,
            activity: "Idle", context: 0.05, context_limit: 200000,
            tool0: "GitHub", cost_cents: 4, elapsed_secs: 65, parent_idx: 3, branch_idx: 1, depth: 2,
        });
        ac.agents.push(CrewAgent {
            id: "reviewer", name: "Reviewer", model: "Claude Opus", status: CrewStatus.Idle,
            activity: "Waiting for work", context: 0.03, context_limit: 200000,
            tool0: "GitHub",
            task: "Audit diff safety, edge cases, and backwards compatibility before merge.",
            cost_cents: 11, elapsed_secs: 90, parent_idx: 0, branch_idx: 2, depth: 1,
        });
        ac.agents.push(CrewAgent {
            id: "docs-writer", name: "Docs writer", model: "Claude Haiku", status: CrewStatus.Idle,
            activity: "Idle", context: 0.05, context_limit: 200000,
            tool0: "Notion", cost_cents: 3, elapsed_secs: 54, parent_idx: 6, branch_idx: 2, depth: 2,
        });

        // Apply handoff step progression
        if ac.handoff_step >= 1 {
            ac.agents[3].status = CrewStatus.Active;
            ac.agents[3].activity = "Guard empty carts before coupon calc";
            ac.agents[3].last = CrewLastHandoff { from: "Lead", text: "Guard empty carts before coupon calc" };
        }
        if ac.handoff_step >= 2 {
            ac.agents[4].status = CrewStatus.Active;
            ac.agents[4].activity = "Check strict null types on cart.ts";
            ac.agents[4].last = CrewLastHandoff { from: "Coder", text: "Check strict null types on cart.ts" };
        }
        if ac.handoff_step >= 3 {
            ac.agents[6].status = CrewStatus.Active;
            ac.agents[6].activity = "Verify regression diff & release note";
            ac.agents[6].last = CrewLastHandoff { from: "Lead", text: "Verify regression diff & release note" };
        }
    } else if pidx == 1 {
        // Project 1: Q4 pricing rollout (5 agents)
        ac.agents.push(CrewAgent {
            id: "p-lead", name: "Lead", model: "Claude Opus", status: CrewStatus.Active,
            activity: "Syncing annual tiers", context: 0.46, context_limit: 200000,
            tool0: "Stripe", tool1: "Figma", tool2: "Slack",
            task: "Coordinate Q4 self-serve & enterprise pricing rollout across Stripe and marketing pages.",
            cost_cents: 64, elapsed_secs: 520, parent_idx: -1, branch_idx: -1, depth: 0,
        });
        ac.agents.push(CrewAgent {
            id: "p-billing", name: "Billing sync", model: "Claude Sonnet", status: CrewStatus.Waiting,
            activity: "Approve Stripe live publish?", context: 0.84, context_limit: 200000,
            tool0: "Stripe", tool1: "GitHub",
            last: CrewLastHandoff { from: "Lead", text: "Stage annual coupon IDs" },
            task: "Create live annual Stripe prices ($24/mo billed yearly) after operator approval.",
            cost_cents: 34, elapsed_secs: 410, parent_idx: 0, branch_idx: 0, depth: 1,
        });
        ac.agents.push(CrewAgent {
            id: "p-copy", name: "Copywriter", model: "GPT-5", status: CrewStatus.Done,
            activity: "Drafted FAQ table", context: 0.58, context_limit: 128000,
            tool0: "Notion", tool1: "Figma",
            cost_cents: 22, elapsed_secs: 290, parent_idx: 0, branch_idx: 1, depth: 1,
        });
        ac.agents.push(CrewAgent {
            id: "p-seo", name: "SEO auditor", model: "Gemini 2.5 Pro", status: CrewStatus.Active,
            activity: "Checking canonical tags", context: 0.32, context_limit: 200000,
            tool0: "Google Drive",
            cost_cents: 8, elapsed_secs: 115, parent_idx: 2, branch_idx: 1, depth: 2,
        });
        ac.agents.push(CrewAgent {
            id: "p-qa", name: "Stage verifier", model: "Claude Haiku", status: CrewStatus.Idle,
            activity: "Waiting for work", context: 0.14, context_limit: 200000,
            tool0: "GitHub", tool1: "Slack",
            cost_cents: 5, elapsed_secs: 70, parent_idx: 0, branch_idx: 2, depth: 1,
        });
    } else {
        // Project 2: Auth token migration (3 agents)
        ac.agents.push(CrewAgent {
            id: "a-lead", name: "Lead", model: "Claude Opus", status: CrewStatus.Active,
            activity: "Delegating", context: 0.62, context_limit: 200000,
            tool0: "GitHub", tool1: "Slack",
            task: "Rotate signing keys for session tokens with zero downtime across edge workers.",
            cost_cents: 71, elapsed_secs: 680, parent_idx: -1, branch_idx: -1, depth: 0,
        });
        ac.agents.push(CrewAgent {
            id: "a-rotator", name: "Key rotator", model: "Claude Sonnet", status: CrewStatus.Failed,
            activity: "Legacy JWT signature mismatch", context: 0.96, context_limit: 200000,
            tool0: "GitHub", tool1: "Linear",
            last: CrewLastHandoff { from: "Lead", text: "Verify dual-key window" },
            task: "Validate dual JWKS verification against v1 mobile refresh tokens.",
            cost_cents: 41, elapsed_secs: 495, parent_idx: 0, branch_idx: 0, depth: 1,
        });
        ac.agents.push(CrewAgent {
            id: "a-audit", name: "Audit logger", model: "Gemini 2.5 Pro", status: CrewStatus.Active,
            activity: "Tracing cart.ts", context: 0.29, context_limit: 200000,
            tool0: "Notion", tool1: "Slack",
            cost_cents: 16, elapsed_secs: 210, parent_idx: 0, branch_idx: 1, depth: 1,
        });
    }

    // Apply steering override if any
    if ac.steer_override_idx >= 0 && ac.steer_override_idx < ac.agents.len && ac.steer_override_action > 0 {
        let idx = ac.steer_override_idx;
        let act = ac.steer_override_action;
        if act == 1 {
            ac.agents[idx].status = CrewStatus.Paused;
            ac.agents[idx].activity = "Paused by you";
        } else if act == 2 {
            ac.agents[idx].status = CrewStatus.Active;
            ac.agents[idx].activity = "Resuming assigned task";
        } else if act == 3 {
            ac.agents[idx].status = CrewStatus.Idle;
            ac.agents[idx].activity = "Stopped";
        } else if act == 4 {
            ac.agents[idx].status = CrewStatus.Active;
            ac.agents[idx].activity = "Approved — applying changes";
        } else if act == 5 {
            ac.agents[idx].status = CrewStatus.Paused;
            ac.agents[idx].activity = "Declined — awaiting guidance";
        } else if act == 6 {
            ac.agents[idx].status = CrewStatus.Active;
            ac.agents[idx].context = clamp(ac.agents[idx].context * 0.65, 0.12, 0.72);
            ac.agents[idx].activity = "Retrying clean run";
        } else if act == 7 {
            ac.agents[idx].status = CrewStatus.Active;
            ac.agents[idx].last = CrewLastHandoff { from: "You", text: "Prioritize regression test" };
            ac.agents[idx].activity = "Prioritize regression test";
        }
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

fn render_crew_card(
    ui: kui_ui::Ui&,
    ac: AgentCrew&,
    idx: i64,
    compact: bool,
    p: kui::ProPalette,
    base_eid: u64,
    now_s: f32,
) -> kui_ui::El {
    let ag = ac.agents[idx];
    let bcol = branch_color_at(ag.branch_idx, p);
    let cid = kui_ui::eid_index(base_eid, 50 + idx);
    if ui.was_clicked(cid) {
        ac.project_menu_open = false;
        if ac.open_agent_idx == idx { ac.open_agent_idx = -1; } else { ac.open_agent_idx = idx; }
    }
    let is_open = ac.open_agent_idx == idx;
    let disp_name = tr_agent_name(ui, ag.id, ag.name);
    let disp_act = tr_activity(ui, ag.activity);

    let ratio = kui_ui::clamp01(ag.context);
    let used_k = ((ratio * ag.context_limit) / 1000.0 + 0.5) as i64;
    let lim_k = max(1, ag.context_limit / 1000);

    let bar_col = if ratio >= 0.95 { p.red } else if ratio >= 0.80 { p.orange } else { bcol };
    let ctx_col = if ratio >= 0.95 { p.red_ink } else if ratio >= 0.80 { p.amber_ink } else { p.muted };

    let st_bg = match ag.status {
        Active => p.accent_soft,
        Waiting => p.amber_soft,
        Done => p.green_soft,
        Failed => p.red_soft,
        _ => p.chip,
    };
    let st_fg = match ag.status {
        Active => p.blue,
        Waiting => p.amber_ink,
        Done => p.green_ink,
        Failed => p.red_ink,
        _ => p.text,
    };

    var st_pill = kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(4.0).bg(st_bg).flex_none()
        .flex_row().items_center().gap(3.5);
    if ag.status == CrewStatus.Waiting {
        st_pill = st_pill.child(kui_ui::div(ui).size(5.5).rounded(2.75).bg(p.amber).flex_none());
    } else if ag.status == CrewStatus.Done {
        st_pill = st_pill.child(kui::pro_icon(ui, kui::ProIcon.Check, 10.5, p.green).flex_none());
    } else if ag.status == CrewStatus.Failed {
        st_pill = st_pill.child(kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 10.5, st_fg).flex_none());
    } else if ag.status == CrewStatus.Paused {
        st_pill = st_pill.child(kui::pro_icon(ui, kui::ProIcon.Pause, 10.0, st_fg).flex_none());
    } else if ag.status == CrewStatus.Active {
        var dl = kui_ui::DrawList { .. };
        var pb = kui_ui::PathBuilder { .. };
        pb.add_circle(5.5, 5.5, 4.0, 14);
        pb.stroke_into(dl, 1.3, st_fg.with_alpha(0.25), true);
        pb.reset();
        let a0 = -1.57 + now_s * 4.4;
        pb.add_arc(5.5, 5.5, 4.0, a0, a0 + 1.85, 8);
        pb.stroke_into(dl, 1.4, st_fg, true);
        st_pill = st_pill.child(kui_ui::canvas_el(ui, 11.0, 11.0, dl.vertices).flex_none());
    }
    st_pill = st_pill.child(kui_ui::text_el(ui, crew_status_label(ui, ag.status)).text_size(10.5).font_medium().text_color(st_fg).whitespace_nowrap());

    let act_col = match ag.status {
        Waiting => p.amber_ink,
        Failed => p.red_ink,
        Active => kui::pro_mix_color(p.text, p.strong, 0.35 + 0.35 * sin(now_s * 3.2)),
        _ => p.text,
    };

    var name_col = kui_ui::div(ui).flex_1().min_w(0.0).flex_col()
        .child(kui_ui::text_el(ui, disp_name).text_size(12.5).font_medium().text_color(p.strong).truncate());
    if !compact && ag.model.len > 0 {
        name_col = name_col.child(kui_ui::text_el(ui, ag.model).text_size(10.5).text_color(p.muted).truncate());
    }

    let card_inner = kui_ui::div(ui).w_full().p(if compact { 8.0 } else { 9.5 })
        .rounded(8.0).bg(p.card).hover_bg(p.subtle)
        .border_1().border_color(if is_open { p.line_strong } else { p.line })
        .flex_col().gap(if compact { 4.5 } else { 5.5 })
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().gap(7.0).min_w(0.0)
                .child(kui::pro_agent_avatar(ui, crew_avatar_seed(ag.model), 22.0))
                .child(name_col)
                .child(st_pill)
        )
        .child(kui_ui::text_el(ui, disp_act).text_size(11.5).text_color(act_col))
        .child(
            kui_ui::div(ui).w_full().h(14.0).flex_row().items_center().gap(7.0)
                .child(kui_ui::div(ui).flex_1().min_w(0.0).child(kui::pro_spring_bar(ui, ratio, bar_col, 3.0)))
                .child(kui_ui::text_el(ui, str(used_k, "k / ", lim_k, "k")).text_size(10.5).text_color(ctx_col).whitespace_nowrap().flex_none())
        );

    var tray = kui_ui::div(ui).id_u64(cid).w_full().p(2.5).rounded(10.0)
        .bg(p.tray).border_1().border_color(if is_open { bcol.with_alpha(0.65) } else { p.line_soft })
        .cursor_pointer().flex_col()
        .child(card_inner);

    let has_foot = ag.tool0.len > 0 || ag.last.text.len > 0;
    if has_foot {
        var foot = kui_ui::div(ui).w_full().h(21.0).px_pad(6.0).flex_row().items_center().gap(5.0).min_w(0.0);
        if ag.tool0.len > 0 {
            var tstrip = kui_ui::div(ui).flex_none().flex_row().items_center()
                .child(kui::pro_app_tile(ui, ag.tool0, 15.0));
            if ag.tool1.len > 0 {
                tstrip = tstrip.child(kui_ui::div(ui).ml(-3.5).child(kui::pro_app_tile(ui, ag.tool1, 15.0)));
            }
            if ag.tool2.len > 0 {
                tstrip = tstrip.child(kui_ui::div(ui).ml(-3.5).child(kui::pro_app_tile(ui, ag.tool2, 15.0)));
            }
            foot = foot.child(tstrip);
        }
        if ag.last.text.len > 0 {
            let f_txt = tr_agent_name(ui, ag.last.from, ag.last.from);
            foot = foot.child(
                kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(3.5)
                    .child(kui_ui::svg_el(ui, CORNER_HANDOFF_SVG, 10.5, 24.0, p.muted).flex_none())
                    .child(kui_ui::text_el(ui, f_txt).text_size(10.5).font_medium().text_color(p.text).whitespace_nowrap().flex_none())
                    .child(kui_ui::text_el(ui, ag.last.text).flex_1().min_w(0.0).text_size(10.5).text_color(p.muted).truncate())
            );
        }
        tray = tray.child(foot);
    }
    tray
}

fn render_fan_canvas(ui: kui_ui::Ui&, w: f32, cols: i64, p: kui::ProPalette, hot_col: i64, phase: f32) -> kui_ui::El {
    let h: f32 = 32.0;
    var dl = kui_ui::DrawList { .. };
    let cx = w * 0.5;
    let mid_y = h * 0.5;
    for i in 0..cols {
        let cf: f32 = cols;
        let fi: f32 = i;
        let tx = w * ((fi + 0.5) / cf);
        let is_hot = i == hot_col;
        let col = if is_hot { p.blue } else { p.blue.with_alpha(0.45) };
        var pb = kui_ui::PathBuilder { .. };
        pb.move_to(kui_ui::point(cx, 2.0));
        if abs(tx - cx) < 2.0 {
            pb.line_to(kui_ui::point(tx, h - 2.0));
        } else {
            let sx: f32 = if tx > cx { 1.0 } else { -1.0 };
            let r: f32 = 7.0;
            pb.line_to(kui_ui::point(cx, mid_y - r));
            pb.quad_to(kui_ui::point(cx, mid_y), kui_ui::point(cx + sx * r, mid_y));
            pb.line_to(kui_ui::point(tx - sx * r, mid_y));
            pb.quad_to(kui_ui::point(tx, mid_y), kui_ui::point(tx, mid_y + r));
            pb.line_to(kui_ui::point(tx, h - 2.0));
        }
        pb.stroke_into(dl, if is_hot { 1.9 } else { 1.45 }, col, true);
        if is_hot {
            let t = kui::pro_ease(phase);
            var px: f32 = cx;
            var py: f32 = 2.0;
            if t < 0.35 {
                py = 2.0 + (mid_y - 2.0) * (t / 0.35);
            } else if t < 0.65 {
                px = cx + (tx - cx) * ((t - 0.35) / 0.30);
                py = mid_y;
            } else {
                px = tx;
                py = mid_y + (h - 2.0 - mid_y) * ((t - 0.65) / 0.35);
            }
            var dot = kui_ui::PathBuilder { .. };
            dot.add_circle(px, py, 2.8, 12);
            dot.fill_into(dl, p.blue);
        }
    }
    var ring = kui_ui::PathBuilder { .. };
    ring.add_circle(cx, 3.0, 3.2, 12);
    ring.fill_into(dl, p.blue);
    ring.reset();
    ring.add_circle(cx, 3.0, 1.7, 10);
    ring.fill_into(dl, p.card);
    kui_ui::canvas_el(ui, w, h, dl.vertices).flex_none()
}

fn render(ui: kui_ui::Ui&, ac: AgentCrew&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base_eid = kui_ui::eid_hash(ac.id_str);
    let now_s = kui_ui::now_secs() as f32;
    let stage_w = clamp(ui.viewport_w - 40.0, 560.0, 920.0);
    let wide = stage_w >= 700.0;

    let n = ac.agents.len;
    if ac.empty || n == 0 {
        return kui::pro_empty_state(
            ui, kui::ProIcon.Users,
            kui::tr(ui, "No active agent crew", "暂无活跃的智能体协作组"),
            kui::tr(ui, "Assign a lead agent and sub-agents to monitor live handoffs and context windows.", "配置主控智能体与子智能体后，即可在此实时查看上下文用量与交接脉动。"),
        );
    }

    var working_cnt: i64 = 0;
    var waiting_cnt: i64 = 0;
    var total_cost_cents: i64 = 0;
    for i in 0..n {
        if ac.agents[i].status == CrewStatus.Active { working_cnt += 1; }
        if ac.agents[i].status == CrewStatus.Waiting { waiting_cnt += 1; }
        total_cost_cents += ac.agents[i].cost_cents;
    }

    let proj_btn_id = kui_ui::eid_index(base_eid, 1);
    let handoff_btn_id = kui_ui::eid_index(base_eid, 2);
    if ui.was_clicked(proj_btn_id) {
        ac.project_menu_open = !ac.project_menu_open;
    }
    if ui.was_clicked(handoff_btn_id) {
        ac.handoff_step = (ac.handoff_step + 1) % 4;
        ac.toast_action = 8;
        ac.toast_started = now_s;
        populate_crew_project(ac);
    }

    let cur_proj = ac.projects[max(0, min(ac.active_project_idx, ac.projects.len - 1))];
    let proj_title = tr_project_name(ui, cur_proj.id, cur_proj.name);

    let proj_trigger = kui_ui::div(ui).id_u64(proj_btn_id).h(28.0).pl(8.0).pr(7.0).rounded(6.0)
        .bg(if ac.project_menu_open { p.chip } else { kui_ui::hsla(0.0, 0.0, 0.0, 0.0) })
        .hover_bg(p.chip_hover).cursor_pointer().flex_none()
        .flex_row().items_center().gap(6.0)
        .child(kui::pro_icon(ui, kui::ProIcon.Folder, 13.5, p.muted).flex_none())
        .child(kui_ui::text_el(ui, proj_title).text_size(13.0).font_medium().text_color(p.strong).whitespace_nowrap())
        .child(kui::pro_icon(ui, if ac.project_menu_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 12.0, p.muted).flex_none());

    var hdr_right = kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(8.0)
        .child(u64_btn_icon(ui, handoff_btn_id, kui::ProIcon.Bolt, kui::tr(ui, "Send handoff", "模拟交接"), false));
    if working_cnt > 0 {
        hdr_right = hdr_right.child(kui_ui::text_el(ui, str(working_cnt, " ", kui::tr(ui, "working", "工作中"))).text_size(12.0).font_medium().text_color(p.blue).whitespace_nowrap());
    }
    if waiting_cnt > 0 {
        hdr_right = hdr_right.child(kui_ui::text_el(ui, str(waiting_cnt, " ", kui::tr(ui, "needs you", "待确认"))).text_size(12.0).font_medium().text_color(p.amber_ink).whitespace_nowrap());
    }
    hdr_right = hdr_right
        .child(kui_ui::text_el(ui, format_cents(total_cost_cents)).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
        .child(kui_ui::text_el(ui, str(n, " ", kui::tr(ui, "agents", "个智能体"))).text_size(12.0).text_color(p.muted).whitespace_nowrap());

    let header = kui_ui::div(ui).w_full().mb(12.0).flex_row().flex_wrap().items_center().justify_between().gap(8.0)
        .child(proj_trigger)
        .child(hdr_right);

    // Collect level-1 children of root (index 0)
    var l1_indices: i64[..6] = [];
    for i in 1..n {
        if ac.agents[i].parent_idx == 0 {
            l1_indices.push(i);
        }
    }
    let l1_cnt = l1_indices.len;

    let lead_wrap = kui_ui::div(ui).w(if wide { 248.0 } else { stage_w - 28.0 })
        .child(render_crew_card(ui, ac, 0, false, p, base_eid, now_s));

    var l1_row = kui_ui::div(ui).w_full();
    if wide {
        l1_row = l1_row.flex_row().items_start().gap(10.0);
    } else {
        l1_row = l1_row.flex_col().gap(12.0);
    }

    for j in 0..l1_cnt {
        let l1_idx = l1_indices[j];
        let bcol = branch_color_at(ac.agents[l1_idx].branch_idx, p);
        var col = kui_ui::div(ui).flex_col().gap(8.0);
        if wide { col = col.flex_1().min_w(0.0); } else { col = col.w_full(); }
        col = col.child(render_crew_card(ui, ac, l1_idx, false, p, base_eid, now_s));

        // Render depth-2 children under this L1 branch with L-elbow connectors
        for k in 1..n {
            if ac.agents[k].parent_idx == l1_idx {
                var edl = kui_ui::DrawList { .. };
                var epb = kui_ui::PathBuilder { .. };
                epb.move_to(kui_ui::point(8.0, 0.0));
                epb.line_to(kui_ui::point(8.0, 32.0));
                epb.quad_to(kui_ui::point(8.0, 38.0), kui_ui::point(14.0, 38.0));
                epb.line_to(kui_ui::point(20.0, 38.0));
                epb.stroke_into(edl, 1.5, bcol.with_alpha(0.65), true);
                let l2_row = kui_ui::div(ui).w_full().flex_row().items_start()
                    .child(kui_ui::canvas_el(ui, 20.0, 56.0, edl.vertices).flex_none())
                    .child(kui_ui::div(ui).flex_1().min_w(0.0).child(render_crew_card(ui, ac, k, true, p, base_eid, now_s)));
                col = col.child(l2_row);
            }
        }
        l1_row = l1_row.child(col);
    }

    let hot_col = ac.handoff_step % max(1, l1_cnt);
    var tree_col = kui_ui::div(ui).w_full().flex_col().items_center().child(lead_wrap);
    if wide && l1_cnt > 0 {
        tree_col = tree_col.child(render_fan_canvas(ui, max(480.0, stage_w - 28.0), l1_cnt, p, hot_col, fract(now_s * 0.72)));
    } else {
        tree_col = tree_col.child(kui_ui::div(ui).h(10.0));
    }
    tree_col = tree_col.child(l1_row);

    var root_el = kui_ui::div(ui).w(stage_w).p(14.0).rounded(14.0)
        .bg(p.panel).border_1().border_color(p.line).relative().overflow_hidden().flex_col()
        .child(header)
        .child(tree_col);

    // Project switcher dropdown popover
    if ac.project_menu_open {
        var menu = kui_ui::div(ui).absolute().top(44.0).left(14.0).w(280.0).p(4.0)
            .rounded(10.0).bg(p.card).border_1().border_color(p.line_strong).flex_col().gap(2.0);
        for pi in 0..3 {
            let pr = ac.projects[pi];
            let opt_id = kui_ui::eid_index(base_eid, 10 + pi);
            if ui.was_clicked(opt_id) {
                ac.active_project_idx = pi;
                ac.project_menu_open = false;
                ac.open_agent_idx = -1;
                ac.steer_override_idx = -1;
                ac.steer_override_action = 0;
                ac.handoff_step = 0;
            }
            let sel = pi == ac.active_project_idx;
            var opt = kui_ui::div(ui).id_u64(opt_id).w_full().h(32.0).px_pad(8.0).rounded(7.0)
                .bg(if sel { p.select } else { kui_ui::hsla(0.0, 0.0, 0.0, 0.0) })
                .hover_bg(p.hover).cursor_pointer().flex_row().items_center().gap(8.0)
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0)
                        .child(
                            kui_ui::text_el(ui, tr_project_name(ui, pr.id, pr.name))
                                .text_size(12.5)
                                .font_weight(if sel { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                                .text_color(p.strong)
                        )
                );
            if sel {
                opt = opt.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.primary).flex_none());
            }
            menu = menu.child(opt);
        }
        root_el = root_el.child(menu);
    }

    // Steering modal when an agent card is clicked
    if ac.open_agent_idx >= 0 && ac.open_agent_idx < n {
        let idx = ac.open_agent_idx;
        let ag = ac.agents[idx];
        let bcol = branch_color_at(ag.branch_idx, p);
        let disp_name = tr_agent_name(ui, ag.id, ag.name);
        let close_id = kui_ui::eid_index(base_eid, 200);
        let scrim_id = kui_ui::eid_index(base_eid, 201);
        let act1_id = kui_ui::eid_index(base_eid, 202);
        let act2_id = kui_ui::eid_index(base_eid, 203);
        let send_id = kui_ui::eid_index(base_eid, 204);

        if ui.was_clicked(close_id) || ui.was_clicked(scrim_id) {
            ac.open_agent_idx = -1;
        }
        if ui.was_clicked(act1_id) {
            ac.steer_override_idx = idx;
            ac.steer_override_action = match ag.status {
                Active => 1,
                Waiting => 4,
                Failed => 6,
                _ => 2,
            };
            ac.toast_action = ac.steer_override_action;
            ac.toast_started = now_s;
            ac.open_agent_idx = -1;
        }
        if ui.was_clicked(act2_id) {
            ac.steer_override_idx = idx;
            ac.steer_override_action = match ag.status {
                Active => 3,
                Waiting => 5,
                Failed => 3,
                _ => 6,
            };
            ac.toast_action = ac.steer_override_action;
            ac.toast_started = now_s;
            ac.open_agent_idx = -1;
        }
        if ui.was_clicked(send_id) {
            ac.steer_override_idx = idx;
            ac.steer_override_action = 7;
            ac.toast_action = 7;
            ac.toast_started = now_s;
            ac.open_agent_idx = -1;
        }

        let ratio = kui_ui::clamp01(ag.context);
        let used_k = ((ratio * ag.context_limit) / 1000.0 + 0.5) as i64;
        let lim_k = max(1, ag.context_limit / 1000);
        let task_txt: const u8[:] = if ag.task.len > 0 { ag.task } else { tr_activity(ui, ag.activity) };

        let b1_lbl: const u8[:] = match ag.status {
            Active => kui::tr(ui, "Pause", "暂停"),
            Waiting => kui::tr(ui, "Approve", "批准"),
            Failed => kui::tr(ui, "Retry", "重试"),
            _ => kui::tr(ui, "Resume", "恢复运行"),
        };
        let b2_lbl: const u8[:] = match ag.status {
            Active => kui::tr(ui, "Stop", "停止"),
            Waiting => kui::tr(ui, "Decline", "拒绝"),
            Failed => kui::tr(ui, "Stop", "停止"),
            _ => kui::tr(ui, "Restart", "重新开始"),
        };

        let dlg = kui_ui::div(ui).w(340.0).p(12.0).rounded(10.0).bg(p.card)
            .border_1().border_color(p.line_strong).flex_col().gap(10.0)
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0)
                    .child(kui::pro_agent_avatar(ui, crew_avatar_seed(ag.model), 26.0))
                    .child(
                        kui_ui::div(ui).flex_1().min_w(0.0).flex_col()
                            .child(kui_ui::text_el(ui, disp_name).text_size(13.5).font_medium().text_color(p.strong))
                            .child(
                                kui_ui::div(ui).flex_row().items_center().gap(4.0)
                                    .child(kui::brand_mark_el(ui, crew_provider_brand(ag.model), 11.5, p.ink))
                                    .child(kui_ui::text_el(ui, ag.model).text_size(11.0).text_color(p.muted))
                            )
                    )
                    .child(
                        kui_ui::div(ui).id_u64(close_id).size(24.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                            .flex_row().items_center().justify_center()
                            .child(kui::pro_icon(ui, kui::ProIcon.Close, 13.0, p.muted))
                    )
            )
            .child(kui_ui::text_el(ui, task_txt).text_size(12.0).line_height(17.5).text_color(p.text))
            .child(
                kui_ui::div(ui).w_full().py_pad(8.0).border_t_1().border_b_1().border_color(p.line).flex_col().gap(7.0)
                    .child(
                        kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0)
                            .child(
                                kui_ui::div(ui).flex_1().flex_col().gap(2.0)
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Time", "耗时")).text_size(11.0).text_color(p.muted))
                                    .child(kui_ui::text_el(ui, format_duration_secs(ag.elapsed_secs)).text_size(12.5).font_medium().text_color(p.ink))
                            )
                            .child(
                                kui_ui::div(ui).flex_1().flex_col().gap(2.0)
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Cost", "花费")).text_size(11.0).text_color(p.muted))
                                    .child(kui_ui::text_el(ui, format_cents(ag.cost_cents)).text_size(12.5).font_medium().text_color(p.ink))
                            )
                            .child(
                                kui_ui::div(ui).flex_1().flex_col().gap(2.0)
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Context", "上下文")).text_size(11.0).text_color(p.muted))
                                    .child(kui_ui::text_el(ui, str(used_k, "k / ", lim_k, "k")).text_size(12.5).font_medium().text_color(p.ink))
                            )
                    )
                    .child(kui::pro_spring_bar(ui, ratio, bcol, 4.0))
            )
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().gap(6.0)
                    .child(u64_btn(ui, act1_id, b1_lbl, ag.status != CrewStatus.Active))
                    .child(u64_btn(ui, act2_id, b2_lbl, false))
                    .child(kui_ui::div(ui).flex_1())
                    .child(u64_btn_icon(ui, send_id, kui::ProIcon.ArrowUp, kui::tr(ui, "Steer", "发送指令"), true))
            );

        let scrim = kui_ui::div(ui).id_u64(scrim_id).absolute().inset_0()
            .bg(kui_ui::hsla(0.0, 0.0, 0.0, if p.dark { 0.48 } else { 0.22 }))
            .flex_row().items_center().justify_center().p(16.0)
            .child(dlg);
        root_el = root_el.child(scrim);
    }

    let toast_age = now_s - ac.toast_started;
    if ac.toast_action > 0 && toast_age >= 0.0 && toast_age < 2.6 {
        let tmsg: const u8[:] = if ac.toast_action == 8 {
            kui::tr(ui, "Handoff dispatched to sub-agent", "已向子智能体发送交接任务")
        } else if ac.toast_action == 1 {
            kui::tr(ui, "Paused agent", "已暂停智能体")
        } else if ac.toast_action == 4 {
            kui::tr(ui, "Approved agent", "已批准智能体继续执行")
        } else if ac.toast_action == 7 {
            kui::tr(ui, "Sent instruction to agent", "已向智能体发送指令")
        } else {
            kui::tr(ui, "Updated agent state", "已更新智能体状态")
        };
        root_el = root_el.child(kui::pro_toast_banner(ui, tmsg, p.blue));
    }

    root_el
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let st_base = kui_ui::eid_hash("agent-crew-st");
    let st0 = kui_ui::eid_index(st_base, 0);
    let st1 = kui_ui::eid_index(st_base, 1);

    var ac = AgentCrew { .. };
    {
        let r0 .= ui.state_of(st0);
        if r0.initialized {
            ac.active_project_idx = r0.int_val;
            ac.project_menu_open = r0.bool_val;
            ac.open_agent_idx = (r0.scroll_x as i64) - 1;
            ac.handoff_step = r0.scroll_y as i64;
        }
    }
    {
        let r1 .= ui.state_of(st1);
        if r1.initialized {
            ac.steer_override_idx = r1.int_val - 1;
            ac.steer_override_action = r1.scroll_x as i64;
            ac.toast_action = r1.scroll_y as i64;
            ac.toast_started = r1.float_val;
        }
    }

    populate_crew_project(ac);
    let el = render(ui, ac);

    {
        let r0 .= ui.state_of(st0);
        r0.initialized = true;
        r0.int_val = ac.active_project_idx;
        r0.bool_val = ac.project_menu_open;
        r0.scroll_x = ac.open_agent_idx + 1;
        r0.scroll_y = ac.handoff_step;
    }
    {
        let r1 .= ui.state_of(st1);
        r1.initialized = true;
        r1.int_val = ac.steer_override_idx + 1;
        r1.scroll_x = ac.steer_override_action;
        r1.scroll_y = ac.toast_action;
        r1.float_val = ac.toast_started;
    }
    el
}
