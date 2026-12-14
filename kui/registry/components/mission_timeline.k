// Unified multi-agent mission timeline with event-peak recap curve, interactive Gantt swimlanes, and action inbox.
// Reference: registry/src/components/mission_timeline.rs

namespace kui_mission_timeline;

import std;
import math;
import engine.motion;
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

enum TimelineFilter {
    All,
    Running,
    NeedsYou,
    Failed,
}

enum TimelineAgentStatus {
    Running,
    Waiting,
    Failed,
    Done,
}

enum TimelineEventKind {
    Done,
    NeedsYou,
    Failed,
}

struct TimelineAgentAsk {
    title_en: const u8[:],
    title_zh: const u8[:],
    detail_en: const u8[:],
    detail_zh: const u8[:],
    choice1_en: const u8[:],
    choice1_zh: const u8[:],
    choice2_en: const u8[:],
    choice2_zh: const u8[:],
}

struct TimelineAgentLane {
    id: const u8[:],
    name_en: const u8[:],
    name_zh: const u8[:],
    model: const u8[:],
    seed: const u8[:],
    status: TimelineAgentStatus,
    task_en: const u8[:],
    task_zh: const u8[:],
    error_en: const u8[:],
    error_zh: const u8[:],
    cost_str: const u8[:],
    elapsed: const u8[:],
    tool1: const u8[:],
    tool2: const u8[:],
    has_ask: bool,
    ask: TimelineAgentAsk,
}

struct TimelineTaskSpan {
    id: const u8[:],
    lane_idx: i64,
    title_en: const u8[:],
    title_zh: const u8[:],
    start: f32,
    end: f32,
    status: TimelineAgentStatus,
    duration_label: const u8[:],
    tool1: const u8[:],
    tool2: const u8[:],
    note_en: const u8[:],
    note_zh: const u8[:],
}

struct TimelineHandoff {
    from_lane: i64,
    to_lane: i64,
    from_frac: f32,
    to_frac: f32,
    live: bool,
}

struct TimelineRecapEvent {
    id: const u8[:],
    lane_idx: i64,
    at_label: const u8[:],
    position: f32,
    weight: f32,
    kind: TimelineEventKind,
    title_en: const u8[:],
    title_zh: const u8[:],
}

enum MissionTimelineEvent {
    None,
    FilterChanged,
    TaskSelected,
    TaskToggled,
    Approved,
    Rejected,
    Answered,
    Retried,
    Dismissed,
    EventHovered,
}

struct MissionTimelineBlock {
    id_str: const u8[:],
    title: const u8[:] = "Mission timeline",
    since_label: const u8[:] = "7:08",
    now_label: const u8[:] = "7:53",
    filter: TimelineFilter = TimelineFilter.All,
    span_minutes: i64 = 30,
    lanes: TimelineAgentLane[..32] = [],
    spans: TimelineTaskSpan[..96] = [],
    handoffs: TimelineHandoff[..64] = [],
    selected_task_idx: i64 = -1,
    last_task_idx: i64 = -1,
    boot_at: f64 = 0.0,
    events: TimelineRecapEvent[..64] = [],
    hovered_event: i64 = -1,
    last_event: i64 = -1,
    hover_suppressed: bool = false,
    cursor: kui_ui::Slide = kui_ui::Slide {},
    tip_alpha: kui_ui::Slide = kui_ui::Slide {},
    event: MissionTimelineEvent = MissionTimelineEvent.None,
    lane_idx: i64 = -1,
    choice: i64 = -1,
    toast: MissionTimelineEvent = MissionTimelineEvent.None,
    answer: const u8[:] = "",
    timer: kui::ProToastTimer = kui::ProToastTimer {},
    loading: bool = false,
    empty: bool = false,
}

fn new(id: const u8[:] = "mission-timeline") -> MissionTimelineBlock {
    var st = MissionTimelineBlock { id_str: id, .. };
    st.lanes.append(default_lanes());
    st.spans.append(default_spans());
    st.handoffs.append(default_handoffs());
    st.boot_at = kui_ui::now_secs();
    st.events.append(default_recap_events());
    st.cursor = kui_ui::slide_snappy(0.50);
    st.tip_alpha = kui_ui::slide_snappy(0.0);
    st
}

fn filter_from_i64(v: i64) -> TimelineFilter {
    if v == 1 { TimelineFilter.Running }
    else if v == 2 { TimelineFilter.NeedsYou }
    else if v == 3 { TimelineFilter.Failed }
    else { TimelineFilter.All }
}

fn filter_to_i64(f: TimelineFilter) -> i64 {
    match f {
        All => 0,
        Running => 1,
        NeedsYou => 2,
        Failed => 3,
    }
}

fn filter_label(ui: const kui_ui::Ui&, f: TimelineFilter) -> const u8[:] {
    match f {
        All => kui::tr(ui, "All", "全部"),
        Running => kui::tr(ui, "Running", "运行中"),
        NeedsYou => kui::tr(ui, "Needs you", "待你处理"),
        Failed => kui::tr(ui, "Failed", "失败"),
    }
}

fn status_label(ui: const kui_ui::Ui&, s: TimelineAgentStatus) -> const u8[:] {
    match s {
        Running => kui::tr(ui, "Running", "运行中"),
        Waiting => kui::tr(ui, "Needs you", "待你处理"),
        Failed => kui::tr(ui, "Failed", "失败"),
        Done => kui::tr(ui, "Done", "已完成"),
    }
}

fn empty_ask() -> TimelineAgentAsk {
    TimelineAgentAsk {
        title_en: "", title_zh: "",
        detail_en: "", detail_zh: "",
        choice1_en: "", choice1_zh: "",
        choice2_en: "", choice2_zh: "",
    }
}

