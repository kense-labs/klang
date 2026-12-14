// Unified multi-agent mission control block with event-peak recap curve, hierarchy tree, and action inbox.
// Reference: registry/src/components/mission_control.rs

namespace kui_mission_control;

import std;
import math;
import engine.motion;
import components.pro_series;
import components.pro_recap;
import engine.color;
import engine.geom;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

enum MissionFilter {
    All,
    Running,
    NeedsYou,
    Failed,
}

enum MissionAgentStatus {
    Running,
    Waiting,
    Failed,
    Done,
}

enum MissionEventKind {
    Done,
    NeedsYou,
    Failed,
}

struct MissionAgentAsk {
    title_en: const u8[:],
    title_zh: const u8[:],
    detail_en: const u8[:],
    detail_zh: const u8[:],
    choice1_en: const u8[:],
    choice1_zh: const u8[:],
    choice2_en: const u8[:],
    choice2_zh: const u8[:],
}

struct MissionAgent {
    id: const u8[:],
    name_en: const u8[:],
    name_zh: const u8[:],
    model: const u8[:],
    seed: const u8[:],
    lead_idx: i64, // -1 if lead, ordinal if child of that lead
    status: MissionAgentStatus,
    task_en: const u8[:],
    task_zh: const u8[:],
    error_en: const u8[:],
    error_zh: const u8[:],
    cost_usd: f64,
    elapsed: const u8[:],
    tool1: const u8[:],
    tool2: const u8[:],
    has_ask: bool,
    ask: MissionAgentAsk,
}

struct MissionRecapEvent {
    id: const u8[:],
    agent_idx: i64, // agent index
    lead_idx: i64,  // ordinal
    at_label: const u8[:],
    position: f32,
    weight: f32,
    kind: MissionEventKind,
    title_en: const u8[:],
    title_zh: const u8[:],
}

enum MissionControlEvent {
    None,
    FilterChanged,
    LeadSelected,
    Approved,
    Rejected,
    Answered,
    Retried,
    Dismissed,
    EventHovered,
}

struct MissionControlBlock {
    id_str: const u8[:],
    title: const u8[:] = "Mission control",
    since_label: const u8[:] = "7:08",
    now_label: const u8[:] = "7:53",
    filter: MissionFilter = MissionFilter.All,
    agents: MissionAgent[..32] = [],
    events: MissionRecapEvent[..64] = [],
    open_lead_idx: i64 = 0,
    hovered_event: i64 = -1,
    last_event: i64 = -1,
    hover_suppressed: bool = false,
    cursor: kui_ui::Slide = kui_ui::Slide {},
    tip_alpha: kui_ui::Slide = kui_ui::Slide {},
    event: MissionControlEvent = MissionControlEvent.None,
    agent_idx: i64 = -1,
    choice: i64 = -1,
    toast: MissionControlEvent = MissionControlEvent.None,
    answer: const u8[:] = "",
    timer: kui::ProToastTimer = kui::ProToastTimer {},
    loading: bool = false,
    empty: bool = false,
}

fn new(id: const u8[:] = "mission-control") -> MissionControlBlock {
    var st = MissionControlBlock { id_str: id, .. };
    st.agents.append(default_agents());
    st.events.append(default_recap_events());
    st.cursor = kui_ui::slide_snappy(0.50);
    st.tip_alpha = kui_ui::slide_snappy(0.0);
    st
}

fn filter_from_i64(v: i64) -> MissionFilter {
    if v == 1 { MissionFilter.Running }
    else if v == 2 { MissionFilter.NeedsYou }
    else if v == 3 { MissionFilter.Failed }
    else { MissionFilter.All }
}

fn filter_to_i64(f: MissionFilter) -> i64 {
    match f {
        All => 0,
        Running => 1,
        NeedsYou => 2,
        Failed => 3,
    }
}

fn filter_label(ui: const kui_ui::Ui&, f: MissionFilter) -> const u8[:] {
    match f {
        All => kui::tr(ui, "All", "全部"),
        Running => kui::tr(ui, "Running", "运行中"),
        NeedsYou => kui::tr(ui, "Needs you", "待处理"),
        Failed => kui::tr(ui, "Failed", "失败"),
    }
}

fn status_matches_filter(s: MissionAgentStatus, f: MissionFilter) -> bool {
    match f {
        All => true,
        Running => s == MissionAgentStatus.Running,
        NeedsYou => s == MissionAgentStatus.Waiting || s == MissionAgentStatus.Failed,
        Failed => s == MissionAgentStatus.Failed,
    }
}

fn empty_ask() -> MissionAgentAsk {
    MissionAgentAsk {
        title_en: "", title_zh: "", detail_en: "", detail_zh: "",
        choice1_en: "", choice1_zh: "", choice2_en: "", choice2_zh: "",
    }
}

