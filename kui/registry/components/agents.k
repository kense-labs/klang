// Agents — Agent roster screen with 3x3 mirrored pixel marks, 14-day run bar charts,
// Grid/List view toggle, right-hand detail inspector, and New Agent modal inside AppShell.
// Source-to-source pure-K port of KUI registry/src/components/agents.rs.

namespace kui_agents;

import std;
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
import components.app_shell;

enum AgentRunStatus {
    Working,
    Idle,
    Paused,
}

enum AgentColor {
    Blue,
    Purple,
    Pink,
    Green,
    Amber,
    Teal,
}

enum AgentsViewMode {
    Grid,
    List,
}

enum AgentStatusFilter {
    All,
    Working,
    Idle,
    Paused,
}

enum AgentTaskState {
    Running,
    Done,
    Failed,
}

enum AgentModelPreset {
    Claude,
    Gpt,
    Gemini,
    Grok,
}

struct AgentRecentTask {
    title_en: const u8[:],
    title_zh: const u8[:],
    state: AgentTaskState,
    at_en: const u8[:],
    at_zh: const u8[:],
}

struct AgentItem {
    id: const u8[:],
    name: const u8[:],
    role_en: const u8[:],
    role_zh: const u8[:],
    color: AgentColor,
    model: const u8[:],
    model_brand: kui::BrandMark,
    default_status: AgentRunStatus,
    doing_en: const u8[:],
    doing_zh: const u8[:],
    last_run_en: const u8[:],
    last_run_zh: const u8[:],
    runs: i64,
    cost_str: const u8[:],
    cost_short: const u8[:],
    daily: i64[14],
    owner: const u8[:],
    instructions_head_en: const u8[:],
    instructions_rest_en: const u8[:],
    instructions_zh: const u8[:],
    skill_count: i64,
    s0: const u8[:],
    s1: const u8[:],
    s2: const u8[:],
    app_count: i64,
    a0: const u8[:],
    a1: const u8[:],
    a2: const u8[:],
    recent_count: i64,
    r0: AgentRecentTask,
    r1: AgentRecentTask,
    r2: AgentRecentTask,
}

struct State {
    id_str: const u8[:],
    filter: i64 = 0, // 0=All, 1=Working, 2=Idle, 3=Paused
    view_list: bool = false, // false=Grid, true=List
    selected_idx: i64 = 0,
    paused_mask: i64 = 32, // bit 5 => Support starts Paused
    inst_expanded: bool = false,
    panel_open: bool = true,
    modal_open: bool = false,
    draft_model: i64 = 0, // 0=Claude, 1=GPT, 2=Gemini, 3=Grok
    draft_color: i64 = 0, // 0..5
    created_custom: bool = false,
    msg_ping: i64 = 0,
    active_nav: i64 = 2, // Agents
    sidebar_open: bool = true,
}

fn new(id: const u8[:] = "agents") -> State {
    State {
        id_str: id,
        filter: 0,
        view_list: false,
        selected_idx: 0,
        paused_mask: 32,
        inst_expanded: false,
        panel_open: true,
        modal_open: false,
        draft_model: 0,
        draft_color: 0,
        created_custom: false,
        msg_ping: 0,
        active_nav: 2,
        sidebar_open: true,
    }
}

fn resolve_agent_color(c: AgentColor, p: kui::ProPalette) -> kgpui::Hsla {
    match c {
        Blue => p.blue,
        Purple => p.purple,
        Pink => p.pink,
        Green => p.green,
        Amber => p.amber,
        Teal => p.teal,
    }
}

fn color_by_idx(i: i64) -> AgentColor {
    if i == 1 { return AgentColor.Purple; }
    if i == 2 { return AgentColor.Pink; }
    if i == 3 { return AgentColor.Green; }
    if i == 4 { return AgentColor.Amber; }
    if i == 5 { return AgentColor.Teal; }
    AgentColor.Blue
}

// Render deterministic 3x3 mirrored pixel mark tinted with the agent's color (matches agents.rs pro_agent_avatar).
fn render_pixel_mark(ui: kui_ui::Ui&, seed: const u8[:], tone: kgpui::Hsla, size_px: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let rad = max(5.0, min(9.0, size_px * 0.27));
    let tile_bg = if p.dark { kui_ui::rgb(0x232327) } else { kui_ui::rgb(0xffffff) };
    let bdr = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.07) };
    let cells = kui::agent_pixel_cells(seed);
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let inset_px = size_px * 0.21;
    let inner = size_px - inset_px * 2.0;
    let step = inner / 3.0;
    let dot = max(2.2, step * 0.74);
    for r in 0..3 {
        for c in 0..3 {
            if cells[r * 3 + c] {
                pb.reset();
                pb.add_rect(inset_px + c * step, inset_px + r * step, dot, dot);
                pb.fill_into(dl, tone);
            }
        }
    }
    kui_ui::div(ui)
        .size(size_px).flex_none().rounded(rad).bg(tile_bg).border_1().border_color(bdr)
        .flex_row().items_center().justify_center()
        .child(kui_ui::canvas_el(ui, size_px, size_px, dl.vertices))
}

fn render_mini_app_tile(ui: kui_ui::Ui&, app: const u8[:], size_px: f32, overlap: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let is_web = app == "Web";
    var tile = kui_ui::div(ui)
        .size(size_px).flex_none().rounded(5.0).bg(p.logo_tile)
        .border_1().border_color(if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { p.line })
        .flex_row().items_center().justify_center();
    if overlap { tile = tile.ml(-4.0); }
    if is_web {
        tile = tile.child(kui::pro_icon(ui, kui::ProIcon.Globe, max(10.0, size_px * 0.62), p.ink));
    } else {
        let bm, ok = kui::infer_app_brand(app);
        if ok {
            tile = tile.child(kui::brand_mark_el(ui, bm, max(10.0, size_px * 0.62), p.ink));
        } else {
            tile = tile.child(kui_ui::text_el(ui, kui::person_initials(app)).text_size(9.0).font_semibold().text_color(p.muted));
        }
    }
    tile
}

fn render_status_tag(ui: kui_ui::Ui&, status: AgentRunStatus) -> kui_ui::El {
    let p = kui::pro_palette();
    let bg_c = match status {
        Working => p.accent_soft,
        Idle => p.chip,
        Paused => p.amber_soft,
    };
    let fg_c = match status {
        Working => if p.dark { kui_ui::rgb(0x7cc3fe) } else { kui_ui::rgb(0x0a6fc2) },
        Idle => p.muted,
        Paused => if p.dark { p.amber } else { kui_ui::rgb(0x8a6a00) },
    };
    let lbl = match status {
        Working => kui::tr(ui, "Working", "运行中"),
        Idle => kui::tr(ui, "Idle", "空闲"),
        Paused => kui::tr(ui, "Paused", "已暂停"),
    };
    kui_ui::div(ui)
        .h(20.0).px_pad(7.0).flex_none().rounded(6.0).bg(bg_c)
        .flex_row().items_center()
        .child(kui_ui::text_el(ui, lbl).text_size(11.0).font_medium().text_color(fg_c).whitespace_nowrap())
}