fn default_lanes() -> TimelineAgentLane[>..] {
    [
        TimelineAgentLane {
            id: "launch",
            name_en: "Launch lead", name_zh: "发布总控",
            model: "Opus 5.5", seed: "claude",
            status: TimelineAgentStatus.Running,
            task_en: "Coordinate pricing launch", task_zh: "统筹定价页发布",
            error_en: "", error_zh: "",
            cost_str: "$0.34", elapsed: "26m",
            tool1: "Linear", tool2: "Notion",
            has_ask: false, ask: empty_ask(),
        },
        TimelineAgentLane {
            id: "research",
            name_en: "Researcher", name_zh: "调研员",
            model: "Sonnet 5.5", seed: "gemini",
            status: TimelineAgentStatus.Done,
            task_en: "Compare 5 competitors & verify Stripe IDs", task_zh: "对比 5 家竞品并核验 Stripe ID",
            error_en: "", error_zh: "",
            cost_str: "$0.11", elapsed: "19m",
            tool1: "Notion", tool2: "Figma",
            has_ask: false, ask: empty_ask(),
        },
        TimelineAgentLane {
            id: "writer",
            name_en: "Writer", name_zh: "文案撰写",
            model: "Opus 5.5", seed: "claude",
            status: TimelineAgentStatus.Waiting,
            task_en: "Draft plan copy & confirm Team seat price", task_zh: "起草方案文案并确认团队版席位价",
            error_en: "", error_zh: "",
            cost_str: "$0.16", elapsed: "14m",
            tool1: "Notion", tool2: "",
            has_ask: true,
            ask: TimelineAgentAsk {
                title_en: "Pick the Team plan seat price",
                title_zh: "选择团队版每席位价格",
                detail_en: "Free ($0) and Pro ($12) copy ready · confirm Team tier price",
                detail_zh: "免费版 ($0) 与专业版 ($12) 文案已就绪 · 确认团队版定价",
                choice1_en: "$20 / seat", choice1_zh: "$20 / 席位",
                choice2_en: "$24 / seat", choice2_zh: "$24 / 席位",
            },
        },
        TimelineAgentLane {
            id: "release",
            name_en: "Release", name_zh: "发布助手",
            model: "Sonnet 5.5", seed: "gpt",
            status: TimelineAgentStatus.Waiting,
            task_en: "Stage PR #482 & deploy pricing page", task_zh: "预发 PR #482 并部署定价页",
            error_en: "", error_zh: "",
            cost_str: "$0.09", elapsed: "4m",
            tool1: "GitHub", tool2: "Vercel",
            has_ask: true,
            ask: TimelineAgentAsk {
                title_en: "Deploy pricing page PR #482",
                title_zh: "批准部署定价页 PR #482",
                detail_en: "All 212 staging checks green · waiting on prod approval",
                detail_zh: "预发环境全部 212 项检查通过 · 等待生产发布批准",
                choice1_en: "", choice1_zh: "",
                choice2_en: "", choice2_zh: "",
            },
        },
        TimelineAgentLane {
            id: "support",
            name_en: "Support lead", name_zh: "客服主管",
            model: "Sonnet 5.5", seed: "claude",
            status: TimelineAgentStatus.Running,
            task_en: "Answer 38 open tickets", task_zh: "处理 38 条待回复工单",
            error_en: "", error_zh: "",
            cost_str: "$0.21", elapsed: "29m",
            tool1: "Slack", tool2: "",
            has_ask: false, ask: empty_ask(),
        },
        TimelineAgentLane {
            id: "billing",
            name_en: "Billing", name_zh: "计费专员",
            model: "Haiku 4.5", seed: "claude",
            status: TimelineAgentStatus.Failed,
            task_en: "Refund $240 Acme", task_zh: "为 Acme 退款 $240",
            error_en: "Stripe live refund token expired (HTTP 401)",
            error_zh: "Stripe 线上退款令牌已过期（HTTP 401）",
            cost_str: "$0.04", elapsed: "3m",
            tool1: "Stripe", tool2: "",
            has_ask: false, ask: empty_ask(),
        },
        TimelineAgentLane {
            id: "ops",
            name_en: "Ops", name_zh: "运维助手",
            model: "GPT-5.4", seed: "gpt",
            status: TimelineAgentStatus.Running,
            task_en: "Sync CRM & rotate staging keys", task_zh: "同步 CRM 并轮换预发密钥",
            error_en: "", error_zh: "",
            cost_str: "$0.12", elapsed: "18m",
            tool1: "HubSpot", tool2: "GitHub",
            has_ask: false, ask: empty_ask(),
        },
    ]
}

fn default_spans() -> TimelineTaskSpan[>..] {
    [
        // Lane 0: Launch lead
        TimelineTaskSpan {
            id: "t-plan", lane_idx: 0,
            title_en: "Plan launch", title_zh: "规划发布",
            start: 0.02, end: 0.25,
            status: TimelineAgentStatus.Done, duration_label: "7m",
            tool1: "Linear", tool2: "",
            note_en: "Split launch into competitor pricing, copy, and release tracks.",
            note_zh: "将发布拆分为竞品调研、文案与上线三条并行任务。",
        },
        TimelineTaskSpan {
            id: "t-coord", lane_idx: 0,
            title_en: "Coordinate the team", title_zh: "协调团队推进",
            start: 0.28, end: 1.00,
            status: TimelineAgentStatus.Running, duration_label: "19m",
            tool1: "Notion", tool2: "",
            note_en: "Waiting on Team plan seat price and PR #482 deploy gate.",
            note_zh: "正在等待团队版席位价确认与 PR #482 发布门禁。",
        },
        // Lane 1: Researcher
        TimelineTaskSpan {
            id: "t-comp", lane_idx: 1,
            title_en: "Competitor pricing", title_zh: "竞品定价对比",
            start: 0.10, end: 0.46,
            status: TimelineAgentStatus.Done, duration_label: "11m",
            tool1: "Notion", tool2: "Figma",
            note_en: "Benchmarked Linear, Notion, Vercel, Raycast, and Loom seat tiers.",
            note_zh: "已完成 5 家竞品席位与年付折扣基准整理。",
        },
        TimelineTaskSpan {
            id: "t-stripe-check", lane_idx: 1,
            title_en: "Verify Stripe IDs", title_zh: "核验 Stripe ID",
            start: 0.50, end: 0.78,
            status: TimelineAgentStatus.Done, duration_label: "8m",
            tool1: "Stripe", tool2: "",
            note_en: "Verified live & test price IDs for Starter, Pro, and Team.",
            note_zh: "已核对全部三档套餐的测试与线上价格 ID。",
        },
        // Lane 2: Writer
        TimelineTaskSpan {
            id: "t-draft", lane_idx: 2,
            title_en: "Draft plan copy", title_zh: "撰写方案文案",
            start: 0.14, end: 0.54,
            status: TimelineAgentStatus.Done, duration_label: "12m",
            tool1: "Notion", tool2: "",
            note_en: "Finished hero, tier headlines, and FAQ copy in Notion.",
            note_zh: "已在 Notion 完成首屏、三档标题与 FAQ 文案。",
        },
        TimelineTaskSpan {
            id: "t-team-price", lane_idx: 2,
            title_en: "Team seat price?", title_zh: "确认团队版席位价？",
            start: 0.57, end: 1.00,
            status: TimelineAgentStatus.Waiting, duration_label: "14m",
            tool1: "", tool2: "",
            note_en: "Needs your choice between $20 / seat and $24 / seat.",
            note_zh: "需要你选择 $20 / 席位 或 $24 / 席位。",
        },
        // Lane 3: Release
        TimelineTaskSpan {
            id: "t-stage", lane_idx: 3,
            title_en: "Stage PR #482", title_zh: "预发 PR #482",
            start: 0.42, end: 0.68,
            status: TimelineAgentStatus.Done, duration_label: "8m",
            tool1: "GitHub", tool2: "",
            note_en: "Built staging preview and passed all 14 checkout assertions.",
            note_zh: "已构建预发预览并通过全部 14 项结账测试。",
        },
        TimelineTaskSpan {
            id: "t-deploy", lane_idx: 3,
            title_en: "Approve deploy", title_zh: "审批生产部署",
            start: 0.71, end: 1.00,
            status: TimelineAgentStatus.Waiting, duration_label: "4m",
            tool1: "Vercel", tool2: "",
            note_en: "Production deployment paused at release approval gate.",
            note_zh: "生产部署已在发布审批门禁处暂停等待确认。",
        },
        // Lane 4: Support lead
        TimelineTaskSpan {
            id: "t-tickets", lane_idx: 4,
            title_en: "Answer 38 open tickets", title_zh: "回复 38 条待处理工单",
            start: 0.05, end: 1.00,
            status: TimelineAgentStatus.Running, duration_label: "29m",
            tool1: "Slack", tool2: "",
            note_en: "31 resolved automatically, 7 active billing & SSO threads remaining.",
            note_zh: "已自动关闭 31 条，剩余 7 条计费与 SSO 工单处理中。",
        },
        // Lane 5: Billing
        TimelineTaskSpan {
            id: "t-refund", lane_idx: 5,
            title_en: "Refund $240 Acme", title_zh: "Acme 退款 $240",
            start: 0.45, end: 0.74,
            status: TimelineAgentStatus.Failed, duration_label: "3m",
            tool1: "Stripe", tool2: "",
            note_en: "Stripe live refund token expired (HTTP 401). Retry with refreshed secret.",
            note_zh: "Stripe 线上退款令牌已过期（HTTP 401），可刷新密钥后重试。",
        },
        // Lane 6: Ops
        TimelineTaskSpan {
            id: "t-crm", lane_idx: 6,
            title_en: "Sync CRM", title_zh: "同步 CRM",
            start: 0.16, end: 0.48,
            status: TimelineAgentStatus.Done, duration_label: "9m",
            tool1: "HubSpot", tool2: "",
            note_en: "Synced 142 enterprise accounts & renewal dates into HubSpot.",
            note_zh: "已同步 142 家企业客户及续约日期至 HubSpot。",
        },
        TimelineTaskSpan {
            id: "t-keys", lane_idx: 6,
            title_en: "Rotate keys", title_zh: "轮换预发密钥",
            start: 0.52, end: 1.00,
            status: TimelineAgentStatus.Running, duration_label: "14m",
            tool1: "GitHub", tool2: "",
            note_en: "Rotating GitHub Actions & staging Stripe webhook signing keys.",
            note_zh: "正在轮换 GitHub Actions 与预发 Stripe Webhook 签名密钥。",
        },
    ]
}