// 7 agents flat indexed agent index:
// 0=launch(lead 0), 1=research(child of 0), 2=writer(child of 0), 3=release(child of 0),
// 4=support(lead 1), 5=billing(child of 1), 6=ops(lead 2)
fn default_agents() -> MissionAgent[>..] {
    [
        MissionAgent {
            id: "launch", name_en: "Launch lead", name_zh: "发布负责人", model: "Opus 5.5", seed: "claude",
            lead_idx: -1, status: MissionAgentStatus.Running,
            task_en: "Launch the new pricing page by Friday", task_zh: "周五前完成新版定价页上线",
            error_en: "", error_zh: "", cost_usd: 2.15, elapsed: "26m 31s", tool1: "Linear", tool2: "Notion",
            has_ask: false, ask: empty_ask(),
        },
        MissionAgent {
            id: "research", name_en: "Researcher", name_zh: "调研助手", model: "Sonnet 5.5", seed: "claude",
            lead_idx: 0, status: MissionAgentStatus.Done,
            task_en: "Compare Linear, Notion & Figma seat pricing", task_zh: "对比 Linear、Notion 与 Figma 席位定价",
            error_en: "", error_zh: "", cost_usd: 0.48, elapsed: "8m 12s", tool1: "Notion", tool2: "Figma",
            has_ask: false, ask: empty_ask(),
        },
        MissionAgent {
            id: "writer", name_en: "Writer", name_zh: "文案撰写", model: "Opus 5.5", seed: "claude",
            lead_idx: 0, status: MissionAgentStatus.Waiting,
            task_en: "Draft the copy for Free, Pro and Team", task_zh: "起草免费版、专业版与团队版方案文案",
            error_en: "", error_zh: "", cost_usd: 0.92, elapsed: "14m 05s", tool1: "Notion", tool2: "",
            has_ask: true,
            ask: MissionAgentAsk {
                title_en: "Pick the Team plan seat price", title_zh: "确认团队版席位定价",
                detail_en: "Copy for Free ($0) and Pro ($12) is ready · choose Team pricing",
                detail_zh: "免费版 ($0) 与专业版 ($12) 文案已就绪 · 请选择团队版单价",
                choice1_en: "$20 / seat", choice1_zh: "$20 / 席位",
                choice2_en: "$24 / seat", choice2_zh: "$24 / 席位",
            },
        },
        MissionAgent {
            id: "release", name_en: "Release", name_zh: "发布流水线", model: "GPT-5.4", seed: "gpt",
            lead_idx: 0, status: MissionAgentStatus.Waiting,
            task_en: "Merge & deploy pricing page PR #482", task_zh: "合并并部署定价页 PR #482",
            error_en: "", error_zh: "", cost_usd: 0.75, elapsed: "4m 14s", tool1: "GitHub", tool2: "Vercel",
            has_ask: true,
            ask: MissionAgentAsk {
                title_en: "Deploy pricing page PR #482", title_zh: "部署定价页 PR #482",
                detail_en: "All 212 staging checks passed · waiting on production sign-off",
                detail_zh: "预发环境全部 212 项检查已通过 · 等待生产发布签字确认",
                choice1_en: "", choice1_zh: "", choice2_en: "", choice2_zh: "",
            },
        },
        MissionAgent {
            id: "support", name_en: "Support lead", name_zh: "客服负责人", model: "Sonnet 5.5", seed: "claude",
            lead_idx: -1, status: MissionAgentStatus.Running,
            task_en: "Answer the open tickets in the queue", task_zh: "自动跟进并回复待处理工单队列",
            error_en: "", error_zh: "", cost_usd: 1.02, elapsed: "29m 31s", tool1: "Slack", tool2: "Gmail",
            has_ask: false, ask: empty_ask(),
        },
        MissionAgent {
            id: "billing", name_en: "Billing", name_zh: "账务专员", model: "Haiku 4.5", seed: "claude",
            lead_idx: 1, status: MissionAgentStatus.Failed,
            task_en: "Refund $240 to Acme Corp", task_zh: "向 Acme Corp 退还 $240 款项",
            error_en: "Stripe live refund token expired (HTTP 401)", error_zh: "Stripe 生产环境退款令牌已过期 (HTTP 401)",
            cost_usd: 0.19, elapsed: "3m 08s", tool1: "Stripe", tool2: "",
            has_ask: false, ask: empty_ask(),
        },
        MissionAgent {
            id: "ops", name_en: "Ops", name_zh: "运维同步", model: "Gemini 3.0 Flash", seed: "gemini",
            lead_idx: -1, status: MissionAgentStatus.Running,
            task_en: "Sync CRM contacts & rotate webhook keys", task_zh: "同步 CRM 联系人并轮换密钥",
            error_en: "", error_zh: "", cost_usd: 0.64, elapsed: "18m 10s", tool1: "HubSpot", tool2: "GitHub",
            has_ask: false, ask: empty_ask(),
        },
    ]
}

fn default_recap_events() -> MissionRecapEvent[>..] {
    [
        MissionRecapEvent {
            id: "ev-1", agent_idx: 1, lead_idx: 0, at_label: "7:12", position: 0.10, weight: 0.62,
            kind: MissionEventKind.Done,
            title_en: "Compared seat prices across Linear, Notion & Figma", title_zh: "已完成 Linear、Notion 与 Figma 席位定价对比",
        },
        MissionRecapEvent {
            id: "ev-2", agent_idx: 6, lead_idx: 2, at_label: "7:18", position: 0.22, weight: 0.46,
            kind: MissionEventKind.Done,
            title_en: "Synced 1,240 CRM contacts to HubSpot", title_zh: "已同步 1,240 条 CRM 联系人至 HubSpot",
        },
        MissionRecapEvent {
            id: "ev-3", agent_idx: 4, lead_idx: 1, at_label: "7:29", position: 0.46, weight: 0.84,
            kind: MissionEventKind.Done,
            title_en: "Answered 24 support tickets in #help", title_zh: "已在 #help 频道解答 24 张支持工单",
        },
        MissionRecapEvent {
            id: "ev-4", agent_idx: 5, lead_idx: 1, at_label: "7:36", position: 0.61, weight: 0.56,
            kind: MissionEventKind.Failed,
            title_en: "Refund $240 to Acme Corp failed (token expired)", title_zh: "向 Acme Corp 退款 $240 失败（令牌过期）",
        },
        MissionRecapEvent {
            id: "ev-5", agent_idx: 2, lead_idx: 0, at_label: "7:40", position: 0.70, weight: 0.58,
            kind: MissionEventKind.NeedsYou,
            title_en: "Writer asks: Team plan $20 or $24 per seat?", title_zh: "文案智能体询问：团队版定为 $20 还是 $24 / 席位？",
        },
        MissionRecapEvent {
            id: "ev-6", agent_idx: 3, lead_idx: 0, at_label: "7:45", position: 0.79, weight: 0.64,
            kind: MissionEventKind.NeedsYou,
            title_en: "Release asks: Approve PR #482 deploy", title_zh: "发布流水线请求：批准部署 PR #482",
        },
        MissionRecapEvent {
            id: "ev-7", agent_idx: 0, lead_idx: 0, at_label: "7:49", position: 0.88, weight: 0.44,
            kind: MissionEventKind.Done,
            title_en: "Verified Stripe webhook signatures on staging", title_zh: "已在预发环境验证 Stripe Webhook 签名",
        },
    ]
}