fn default_agents(draft_model: i64, draft_color: i64) -> AgentItem[7] {
    let custom_model = if draft_model == 1 { "GPT-6 mini" } else if draft_model == 2 { "Gemini 3.8 Pro" } else if draft_model == 3 { "Grok 5" } else { "Sonnet 5.5" };
    let custom_brand = if draft_model == 1 { kui::BrandMark.OpenAi } else if draft_model == 2 { kui::BrandMark.Gemini } else if draft_model == 3 { kui::BrandMark.XAi } else { kui::BrandMark.Claude };
    [
        AgentItem {
            id: "builder", name: "Builder",
            role_en: "Writes and ships code", role_zh: "编写并交付代码",
            color: AgentColor.Blue, model: "Opus 5.5", model_brand: kui::BrandMark.Claude,
            default_status: AgentRunStatus.Working,
            doing_en: "Running the migration on staging", doing_zh: "正在预发环境执行数据库迁移",
            last_run_en: "Idle · 2m ago", last_run_zh: "空闲 · 2 分钟前",
            runs: 38, cost_str: "€46.20", cost_short: "€46",
            daily: [2, 5, 3, 4, 2, 2, 5, 9, 3, 8, 8, 3, 4, 3],
            owner: "Alex Morgan",
            instructions_head_en: "You work in the Fieldwork monorepo. Keep pull requests small, write tests first and never deploy to production without a person approving it.",
            instructions_rest_en: "When a migration touches user data, do a dry run on staging first and post the result.",
            instructions_zh: "你在 Fieldwork 代码库工作。保持 Pull Request 精简、测试先行，未经人工批准绝不发布到生产环境。涉及用户数据的迁移必须先在预发环境演练并公布结果。",
            skill_count: 3, s0: "Code review", s1: "Release notes", s2: "Spreadsheet analysis",
            app_count: 3, a0: "GitHub", a1: "Linear", a2: "Slack",
            recent_count: 3,
            r0: AgentRecentTask { title_en: "Migrate users table", title_zh: "迁移 users 数据表", state: AgentTaskState.Running, at_en: "now", at_zh: "刚刚" },
            r1: AgentRecentTask { title_en: "Fix flaky checkout test", title_zh: "修复不稳定结账测试", state: AgentTaskState.Done, at_en: "3 hours ago", at_zh: "3 小时前" },
            r2: AgentRecentTask { title_en: "Billing webhooks", title_zh: "计费 Webhook", state: AgentTaskState.Done, at_en: "yesterday", at_zh: "昨天" },
        },
        AgentItem {
            id: "reviewer", name: "Reviewer",
            role_en: "Reviews pull requests", role_zh: "审查 Pull Request",
            color: AgentColor.Purple, model: "Sonnet 5.5", model_brand: kui::BrandMark.Claude,
            default_status: AgentRunStatus.Working,
            doing_en: "Writing comments on PR #482", doing_zh: "正在为 PR #482 撰写评审意见",
            last_run_en: "Idle · 8m ago", last_run_zh: "空闲 · 8 分钟前",
            runs: 64, cost_str: "€22.40", cost_short: "€22",
            daily: [5, 8, 6, 9, 4, 3, 7, 11, 9, 12, 8, 10, 7, 7],
            owner: "Alex Morgan",
            instructions_head_en: "Review every pull request opened against main within ten minutes. Point out missing edge-case tests, SQL lock risks and breaking API changes concisely.",
            instructions_rest_en: "Approve clean fixes without nitpicking formatting.",
            instructions_zh: "十分钟内审查提交至 main 的每个 Pull Request。简洁指出缺失的边界测试、SQL 锁风险及破坏性 API 变更，不纠结格式细节。",
            skill_count: 3, s0: "Code review", s1: "Security audit", s2: "Test coverage",
            app_count: 2, a0: "GitHub", a1: "Slack", a2: "",
            recent_count: 3,
            r0: AgentRecentTask { title_en: "Review PR #482 – Retry failed billing webhooks", title_zh: "审查 PR #482 – 计费 Webhook 重试", state: AgentTaskState.Running, at_en: "now", at_zh: "刚刚" },
            r1: AgentRecentTask { title_en: "Audit auth token rotation PR #480", title_zh: "审计鉴权令牌轮换 PR #480", state: AgentTaskState.Done, at_en: "1 hour ago", at_zh: "1 小时前" },
            r2: AgentRecentTask { title_en: "Verify API v2 schema diff", title_zh: "核验 API v2 结构差异", state: AgentTaskState.Done, at_en: "yesterday", at_zh: "昨天" },
        },
        AgentItem {
            id: "writer", name: "Writer",
            role_en: "Drafts posts, emails and notes", role_zh: "起草公告、邮件与文档",
            color: AgentColor.Pink, model: "Sonnet 5.5", model_brand: kui::BrandMark.Claude,
            default_status: AgentRunStatus.Working,
            doing_en: "Drafting the release highlights", doing_zh: "正在起草版本亮点说明",
            last_run_en: "Idle · 15m ago", last_run_zh: "空闲 · 15 分钟前",
            runs: 27, cost_str: "€12.10", cost_short: "€12",
            daily: [2, 3, 4, 2, 1, 3, 2, 4, 5, 3, 6, 4, 2, 3],
            owner: "Priya Shah",
            instructions_head_en: "Write in Fieldwork's plain, direct voice – short sentences, concrete numbers, no hype.",
            instructions_rest_en: "Save customer email drafts in Gmail without sending until a person approves.",
            instructions_zh: "采用 Fieldwork 简洁直接的表达风格——短句、具体数据、避免夸大。客户邮件草稿保存至 Gmail，未经人工审批不得发送。",
            skill_count: 3, s0: "Release notes", s1: "Customer emails", s2: "Weekly briefs",
            app_count: 3, a0: "Google Drive", a1: "Slack", a2: "Gmail",
            recent_count: 3,
            r0: AgentRecentTask { title_en: "Drafting week 46 release highlights", title_zh: "起草第 46 周发布亮点", state: AgentTaskState.Running, at_en: "now", at_zh: "刚刚" },
            r1: AgentRecentTask { title_en: "Weekly update to Priya Shah", title_zh: "致 Priya Shah 的周报", state: AgentTaskState.Done, at_en: "2 hours ago", at_zh: "2 小时前" },
            r2: AgentRecentTask { title_en: "Onboarding email sequence copy", title_zh: "新客引导邮件文案", state: AgentTaskState.Done, at_en: "yesterday", at_zh: "昨天" },
        },
        AgentItem {
            id: "ops", name: "Ops",
            role_en: "Keeps data and tools tidy", role_zh: "维护数据与工具整洁",
            color: AgentColor.Green, model: "GPT-6 mini", model_brand: kui::BrandMark.OpenAi,
            default_status: AgentRunStatus.Idle,
            doing_en: "", doing_zh: "",
            last_run_en: "Idle · last run 38m ago", last_run_zh: "空闲 · 上次运行 38 分钟前",
            runs: 112, cost_str: "€9.40", cost_short: "€9",
            daily: [12, 15, 14, 16, 11, 13, 15, 18, 16, 14, 19, 15, 16, 14],
            owner: "Alex Morgan",
            instructions_head_en: "Reconcile Stripe payouts with HubSpot deals every morning, refund duplicate webhook captures under €50.",
            instructions_rest_en: "Prune merged staging branches older than 14 days.",
            instructions_zh: "每天上午核对 Stripe 结算与 HubSpot 商机，自动退还 €50 以下重复扣款，并清理合并超过 14 天的预发分支。",
            skill_count: 3, s0: "Webhook triage", s1: "CRM sync", s2: "Billing reconciliation",
            app_count: 3, a0: "HubSpot", a1: "Stripe", a2: "GitHub",
            recent_count: 3,
            r0: AgentRecentTask { title_en: "Refund duplicate €38 charge", title_zh: "退还 €38 重复扣款", state: AgentTaskState.Done, at_en: "38m ago", at_zh: "38 分钟前" },
            r1: AgentRecentTask { title_en: "Sync 14 HubSpot renewals", title_zh: "同步 14 笔 HubSpot 续约", state: AgentTaskState.Done, at_en: "4 hours ago", at_zh: "4 小时前" },
            r2: AgentRecentTask { title_en: "Prune 6 merged staging branches", title_zh: "清理 6 个已合并预发分支", state: AgentTaskState.Done, at_en: "yesterday", at_zh: "昨天" },
        },
        AgentItem {
            id: "researcher", name: "Researcher",
            role_en: "Reads widely, writes cited briefs", role_zh: "广泛阅读并撰写附引用简报",
            color: AgentColor.Amber, model: "Gemini 3.8 Pro", model_brand: kui::BrandMark.Gemini,
            default_status: AgentRunStatus.Idle,
            doing_en: "", doing_zh: "",
            last_run_en: "Idle · last run 3 hours ago", last_run_zh: "空闲 · 上次运行 3 小时前",
            runs: 9, cost_str: "€31.80", cost_short: "€32",
            daily: [1, 2, 0, 1, 2, 1, 0, 2, 1, 2, 0, 1, 2, 1],
            owner: "Priya Shah",
            instructions_head_en: "Synthesize primary papers, benchmarks and changelogs into cited two-page briefs in Google Drive.",
            instructions_rest_en: "Always link original sources and quote exact numbers.",
            instructions_zh: "将一手论文、基准测试与更新日志综合为带引用的两页简报并存入 Google Drive，始终标注原文链接与精确数字。",
            skill_count: 3, s0: "Literature review", s1: "Market briefs", s2: "Citation check",
            app_count: 2, a0: "Web", a1: "Google Drive", a2: "",
            recent_count: 3,
            r0: AgentRecentTask { title_en: "EU AI Act compliance brief", title_zh: "欧盟 AI 法案合规简报", state: AgentTaskState.Done, at_en: "3 hours ago", at_zh: "3 小时前" },
            r1: AgentRecentTask { title_en: "Vector index latency comparison", title_zh: "向量索引延迟对比", state: AgentTaskState.Done, at_en: "2 days ago", at_zh: "2 天前" },
            r2: AgentRecentTask { title_en: "Q4 pricing teardown", title_zh: "Q4 定价拆解报告", state: AgentTaskState.Done, at_en: "4 days ago", at_zh: "4 天前" },
        },
        AgentItem {
            id: "support", name: "Support",
            role_en: "Answers customer questions", role_zh: "解答客户咨询",
            color: AgentColor.Teal, model: "Grok 5", model_brand: kui::BrandMark.XAi,
            default_status: AgentRunStatus.Paused,
            doing_en: "", doing_zh: "",
            last_run_en: "Paused · yesterday", last_run_zh: "已暂停 · 昨天",
            runs: 0, cost_str: "€0.00", cost_short: "€0",
            daily: [4, 6, 5, 3, 4, 2, 0, 0, 0, 0, 0, 0, 0, 0],
            owner: "Tom Becker",
            instructions_head_en: "Answer incoming support threads using verified product docs and recent changelog entries.",
            instructions_rest_en: "Escalate billing disputes or account deletions to Tom Becker in Slack immediately.",
            instructions_zh: "基于核验过的产品文档与最新更新日志回复客户工单；如遇计费争议或删号请求，立即在 Slack 升级给 Tom Becker。",
            skill_count: 2, s0: "Ticket triage", s1: "Docs lookup", s2: "",
            app_count: 2, a0: "Gmail", a1: "Slack", a2: "",
            recent_count: 2,
            r0: AgentRecentTask { title_en: "SSO SAML metadata question", title_zh: "SSO SAML 元数据咨询", state: AgentTaskState.Done, at_en: "2 days ago", at_zh: "2 天前" },
            r1: AgentRecentTask { title_en: "Webhook signature mismatch #109", title_zh: "Webhook 签名不匹配 #109", state: AgentTaskState.Failed, at_en: "3 days ago", at_zh: "3 天前" },
            r2: AgentRecentTask { title_en: "", title_zh: "", state: AgentTaskState.Done, at_en: "", at_zh: "" },
        },
        AgentItem {
            id: "analyst", name: "Analyst",
            role_en: "Summarizes customer calls and files follow-ups", role_zh: "总结客户通话并整理后续跟进事项",
            color: color_by_idx(draft_color), model: custom_model, model_brand: custom_brand,
            default_status: AgentRunStatus.Idle,
            doing_en: "", doing_zh: "",
            last_run_en: "Idle · created just now", last_run_zh: "空闲 · 刚刚创建",
            runs: 0, cost_str: "€0.00", cost_short: "€0",
            daily: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
            owner: "Alex Morgan",
            instructions_head_en: "You are Analyst in the Fieldwork workspace. Ask before taking irreversible external actions and keep updates concise.",
            instructions_rest_en: "",
            instructions_zh: "你是 Fieldwork 工作区的 Analyst 智能体。执行不可逆的外部操作前请先征求确认，保持汇报简明扼要。",
            skill_count: 2, s0: "Task triage", s1: "Workspace search", s2: "",
            app_count: 2, a0: "Slack", a1: "Google Drive", a2: "",
            recent_count: 0,
            r0: AgentRecentTask { title_en: "", title_zh: "", state: AgentTaskState.Done, at_en: "", at_zh: "" },
            r1: AgentRecentTask { title_en: "", title_zh: "", state: AgentTaskState.Done, at_en: "", at_zh: "" },
            r2: AgentRecentTask { title_en: "", title_zh: "", state: AgentTaskState.Done, at_en: "", at_zh: "" },
        },
    ]
}