fn default_handoffs() -> TimelineHandoff[4] {
    [
        TimelineHandoff { from_lane: 0, from_frac: 0.10, to_lane: 1, to_frac: 0.10, live: false },
        TimelineHandoff { from_lane: 0, from_frac: 0.14, to_lane: 2, to_frac: 0.14, live: true },
        TimelineHandoff { from_lane: 1, from_frac: 0.46, to_lane: 3, to_frac: 0.42, live: true },
        TimelineHandoff { from_lane: 4, from_frac: 0.44, to_lane: 5, to_frac: 0.45, live: false },
    ]
}

fn default_recap_events() -> TimelineRecapEvent[>..] {
    [
        TimelineRecapEvent {
            id: "ev-1", lane_idx: 1, at_label: "7:12", position: 0.10, weight: 0.62,
            kind: TimelineEventKind.Done,
            title_en: "Compared seat prices across Linear, Notion & Figma", title_zh: "已完成 Linear、Notion 与 Figma 席位定价对比",
        },
        TimelineRecapEvent {
            id: "ev-2", lane_idx: 6, at_label: "7:18", position: 0.22, weight: 0.46,
            kind: TimelineEventKind.Done,
            title_en: "Synced 1,240 CRM contacts to HubSpot", title_zh: "已同步 1,240 条 CRM 联系人至 HubSpot",
        },
        TimelineRecapEvent {
            id: "ev-3", lane_idx: 4, at_label: "7:29", position: 0.46, weight: 0.84,
            kind: TimelineEventKind.Done,
            title_en: "Answered 24 support tickets in #help", title_zh: "已在 #help 频道解答 24 张支持工单",
        },
        TimelineRecapEvent {
            id: "ev-4", lane_idx: 5, at_label: "7:36", position: 0.61, weight: 0.56,
            kind: TimelineEventKind.Failed,
            title_en: "Refund $240 to Acme Corp failed (token expired)", title_zh: "向 Acme Corp 退款 $240 失败（令牌过期）",
        },
        TimelineRecapEvent {
            id: "ev-5", lane_idx: 2, at_label: "7:40", position: 0.70, weight: 0.58,
            kind: TimelineEventKind.NeedsYou,
            title_en: "Writer asks: Team plan $20 or $24 per seat?", title_zh: "文案智能体询问：团队版定为 $20 还是 $24 / 席位？",
        },
        TimelineRecapEvent {
            id: "ev-6", lane_idx: 3, at_label: "7:45", position: 0.79, weight: 0.64,
            kind: TimelineEventKind.NeedsYou,
            title_en: "Release asks: Approve PR #482 deploy", title_zh: "发布流水线请求：批准部署 PR #482",
        },
        TimelineRecapEvent {
            id: "ev-7", lane_idx: 0, at_label: "7:49", position: 0.88, weight: 0.44,
            kind: TimelineEventKind.Done,
            title_en: "Verified Stripe webhook signatures on staging", title_zh: "已在预发环境验证 Stripe Webhook 签名",
        },
    ]
}

fn lane_matches_filter(f: TimelineFilter, s: TimelineAgentStatus) -> bool {
    match f {
        All => true,
        Running => s == TimelineAgentStatus.Running,
        NeedsYou => s == TimelineAgentStatus.Waiting || s == TimelineAgentStatus.Failed,
        Failed => s == TimelineAgentStatus.Failed,
    }
}

fn count_timeline_lanes(st: const MissionTimelineBlock&, f: TimelineFilter) -> i64 {
    var count = 0;
    for agent in st.lanes { if lane_matches_filter(f,agent.status) { count += 1; } }
    count
}

fn event_visible(st: const MissionTimelineBlock&, e: TimelineRecapEvent) -> bool {
    if e.lane_idx < 0 || e.lane_idx >= st.lanes.len { return false; }
    lane_matches_filter(st.filter,st.lanes[e.lane_idx].status)
}