fn render_status_pill(ui: kui_ui::Ui&, id: u64, s: MissionAgentStatus) -> kui_ui::El {
    let p = kui::pro_palette();
    let dot_c = match s {
        Running => p.blue,
        Waiting => p.amber,
        Failed => p.red,
        Done => p.green,
    };
    let fg = match s {
        Running => p.text,
        Waiting => p.text,
        Failed => p.red_ink,
        Done => p.muted,
    };
    let lbl = match s {
        Running => kui::tr(ui, "Running", "运行中"),
        Waiting => kui::tr(ui, "Needs you", "待确认"),
        Failed => kui::tr(ui, "Failed", "失败"),
        Done => kui::tr(ui, "Done", "已完成"),
    };
    let glyph = if s == MissionAgentStatus.Done {
        kui::pro_check_draw(ui,id,true,12.0,false,dot_c)
    } else {
        kui_ui::div(ui).size(5.5).rounded_full().bg(dot_c)
    };
    kui_ui::div(ui).h(19.0).px_pad(7.0).rounded_full()
        .bg(p.chip).border_1().border_color(p.line).flex_none()
        .flex_row().items_center().gap(4.5)
        .child(glyph)
        .child(kui::pro_swap_label(ui,kui_ui::eid_child(id,"label"),lbl,11.0,fg,true))
}


fn lead_for(st: const MissionControlBlock&, index: i64) -> i64 {
    if index < 0 || index >= st.agents.len { return -1; }
    if st.agents[index].lead_idx >= 0 { return st.agents[index].lead_idx; }
    var lead = 0;
    for i in 0..index { if st.agents[i].lead_idx < 0 { lead += 1; } }
    lead
}

fn count_mission_agents(st: const MissionControlBlock&, f: MissionFilter) -> i64 {
    var count = 0;
    for agent in st.agents { if status_matches_filter(agent.status,f) { count += 1; } }
    count
}

fn matches_tree(st: const MissionControlBlock&, i: i64) -> bool {
    let lead = st.lead_for(i);
    for j in 0..st.agents.len {
        if (i == j || st.agents[j].lead_idx == lead) && status_matches_filter(st.agents[j].status,st.filter) { return true; }
    }
    false
}

fn set_filter(st: MissionControlBlock&, f: MissionFilter) {
    if f == st.filter { return; }
    st.filter = f;
    st.event = MissionControlEvent.FilterChanged;
    var first = -1;
    for i in 0..st.agents.len {
        if st.agents[i].lead_idx >= 0 || !st.matches_tree(i) { continue; }
        let lead = st.lead_for(i);
        if st.open_lead_idx == lead { return; }
        if first < 0 { first = lead; }
    }
    if first >= 0 { st.open_lead_idx = first; }
}

fn with_agents(st: MissionControlBlock&, agents: const MissionAgent[:]) -> bool {
    if agents.len > 32 { return false; }
    var count = 0;
    for a in agents { if a.lead_idx < 0 { count += 1; } }
    for a in agents { if a.lead_idx >= count { return false; } }
    st.agents.clear();
    st.agents.append(agents);
    st.open_lead_idx = 0;
    st.hovered_event = -1;
    st.last_event = -1;
    true
}

fn with_events(st: MissionControlBlock&, items: const MissionRecapEvent[:]) -> bool {
    if items.len > 64 { return false; }
    for e in items {
        if e.agent_idx < 0 || e.agent_idx >= st.agents.len || !is_finite(e.weight) || !is_finite(e.position) { return false; }
    }
    st.events.clear();
    st.events.append(items);
    st.hovered_event = -1;
    st.last_event = -1;
    true
}

fn event_visible(st: const MissionControlBlock&, e: MissionRecapEvent) -> bool {
    if e.agent_idx < 0 || e.agent_idx >= st.agents.len { return false; }
    status_matches_filter(st.agents[e.agent_idx].status,st.filter)
}

fn actionable(st: const MissionControlBlock&, i: i64) -> bool {
    let s = st.agents[i].status;
    (s == MissionAgentStatus.Waiting || s == MissionAgentStatus.Failed) && status_matches_filter(s,st.filter)
}

// The tree and inbox both resolve the same agent. Recap markers have their
// own state, so clicking one does not implicitly approve a waiting request.
fn resolve(st: MissionControlBlock&, i: i64, accept: bool, choice: i64 = -1) -> bool {
    if i < 0 || i >= st.agents.len { return false; }
    let a .= st.agents[i];
    let failed = a.status == MissionAgentStatus.Failed;
    if !failed && a.status != MissionAgentStatus.Waiting { return false; }
    if failed { st.event = if accept { MissionControlEvent.Retried } else { MissionControlEvent.Dismissed }; }
    else if !accept { st.event = MissionControlEvent.Rejected; }
    else if a.ask.choice1_en.len > 0 {
        st.event = MissionControlEvent.Answered;
        st.choice = if choice == 1 { 1 } else { 0 };
        st.answer = if choice == 1 { a.ask.choice2_en } else { a.ask.choice1_en };
    } else { st.event = MissionControlEvent.Approved; }
    a.status = if accept { MissionAgentStatus.Running } else { MissionAgentStatus.Done };
    a.has_ask = false;
    a.ask = empty_ask();
    a.error_en = "";
    a.error_zh = "";
    let kind = if failed { MissionEventKind.Failed } else { MissionEventKind.NeedsYou };
    for j in 0..st.events.len {
        if st.events[j].agent_idx == i && (!accept || st.events[j].kind == kind) { st.events[j].kind = MissionEventKind.Done; }
    }
    st.agent_idx = i;
    st.toast = st.event;
    st.timer = kui::ProToastTimer { started: kui_ui::now_secs(), .. };
    true
}