fn effective_status(ag: AgentItem, idx: i64, paused_mask: i64) -> AgentRunStatus {
    let paused = (paused_mask & ((1 as i64) << (idx as u32))) != 0;
    if paused { return AgentRunStatus.Paused; }
    if ag.doing_en.len > 0 { return AgentRunStatus.Working; }
    AgentRunStatus.Idle
}

fn render_14day_chart(ui: kui_ui::Ui&, daily: i64[14], tone: kgpui::Hsla, is_paused: bool, p: kui::ProPalette) -> kui_ui::El {
    var mx: i64 = 0;
    for i in 0..14 { if daily[i] > mx { mx = daily[i]; } }
    var y_max: i64 = ((mx + 4) / 5) * 5;
    if y_max < 10 { y_max = 10; }
    let y_mid = y_max / 2;

    var bars = kui_ui::div(ui)
        .flex_1().h(68.0).px_pad(3.0).border_b_1().border_color(p.line)
        .flex_row().items_end().justify_between().gap(2.0);
    for bi in 0..14 {
        let v = daily[bi];
        let bh: f32 = if v <= 0 { 2.0 } else { max(3.0, min(64.0, (v as f32) / y_max * 64.0)) };
        let col = if is_paused || v == 0 {
            p.ink.opacity(0.11)
        } else if bi >= 7 {
            tone.opacity(0.78)
        } else {
            tone.opacity(0.26)
        };
        bars = bars.child(kui_ui::div(ui).flex_1().h(bh).rounded(2.0).bg(col));
    }

    kui_ui::div(ui).w_full().flex_col().gap(5.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0)
                .child(
                    kui_ui::div(ui).w(18.0).h(68.0).flex_none().flex_col().justify_between().items_end()
                        .child(kui_ui::text_el(ui, str(y_max)).text_size(10.0).text_color(p.faint))
                        .child(kui_ui::text_el(ui, str(y_mid)).text_size(10.0).text_color(p.faint))
                        .child(kui_ui::text_el(ui, "0").text_size(10.0).text_color(p.faint))
                )
                .child(bars)
        )
        .child(
            kui_ui::div(ui).w_full().pl(26.0).flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, kui::tr(ui, "2 weeks ago", "两周前")).text_size(10.5).text_color(p.faint))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Today", "今天")).text_size(10.5).text_color(p.faint))
        )
}