fn actionable(st: const MissionTimelineBlock&, i: i64) -> bool {
    let s = st.lanes[i].status;
    (s == TimelineAgentStatus.Waiting || s == TimelineAgentStatus.Failed) && lane_matches_filter(st.filter,s)
}

fn button(ui: kui_ui::Ui&, id: u64, label: const u8[:], active: bool = false) -> kui_ui::El {
    let p = kui::pro_palette();
    let press = kui::pro_snappy(ui,kui_ui::eid_child(id,"press"),ui.is_pressed(id));
    kui_ui::div(ui).id_u64(id).role(kgpui::Role.Button).tab_index(0).aria_label(label).selected(active).cursor_pointer()
        .relative().top(0.5*press).focus_ring(p.focus).rounded(8.0).hover_bg(p.hover)
}

fn top_bar(st: const MissionTimelineBlock&, ui: kui_ui::Ui&, base: u64) -> kui_ui::El {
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
        let count = str(st.count_timeline_lanes(filter));
        strip = strip.child(button(ui,id,str(label," ",count),sel).role(kgpui::Role.Tab).h(26.0)
            .px_pad(if ui.viewport_w < 340.0 { 7.0 } else { 9.0 }).flex_row().items_center().gap(5.0).flex_none()
            .hover_bg(if sel { kgpui::transparent_black() } else { p.hover })
            .child(kui_ui::text_el(ui,label).text_size(12.5).font_medium().text_color(if sel { p.strong } else { p.text }).whitespace_nowrap())
            .child(kui::pro_swap_label(ui,kui_ui::eid_child(id,"count"),count,12.5,p.muted)));
    }
    let title = if st.title == "Mission timeline" { kui::tr(ui,"Mission timeline","任务时间轴") } else { st.title };
    kui_ui::div(ui).w_full().flex_none().flex_row().flex_wrap().items_center().justify_between().gap(10.0)
        .child(kui_ui::text_el(ui,title).text_size(15.0).line_height(24.0).font_semibold().text_color(p.strong)).child(strip)
}