fn update(st: MissionControlBlock&, ui: kui_ui::Ui&, base: u64) {
    st.event = MissionControlEvent.None;
    st.agent_idx = -1;
    st.choice = -1;
    if st.loading || st.empty { return; }
    let k = filter_to_i64(st.filter);
    if ui.key_pressed_named("Left") { st.set_filter(filter_from_i64((k+3)%4)); }
    if ui.key_pressed_named("Right") { st.set_filter(filter_from_i64((k+1)%4)); }
    if ui.key_pressed_named("Home") { st.set_filter(MissionFilter.All); }
    if ui.key_pressed_named("End") { st.set_filter(MissionFilter.Failed); }
    for i in 0..4 {
        if ui.was_clicked(kui_ui::eid_index(base,1+i)) { st.set_filter(filter_from_i64(i)); }
    }
    var hover = -1;
    for i in 0..st.events.len {
        let e .= st.events[i];
        if !st.event_visible(e) { continue; }
        let id = kui_ui::eid_index(base,100+i);
        if ui.is_hovered(id) { hover = i; }
        if ui.was_clicked(id) {
            e.kind = if e.kind == MissionEventKind.Done { MissionEventKind.NeedsYou } else { MissionEventKind.Done };
        }
    }
    if ui.has_mouse_move() { st.hover_suppressed = false; }
    if ui.key_pressed_named("Escape") { st.hover_suppressed = true; }
    if st.hover_suppressed { hover = -1; }
    if st.hovered_event != hover {
        st.hovered_event = hover;
        if hover >= 0 {
            st.open_lead_idx = st.lead_for(st.events[hover].agent_idx);
            st.last_event = hover;
        }
        if st.event == MissionControlEvent.None { st.event = MissionControlEvent.EventHovered; }
    }
    for i in 0..st.agents.len {
        if ui.was_clicked(kui_ui::eid_index(base,200+i)) {
            st.open_lead_idx = st.lead_for(i);
            st.event = MissionControlEvent.LeadSelected;
            st.agent_idx = i;
        }
        if !st.actionable(i) { continue; }
        if ui.was_clicked(kui_ui::eid_index(base,300+i)) { st.resolve(i,true,0); }
        if ui.was_clicked(kui_ui::eid_index(base,400+i)) { st.resolve(i,st.agents[i].ask.choice1_en.len > 0,0); }
        if ui.was_clicked(kui_ui::eid_index(base,500+i)) { st.resolve(i,true,1); }
    }
}

fn button(ui: kui_ui::Ui&, id: u64, label: const u8[:], active: bool = false) -> kui_ui::El {
    let p = kui::pro_palette();
    let press = kui::pro_snappy(ui,kui_ui::eid_child(id,"press"),ui.is_pressed(id));
    kui_ui::div(ui).id_u64(id).role(kgpui::Role.Button).tab_index(0).aria_label(label).selected(active).cursor_pointer()
        .relative().top(0.5*press).focus_ring(p.focus).rounded(8.0).hover_bg(p.hover)
}

fn top_bar(st: const MissionControlBlock&, ui: kui_ui::Ui&, base: u64) -> kui_ui::El {
    let p = kui::pro_palette();
    let surface = kui_ui::eid_child(base,"filters");
    let active = kui_ui::eid_index(base,1+filter_to_i64(st.filter));
    var strip = kui_ui::div(ui).id_u64(surface).relative().p(2.0).rounded(8.0).bg(p.chip).flex_row().flex_none().items_center().gap(2.0)
        .child(kui::pro_pill_indicator(ui,surface,active,7.0,if p.dark { kui_ui::rgb(0x2c2c2e) } else { kgpui::white() },p.line,true));
    for i in 0..4 {
        let filter = filter_from_i64(i);
        let sel = filter == st.filter;
        let id = kui_ui::eid_index(base,1+i);
        let label = filter_label(ui,filter);
        let count = str(st.count_mission_agents(filter));
        strip = strip.child(button(ui,id,str(label," ",count),sel).role(kgpui::Role.Tab).h(26.0)
            .px_pad(if ui.viewport_w < 340.0 { 7.0 } else { 9.0 }).flex_row().items_center().gap(5.0).flex_none()
            .hover_bg(if sel { kgpui::transparent_black() } else { p.hover })
            .child(kui_ui::text_el(ui,label).text_size(12.5).font_medium().text_color(if sel { p.strong } else { p.text }).whitespace_nowrap())
            .child(kui::pro_swap_label(ui,kui_ui::eid_child(id,"count"),count,12.5,p.muted)));
    }
    let title = if st.title == "Mission control" { kui::tr(ui,"Mission control","任务指挥台") } else { st.title };
    kui_ui::div(ui).w_full().flex_none().flex_row().flex_wrap().items_center().justify_between().gap(10.0)
        .child(kui_ui::text_el(ui,title).text_size(15.0).line_height(24.0).font_semibold().text_color(p.strong)).child(strip)
}


fn recap(st: MissionControlBlock&, ui: kui_ui::Ui&, base: u64, w: f32) -> kui_ui::El {
    var view = kui_recap::Model { since_label: st.since_label, now_label: st.now_label, timeline: false,
        hovered_event: st.hovered_event, last_event: st.last_event, cursor: st.cursor, tip_alpha: st.tip_alpha, .. };
    for e in st.events {
        let kind = match e.kind { Done => kui_recap::Kind.Done, NeedsYou => kui_recap::Kind.NeedsYou, Failed => kui_recap::Kind.Failed };
        view.events.push(kui_recap::Point { position: e.position, weight: e.weight, kind: kind, visible: st.event_visible(e),
            at_label: e.at_label, title: kui::tr(ui,e.title_en,e.title_zh) });
    }
    let el = view.recap(ui,base,w);
    st.cursor = view.cursor;
    st.tip_alpha = view.tip_alpha;
    el
}

fn highlight(st: const MissionControlBlock&) -> i64 {
    if st.hovered_event < 0 { return -1; }
    st.events[st.hovered_event].agent_idx
}

fn action(ui: kui_ui::Ui&, id: u64, label: const u8[:], primary: bool, hover: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let transparent = kgpui::transparent_black();
    let bg = if primary { kui::pro_mix_color(p.chip,p.chip_hover,hover*0.85) } else { transparent };
    let bd = if primary { kui::pro_mix_color(p.line,p.line_strong,0.5+0.5*hover) } else { kui::pro_mix_color(transparent,p.line,hover) };
    let fg = if primary { kui::pro_mix_color(p.text,p.strong,0.55+0.45*hover) } else { kui::pro_mix_color(p.muted,p.text,hover) };
    button(ui,id,label).h(20.0).px_pad(6.5).flex_row().items_center().flex_none().bg(bg).border_1().border_color(bd)
        .hover_bg(if primary { p.chip_hover } else { p.chip })
        .child(kui_ui::text_el(ui,label).text_size(11.0).font_medium().text_color(fg).whitespace_nowrap())
}