fn render_agents_nav(ui: kui_ui::Ui&) -> kui::ShellNavItem[11] {
    [
        kui::ShellNavItem { id: "thread", label: kui::tr(ui, "Thread", "会话"), icon: kui::ProIcon.Thread, badge: "" },
        kui::ShellNavItem { id: "inbox", label: kui::tr(ui, "Inbox", "收件箱"), icon: kui::ProIcon.Inbox, badge: "2" },
        kui::ShellNavItem { id: "agents", label: kui::tr(ui, "Agents", "智能体"), icon: kui::ProIcon.Users, badge: "" },
        kui::ShellNavItem { id: "tasks", label: kui::tr(ui, "Tasks", "任务"), icon: kui::ProIcon.Tasks, badge: "" },
        kui::ShellNavItem { id: "memory", label: kui::tr(ui, "Memory", "记忆"), icon: kui::ProIcon.Memory, badge: "" },
        kui::ShellNavItem { id: "skills", label: kui::tr(ui, "Skills", "技能"), icon: kui::ProIcon.Sparkles, badge: "" },
        kui::ShellNavItem { id: "schedules", label: kui::tr(ui, "Schedules", "定时计划"), icon: kui::ProIcon.Calendar, badge: "" },
        kui::ShellNavItem { id: "activity", label: kui::tr(ui, "Activity", "活动记录"), icon: kui::ProIcon.Activity, badge: "" },
        kui::ShellNavItem { id: "usage", label: kui::tr(ui, "Usage", "用量统计"), icon: kui::ProIcon.UsageChart, badge: "" },
        kui::ShellNavItem { id: "permissions", label: kui::tr(ui, "Permissions", "权限策略"), icon: kui::ProIcon.Shield, badge: "" },
        kui::ShellNavItem { id: "settings", label: kui::tr(ui, "Settings", "设置"), icon: kui::ProIcon.Settings, badge: "" },
    ]
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let en = !ui.chinese;
    let narrow = ui.viewport_w < 940.0;
    let base = kui_ui::eid_hash(st.id_str);
    let agents = default_agents(st.draft_model, st.draft_color);
    let total_n: i64 = if st.created_custom { 7 } else { 6 };

    // Handle clicks
    for fi in 0..4 {
        if ui.was_clicked(kui_ui::eid_index(base, 10 + fi)) { st.filter = fi; }
    }
    if ui.was_clicked(kui_ui::eid_child(base, "view-grid")) { st.view_list = false; }
    if ui.was_clicked(kui_ui::eid_child(base, "view-list")) { st.view_list = true; }
    if ui.was_clicked(kui_ui::eid_child(base, "new-agent")) { st.modal_open = true; }
    if ui.was_clicked(kui_ui::eid_child(base, "modal-cancel")) || ui.was_clicked(kui_ui::eid_child(base, "modal-close")) {
        st.modal_open = false;
    }
    if ui.was_clicked(kui_ui::eid_child(base, "modal-submit")) {
        st.created_custom = true;
        st.selected_idx = 6;
        st.panel_open = true;
        st.modal_open = false;
        st.filter = 0;
    }
    for mi in 0..4 {
        if ui.was_clicked(kui_ui::eid_index(base, 40 + mi)) { st.draft_model = mi; }
    }
    for ci in 0..6 {
        if ui.was_clicked(kui_ui::eid_index(base, 50 + ci)) { st.draft_color = ci; }
    }
    if ui.was_clicked(kui_ui::eid_child(base, "close-insp")) { st.panel_open = false; }
    if ui.was_clicked(kui_ui::eid_child(base, "open-insp")) { st.panel_open = true; }
    if ui.was_clicked(kui_ui::eid_child(base, "panel-inst-more")) { st.inst_expanded = !st.inst_expanded; }
    if ui.was_clicked(kui_ui::eid_child(base, "panel-msg")) { st.msg_ping += 1; }
    if ui.was_clicked(kui_ui::eid_child(base, "panel-pause")) {
        let sidx = max(0, min(total_n - 1, st.selected_idx));
        st.paused_mask = st.paused_mask ^ ((1 as i64) << (sidx as u32));
    }
    for i in 0..total_n {
        if ui.was_clicked(kui_ui::eid_index(base, 100 + i)) {
            st.selected_idx = i;
            st.panel_open = true;
            st.inst_expanded = false;
        }
    }

    // Status counts
    var n_work: i64 = 0;
    var n_idle: i64 = 0;
    var n_paused: i64 = 0;
    for i in 0..total_n {
        let es = effective_status(agents[i], i, st.paused_mask);
        if es == AgentRunStatus.Working { n_work += 1; }
        else if es == AgentRunStatus.Idle { n_idle += 1; }
        else { n_paused += 1; }
    }

    // Toolbar (matches upstream AgentsScreen::render_toolbar)
    let scope_lbls: const u8[:][4] = [
        kui::tr(ui, "All agents", "全部智能体"),
        kui::tr(ui, "Working", "运行中"),
        kui::tr(ui, "Idle", "空闲"),
        kui::tr(ui, "Paused", "已暂停"),
    ];
    let scope_cnts: i64[4] = [total_n, n_work, n_idle, n_paused];

    var scopes = kui_ui::div(ui).flex_row().items_center().gap(3.0).min_w_0().overflow_hidden();
    for fi in 0..4 {
        let sel = st.filter == fi;
        var tab = kui_ui::div(ui)
            .id_u64(kui_ui::eid_index(base, 10 + fi)).role(kgpui::Role.Tab).tab_index(0).selected(sel)
            .h(28.0).px_pad(if narrow { 7.0 } else { 9.0 }).rounded(7.0).flex_none()
            .bg(if sel { p.chip } else { kgpui::transparent_black() })
            .hover_bg(if sel { p.chip } else { p.hover }).cursor_pointer()
            .flex_row().items_center().gap(5.0)
            .child(kui_ui::text_el(ui, scope_lbls[fi]).text_size(12.5).font_medium().text_color(if sel { p.ink } else { p.muted }).whitespace_nowrap())
            .child(kui_ui::text_el(ui, str(scope_cnts[fi])).text_size(11.5).text_color(p.faint).whitespace_nowrap());
        scopes = scopes.child(tab);
    }

    let view_toggle = kui_ui::div(ui).flex_none().flex_row().items_center().gap(2.0)
        .child(
            kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "view-grid")).role(kgpui::Role.RadioButton).tab_index(0)
                .size(28.0).rounded(7.0).cursor_pointer()
                .bg(if !st.view_list { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover)
                .flex_row().items_center().justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.Grid, 14.0, if !st.view_list { p.ink } else { p.muted }))
        )
        .child(
            kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "view-list")).role(kgpui::Role.RadioButton).tab_index(0)
                .size(28.0).rounded(7.0).cursor_pointer()
                .bg(if st.view_list { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover)
                .flex_row().items_center().justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.List, 14.0, if st.view_list { p.ink } else { p.muted }))
        );

    var new_btn = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(base, "new-agent")).role(kgpui::Role.Button).tab_index(0)
        .h(28.0).px_pad(if narrow { 8.0 } else { 10.0 }).rounded(7.0).bg(p.primary).cursor_pointer().flex_none()
        .flex_row().items_center().gap(5.0)
        .child(kui::pro_icon(ui, kui::ProIcon.Plus, 13.0, p.on_primary));
    if !narrow {
        new_btn = new_btn.child(kui_ui::text_el(ui, kui::tr(ui, "New agent", "新建智能体")).text_size(12.5).font_medium().text_color(p.on_primary).whitespace_nowrap());
    }

    var toolbar_right = kui_ui::div(ui).flex_none().flex_row().items_center().gap(5.0)
        .child(view_toggle)
        .child(new_btn);
    if !st.panel_open {
        toolbar_right = toolbar_right.child(
            kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "open-insp")).role(kgpui::Role.Button).tab_index(0)
                .size(28.0).rounded(7.0).bg(p.chip).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.SidebarRight, 14.0, p.muted))
        );
    }

    let toolbar = kui_ui::div(ui)
        .w_full().h(46.0).flex_none().px_pad(14.0).border_b_1().border_color(p.line)
        .flex_row().items_center().justify_between().gap(8.0)
        .child(scopes)
        .child(toolbar_right);

    // Filter visible indices
    var vis_idx: i64[7] = [0, 0, 0, 0, 0, 0, 0];
    var vis_len: i64 = 0;
    for i in 0..total_n {
        let es = effective_status(agents[i], i, st.paused_mask);
        let ok = if st.filter == 1 { es == AgentRunStatus.Working }
            else if st.filter == 2 { es == AgentRunStatus.Idle }
            else if st.filter == 3 { es == AgentRunStatus.Paused }
            else { true };
        if ok {
            vis_idx[vis_len] = i;
            vis_len += 1;
        }
    }

    // Roster body (2-col Grid on wide, 1-col on narrow, or compact List rows)
    let two_cols = !st.view_list && !narrow;
    var roster = kui_ui::div(ui).flex_1().min_w_0().h_full().p(14.0).flex_col().gap(8.0).overflow_y_scroll();

    if vis_len == 0 {
        roster = roster.child(kui::pro_empty_state(
            ui,
            kui::ProIcon.Users,
            kui::tr(ui, "No matching agents", "没有匹配的智能体"),
            kui::tr(ui, "Switch back to All agents to see the full team.", "请切换回全部智能体查看完整列表。"),
        ));
    } else if st.view_list {
        for vi in 0..vis_len {
            let i = vis_idx[vi];
            let ag = agents[i];
            let es = effective_status(ag, i, st.paused_mask);
            let is_sel = st.selected_idx == i;
            let is_paused = es == AgentRunStatus.Paused;
            let tone = if is_paused { p.faint } else { resolve_agent_color(ag.color, p) };

            var apps_mini = kui_ui::div(ui).flex_none().flex_row().items_center();
            if ag.app_count >= 1 { apps_mini = apps_mini.child(render_mini_app_tile(ui, ag.a0, 17.0, false)); }
            if ag.app_count >= 2 { apps_mini = apps_mini.child(render_mini_app_tile(ui, ag.a1, 17.0, true)); }
            if ag.app_count >= 3 { apps_mini = apps_mini.child(render_mini_app_tile(ui, ag.a2, 17.0, true)); }

            var row = kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(base, 100 + i)).role(kgpui::Role.Button).tab_index(0).selected(is_sel)
                .w_full().h(42.0).px_pad(10.0).rounded(9.0).cursor_pointer()
                .bg(if is_sel { p.chip } else { kgpui::transparent_black() })
                .hover_bg(if is_sel { p.chip } else { p.hover })
                .flex_row().items_center().gap(10.0)
                .child(render_pixel_mark(ui, ag.name, tone, 22.0))
                .child(kui_ui::text_el(ui, ag.name).text_size(12.5).font_medium().text_color(if is_paused { p.faint } else { p.ink }).w(78.0).flex_none().truncate())
                .child(kui_ui::text_el(ui, if en { ag.role_en } else { ag.role_zh }).text_size(12.0).text_color(p.muted).flex_1().min_w_0().truncate())
                .child(apps_mini)
                .child(render_status_tag(ui, es))
                .child(kui_ui::text_el(ui, str(ag.runs)).text_size(11.5).font_mono().text_color(p.faint).w(30.0).text_right().flex_none())
                .child(kui_ui::text_el(ui, ag.cost_short).text_size(11.5).font_mono().text_color(p.faint).w(34.0).text_right().flex_none());
            roster = roster.child(row);
        }
    } else {
        var vi: i64 = 0;
        while vi < vis_len {
            let step: i64 = if two_cols { 2 } else { 1 };
            var line_row = kui_ui::div(ui).w_full().flex_row().gap(10.0);
            for slot in 0..step {
                if vi + slot >= vis_len {
                    line_row = line_row.child(kui_ui::div(ui).flex_1().min_w_0());
                    continue;
                }
                let i = vis_idx[vi + slot];
                let ag = agents[i];
                let es = effective_status(ag, i, st.paused_mask);
                let is_sel = st.selected_idx == i;
                let is_paused = es == AgentRunStatus.Paused;
                let tone = if is_paused { p.faint } else { resolve_agent_color(ag.color, p) };

                var app_tiles = kui_ui::div(ui).flex_none().flex_row().items_center();
                if ag.app_count >= 1 { app_tiles = app_tiles.child(render_mini_app_tile(ui, ag.a0, 18.0, false)); }
                if ag.app_count >= 2 { app_tiles = app_tiles.child(render_mini_app_tile(ui, ag.a1, 18.0, true)); }
                if ag.app_count >= 3 { app_tiles = app_tiles.child(render_mini_app_tile(ui, ag.a2, 18.0, true)); }
                let app_lbl: u8[>..] = if en { str("Access to ", ag.app_count, " apps") } else { str("可访问 ", ag.app_count, " 个应用") };

                let card = kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(base, 100 + i)).role(kgpui::Role.Button).tab_index(0).selected(is_sel)
                    .flex_1().min_w_0().p(12.0).rounded(11.0).bg(p.card)
                    .border_1().border_color(if is_sel { p.line_strong } else { p.line })
                    .hover_bg(p.subtle).cursor_pointer().flex_col().gap(10.0)
                    .child(
                        kui_ui::div(ui).w_full().min_w_0().flex_row().items_center().gap(9.0)
                            .child(render_pixel_mark(ui, ag.name, tone, 24.0))
                            .child(
                                kui_ui::div(ui).flex_1().min_w_0().flex_col()
                                    .child(kui_ui::text_el(ui, ag.name).text_size(13.0).font_medium().text_color(if is_paused { p.faint } else { p.ink }).truncate())
                                    .child(kui_ui::text_el(ui, if en { ag.role_en } else { ag.role_zh }).text_size(11.5).text_color(if is_paused { p.faint } else { p.muted }).truncate())
                            )
                            .child(render_status_tag(ui, es))
                    )
                    .child(
                        kui_ui::div(ui).w_full().min_w_0().flex_row().items_center().gap(7.0)
                            .child(app_tiles)
                            .child(kui_ui::text_el(ui, app_lbl).text_size(11.5).text_color(p.muted).truncate())
                    )
                    .child(
                        kui_ui::div(ui).w_full().min_w_0().flex_row().items_center().justify_between().gap(6.0)
                            .child(
                                kui_ui::div(ui).h(20.0).px_pad(6.0).rounded(5.0).bg(p.chip)
                                    .flex_row().items_center().gap(4.0).min_w_0()
                                    .child(kui::brand_mark_el(ui, ag.model_brand, 11.5, p.ink))
                                    .child(kui_ui::text_el(ui, ag.model).text_size(11.0).text_color(p.muted).truncate())
                            )
                            .child(
                                kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0)
                                    .child(kui_ui::text_el(ui, str(ag.runs, " ", kui::tr(ui, "runs", "次"))).text_size(11.5).text_color(p.faint).whitespace_nowrap())
                                    .child(kui_ui::div(ui).w(1.0).h(10.0).bg(p.line_strong))
                                    .child(kui_ui::text_el(ui, ag.cost_short).text_size(11.5).font_mono().text_color(p.faint).whitespace_nowrap())
                            )
                    );
                line_row = line_row.child(card);
            }
            roster = roster.child(line_row);
            vi += step;
        }
    }

    // Right-hand Agent Detail Inspector (matches upstream AgentsScreen::render_inspector)
    let sidx = max(0, min(total_n - 1, st.selected_idx));
    let sel = agents[sidx];
    let sel_status = effective_status(sel, sidx, st.paused_mask);
    let sel_paused = sel_status == AgentRunStatus.Paused;
    let sel_working = sel_status == AgentRunStatus.Working;
    let sel_tone = resolve_agent_color(sel.color, p);
    let sel_mark_c = if sel_paused { p.faint } else { sel_tone };
    let insp_w: f32 = if narrow { 248.0 } else { 300.0 };

    let status_dot = if sel_working {
        kui_ui::div(ui).size(12.0).flex_none().rounded_full().bg(p.green.opacity(0.20))
            .flex_row().items_center().justify_center()
            .child(kui_ui::div(ui).size(6.5).rounded_full().bg(p.green))
    } else if sel_paused {
        kui_ui::div(ui).size(8.0).flex_none().rounded_full().border_1().border_color(p.faint)
    } else {
        kui_ui::div(ui).size(7.0).flex_none().rounded_full().bg(p.faint)
    };
    let status_line = if sel_working {
        if en { sel.doing_en } else { sel.doing_zh }
    } else if sel_paused {
        kui::tr(ui, "Paused · just now", "已暂停 · 刚刚")
    } else {
        if en { sel.last_run_en } else { sel.last_run_zh }
    };

    let well_bg = if p.dark { kui_ui::rgb(0x222226) } else { kui_ui::rgb(0xf6f6f7) };
    let inst_txt: u8[>..] = if !en {
        str(sel.instructions_zh)
    } else if st.inst_expanded && sel.instructions_rest_en.len > 0 {
        str(sel.instructions_head_en, " ", sel.instructions_rest_en)
    } else {
        str(sel.instructions_head_en)
    };

    var inst_well = kui_ui::div(ui).w_full().p(11.0).rounded(9.0).bg(well_bg).flex_col().gap(5.0)
        .child(kui_ui::text_el(ui, inst_txt).text_size(12.0).text_color(p.text));
    if en && sel.instructions_rest_en.len > 0 {
        inst_well = inst_well.child(
            kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "panel-inst-more")).role(kgpui::Role.Button).tab_index(0)
                .h(20.0).px_pad(5.0).rounded(5.0).hover_bg(p.chip).cursor_pointer().flex_row().items_center()
                .child(kui_ui::text_el(ui, if st.inst_expanded { kui::tr(ui, "Show less", "收起") } else { kui::tr(ui, "Show all", "展开全部") }).text_size(11.5).text_color(p.muted))
        );
    }

    var skill_tags = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(5.0);
    if sel.skill_count >= 1 {
        skill_tags = skill_tags.child(
            kui_ui::div(ui).h(24.0).px_pad(7.0).rounded(7.0).border_1().border_color(p.line).flex_row().items_center().gap(5.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 11.0, p.muted))
                .child(kui_ui::text_el(ui, sel.s0).text_size(11.5).text_color(p.text).whitespace_nowrap())
        );
    }
    if sel.skill_count >= 2 {
        skill_tags = skill_tags.child(
            kui_ui::div(ui).h(24.0).px_pad(7.0).rounded(7.0).border_1().border_color(p.line).flex_row().items_center().gap(5.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 11.0, p.muted))
                .child(kui_ui::text_el(ui, sel.s1).text_size(11.5).text_color(p.text).whitespace_nowrap())
        );
    }
    if sel.skill_count >= 3 {
        skill_tags = skill_tags.child(
            kui_ui::div(ui).h(24.0).px_pad(7.0).rounded(7.0).border_1().border_color(p.line).flex_row().items_center().gap(5.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 11.0, p.muted))
                .child(kui_ui::text_el(ui, sel.s2).text_size(11.5).text_color(p.text).whitespace_nowrap())
        );
    }

    var app_tags = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(5.0);
    if sel.app_count >= 1 {
        app_tags = app_tags.child(
            kui_ui::div(ui).h(24.0).pl(4.0).pr(8.0).rounded(7.0).border_1().border_color(p.line).flex_row().items_center().gap(5.0)
                .child(render_mini_app_tile(ui, sel.a0, 15.0, false))
                .child(kui_ui::text_el(ui, sel.a0).text_size(11.5).text_color(p.text).whitespace_nowrap())
        );
    }
    if sel.app_count >= 2 {
        app_tags = app_tags.child(
            kui_ui::div(ui).h(24.0).pl(4.0).pr(8.0).rounded(7.0).border_1().border_color(p.line).flex_row().items_center().gap(5.0)
                .child(render_mini_app_tile(ui, sel.a1, 15.0, false))
                .child(kui_ui::text_el(ui, sel.a1).text_size(11.5).text_color(p.text).whitespace_nowrap())
        );
    }
    if sel.app_count >= 3 {
        app_tags = app_tags.child(
            kui_ui::div(ui).h(24.0).pl(4.0).pr(8.0).rounded(7.0).border_1().border_color(p.line).flex_row().items_center().gap(5.0)
                .child(render_mini_app_tile(ui, sel.a2, 15.0, false))
                .child(kui_ui::text_el(ui, sel.a2).text_size(11.5).text_color(p.text).whitespace_nowrap())
        );
    }

    var recent_list = kui_ui::div(ui).w_full().flex_col().gap(6.0);
    let recents: AgentRecentTask[3] = [sel.r0, sel.r1, sel.r2];
    for ri in 0..sel.recent_count {
        let rt = recents[ri];
        let rdot = match rt.state {
            Running => kui_ui::div(ui).size(7.5).flex_none().rounded_full().border_2().border_color(p.blue),
            Done => kui_ui::div(ui).size(7.5).flex_none().rounded_full().bg(p.green),
            Failed => kui_ui::div(ui).size(7.5).flex_none().rounded_full().bg(p.red),
        };
        recent_list = recent_list.child(
            kui_ui::div(ui).w_full().min_w_0().flex_row().items_center().gap(8.0)
                .child(rdot)
                .child(kui_ui::text_el(ui, if en { rt.title_en } else { rt.title_zh }).text_size(12.0).text_color(p.text).flex_1().min_w_0().truncate())
                .child(kui_ui::text_el(ui, if en { rt.at_en } else { rt.at_zh }).text_size(11.0).text_color(p.faint).flex_none().whitespace_nowrap())
        );
    }

    let insp_body = kui_ui::div(ui).flex_1().min_h_0().w_full().p(14.0).flex_col().gap(16.0).overflow_y_scroll()
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0)
                .child(render_pixel_mark(ui, sel.name, sel_mark_c, 26.0))
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_col()
                        .child(kui_ui::text_el(ui, sel.name).text_size(13.0).font_medium().text_color(p.ink).truncate())
                        .child(kui_ui::text_el(ui, if en { sel.role_en } else { sel.role_zh }).text_size(11.5).text_color(p.muted).truncate())
                )
                .child(
                    kui_ui::div(ui).flex_none().flex_row().items_center().gap(5.0)
                        .child(
                            kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "panel-msg")).role(kgpui::Role.Button).tab_index(0)
                                .h(26.0).px_pad(9.0).rounded(7.0).bg(p.primary).cursor_pointer()
                                .flex_row().items_center().gap(4.0)
                                .child(kui::pro_icon(ui, kui::ProIcon.Thread, 12.0, p.on_primary))
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Message", "发消息")).text_size(11.5).font_medium().text_color(p.on_primary).whitespace_nowrap())
                        )
                        .child(
                            kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "panel-pause")).role(kgpui::Role.Button).tab_index(0)
                                .size(26.0).rounded(7.0).bg(p.card).border_1().border_color(p.line_strong).hover_bg(p.hover).cursor_pointer()
                                .flex_row().items_center().justify_center()
                                .child(kui::pro_icon(ui, if sel_paused { kui::ProIcon.Play } else { kui::ProIcon.Pause }, 12.0, p.muted))
                        )
                )
        )
        .child(
            kui_ui::div(ui).w_full().flex_col().gap(5.0)
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0)
                        .child(kui_ui::div(ui).w(68.0).flex_none().child(kui_ui::text_el(ui, kui::tr(ui, "Status", "状态")).text_size(11.5).text_color(p.muted)))
                        .child(
                            kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(5.0)
                                .child(status_dot)
                                .child(kui_ui::text_el(ui, status_line).text_size(12.0).text_color(if sel_working { p.ink } else { p.muted }).truncate())
                        )
                )
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0)
                        .child(kui_ui::div(ui).w(68.0).flex_none().child(kui_ui::text_el(ui, kui::tr(ui, "Model", "模型")).text_size(11.5).text_color(p.muted)))
                        .child(
                            kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(6.0)
                                .child(kui::brand_mark_el(ui, sel.model_brand, 13.0, p.ink))
                                .child(kui_ui::text_el(ui, sel.model).text_size(12.0).text_color(p.ink).truncate())
                        )
                )
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0)
                        .child(kui_ui::div(ui).w(68.0).flex_none().child(kui_ui::text_el(ui, kui::tr(ui, "Reports to", "汇报对象")).text_size(11.5).text_color(p.muted)))
                        .child(
                            kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(6.0)
                                .child(kui::pro_person_avatar(ui, sel.owner, 18.0))
                                .child(kui_ui::text_el(ui, sel.owner).text_size(12.0).text_color(p.ink).truncate())
                        )
                )
        )
        .child(
            kui_ui::div(ui).w_full().flex_col().gap(8.0)
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Runs", "运行次数")).text_size(11.5).font_medium().text_color(p.muted))
                        .child(kui_ui::text_el(ui, str(sel.runs, " ", kui::tr(ui, "this week", "本周"), " · ", sel.cost_str)).text_size(11.5).text_color(p.faint).whitespace_nowrap())
                )
                .child(render_14day_chart(ui, sel.daily, sel_tone, sel_paused, p))
        )
        .child(
            kui_ui::div(ui).w_full().flex_col().gap(6.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Instructions", "运行指令")).text_size(11.5).font_medium().text_color(p.muted))
                .child(inst_well)
        )
        .child(
            kui_ui::div(ui).w_full().flex_col().gap(7.0)
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Skills", "技能")).text_size(11.5).font_medium().text_color(p.muted))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Skills ›", "技能 ›")).text_size(11.0).text_color(p.muted))
                )
                .child(skill_tags)
                .child(
                    kui_ui::div(ui).w_full().pt(4.0).flex_row().items_center().justify_between()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Can use", "可用应用")).text_size(11.5).font_medium().text_color(p.muted))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Permissions ›", "权限策略 ›")).text_size(11.0).text_color(p.muted))
                )
                .child(app_tags)
        )
        .child(
            kui_ui::div(ui).w_full().flex_col().gap(7.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Recent tasks", "最近任务")).text_size(11.5).font_medium().text_color(p.muted))
                .child(recent_list)
        );

    let inspector = kui_ui::div(ui)
        .w(insp_w).flex_none().h_full().border_l_1().border_color(p.line).bg(p.subtle)
        .flex_col().overflow_hidden()
        .child(
            kui_ui::div(ui).w_full().h(46.0).flex_none().px_pad(14.0).border_b_1().border_color(p.line)
                .flex_row().items_center().justify_between()
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Users, 14.0, p.muted))
                        .child(kui_ui::text_el(ui, sel.name).text_size(12.5).font_medium().text_color(p.ink))
                )
                .child(
                    kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "close-insp")).role(kgpui::Role.Button).tab_index(0)
                        .size(24.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                        .flex_row().items_center().justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.Close, 13.0, p.muted))
                )
        )
        .child(insp_body);

    var split = kui_ui::div(ui).relative().flex_1().min_h_0().w_full().flex_row().overflow_hidden()
        .child(
            kui_ui::div(ui).flex_1().min_w_0().h_full().flex_col().overflow_hidden()
                .child(toolbar)
                .child(roster)
        );
    if st.panel_open {
        split = split.child(inspector);
    }

    // New agent creation modal overlay (matches upstream render_new_agent_modal)
    if st.modal_open {
        let model_lbls: const u8[:][4] = ["Claude", "GPT", "Gemini", "Grok"];
        let model_bms: kui::BrandMark[4] = [kui::BrandMark.Claude, kui::BrandMark.OpenAi, kui::BrandMark.Gemini, kui::BrandMark.XAi];
        var model_pills = kui_ui::div(ui).flex_row().flex_wrap().gap(6.0);
        for mi in 0..4 {
            let ck = st.draft_model == mi;
            model_pills = model_pills.child(
                kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 40 + mi)).role(kgpui::Role.RadioButton).tab_index(0)
                    .h(28.0).px_pad(9.0).rounded(7.0).cursor_pointer()
                    .bg(if ck { p.chip } else { kgpui::transparent_black() })
                    .border_1().border_color(if ck { p.line_strong } else { p.line })
                    .flex_row().items_center().gap(5.0)
                    .child(kui::brand_mark_el(ui, model_bms[mi], 13.0, p.ink))
                    .child(kui_ui::text_el(ui, model_lbls[mi]).text_size(12.0).font_medium().text_color(if ck { p.ink } else { p.muted }))
            );
        }

        var swatches = kui_ui::div(ui).flex_row().items_center().gap(8.0);
        for ci in 0..6 {
            let ck = st.draft_color == ci;
            let fill = resolve_agent_color(color_by_idx(ci), p);
            var sw = kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 50 + ci)).role(kgpui::Role.RadioButton).tab_index(0)
                .size(24.0).rounded_full().p(2.0).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(kui_ui::div(ui).size_full().rounded_full().bg(fill));
            if ck { sw = sw.border_2().border_color(fill); }
            swatches = swatches.child(sw);
        }

        let dialog = kui_ui::div(ui)
            .w(410.0).rounded(14.0).bg(p.card).border_1().border_color(p.line_strong).shadow_lg().flex_col().overflow_hidden()
            .child(
                kui_ui::div(ui).px_pad(18.0).pt(16.0).pb(8.0).flex_row().items_center().gap(10.0)
                    .child(render_pixel_mark(ui, "Analyst", resolve_agent_color(color_by_idx(st.draft_color), p), 34.0))
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "New agent", "新建智能体")).text_size(14.0).font_medium().text_color(p.ink))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Name it and pick its model – the mark draws as you type", "输入名称并选择模型——像素徽标随输入实时生成")).text_size(11.5).text_color(p.muted).truncate())
                    )
                    .child(
                        kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "modal-close")).role(kgpui::Role.Button).tab_index(0)
                            .size(26.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                            .flex_row().items_center().justify_center()
                            .child(kui::pro_icon(ui, kui::ProIcon.Close, 13.0, p.muted))
                    )
            )
            .child(
                kui_ui::div(ui).px_pad(18.0).py_pad(12.0).flex_col().gap(12.0)
                    .child(
                        kui_ui::div(ui).flex_col().gap(5.0)
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Name", "名称")).text_size(11.5).font_medium().text_color(p.muted))
                            .child(kui_ui::div(ui).h(32.0).px_pad(10.0).rounded(7.0).bg(well_bg).border_1().border_color(p.line).flex_row().items_center()
                                .child(kui_ui::text_el(ui, "Analyst").text_size(12.5).text_color(p.ink)))
                    )
                    .child(
                        kui_ui::div(ui).flex_col().gap(5.0)
                            .child(kui_ui::text_el(ui, kui::tr(ui, "What it does", "职责描述")).text_size(11.5).font_medium().text_color(p.muted))
                            .child(kui_ui::div(ui).px_pad(10.0).py_pad(8.0).rounded(7.0).bg(well_bg).border_1().border_color(p.line)
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Summarizes customer calls and files follow-ups…", "总结客户通话并整理后续跟进事项…")).text_size(12.0).text_color(p.text)))
                    )
                    .child(
                        kui_ui::div(ui).flex_col().gap(5.0)
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Model", "模型")).text_size(11.5).font_medium().text_color(p.muted))
                            .child(model_pills)
                    )
                    .child(
                        kui_ui::div(ui).flex_col().gap(5.0)
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Color", "颜色")).text_size(11.5).font_medium().text_color(p.muted))
                            .child(swatches)
                    )
            )
            .child(
                kui_ui::div(ui).px_pad(16.0).py_pad(10.0).border_t_1().border_color(p.line).flex_row().items_center().justify_end().gap(8.0)
                    .child(
                        kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "modal-cancel")).role(kgpui::Role.Button).tab_index(0)
                            .h(30.0).px_pad(12.0).rounded(7.0).hover_bg(p.hover).cursor_pointer().flex_row().items_center()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Cancel", "取消")).text_size(12.5).text_color(p.text))
                    )
                    .child(
                        kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "modal-submit")).role(kgpui::Role.Button).tab_index(0)
                            .h(30.0).px_pad(14.0).rounded(7.0).bg(p.primary).cursor_pointer().flex_row().items_center()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Create agent", "创建智能体")).text_size(12.5).font_medium().text_color(p.on_primary))
                    )
            );

        split = split.child(
            kui_ui::div(ui).absolute().inset_0().bg(kgpui::hsla(0.0, 0.0, 0.0, if p.dark { 0.42 } else { 0.16 }))
                .flex_row().items_center().justify_center()
                .child(dialog)
        );
    }

    let navs = render_agents_nav(ui);
    let shell, _ = kui::render_app_shell(ui, str(st.id_str, "-shell"), "Fieldwork", navs, st.active_nav, st.sidebar_open, split, false);
    shell
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:agents");
    let sid2 = kui_ui::eid_hash("demo:agents:ex");
    var st = new("agents");
    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = 32; // Support starts paused (bit 5)
            r.bool_val = false;
        } else {
            let v = r.int_val;
            st.paused_mask = v & 127;
            st.filter = (v >> 7) & 3;
            st.selected_idx = (v >> 9) & 7;
            st.view_list = ((v >> 12) & 1) != 0;
            st.modal_open = ((v >> 13) & 1) != 0;
            st.created_custom = ((v >> 14) & 1) != 0;
            st.sidebar_open = !r.bool_val;
        }
    }
    {
        let r2 .= ui.state_of(sid2);
        if !r2.initialized {
            r2.initialized = true;
            r2.bool_val = false; // panel_open = true
            r2.int_val = 0;
        } else {
            st.panel_open = !r2.bool_val;
            st.inst_expanded = (r2.int_val & 1) != 0;
            st.draft_model = (r2.int_val >> 1) & 3;
            st.draft_color = (r2.int_val >> 3) & 7;
        }
    }
    let el = st.render(ui);
    {
        let rw .= ui.state_of(sid);
        rw.int_val = (st.paused_mask & 127)
            | ((st.filter & 3) << 7)
            | ((st.selected_idx & 7) << 9)
            | ((if st.view_list { 1 } else { 0 }) << 12)
            | ((if st.modal_open { 1 } else { 0 }) << 13)
            | ((if st.created_custom { 1 } else { 0 }) << 14);
        rw.bool_val = !st.sidebar_open;
    }
    {
        let rw2 .= ui.state_of(sid2);
        rw2.bool_val = !st.panel_open;
        rw2.int_val = (if st.inst_expanded { 1 } else { 0 })
            | ((st.draft_model & 3) << 1)
            | ((st.draft_color & 7) << 3);
    }
    el
}