fn recap(st: MissionTimelineBlock&, ui: kui_ui::Ui&, base: u64, w: f32) -> kui_ui::El {
    var view = kui_recap::Model { since_label: st.since_label, now_label: st.now_label, timeline: true,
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

fn highlight(st: const MissionTimelineBlock&) -> i64 {
    if st.hovered_event < 0 { return -1; }
    st.events[st.hovered_event].lane_idx
}


fn set_filter(st: MissionTimelineBlock&, f: TimelineFilter) {
    if st.filter == f { return; }
    st.filter = f;
    st.event = MissionTimelineEvent.FilterChanged;
}

fn with_span_minutes(st: MissionTimelineBlock&, minutes: i64) { st.span_minutes = max(5,minutes); }

fn with_lanes(st: MissionTimelineBlock&, lanes: const TimelineAgentLane[:], tasks: const TimelineTaskSpan[:]) -> bool {
    if lanes.len > 32 || tasks.len > 96 { return false; }
    for t in tasks {
        if t.lane_idx < 0 || t.lane_idx >= lanes.len || !is_finite(t.start) || !is_finite(t.end) { return false; }
    }
    st.lanes.clear();
    st.lanes.append(lanes);
    st.spans.clear();
    st.spans.append(tasks);
    st.selected_task_idx = -1;
    st.last_task_idx = -1;
    st.hovered_event = -1;
    st.last_event = -1;
    true
}

fn with_events(st: MissionTimelineBlock&, items: const TimelineRecapEvent[:]) -> bool {
    if items.len > 64 { return false; }
    for e in items {
        if e.lane_idx < 0 || e.lane_idx >= st.lanes.len || !is_finite(e.position) || !is_finite(e.weight) { return false; }
    }
    st.events.clear();
    st.events.append(items);
    st.hovered_event = -1;
    st.last_event = -1;
    true
}

fn with_handoffs(st: MissionTimelineBlock&, items: const TimelineHandoff[:]) -> bool {
    if items.len > 64 { return false; }
    for h in items {
        if min(h.from_lane,h.to_lane) < 0 || max(h.from_lane,h.to_lane) >= st.lanes.len || !is_finite(h.from_frac) || !is_finite(h.to_frac) { return false; }
    }
    st.handoffs.clear();
    st.handoffs.append(items);
    true
}

fn resolve(st: MissionTimelineBlock&, i: i64, accept: bool, choice: i64 = 0) -> bool {
    if i < 0 || i >= st.lanes.len { return false; }
    let lane .= st.lanes[i];
    let failed = lane.status == TimelineAgentStatus.Failed;
    if !accept { st.event = if failed { MissionTimelineEvent.Dismissed } else { MissionTimelineEvent.Rejected }; }
    else if failed { st.event = MissionTimelineEvent.Retried; }
    else if lane.ask.choice1_en.len > 0 {
        st.event = MissionTimelineEvent.Answered;
        st.choice = choice;
        st.answer = if choice == 1 { lane.ask.choice2_en } else { lane.ask.choice1_en };
    } else { st.event = MissionTimelineEvent.Approved; }
    lane.status = if accept { TimelineAgentStatus.Running } else { TimelineAgentStatus.Done };
    lane.has_ask = false;
    lane.ask = empty_ask();
    lane.error_en = "";
    lane.error_zh = "";
    for j in 0..st.spans.len {
        let task .= st.spans[j];
        if task.lane_idx != i { continue; }
        if task.status == TimelineAgentStatus.Failed || task.status == TimelineAgentStatus.Waiting {
            if !accept { task.status = TimelineAgentStatus.Done; }
            else if failed && task.status == TimelineAgentStatus.Failed {
                task.status = TimelineAgentStatus.Running;
                task.end = 1.0;
            } else if !failed && task.status == TimelineAgentStatus.Waiting { task.status = TimelineAgentStatus.Running; }
        }
    }
    let kind = if failed { TimelineEventKind.Failed } else { TimelineEventKind.NeedsYou };
    for j in 0..st.events.len {
        if st.events[j].lane_idx == i && (!accept || st.events[j].kind == kind) { st.events[j].kind = TimelineEventKind.Done; }
    }
    st.lane_idx = i;
    st.toast = st.event;
    st.timer = kui::ProToastTimer { started: kui_ui::now_secs(), .. };
    true
}

fn last_task(st: const MissionTimelineBlock&, lane: i64) -> i64 {
    var idx = -1;
    for j in 0..st.spans.len { if st.spans[j].lane_idx == lane { idx = j; } }
    idx
}

fn select_task(st: MissionTimelineBlock&, index: i64) {
    st.selected_task_idx = index;
    if index < 0 { return; }
    st.last_task_idx = index;
    st.lane_idx = st.spans[index].lane_idx;
    st.event = MissionTimelineEvent.TaskSelected;
}

fn toggle_recap_milestone(st: MissionTimelineBlock&, index: i64) {
    if index < 0 || index >= st.events.len { return; }
    let e = st.events[index];
    if e.kind == TimelineEventKind.Done {
        st.events[index].kind = TimelineEventKind.NeedsYou;
        st.select_task(st.last_task(e.lane_idx));
    } else { st.resolve(e.lane_idx,true); }
}

fn update(st: MissionTimelineBlock&, ui: kui_ui::Ui&, base: u64) {
    st.event = MissionTimelineEvent.None;
    st.lane_idx = -1;
    st.choice = -1;
    if st.loading || st.empty { return; }
    let k = filter_to_i64(st.filter);
    if ui.key_pressed_named("Left") { st.set_filter(filter_from_i64((k+3)%4)); }
    if ui.key_pressed_named("Right") { st.set_filter(filter_from_i64((k+1)%4)); }
    if ui.key_pressed_named("Home") { st.set_filter(TimelineFilter.All); }
    if ui.key_pressed_named("End") { st.set_filter(TimelineFilter.Failed); }
    for i in 0..4 { if ui.was_clicked(kui_ui::eid_index(base,1+i)) { st.set_filter(filter_from_i64(i)); } }
    var hover = -1;
    for i in 0..st.events.len {
        if !st.event_visible(st.events[i]) { continue; }
        let id = kui_ui::eid_index(base,100+i);
        if ui.is_hovered(id) { hover = i; }
        if ui.was_clicked(id) { st.toggle_recap_milestone(i); }
    }
    if ui.has_mouse_move() { st.hover_suppressed = false; }
    if ui.key_pressed_named("Escape") {
        if st.selected_task_idx >= 0 { st.select_task(-1); }
        else { st.hover_suppressed = true; }
    }
    if st.hover_suppressed { hover = -1; }
    if st.hovered_event != hover {
        st.hovered_event = hover;
        if hover >= 0 { st.last_event = hover; }
        if st.event == MissionTimelineEvent.None { st.event = MissionTimelineEvent.EventHovered; }
    }
    for i in 0..st.spans.len {
        if ui.was_clicked(kui_ui::eid_index(base,200+i)) { st.select_task(if st.selected_task_idx == i { -1 } else { i }); }
    }
    if st.selected_task_idx >= 0 {
        let task .= st.spans[st.selected_task_idx];
        if ui.was_clicked(kui_ui::eid_child(base,"toggle")) {
            task.status = if task.status == TimelineAgentStatus.Done { TimelineAgentStatus.Running } else { TimelineAgentStatus.Done };
            st.lane_idx = task.lane_idx;
            st.event = MissionTimelineEvent.TaskToggled;
        }
        if ui.was_clicked(kui_ui::eid_hash(str(st.id_str,"-quick"))) { st.resolve(task.lane_idx,true); }
        if ui.was_clicked(kui_ui::eid_hash(str(st.id_str,"-close"))) { st.select_task(-1); }
    }
    for i in 0..st.lanes.len {
        if !st.actionable(i) { continue; }
        if ui.was_clicked(kui_ui::eid_hash(str(st.id_str,"-first-",i))) { st.resolve(i,st.lanes[i].ask.choice1_en.len > 0); }
        if ui.was_clicked(kui_ui::eid_hash(str(st.id_str,"-second-",i))) { st.resolve(i,true,1); }
    }
}

fn route(dl: kui_ui::DrawList&, x0: f32, y0: f32, x1: f32, y1: f32, pulse: f32) {
    kui::pro_connector_pulse(dl,x0,y0,x1,y1,pulse,kui::pro_palette().line_strong,6.0,1.25);
}

fn grid(st: const MissionTimelineBlock&, ui: kui_ui::Ui&, w: f32, visible: const i64[:], n: i64, elapsed: f32, rm: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let h = n*44.0;
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    for i in 0..n {
        let y = i*44.0;
        pb.reset();
        pb.move_to(kui_ui::point(0.0,y));
        pb.line_to(kui_ui::point(w,y));
        pb.stroke_into(dl,1.0,p.line_soft,false);
    }
    for i in 1..6 {
        let x = w*i/6.0;
        var y: f32 = 0.0;
        while y < h {
            pb.reset();
            pb.move_to(kui_ui::point(x,y));
            pb.line_to(kui_ui::point(x,min(h,y+3.0)));
            pb.stroke_into(dl,1.0,p.line_soft,false);
            y += 7.0;
        }
    }
    pb.reset();
    pb.move_to(kui_ui::point(w-1.0,0.0));
    pb.line_to(kui_ui::point(w-1.0,h));
    pb.stroke_into(dl,1.0,p.blue.opacity(0.32),false);
    var seq = 0;
    for link in st.handoffs {
        if min(link.from_lane,link.to_lane) < 0 || max(link.from_lane,link.to_lane) >= visible.len { continue; }
        let a = visible[link.from_lane];
        let b = visible[link.to_lane];
        if a < 0 || b < 0 { continue; }
        let phase = elapsed/2.2+seq*0.25;
        route(dl,w*link.from_frac,44.0*a+22.0,w*link.to_frac,44.0*b+22.0,
            if !rm && link.live { phase-floor(phase) } else { -1.0 });
        seq += 1;
    }
    kui_ui::canvas_el(ui,w,h,dl.vertices).absolute().left(0.0).top(0.0)
}


fn lane_name(ui: kui_ui::Ui&, lane: const TimelineAgentLane&, small: bool, alpha: f32, pulse: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let active = lane.status == TimelineAgentStatus.Running;
    let color = if lane.id == "research" { p.purple } else if lane.id == "writer" { p.teal } else if lane.id == "release" { p.cyan }
        else if lane.id == "support" { p.green } else if lane.id == "billing" { p.red } else if lane.id == "ops" { p.orange } else { p.blue };
    var avatar = kui::pro_agent_avatar(ui,lane.seed,22.0);
    if active { avatar = avatar.border_color(color.opacity(0.25+0.45*pulse)); }
    var row = kui_ui::div(ui).h(44.0).w_full().pl(12.0).pr(8.0).border_t_1().border_color(p.line_soft)
        .flex_row().items_center().gap(8.0).opacity(alpha).aria_label(lane.name_en).child(avatar);
    if !small {
        var title = kui_ui::div(ui).w_full().flex_row().items_center().gap(4.0)
            .child(kui_ui::text_el(ui,lane.name_en).text_size(12.5).line_height(19.0).font_medium().text_color(p.strong).truncate());
        let ask = lane.status == TimelineAgentStatus.Waiting;
        if ask || lane.status == TimelineAgentStatus.Failed {
            title = title.child(kui_ui::div(ui).px_pad(4.0).h(17.0).rounded(4.0).bg(if ask { p.amber_soft } else { p.red_soft })
                .flex_row().items_center().child(kui_ui::text_el(ui,if ask { "Ask" } else { "!" }).text_size(10.5).font_medium()
                    .text_color(if ask { p.amber_ink } else { p.red_ink })));
        }
        row = row.child(kui_ui::div(ui).flex_1().min_w_0().flex_col().child(title)
            .child(kui_ui::text_el(ui,lane.model).text_size(11.0).line_height(17.0).text_color(p.muted).truncate()));
    }
    row
}

fn span_end(ui: kui_ui::Ui&, id: u64, task: const TimelineTaskSpan&, now_grow: f32) -> f32 {
    let rm = ui.reduced_motion || kui::disabled_motion();
    let s = min(0.96,max(0.0,task.start));
    let target = min(1.0,max(s+0.04,task.end));
    let motion .= ui.state_of(kui_ui::eid_child(id,"end"));
    if !motion.initialized {
        motion.initialized = true;
        motion.primary_slide = kui_ui::slide_new(target);
    }
    motion.primary_slide.duration(target,0.32,rm);
    let spring,moving = motion.primary_slide.value(rm);
    if moving { ui.request_animation_frame(); }
    let live = (task.status == TimelineAgentStatus.Running || task.status == TimelineAgentStatus.Waiting) && task.end >= 0.98;
    let edge = if live && !rm { spring-0.045*(1.0-now_grow) } else { spring };
    max(s+0.04,min(1.0,edge))
}

fn span_bar(st: const MissionTimelineBlock&, ui: kui_ui::Ui&, base: u64, index: i64, w: f32, now_grow: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let task = st.spans[index];
    let lane = st.lanes[task.lane_idx];
    let id = kui_ui::eid_index(base,200+index);
    let selected = st.selected_task_idx == index;
    let start = max(0.0,min(0.96,task.start));
    let end = span_end(ui,id,task,now_grow);
    let bg = match task.status { Done => p.chip, Running => p.accent_soft, Waiting => p.amber_soft, Failed => p.red_soft };
    let fg = match task.status { Done => p.text, Running => p.blue, Waiting => p.amber_ink, Failed => p.red_ink };
    let edge = match task.status { Done => p.muted, Running => p.blue, Waiting => p.amber, Failed => p.red };
    let label = str(lane.name_en," · ",task.title_en," (",task.duration_label,")");
    var inner = kui_ui::div(ui).w_full().h_full().px_pad(7.0).overflow_hidden().flex_row().items_center().gap(5.0);
    if task.status == TimelineAgentStatus.Done {
        inner = inner.child(kui::pro_check_draw(ui,kui_ui::eid_child(id,"done"),true,12.5,false,p.green));
    }
    if task.tool1.len > 0 {
        var strip = kui_ui::div(ui).flex_row().flex_none().gap(3.0).child(kui::pro_app_tile(ui,task.tool1,14.0));
        if task.tool2.len > 0 { strip = strip.child(kui::pro_app_tile(ui,task.tool2,14.0)); }
        inner = inner.child(strip);
    }
    inner = inner.child(kui_ui::text_el(ui,task.title_en).text_size(11.5).font_medium().text_color(fg).truncate().flex_1().min_w_0());
    var bar = button(ui,id,label,selected).absolute().left(w*start).top(8.0).w(w*(end-start)).h(28.0).rounded(8.0).bg(bg)
        .hover_bg(kui::pro_mix_color(bg,fg,0.14)).overflow_hidden().child(inner);
    if selected { bar = bar.border_1().border_color(p.focus); }
    if task.status != TimelineAgentStatus.Done {
        bar = bar.child(kui_ui::div(ui).absolute().top(0.0).right(0.0).bottom(0.0).w(2.5).bg(edge));
    }
    bar
}

fn tracks(st: const MissionTimelineBlock&, ui: kui_ui::Ui&, base: u64, width: f32, small: bool, elapsed: f32, rm: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let w = width-14.0-(if small { 46.0 } else { 154.0 });
    let hi = st.highlight();
    var visible: i64[32] = [-1;32];
    var n = 0;
    for i in 0..st.lanes.len {
        if !lane_matches_filter(st.filter,st.lanes[i].status) { continue; }
        visible[i] = n;
        n += 1;
    }
    if n == 0 {
        return kui_ui::div(ui).w_full().py_pad(32.0).flex_row().justify_center()
            .child(kui_ui::text_el(ui,kui::tr(ui,"No agent lanes match this filter.","当前筛选下暂无智能体泳道。")).text_size(12.5).text_color(p.muted));
    }
    let grow: f32 = if rm { 1.0 } else { 0.5+0.5*sin(elapsed*1.8) };
    let pulse: f32 = if rm { 0.0 } else { 0.5+0.5*sin(elapsed*2.855993) };
    var names = kui_ui::div(ui).flex_col().flex_none().w(if small { 46.0 } else { 154.0 });
    var track = kui_ui::div(ui).id_u64(kui_ui::eid_child(base,"grid")).relative().w(w).h(n*44.0).flex_col().flex_none()
        .child(st.grid(ui,w,visible,n,elapsed,rm));
    for i in 0..st.lanes.len {
        if visible[i] < 0 { continue; }
        let id = kui_ui::eid_index(base,400+i);
        let dim = kui::pro_phase(ui,kui_ui::eid_child(id,"fade"),hi >= 0 && hi != i,0.20,0.20);
        names = names.child(lane_name(ui,st.lanes[i],small,1.0-dim*0.62,pulse));
        var row = kui_ui::div(ui).id_u64(id).w_full().h(44.0).flex_none().relative().opacity(1.0-dim*0.62);
        for j in 0..st.spans.len {
            if st.spans[j].lane_idx == i { row = row.child(st.span_bar(ui,base,j,w,grow)); }
        }
        track = track.child(row);
    }
    kui_ui::div(ui).w_full().pr(12.0).pb(8.0).flex_none().flex_row().items_start().child(names).child(track)
}

fn detail(st: const MissionTimelineBlock&, ui: kui_ui::Ui&, base: u64, index: i64) -> kui_ui::El {
    let p = kui::pro_palette();
    let task = st.spans[index];
    let lane = st.lanes[task.lane_idx];
    let done = task.status == TimelineAgentStatus.Done;
    let link = button(ui,kui_ui::eid_child(base,"toggle"),str("Toggle ",task.title_en),done)
        .px_pad(6.0).py_pad(3.0).flex_row().items_center().gap(6.0).min_w_0().overflow_hidden()
        .child(kui::pro_check_draw(ui,kui_ui::eid_index(base,500+index),done,14.0,false,p.green))
        .child(kui_ui::text_el(ui,lane.name_en).text_size(12.0).font_medium().text_color(p.strong).whitespace_nowrap())
        .child(kui_ui::text_el(ui,"·").text_size(12.0).text_color(p.muted))
        .child(kui_ui::text_el(ui,task.title_en).text_size(12.0).text_color(p.ink).truncate())
        .child(kui_ui::text_el(ui,str("(",task.duration_label,")")).text_size(12.0).text_color(p.faint).whitespace_nowrap());
    var right = kui_ui::div(ui).flex_row().items_center().gap(6.0).flex_none();
    let retry = lane.status == TimelineAgentStatus.Failed;
    if retry || lane.status == TimelineAgentStatus.Waiting {
        let btn,_ = kui::pro_btn(ui,str(st.id_str,"-quick"),if retry { kui::tr(ui,"Retry","重试") } else { kui::tr(ui,"Resolve","处理") },kui::ProBtnStyle.Primary,28.0);
        right = right.child(btn);
    }
    let close,_ = kui::pro_icon_btn(ui,str(st.id_str,"-close"),kui::ProIcon.Close,kui::tr(ui,"Close detail","关闭详情"),24.0);
    kui_ui::div(ui).w_full().border_t_1().border_color(p.line).px_pad(10.0).py_pad(7.0).bg(p.subtle)
        .flex_row().items_center().justify_between().gap(8.0).child(link).child(right.child(close))
}


fn lane_header(st: const MissionTimelineBlock&, ui: kui_ui::Ui&, base: u64, small: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let running = st.count_timeline_lanes(TimelineFilter.Running);
    let needs = st.count_timeline_lanes(TimelineFilter.NeedsYou);
    var done = 0;
    for t in st.spans { if t.status == TimelineAgentStatus.Done { done += 1; } }
    let frac: f32 = done*1.0/max(1,st.spans.len);
    let ratio,_ = kui::pro_rolling_value(ui,kui_ui::eid_child(base,"ratio"),frac);
    var left = kui_ui::div(ui).h(21.0).flex_none().flex_row().items_center().gap(10.0)
        .child(kui::pro_icon(ui,kui::ProIcon.Sparkles,15.0,p.blue))
        .child(kui_ui::text_el(ui,kui::tr(ui,"Agents","智能体时间轴")).text_size(13.0).font_medium().text_color(p.strong))
        .child(kui_ui::div(ui).flex_row().items_center().gap(5.0)
            .child(kui_ui::div(ui).size(6.0).rounded_full().bg(p.blue))
            .child(kui::pro_swap_label(ui,kui_ui::eid_child(base,"running"),str(running,kui::tr(ui," running"," 运行中")),12.0,p.muted)));
    if needs > 0 {
        left = left.child(kui_ui::div(ui).flex_row().items_center().gap(5.0)
            .child(kui_ui::div(ui).size(6.0).rounded_full().bg(p.amber))
            .child(kui::pro_swap_label(ui,kui_ui::eid_child(base,"pending"),str(needs,kui::tr(ui," need you"," 待处理")),12.0,p.amber_ink)));
    }
    let right = kui_ui::div(ui).flex_row().items_center().gap(10.0).flex_none()
        .child(kui_ui::div(ui).w(56.0).child(kui::pro_spring_bar(ui,ratio as f32,p.green,4.0).bg(p.chip)))
        .child(kui_ui::div(ui).h(22.0).px_pad(8.0).rounded(6.0).bg(p.chip).flex_row().items_center()
            .child(kui_ui::text_el(ui,str(kui::tr(ui,"Last ","最近 "),st.span_minutes,"m")).text_size(11.5).font_medium().text_color(p.text)));
    let head = kui_ui::div(ui).w_full().px_pad(16.0).py_pad(12.0).flex_row().items_center().justify_between().flex_wrap().gap(10.0)
        .border_b_1().border_color(p.line).child(left).child(right);
    var axis = kui_ui::div(ui).w_full().h(30.0).pt(8.0).pb(4.0).pr(12.0).pl(if small { 46.0 } else { 154.0 })
        .flex_none().flex_row().items_center().justify_between();
    let step = max(1,st.span_minutes/6);
    for i in 0..5 {
        axis = axis.child(kui_ui::text_el(ui,str("−",step*(5-i),"m")).text_size(10.5).text_color(p.faint).whitespace_nowrap());
    }
    axis = axis.child(kui_ui::div(ui).h(16.0).px_pad(5.0).rounded(4.0).bg(p.accent_soft).flex_row().items_center()
        .child(kui_ui::text_el(ui,kui::tr(ui,"now","现在")).text_size(10.5).font_medium().text_color(p.blue)));
    kui_ui::div(ui).w_full().flex_none().flex_col().child(head).child(axis)
}

fn lanes_card(st: const MissionTimelineBlock&, ui: kui_ui::Ui&, base: u64, w: f32, small: bool, elapsed: f32, rm: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    var card = kui_ui::div(ui).id_u64(kui_ui::eid_child(base,"lanes")).w(w).flex_none().flex_col().rounded(8.0)
        .border_1().border_color(p.line).bg(p.card).shadow_sm().overflow_hidden()
        .child(st.lane_header(ui,base,small)).child(st.tracks(ui,base,w,small,elapsed,rm));
    let open = st.selected_task_idx >= 0;
    let t = kui::pro_phase(ui,kui_ui::eid_child(base,"detail-phase"),open,0.25,0.20);
    if st.last_task_idx >= 0 && (open || t > 0.001) {
        card = card.child(kui::pro_fold(ui,kui_ui::eid_child(base,"detail"),t,46.0,st.detail(ui,base,st.last_task_idx)));
    }
    card
}

fn inbox_item(st: const MissionTimelineBlock&, ui: kui_ui::Ui&, base: u64, index: i64) -> kui_ui::El {
    let p = kui::pro_palette();
    let id = kui_ui::eid_index(base,700+index);
    let hi = st.highlight();
    let dim = kui::pro_phase(ui,kui_ui::eid_child(id,"dim"),hi >= 0 && hi != index,0.20,0.20);
    let lane = st.lanes[index];
    let ask = lane.ask;
    let failed = lane.status == TimelineAgentStatus.Failed;
    let last = st.last_task(index);
    let headline = if failed && last >= 0 { st.spans[last].title_en } else if lane.has_ask { ask.title_en } else { lane.name_en };
    let detail = if failed { if lane.error_en.len > 0 { lane.error_en } else { "Execution failed" } }
        else if lane.has_ask { ask.detail_en } else { "Waiting on your confirmation" };
    let options = !failed && ask.choice1_en.len > 0;
    let first = if options { ask.choice1_en } else if failed { kui::tr(ui,"Dismiss","忽略") } else { kui::tr(ui,"Reject","拒绝") };
    let second = if options { ask.choice2_en } else if failed { kui::tr(ui,"Retry","重试") } else { kui::tr(ui,"Approve","批准") };
    let a,_ = kui::pro_btn(ui,str(st.id_str,"-first-",index),first,kui::ProBtnStyle.Secondary,28.0);
    let b,_ = kui::pro_btn(ui,str(st.id_str,"-second-",index),second,kui::ProBtnStyle.Primary,28.0);
    let actions = kui_ui::div(ui).w_full().px_pad(8.0).py_pad(5.0).rounded(8.0).bg(p.subtle).flex_row().items_center().justify_between().gap(6.0)
        .child(kui_ui::text_el(ui,str(lane.name_en," · ",lane.elapsed)).flex_1().min_w_0().truncate().text_size(11.5).text_color(p.muted))
        .child(kui_ui::div(ui).flex_none().flex_row().gap(if options { 5.0 } else { 6.0 }).child(a).child(b));
    kui_ui::div(ui).id_u64(id).w_full().flex_none().flex_col().p(11.0).rounded(8.0).border_1().border_color(p.line)
        .bg(p.card).shadow_sm().opacity(1.0-0.60*dim).gap(6.0)
        .child(kui_ui::div(ui).w_full().flex_row().gap(8.0).items_start()
            .child(kui::pro_icon(ui,if failed { kui::ProIcon.AlertTriangle } else { kui::ProIcon.Sparkles },14.0,if failed { p.red } else { p.amber }).mt(2.0))
            .child(kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0)
                .child(kui_ui::text_el(ui,headline).text_size(13.0).line_height(21.0).font_medium().text_color(p.strong))
                .child(kui_ui::text_el(ui,detail).text_size(12.0).line_height(17.0).text_color(if failed { p.red_ink } else { p.text }))))
        .child(actions)
}

fn inbox(st: const MissionTimelineBlock&, ui: kui_ui::Ui&, base: u64, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    var col = kui_ui::div(ui).w_full().flex_none().flex_col().gap(6.0);
    var count = 0;
    for i in 0..st.lanes.len {
        if st.actionable(i) { col = col.child(st.inbox_item(ui,base,i)); count += 1; }
    }
    if count == 0 {
        col = col.py_pad(36.0).px_pad(12.0).items_center().gap(8.0)
            .child(kui::pro_check_draw(ui,kui_ui::eid_child(base,"all-clear"),true,20.0,false,p.green))
            .child(kui_ui::text_el(ui,kui::tr(ui,"Nothing waiting on you","暂无待你处理的请求")).text_size(12.5).text_color(p.muted));
    }
    let label = kui_ui::div(ui).w_full().h(30.0).px_pad(8.0).flex_row().items_center().gap(6.0)
        .child(kui::pro_icon(ui,kui::ProIcon.Sparkles,13.0,p.blue))
        .child(kui_ui::text_el(ui,kui::tr(ui,"NEEDS YOU","待你处理")).flex_1().text_size(11.0).font_medium().text_color(p.muted))
        .child(kui_ui::div(ui).min_w(20.0).h(18.0).px_pad(5.0).rounded(5.0).bg(p.chip_hover).flex_row().items_center().justify_center()
            .child(kui::pro_swap_label(ui,kui_ui::eid_child(base,"inbox-count"),str(count),11.0,p.text,true)));
    kui_ui::div(ui).id_u64(kui_ui::eid_child(base,"inbox")).w(w).min_h(310.0).rounded(8.0).border_1().border_color(p.line)
        .bg(if p.dark { kui_ui::rgb(0x161618) } else { kui_ui::rgb(0xf4f4f5) }).flex_col().p(6.0).gap(4.0).flex_none().child(label).child(col)
}


fn render(st: MissionTimelineBlock&, ui: kui_ui::Ui&) -> kui_ui::El {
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
    if st.empty || st.lanes.len == 0 {
        return root.p(16.0).child(header).child(kui_ui::div(ui).w_full().rounded(8.0).bg(p.card).border_1().border_color(p.line)
            .child(kui::pro_empty_state(ui,kui::ProIcon.Clock,kui::tr(ui,"No timeline activity yet","暂无时间轴运行记录"),
                kui::tr(ui,"Agent swimlanes, handoff connectors, and pending approvals align on one clock here.","智能体启动后，其并行泳道、跨轨交接与待审批事项将在此统一对齐时间轴。"))));
    }
    let compact = width-48.0 < 480.0;
    let inset = if compact { 14.0 } else { 24.0 };
    let inner = width-2.0*inset;
    let stack = inner < 850.0;
    let small = inner < 520.0;
    let rm = ui.reduced_motion || kui::disabled_motion();
    if !rm && st.count_timeline_lanes(TimelineFilter.Running)>0 { ui.request_animation_frame(); }
    let elapsed = (kui_ui::now_secs()-st.boot_at) as f32;
    var lower = kui_ui::div(ui).w_full().flex_none().gap(14.0).items_start();
    if stack { lower = lower.flex_col(); } else { lower = lower.flex_row(); }
    lower = lower.child(st.lanes_card(ui,base,if stack { inner } else { inner-306.0 },small,elapsed,rm))
        .child(st.inbox(ui,base,if stack { inner } else { 292.0 }));
    root = root.px_pad(inset).py_pad(if compact { 16.0 } else { 20.0 }).gap(12.0)
        .child(kui_ui::div(ui).h(0.0).w_full().flex_none()).child(header)
        .child(kui_ui::div(ui).w_full().flex_col().flex_none().gap(14.0).child(st.recap(ui,base,inner)).child(lower));
    if st.toast != MissionTimelineEvent.None {
        let msg = match st.toast {
            Approved => str(kui::tr(ui,"Approved timeline step","已批准时间轴步骤")),
            Rejected => str(kui::tr(ui,"Closed pending item","已关闭待处理事项")),
            Answered => str(kui::tr(ui,"Answered","已选择回复"),": ",st.answer),
            Retried => str(kui::tr(ui,"Retrying failed task on timeline","正在时间轴上重试任务")),
            Dismissed => str(kui::tr(ui,"Closed pending item","已关闭待处理事项")),
            _ => str(""),
        };
        root = root.child(kui::pro_timed_toast(ui,kui_ui::eid_child(base,"toast"),st.timer,msg));
    }
    root
}

var previews: MissionTimelineBlock[24] = [MissionTimelineBlock { id_str: "mission-timeline", .. }; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let st .= previews[ui.preview_slot];
    if kui_ui::begin_demo(ui,"demo:mission-timeline:session") { st = new(); }
    st.render(ui)
}