fn agent_title(ui: kui_ui::Ui&, id: u64, a: const MissionAgent&, lead: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let name = kui::tr(ui,a.name_en,a.name_zh);
    kui_ui::div(ui).w_full().h(if lead { 36.0 } else { 28.0 }).flex_row().items_center().gap(if lead { 8.0 } else { 7.0 })
        .child(kui::pro_agent_avatar(ui,str(a.name_en," ",a.model),if lead { 22.0 } else { 20.0 }))
        .child(kui_ui::div(ui).flex_1().min_w_0().flex_col()
            .child(kui_ui::text_el(ui,name).text_size(if lead { 12.5 } else { 12.0 }).line_height(if lead { 19.0 } else { 15.0 }).font_medium().text_color(p.strong).truncate())
            .child(kui_ui::text_el(ui,a.model).text_size(if lead { 11.0 } else { 10.5 }).line_height(if lead { 17.0 } else { 13.0 }).text_color(p.muted).truncate()))
        .child(render_status_pill(ui,kui_ui::eid_child(id,"status"),a.status))
}

fn show_cost(a: const MissionAgent&) -> u8[>..] { str("$",kui_series::number(a.cost_usd,2,false)," · ",a.elapsed) }

fn lead_row(st: const MissionControlBlock&, ui: kui_ui::Ui&, base: u64, i: i64) -> kui_ui::El {
    let p = kui::pro_palette();
    let a = st.agents[i];
    let id = kui_ui::eid_index(base,200+i);
    let lead = st.lead_for(i);
    let hi = st.highlight();
    let dim = kui::pro_phase(ui,kui_ui::eid_child(id,"dim"),hi >= 0 && st.lead_for(hi) != lead,0.22,0.22);
    var total = 0;
    var done = 0;
    var wait = 0;
    var fail = 0;
    for child in st.agents {
        if child.lead_idx != lead { continue; }
        total += 1;
        if child.status == MissionAgentStatus.Done { done += 1; }
        if child.status == MissionAgentStatus.Waiting { wait += 1; }
        if child.status == MissionAgentStatus.Failed { fail += 1; }
    }
    let open = lead == st.open_lead_idx && total > 0;
    let sel = kui::pro_phase(ui,kui_ui::eid_child(id,"open"),open,0.22,0.22);
    let label = if total == 0 { str(kui::tr(ui,"Direct agent","独立执行")) }
        else if fail > 0 { str(fail,kui::tr(ui," failed"," 项失败")) }
        else if wait > 0 { str(wait,kui::tr(ui," need you"," 项待确认")) }
        else { str(done,"/",total,kui::tr(ui," done"," 已完成")) };
    let fraction: f32 = if total == 0 { if a.status == MissionAgentStatus.Done { 1.0 } else { 0.65 } } else { max(0.25,done*1.0/total) };
    let progress,_ = kui::pro_rolling_value(ui,kui_ui::eid_child(id,"progress"),fraction);
    var strip = kui_ui::div(ui).flex_row().gap(3.0).flex_none();
    if a.tool1.len > 0 { strip = strip.child(kui::pro_app_tile(ui,a.tool1,16.0)); }
    if a.tool2.len > 0 { strip = strip.child(kui::pro_app_tile(ui,a.tool2,16.0)); }
    let desc = kui_ui::div(ui).w_full().h(19.0).flex_row().items_center().gap(6.0)
        .child(kui_ui::text_el(ui,kui::tr(ui,a.task_en,a.task_zh)).flex_1().min_w_0().truncate().text_size(12.0).text_color(p.text)).child(strip);
    let bottom = kui_ui::div(ui).w_full().h(18.0).flex_row().items_center().gap(8.0).justify_between()
        .child(kui_ui::div(ui).flex_row().items_center().gap(5.0).flex_1().min_w_0().overflow_hidden()
            .child(kui::pro_progress_ring(ui,progress as f32,11.0,p.text,1.6))
            .child(kui::pro_swap_label(ui,kui_ui::eid_child(id,"summary"),label,11.0,p.muted)))
        .child(kui_ui::text_el(ui,a.show_cost()).text_size(11.0).font_medium().text_color(p.ink).whitespace_nowrap());
    button(ui,id,kui::tr(ui,a.name_en,a.name_zh),open).w_full().flex_none().flex_col().bg(p.card)
        .hover_bg(kui::pro_mix_color(p.card,p.hover,0.55)).border_1().border_color(kui::pro_mix_color(p.line,p.line_strong,sel))
        .child(kui_ui::div(ui).w_full().flex_col().p(10.0).gap(6.0).opacity(1.0-0.58*dim)
            .child(agent_title(ui,id,a,true)).child(desc).child(kui::pro_spring_bar(ui,progress as f32,p.text,3.0).bg(p.chip)).child(bottom))
}

fn sub_row(st: const MissionControlBlock&, ui: kui_ui::Ui&, base: u64, i: i64, tight: bool = false) -> kui_ui::El {
    let p = kui::pro_palette();
    let a = st.agents[i];
    let id = kui_ui::eid_index(base,700+i);
    let hi = st.highlight();
    let dim = kui::pro_phase(ui,kui_ui::eid_child(id,"dim"),hi >= 0 && hi != i,0.22,0.22);
    var title = agent_title(ui,id,a,false);
    // Keep the shortcut inside the narrowest split panes. Preserve the
    // model, status and cost in the accessible label.
    if tight {
        let tone = match a.status { Running => p.blue, Waiting => p.amber, Failed => p.red, Done => p.green };
        let status = match a.status { Running => kui::tr(ui,"Running","运行中"), Waiting => kui::tr(ui,"Needs you","待确认"),
            Failed => kui::tr(ui,"Failed","失败"), Done => kui::tr(ui,"Done","已完成") };
        let name = kui::tr(ui,a.name_en,a.name_zh);
        title = kui_ui::div(ui).w_full().h(28.0).flex_col().aria_label(str(name," · ",a.model," · ",status," · ",a.show_cost()))
            .child(kui_ui::div(ui).w_full().flex_row().items_center().gap(4.0)
                .child(kui_ui::div(ui).size(5.0).rounded_full().bg(tone))
                .child(kui_ui::text_el(ui,name).flex_1().min_w_0().truncate().text_size(12.0).line_height(15.0).font_medium().text_color(p.strong)))
            .child(kui_ui::text_el(ui,a.model).truncate().text_size(10.5).line_height(13.0).text_color(p.muted));
    }
    var desc = kui_ui::div(ui).w_full().h(19.0).flex_row().items_center().gap(5.0);
    if a.tool1.len > 0 { desc = desc.child(kui::pro_app_tile(ui,a.tool1,15.0)); }
    desc = desc.child(kui_ui::text_el(ui,kui::tr(ui,a.task_en,a.task_zh)).flex_1().min_w_0().truncate().text_size(11.5).text_color(p.text));
    var bottom = kui_ui::div(ui).w_full().min_h(18.0).flex_row().items_center().gap(6.0).justify_between()
        .child(kui_ui::text_el(ui,a.show_cost()).flex_1().min_w_0().truncate().text_size(11.0).text_color(p.muted));
    if st.actionable(i) {
        let label = if a.status == MissionAgentStatus.Failed { kui::tr(ui,"Retry","重试") }
            else if a.ask.choice1_en.len > 0 { kui::tr(ui,"Answer","回答") } else { kui::tr(ui,"Approve","批准") };
        if tight { bottom = kui_ui::div(ui).w_full().flex_row().justify_end(); }
        bottom = bottom.child(action(ui,kui_ui::eid_index(base,300+i),label,true,0.0));
    }
    kui_ui::div(ui).id_u64(id).w_full().flex_col().flex_none().rounded(8.0).p(9.0).gap(5.0).bg(p.subtle)
        .border_1().border_color(p.line).opacity(1.0-0.58*dim).child(title).child(desc).child(bottom)
}

fn connectors(ui: kui_ui::Ui&, y: f32, targets: const f32[:], height: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    for end in targets {
        let dir: f32 = if end >= y { 1.0 } else { -1.0 };
        let r = min(8.0,abs(y-end)*0.5);
        pb.reset();
        pb.move_to(kui_ui::point(4.0,y));
        pb.line_to(kui_ui::point(24.0-r,y));
        pb.quad_to(kui_ui::point(24.0,y),kui_ui::point(24.0,y+r*dir));
        pb.line_to(kui_ui::point(24.0,end-r*dir));
        pb.quad_to(kui_ui::point(24.0,end),kui_ui::point(24.0+r,end));
        pb.line_to(kui_ui::point(44.0,end));
        pb.stroke_into(dl,1.25,p.line_strong,false);
    }
    pb.reset();
    pb.add_circle(4.0,y,3.5,20);
    pb.fill_into(dl,p.muted);
    pb.reset();
    pb.add_circle(4.0,y,2.1,20);
    pb.fill_into(dl,p.card);
    kui_ui::canvas_el(ui,44.0,height,dl.vertices).absolute().left(232.0).top(0.0)
}

fn fleet_body(st: const MissionControlBlock&, ui: kui_ui::Ui&, base: u64, wide: bool, tight: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    var col = kui_ui::div(ui).flex_none().flex_col().gap(8.0);
    if wide { col = col.w(236.0); } else { col = col.w_full(); }
    var right = kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(8.0);
    var targets: f32[..32] = [];
    var y: f32 = 0.0;
    var lead_y: f32 = 0.0;
    var seen = 0;
    for i in 0..st.agents.len {
        if st.agents[i].lead_idx >= 0 || !st.matches_tree(i) { continue; }
        let lead = st.lead_for(i);
        let open = lead == st.open_lead_idx;
        col = col.child(st.lead_row(ui,base,i));
        var indent = kui_ui::div(ui).w_full().pl(20.0).border_l_1().border_color(p.blue.opacity(0.35)).flex_col().gap(6.0);
        var hidden = 0;
        var shown = 0;
        for j in 0..st.agents.len {
            if st.agents[j].lead_idx != lead { continue; }
            if !status_matches_filter(st.agents[j].status,st.filter) { hidden += 1; continue; }
            shown += 1;
            if wide && open {
                let h: f32 = if st.actionable(j) { 97.0 } else { 95.0 };
                targets.push(y+h*0.5);
                y += h+8.0;
                right = right.child(st.sub_row(ui,base,j,tight));
            } else if !wide { indent = indent.child(st.sub_row(ui,base,j)); }
        }
        if open {
            lead_y = seen*124.0+58.0;
            if wide && shown <= 1 {
                let note = if hidden > 0 {
                    if ui.chinese { str("另有 ",hidden," 个关联子智能体在「全部」视图中运行或已完成") }
                    else { str(hidden," additional sub-agent",if hidden == 1 { "" } else { "s" }," active in All view") }
                } else if st.agents[i].id == "support" { str(kui::tr(ui,"Slack #help & Gmail queue monitored · 24 tickets auto-resolved","持续监听 Slack #help 与 Gmail 队列 · 已自动闭环 24 张工单")) }
                else { str(kui::tr(ui,"Direct execution stream · telemetry & tool logs healthy","独立执行工作流 · 工具调用与实时遥测状态正常")) };
                right = right.child(kui_ui::div(ui).w_full().h(36.0).rounded(8.0).border_1().border_color(p.line).px_pad(10.0)
                    .flex_row().items_center().gap(7.0).child(kui_ui::div(ui).size(5.0).rounded_full().bg(p.blue.opacity(0.65)))
                    .child(kui_ui::text_el(ui,note).text_size(11.0).text_color(p.muted).truncate().flex_1().min_w_0()));
            }
        }
        if !wide && shown > 0 {
            let key = kui_ui::eid_index(base,800+i);
            let amount = kui::pro_phase(ui,key,open,0.25,0.20);
            let inner = kui_ui::div(ui).w_full().pl(8.0).flex_col().child(indent);
            col = col.child(kui::pro_fold(ui,kui_ui::eid_child(key,"indent"),amount,180.0,inner).mt(-8.0*(1.0-amount)));
        }
        seen += 1;
    }
    if seen == 0 { return kui_ui::div(ui).w_full().py_pad(28.0).flex_row().justify_center()
        .child(kui_ui::text_el(ui,kui::tr(ui,"No agents match this filter.","当前筛选下暂无智能体。")).text_size(12.5).text_color(p.muted)); }
    if !wide { return col; }
    var body = kui_ui::div(ui).w_full().relative().flex_row().items_start().gap(40.0).child(col).child(right);
    if targets.len > 0 { body = body.child(connectors(ui,lead_y,targets,max(lead_y+6.0,y))); }
    body
}


fn fleet(st: const MissionControlBlock&, ui: kui_ui::Ui&, base: u64, w: f32, wide: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    var leads = 0;
    var waiting = 0;
    var cost: f64 = 0.0;
    for a in st.agents {
        if a.lead_idx < 0 { leads += 1; }
        if a.status == MissionAgentStatus.Waiting { waiting += 1; }
        cost += a.cost_usd;
    }
    let title = kui_ui::div(ui).h(21.0).flex_row().items_center().gap(7.0).flex_none()
        .child(kui_ui::div(ui).size(6.0).rounded_full().bg(p.ink.opacity(0.65)))
        .child(kui_ui::text_el(ui,kui::tr(ui,"Agents","智能体编队")).text_size(13.0).font_medium().text_color(p.strong));
    let run = str(st.count_mission_agents(MissionFilter.Running),kui::tr(ui," running"," 运行中"));
    let count = str(leads,kui::tr(ui," agents / "," 主智能体 / "),st.agents.len-leads,kui::tr(ui," sub-agents"," 子智能体"));
    var stats = kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(10.0).min_h(19.0)
        .child(kui_ui::text_el(ui,count).text_size(11.5).text_color(p.muted).whitespace_nowrap())
        .child(kui::pro_swap_label(ui,kui_ui::eid_child(base,"running"),run,11.5,p.muted));
    if waiting > 0 {
        stats = stats.child(kui_ui::text_el(ui,str(waiting,kui::tr(ui," needs you"," 待确认"))).text_size(11.5).text_color(p.muted).whitespace_nowrap());
    }
    stats = stats.child(kui_series::roll(ui,kui_ui::eid_child(base,"cost"),cost,2,"$","",12.0,19.0));
    let header = kui_ui::div(ui).w_full().px_pad(16.0).py_pad(12.0).border_b_1().border_color(p.line)
        .flex_row().flex_wrap().items_center().justify_between().gap(10.0).child(title).child(stats);
    kui_ui::div(ui).id_u64(kui_ui::eid_child(base,"fleet")).w(w).flex_none().flex_col()
        .rounded(8.0).border_1().border_color(p.line).bg(p.card).shadow_sm().child(header)
        .child(kui_ui::div(ui).w_full().p(14.0).flex_col().child(st.fleet_body(ui,base,wide,w < 490.0)))
}

fn inbox_item(st: const MissionControlBlock&, ui: kui_ui::Ui&, base: u64, i: i64) -> kui_ui::El {
    let p = kui::pro_palette();
    let a = st.agents[i];
    let id = kui_ui::eid_index(base,900+i);
    let hi = st.highlight();
    let dim = kui::pro_phase(ui,kui_ui::eid_child(id,"dim"),hi >= 0 && hi != i,0.22,0.22);
    let hover = kui::pro_snappy(ui,kui_ui::eid_child(id,"hover"),ui.bounds_of(id).contains(ui.mouse_pos));
    let failed = a.status == MissionAgentStatus.Failed;
    let ask = a.ask;
    let options = !failed && ask.choice1_en.len > 0;
    let headline = if failed || !a.has_ask { kui::tr(ui,a.task_en,a.task_zh) } else { kui::tr(ui,ask.title_en,ask.title_zh) };
    let detail = if failed { if a.error_en.len == 0 { kui::tr(ui,"Execution failed","执行失败") } else { kui::tr(ui,a.error_en,a.error_zh) } }
        else if a.has_ask { kui::tr(ui,ask.detail_en,ask.detail_zh) } else { kui::tr(ui,"Waiting on your confirmation","等待你的确认") };
    let color = if failed { p.red } else { p.amber };
    let mark = if failed { kui_ui::div(ui).size(6.0).rounded_full().bg(color) } else { kui_ui::svg_el(ui,kui_recap::RECAP_FAIL_SVG,11.0,24.0,color) };
    let status = if failed { kui::tr(ui,"Failed","失败") } else { kui::tr(ui,"Waiting for you","等待你确认") };
    let meta = kui_ui::div(ui).h(18.0).flex_row().items_center().gap(5.0).flex_none()
        .child(mark).child(kui_ui::text_el(ui,str(status," · ",a.elapsed)).text_size(11.0)
            .text_color(if failed { p.red_ink } else { p.muted }).whitespace_nowrap());
    let left = if failed { kui::tr(ui,"Dismiss","忽略") } else if options { kui::tr(ui,ask.choice1_en,ask.choice1_zh) } else { kui::tr(ui,"Reject","拒绝") };
    let right = if failed { kui::tr(ui,"Retry","重试") } else if options { kui::tr(ui,ask.choice2_en,ask.choice2_zh) } else { kui::tr(ui,"Approve","批准") };
    let actions = kui_ui::div(ui).flex_row().gap(4.0).flex_none()
        .child(action(ui,kui_ui::eid_index(base,400+i),left,false,hover))
        .child(action(ui,kui_ui::eid_index(base,500+i),right,true,hover));
    kui_ui::div(ui).id_u64(id).w_full().rounded(8.0).border_1().border_color(kui::pro_mix_color(p.line,p.line_strong,hover))
        .bg(if p.dark { kui_ui::rgb(0x202024) } else { p.subtle }).opacity(1.0-0.58*dim)
        .px_pad(11.0).py_pad(9.0).flex_col().gap(4.0).flex_none()
        .child(kui_ui::div(ui).w_full().flex_row().items_center().gap(6.0).h(20.0)
            .child(kui_ui::div(ui).size(5.0).rounded_full().bg(color))
            .child(kui_ui::text_el(ui,headline).text_size(12.5).font_medium().text_color(p.strong).flex_1().min_w_0().truncate()))
        .child(kui_ui::text_el(ui,detail).w_full().pl(11.0).text_size(11.5).line_height(16.0).text_color(p.muted))
        .child(kui_ui::div(ui).w_full().pl(11.0).pt(1.0).flex_row().items_center().justify_between().flex_wrap().gap(6.0).child(meta).child(actions))
}

fn inbox(st: const MissionControlBlock&, ui: kui_ui::Ui&, base: u64, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    var col = kui_ui::div(ui).w_full().flex_none().flex_col().gap(7.0);
    var n = 0;
    for i in 0..st.agents.len {
        if st.actionable(i) { col = col.child(st.inbox_item(ui,base,i)); n += 1; }
    }
    if n == 0 {
        col = col.py_pad(36.0).px_pad(12.0).items_center().gap(8.0)
            .child(kui::pro_check_draw(ui,kui_ui::eid_child(base,"clear"),true,19.0,false,p.green))
            .child(kui_ui::text_el(ui,kui::tr(ui,"Nothing waiting on you","暂无待你处理的请求")).text_size(12.5).text_color(p.muted));
    }
    let label = kui_ui::div(ui).h(24.0).px_pad(4.0).flex_row().items_center().gap(6.0)
        .child(kui_ui::div(ui).size(5.5).rounded_full().bg(p.amber))
        .child(kui_ui::text_el(ui,kui::tr(ui,"Needs you","待你处理")).text_size(11.5).font_medium().text_color(p.strong))
        .child(kui_ui::div(ui).min_w(18.0).h(17.0).px_pad(5.0).rounded(4.0).bg(p.chip).flex_row().items_center().justify_center()
            .child(kui::pro_swap_label(ui,kui_ui::eid_child(base,"inbox-count"),str(n),10.5,p.text,true)));
    kui_ui::div(ui).id_u64(kui_ui::eid_child(base,"inbox")).w(w).rounded(8.0).border_1().border_color(p.line).bg(p.card)
        .shadow_sm().flex_col().p(10.0).gap(8.0).flex_none().child(label).child(col)
}

fn render(st: MissionControlBlock&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(st.id_str);
    st.update(ui,base);
    let measured = ui.bounds_of(base).size.width;
    let width = if measured > 10.0 && measured <= ui.viewport_w { measured } else { ui.viewport_w };
    if measured <= 10.0 { ui.request_animation_frame(); }
    let header = st.top_bar(ui,base);
    var root = kui_ui::div(ui).id_u64(base).relative().w_full().flex_none().flex_col().gap(14.0);
    if st.loading {
        let rm = ui.reduced_motion || kui::disabled_motion();
        if !rm { ui.request_animation_frame(); }
        let alpha = if rm { 1.0 } else { (0.72+0.28*sin(kui_ui::now_secs()*5.65487)) as f32 };
        return root.p(16.0).child(header)
            .child(kui_ui::div(ui).w_full().h(148.0).rounded(8.0).p(16.0).bg(p.card).opacity(alpha)
                .child(kui::pro_skeleton_bar(ui,168.0,20.0)))
            .child(kui_ui::div(ui).w_full().h(280.0).rounded(8.0).p(16.0).bg(p.card).opacity(alpha)
                .child(kui::pro_skeleton_bar(ui,218.0,22.0)));
    }
    if st.empty || st.agents.len == 0 {
        return root.p(16.0).child(header).child(kui_ui::div(ui).w_full().rounded(8.0).bg(p.card).border_1().border_color(p.line)
            .child(kui::pro_empty_state(ui,kui::ProIcon.Grid,kui::tr(ui,"All quiet in Mission Control","任务指挥台当前空闲"),
                kui::tr(ui,"Active agents, sub-agent trees, recap peaks, and approval requests appear here.","启动智能体后，此处将汇总事件曲线、主从编队树与待审批事项。"))));
    }
    // Rust measures the inner sensor inside the horizontal padding. Its
    // zero-height row also participates in the 14 px vertical gap.
    let compact = width-36.0 < 480.0;
    let inset = if compact { 12.0 } else { 18.0 };
    let inner = width-2.0*inset;
    let stack = inner < 720.0;
    let wide = inner >= 540.0;
    var lower = kui_ui::div(ui).w_full().flex_none().gap(14.0).items_start();
    if stack { lower = lower.flex_col(); } else { lower = lower.flex_row(); }
    lower = lower.child(st.fleet(ui,base,if stack { inner } else { inner-318.0 },wide))
        .child(st.inbox(ui,base,if stack { inner } else { 304.0 }));
    root = root.px_pad(inset).py_pad(if compact { 16.0 } else { 22.0 })
        .child(kui_ui::div(ui).h(0.0).w_full().flex_none()).child(header)
        .child(st.recap(ui,base,inner)).child(lower);
    if st.toast != MissionControlEvent.None {
        let msg = match st.toast {
            Approved => str(kui::tr(ui,"Approved agent action","已批准智能体操作")),
            Rejected => str(kui::tr(ui,"Rejected pending request","已拒绝待审批请求")),
            Answered => str(kui::tr(ui,"Sent answer","已发送回复"),": ",st.answer),
            Retried => str(kui::tr(ui,"Retrying agent step","正在重试失败步骤")),
            Dismissed => str(kui::tr(ui,"Dismissed failed run","已忽略失败任务")),
            _ => str(""),
        };
        root = root.child(kui::pro_timed_toast(ui,kui_ui::eid_child(base,"toast"),st.timer,msg));
    }
    root
}

var previews: MissionControlBlock[24] = [MissionControlBlock { id_str: "mission-control", .. }; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let st .= previews[ui.preview_slot];
    if kui_ui::begin_demo(ui,"demo:mission-control:session") { st = new(); }
    st.render(ui)
}

