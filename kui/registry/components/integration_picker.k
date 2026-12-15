// IntegrationPicker — Two-pane command-menu integrations picker with Workspace & Personal OAuth tiles.
// 1:1 source-level, layout, motion, and interaction pure-K port of upstream KUI:
//   - registry/src/components/integration_picker.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_integration_picker;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import primitives.brand_mark;
import primitives.kense_mark;
import primitives.editor;
import components.pro_chrome;

const MAX_SERVICES: i64 = 20;
const MAX_CAPABILITIES: i64 = 6;
const MAX_EVENTS: i64 = 16;

let ICON_BACK: const u8[:] = "<path d=\"M10 3.5 5.5 8l4.5 4.5\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.35\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";
let ICON_SYNC: const u8[:] = "<path d=\"M2.5 6h10.5M10.5 3.5 13 6l-2.5 2.5M13.5 10H3M5.5 7.5 3 10l2.5 2.5\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.35\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";
let ICON_CHEVRON_R: const u8[:] = "<path d=\"M6.5 4 10.5 8l-4 4\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.35\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";
let ICON_RETURN_16: const u8[:] = "<path d=\"M12.5 3.5v4a2 2 0 0 1-2 2H4m0 0 2.8-2.8M4 9.5l2.8 2.8\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.4\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:integration_picker:slot0",  "demo:integration_picker:slot1",
    "demo:integration_picker:slot2",  "demo:integration_picker:slot3",
    "demo:integration_picker:slot4",  "demo:integration_picker:slot5",
    "demo:integration_picker:slot6",  "demo:integration_picker:slot7",
    "demo:integration_picker:slot8",  "demo:integration_picker:slot9",
    "demo:integration_picker:slot10", "demo:integration_picker:slot11",
    "demo:integration_picker:slot12", "demo:integration_picker:slot13",
    "demo:integration_picker:slot14", "demo:integration_picker:slot15",
];

// --- UTF-8 Buffer, String & Key Helpers ---

fn utf8_clip(src: const u8[:], cap: i64) -> i64 {
    var n = min(src.len, cap);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 {
        n -= 1;
    }
    n
}

fn buf40(src: const u8[:]) -> u8[..40] {
    var out: u8[..40] = [];
    let n = utf8_clip(src, 40);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf48(src: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    let n = utf8_clip(src, 48);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf64(src: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    let n = utf8_clip(src, 64);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf80(src: const u8[:]) -> u8[..80] {
    var out: u8[..80] = [];
    let n = utf8_clip(src, 80);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf96(src: const u8[:]) -> u8[..96] {
    var out: u8[..96] = [];
    let n = utf8_clip(src, 96);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf128(src: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    let n = utf8_clip(src, 128);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf192(src: const u8[:]) -> u8[..192] {
    var out: u8[..192] = [];
    let n = utf8_clip(src, 192);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn ascii_lower(b: u8) -> u8 {
    if b >= 'A' && b <= 'Z' { b + 32 } else { b }
}

fn trim_ws(s: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    var hi: i64 = s.len;
    while lo < hi && (s[lo] == ' ' || s[lo] == '\t' || s[lo] == '\n' || s[lo] == '\r') {
        lo += 1;
    }
    while hi > lo && (s[hi - 1] == ' ' || s[hi - 1] == '\t' || s[hi - 1] == '\n' || s[hi - 1] == '\r') {
        hi -= 1;
    }
    s[lo..hi]
}

fn contains_ci_str(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if needle.len > hay.len { return false; }
    let lim = hay.len - needle.len + 1;
    var i: i64 = 0;
    while i < lim {
        var ok = true;
        var j: i64 = 0;
        while j < needle.len {
            if ascii_lower(hay[i + j]) != ascii_lower(needle[j]) {
                ok = false;
                break;
            }
            j += 1;
        }
        if ok { return true; }
        i += 1;
    }
    false
}

fn upper_ascii_buf(src: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    let n = utf8_clip(src, 48);
    var i: i64 = 0;
    while i < n {
        let ch = src[i];
        if ch >= 'a' && ch <= 'z' { out.push(ch - 32); } else { out.push(ch); }
        i += 1;
    }
    out
}

fn key_is_up(kn: const u8[:]) -> bool { kn == "Up" || kn == "ArrowUp" || kn == "up" }
fn key_is_down(kn: const u8[:]) -> bool { kn == "Down" || kn == "ArrowDown" || kn == "down" }
fn key_is_left(kn: const u8[:]) -> bool { kn == "Left" || kn == "ArrowLeft" || kn == "left" }
fn key_is_enter(kn: const u8[:]) -> bool { kn == "Return" || kn == "Enter" || kn == "enter" }
fn key_is_escape(kn: const u8[:]) -> bool { kn == "Escape" || kn == "escape" }

// --- Deterministic ElementId Helpers ---

fn root_eid(id: const u8[:]) -> u64 { kui_ui::eid_hash(id) }
fn card_eid(base: u64) -> u64 { kui_ui::eid_child(base, "card") }
fn back_eid(base: u64) -> u64 { kui_ui::eid_child(base, "back-btn") }
fn search_hit_eid(base: u64) -> u64 { kui_ui::eid_child(base, "search-hit") }
fn search_eid(base: u64) -> u64 { kui_ui::eid_child(base, "picker-search") }
fn list_scroll_eid(base: u64) -> u64 { kui_ui::eid_child(base, "svc-list-scroll") }
fn list_surface_eid(base: u64) -> u64 { kui_ui::eid_child(base, "svc-list-surface") }
fn row_eid(base: u64, svc_id: const u8[:]) -> u64 { kui_ui::eid_child(base, str("svc-row-", svc_id)) }
fn banner_eid(base: u64) -> u64 { kui_ui::eid_child(base, "art-banner") }
fn detail_vtx_eid(base: u64) -> u64 { kui_ui::eid_child(base, "detail-vtx") }
fn detail_scroll_eid(base: u64, svc_id: const u8[:]) -> u64 { kui_ui::eid_child(base, str("detail-scroll-", svc_id)) }
fn explore_eid(base: u64, svc_id: const u8[:]) -> u64 { kui_ui::eid_child(base, str("explore-", svc_id)) }
fn footer_count_eid(base: u64) -> u64 { kui_ui::eid_child(base, "foot-cnt") }
fn toast_eid(base: u64) -> u64 { kui_ui::eid_child(base, "picker-toast") }

fn tile_key_suffix(target: ConnectionTarget) -> const u8[:] {
    match target {
        Workspace => "ws",
        Personal => "ps",
    }
}

fn tile_spring_eid(base: u64, svc_id: const u8[:], target: ConnectionTarget) -> u64 {
    kui_ui::eid_child(base, str("tile-sp-", svc_id, "-", tile_key_suffix(target)))
}

fn switch_id_str(pid: const u8[:], svc_id: const u8[:], target: ConnectionTarget) -> u8[..96] {
    buf96(str(pid, ":sw-", svc_id, "-", tile_key_suffix(target)))
}

fn switch_eid(pid: const u8[:], svc_id: const u8[:], target: ConnectionTarget) -> u64 {
    kui_ui::eid_hash(switch_id_str(pid, svc_id, target))
}

fn tile_action_eid(base: u64, svc_id: const u8[:], target: ConnectionTarget) -> u64 {
    kui_ui::eid_child(base, str("act-", svc_id, "-", tile_key_suffix(target)))
}

fn tile_check_eid(base: u64, svc_id: const u8[:], target: ConnectionTarget) -> u64 {
    kui_ui::eid_child(base, str("chk-", svc_id, "-", tile_key_suffix(target)))
}

fn tile_status_eid(base: u64, svc_id: const u8[:], target: ConnectionTarget) -> u64 {
    kui_ui::eid_child(base, str("st-", svc_id, "-", tile_key_suffix(target)))
}

fn tile_action_lbl_eid(base: u64, svc_id: const u8[:], target: ConnectionTarget) -> u64 {
    kui_ui::eid_child(base, str("act-lbl-", svc_id, "-", tile_key_suffix(target)))
}

// --- Public Enums & Data Structures (1:1 Rust Parity) ---

// OAuth connection target scope on IntegrationPicker.
enum ConnectionTarget {
    Workspace,
    Personal,
}

// Localized tile heading.
fn title(target: ConnectionTarget, ui: const kui_ui::Ui&) -> const u8[:] {
    match target {
        Workspace => kui::tr(ui, "Workspace", "团队工作区"),
        Personal => kui::tr(ui, "Personal", "个人账号"),
    }
}

// Localized visibility caption.
fn subtitle(target: ConnectionTarget, ui: const kui_ui::Ui&) -> const u8[:] {
    match target {
        Workspace => kui::tr(ui, "Shared with workspace", "全员共享授权"),
        Personal => kui::tr(ui, "Only visible to you", "仅对你本人可见"),
    }
}

// Service entry displayed inside IntegrationPicker.
struct PickerService {
    id: u8[..40] = [],
    name: u8[..64] = [],
    app_mark: u8[..40] = [],
    domain: u8[..64] = [],
    category: u8[..48] = [],
    description: u8[..192] = [],
    workspace_scopes: u8[..80] = [],
    personal_scopes: u8[..80] = [],
    capabilities: u8[..128][..6] = [],
    workspace_connected: bool = false,
    personal_connected: bool = false,
}

// Construct a PickerService entry (disconnected by default).
fn picker_service_new(
    id: const u8[:],
    name: const u8[:],
    domain: const u8[:],
    category: const u8[:],
    description: const u8[:],
) -> PickerService {
    PickerService {
        id: buf40(id),
        name: buf64(name),
        app_mark: buf40(id),
        domain: buf64(domain),
        category: buf48(category),
        description: buf192(description),
        workspace_scopes: buf80("read · write · webhooks"),
        personal_scopes: buf80("profile:read · notifications"),
        capabilities: [],
        workspace_connected: false,
        personal_connected: false,
    }
}

// Override the brand key passed to pro_app_tile.
fn with_app_mark(svc: PickerService, mark: const u8[:]) -> PickerService {
    var out = svc;
    out.app_mark = buf40(mark);
    out
}

// Set the OAuth permission summaries for Workspace and Personal tiles.
fn with_scopes(
    svc: PickerService,
    workspace_scopes: const u8[:],
    personal_scopes: const u8[:],
) -> PickerService {
    var out = svc;
    out.workspace_scopes = buf80(workspace_scopes);
    out.personal_scopes = buf80(personal_scopes);
    out
}

// Attach dynamic bulleted capabilities listed beneath the two connection tiles.
fn with_capabilities(svc: PickerService, items: const u8[:][:]) -> PickerService {
    var out = svc;
    out.capabilities.resize(0);
    let lim = min(items.len, MAX_CAPABILITIES);
    var i: i64 = 0;
    while i < lim {
        out.capabilities.push(buf128(items[i]));
        i += 1;
    }
    out
}

// Configure initial Workspace and Personal connection states.
fn with_connections(svc: PickerService, workspace: bool, personal: bool) -> PickerService {
    var out = svc;
    out.workspace_connected = workspace;
    out.personal_connected = personal;
    out
}

// Return true when either Workspace or Personal OAuth is active.
fn is_connected(svc: const PickerService&) -> bool {
    svc.workspace_connected || svc.personal_connected
}

// Typed events emitted by IntegrationPicker.
enum IntegrationPickerEvent {
    Selected { id: u8[..40] },
    ConnectionToggled {
        id: u8[..40],
        target: ConnectionTarget,
        connected: bool,
    },
    Explore { id: u8[..40] },
    Back,
    Closed,
}

// Default 10 SaaS services with real brand artwork and Workspace/Personal OAuth scopes.
fn default_picker_services(zh: bool = false) -> PickerService[..20] {
    var out: PickerService[..20] = [];
    if zh {
        let caps_linear: (const u8[:])[2] = [
            "从消息一键创建带优先级的 Issue",
            "PR 合并后自动推进状态并回写线程",
        ];
        out.push(
            picker_service_new(
                "linear",
                "Linear",
                "linear.app",
                "项目管理",
                "将对话中的需求直接转为工作项，并双向实时同步状态流转。",
            )
            .with_scopes("issues:write · webhooks:read", "assigned:read · comments:write")
            .with_capabilities(caps_linear)
            .with_connections(true, true)
        );

        let caps_slack: (const u8[:])[2] = [
            "订阅指定频道并自动提炼每日摘要",
            "个人提及与待办实时私信提醒",
        ];
        out.push(
            picker_service_new(
                "slack",
                "Slack",
                "slack.com",
                "团队沟通",
                "在项目频道接收关键事件推送，并直接通过快捷按钮完成审批。",
            )
            .with_scopes("channels:history · chat:write", "dm:write · reminders:write")
            .with_capabilities(caps_slack)
            .with_connections(true, false)
        );

        let caps_github: (const u8[:])[2] = [
            "自动解析 PR 变更影响面与构建日志",
            "行内引用提交记录与分支对比",
        ];
        out.push(
            picker_service_new(
                "github",
                "GitHub",
                "github.com",
                "代码托管",
                "关联仓库提交、Pull Request 检查结果与部署流水线状态。",
            )
            .with_scopes("repo:status · pull_requests:read", "notifications · gist:write")
            .with_capabilities(caps_github)
            .with_connections(true, false)
        );

        let caps_notion: (const u8[:])[2] = [
            "实时索引规格说明与会议纪要",
            "将整理后的结论导出为新页面",
        ];
        out.push(
            picker_service_new(
                "notion",
                "Notion",
                "notion.so",
                "知识库与文档",
                "检索团队 Wiki 页面与数据库条目，保持技术方案上下文同步。",
            )
            .with_scopes("pages:read · databases:query", "drafts:write · search")
            .with_capabilities(caps_notion)
        );

        let caps_stripe: (const u8[:])[2] = [
            "自动匹配客户邮箱展示 MRR 与续费日期",
            "付款失败与争议工单即时预警",
        ];
        out.push(
            picker_service_new(
                "stripe",
                "Stripe",
                "stripe.com",
                "支付与订阅",
                "在客户上下文旁查看订阅层级、账单状态与最近退款记录。",
            )
            .with_scopes("customers:read · invoices:read", "alerts:read")
            .with_capabilities(caps_stripe)
        );

        let caps_figma: (const u8[:])[2] = [
            "粘贴链接自动生成高清画板预览",
            "设计稿版本更新时通知负责研发",
        ];
        out.push(
            picker_service_new(
                "figma",
                "Figma",
                "figma.com",
                "界面设计",
                "展开画板实时缩略图，并在任务旁同步设计评论变更。",
            )
            .with_scopes("files:read · webhooks:manage", "comments:write")
            .with_capabilities(caps_figma)
        );

        let caps_hubspot: (const u8[:])[2] = [
            "通话结束后自动补全跟进纪要",
            "按商机金额筛选高优客户请求",
        ];
        out.push(
            picker_service_new(
                "hubspot",
                "HubSpot",
                "hubspot.com",
                "客户关系管理",
                "同步商机阶段、联系人画像与最近跟进记录。",
            )
            .with_scopes("crm.deals:read · contacts:write", "tasks:write")
            .with_capabilities(caps_hubspot)
        );

        let caps_gcal: (const u8[:])[2] = [
            "跨时区推荐最佳评审会议窗口",
            "会前十分钟推送背景资料卡片",
        ];
        out.push(
            picker_service_new(
                "google-calendar",
                "Google Calendar",
                "calendar.google.com",
                "日程协作",
                "读取参会人空闲时段并自动附带议程文档链接。",
            )
            .with_app_mark("google calendar")
            .with_scopes("calendars.freebusy · rooms:read", "events:write · availability")
            .with_capabilities(caps_gcal)
        );

        let caps_vercel: (const u8[:])[2] = [
            "每个分支自动挂载可点击预览地址",
            "构建报错时直接定位首条异常堆栈",
        ];
        out.push(
            picker_service_new(
                "vercel",
                "Vercel",
                "vercel.com",
                "前端部署",
                "追踪预览环境构建进度、边缘函数日志与线上回滚。",
            )
            .with_scopes("deployments:read · logs:read", "previews:comment")
            .with_capabilities(caps_vercel)
        );

        let caps_supa: (const u8[:])[2] = [
            "根据真实表结构生成类型安全查询",
            "监控连接池水位与迁移执行状态",
        ];
        out.push(
            picker_service_new(
                "supabase",
                "Supabase",
                "supabase.com",
                "数据库与鉴权",
                "安全只读检索表结构、RLS 策略与慢查询指标。",
            )
            .with_scopes("schema:read · metrics:read", "sql_snippets:read")
            .with_capabilities(caps_supa)
        );
        return out;
    }

    let caps_linear: (const u8[:])[2] = [
        "Create prioritized issues directly from threads",
        "Sync status transitions and assignees two-way",
    ];
    out.push(
        picker_service_new(
            "linear",
            "Linear",
            "linear.app",
            "Project management",
            "Turn requests from chat into issues and keep their status in sync both ways.",
        )
        .with_scopes("issues:write · webhooks:read", "assigned:read · comments:write")
        .with_capabilities(caps_linear)
        .with_connections(true, true)
    );

    let caps_slack: (const u8[:])[2] = [
        "Post structured release and incident digests",
        "Deliver personal @mention nudges via direct message",
    ];
    out.push(
        picker_service_new(
            "slack",
            "Slack",
            "slack.com",
            "Team messaging",
            "Route alerts into project channels and approve agent actions inline.",
        )
        .with_scopes("channels:history · chat:write", "dm:write · reminders:write")
        .with_capabilities(caps_slack)
        .with_connections(true, false)
    );

    let caps_github: (const u8[:])[2] = [
        "Unfurl PR checks, reviewers, and branch status",
        "Auto-close linked tasks when pull requests merge",
    ];
    out.push(
        picker_service_new(
            "github",
            "GitHub",
            "github.com",
            "Source control",
            "Link pull requests, CI check runs, and commit diffs next to every task.",
        )
        .with_scopes("repo:status · pull_requests:read", "notifications · gist:write")
        .with_capabilities(caps_github)
        .with_connections(true, false)
    );

    let caps_notion: (const u8[:])[2] = [
        "Index product specs and meeting notes live",
        "Export thread summaries into clean Notion pages",
    ];
    out.push(
        picker_service_new(
            "notion",
            "Notion",
            "notion.so",
            "Docs & wiki",
            "Search workspace specs and databases so answers cite current docs.",
        )
        .with_scopes("pages:read · databases:query", "drafts:write · search")
        .with_capabilities(caps_notion)
    );

    let caps_stripe: (const u8[:])[2] = [
        "Match accounts by domain for live plan context",
        "Flag failed renewals and disputed charges early",
    ];
    out.push(
        picker_service_new(
            "stripe",
            "Stripe",
            "stripe.com",
            "Payments & billing",
            "Surface subscription tier, invoice health, and MRR beside customer threads.",
        )
        .with_scopes("customers:read · invoices:read", "alerts:read")
        .with_capabilities(caps_stripe)
    );

    let caps_figma: (const u8[:])[2] = [
        "Render crisp frame thumbnails on link paste",
        "Notify engineers when inspected components change",
    ];
    out.push(
        picker_service_new(
            "figma",
            "Figma",
            "figma.com",
            "Design",
            "Embed live frame previews and keep design review comments synchronized.",
        )
        .with_scopes("files:read · webhooks:manage", "comments:write")
        .with_capabilities(caps_figma)
    );

    let caps_hubspot: (const u8[:])[2] = [
        "Log call recaps onto the right deal timeline",
        "Prioritize inbound threads by ARR and stage",
    ];
    out.push(
        picker_service_new(
            "hubspot",
            "HubSpot",
            "hubspot.com",
            "CRM",
            "Keep deal stages, account owners, and call notes aligned without tab-switching.",
        )
        .with_scopes("crm.deals:read · contacts:write", "tasks:write")
        .with_capabilities(caps_hubspot)
    );

    let caps_gcal: (const u8[:])[2] = [
        "Propose conflict-free slots in one click",
        "Attach context docs ten minutes before kickoff",
    ];
    out.push(
        picker_service_new(
            "google-calendar",
            "Google Calendar",
            "calendar.google.com",
            "Scheduling",
            "Check team availability across time zones and attach prep briefs to invites.",
        )
        .with_app_mark("google calendar")
        .with_scopes("calendars.freebusy · rooms:read", "events:write · availability")
        .with_capabilities(caps_gcal)
    );

    let caps_vercel: (const u8[:])[2] = [
        "Open branch preview deployments immediately",
        "Surface failing build traces inline",
    ];
    out.push(
        picker_service_new(
            "vercel",
            "Vercel",
            "vercel.com",
            "Deployments",
            "Inspect preview URLs, build durations, and edge logs from the command bar.",
        )
        .with_scopes("deployments:read · logs:read", "previews:comment")
        .with_capabilities(caps_vercel)
    );

    let caps_supa: (const u8[:])[2] = [
        "Ground SQL helpers in live table definitions",
        "Track migration history and pool saturation",
    ];
    out.push(
        picker_service_new(
            "supabase",
            "Supabase",
            "supabase.com",
            "Database & auth",
            "Inspect table schemas, row-level security policies, and query health safely.",
        )
        .with_scopes("schema:read · metrics:read", "sql_snippets:read")
        .with_capabilities(caps_supa)
    );
    out
}

// Ordered indices split into (connected_indices, available_indices) matching query.
fn partition_services(
    services: const PickerService[:],
    query_raw: const u8[:],
) -> i64[..20], i64[..20] {
    let q = trim_ws(query_raw);
    var connected: i64[..20] = [];
    var available: i64[..20] = [];
    var idx: i64 = 0;
    while idx < services.len && idx < MAX_SERVICES {
        let svc = services[idx];
        let matched = q.len == 0
            || contains_ci_str(svc.name, q)
            || contains_ci_str(svc.category, q)
            || contains_ci_str(svc.domain, q)
            || contains_ci_str(svc.description, q);
        if matched {
            if svc.is_connected() {
                connected.push(idx);
            } else {
                available.push(idx);
            }
        }
        idx += 1;
    }
    return connected, available;
}

// --- IntegrationPicker State Struct & Public API ---

struct IntegrationPicker {
    id_buf: u8[..48] = [],
    app_name: u8[..48] = [],
    services: PickerService[..20] = [],
    custom_services: bool = false,
    services_lang_zh: bool = false,
    selected_id_buf: u8[..40] = [],
    show_back: bool = true,
    editor: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Search, .. },
    editor_init: bool = false,
    measured_width: f32 = 660.0,
    last_vp_w: f32 = 0.0,
    started_at: f64 = 0.0,
    started_init: bool = false,
    loading: bool = false,
    empty: bool = false,
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    toast_msg: u8[..128] = [],
    events: IntegrationPickerEvent[..16] = [],
}

type State = IntegrationPicker;

fn id_str(ip: const IntegrationPicker&) -> const u8[:] {
    if ip.id_buf.len > 0 { return ip.id_buf; }
    "integration-picker"
}

fn init_picker(ip: IntegrationPicker&, id: const u8[:] = "integration-picker", zh: bool = false) {
    ip.id_buf = buf48(id);
    ip.app_name = buf48("Kense");
    ip.services = default_picker_services(zh);
    ip.custom_services = false;
    ip.services_lang_zh = zh;
    if ip.services.len > 0 {
        ip.selected_id_buf = ip.services[0].id;
    } else {
        ip.selected_id_buf = buf40("linear");
    }
    ip.show_back = true;
    let base = kui_ui::eid_hash(ip.id_str());
    ip.editor = kui::Editor {
        id: search_eid(base),
        mode: kui::InputMode.Search,
        placeholder: if zh { "搜索集成服务…" } else { "Search integrations…" },
        ..
    };
    ip.editor_init = true;
    ip.measured_width = 660.0;
    ip.last_vp_w = 0.0;
    ip.started_at = 0.0;
    ip.started_init = false;
    ip.loading = false;
    ip.empty = false;
    ip.toast_timer = kui::ProToastTimer {};
    ip.toast_msg.resize(0);
    ip.events.resize(0);
}

// Construct an IntegrationPicker with 10 SaaS connectors and "Kense" product branding.
fn new(id: const u8[:] = "integration-picker", zh: bool = false) -> IntegrationPicker {
    var ip = IntegrationPicker {};
    init_picker(ip, id, zh);
    ip
}

// --- Builders (1:1 Rust Parity) ---

// Override the host product name shown in the detail title (e.g. "Kense + Linear").
fn with_app_name(ip: IntegrationPicker, app_name: const u8[:]) -> IntegrationPicker {
    var out = ip;
    out.app_name = buf48(app_name);
    out
}

// Replace the list of selectable services.
fn with_services(ip: IntegrationPicker, services: const PickerService[:]) -> IntegrationPicker {
    var out = ip;
    out.services.resize(0);
    let lim = min(services.len, MAX_SERVICES);
    var i: i64 = 0;
    while i < lim {
        out.services.push(services[i]);
        i += 1;
    }
    if out.services.len > 0 {
        out.selected_id_buf = out.services[0].id;
    } else {
        out.selected_id_buf.resize(0);
    }
    out.custom_services = true;
    out
}

// Select the initially highlighted service by id.
fn with_selected(ip: IntegrationPicker, id: const u8[:]) -> IntegrationPicker {
    var out = ip;
    out.selected_id_buf = buf40(id);
    out
}

// Show or hide the leading Back button in the search bar.
fn with_back_button(ip: IntegrationPicker, show: bool) -> IntegrationPicker {
    var out = ip;
    out.show_back = show;
    out
}

// Enable or disable the loading skeleton state.
fn with_loading(ip: IntegrationPicker, loading: bool) -> IntegrationPicker {
    var out = ip;
    out.loading = loading;
    out
}

// Enable or disable the empty state override.
fn with_empty(ip: IntegrationPicker, empty: bool) -> IntegrationPicker {
    var out = ip;
    out.empty = empty;
    out
}

// --- Queries & Domain Mutators (1:1 Rust Parity) ---

fn emit(ip: IntegrationPicker&, ev: IntegrationPickerEvent) {
    if ip.events.len >= MAX_EVENTS {
        var i: i64 = 1;
        while i < ip.events.len {
            ip.events[i - 1] = ip.events[i];
            i += 1;
        }
        ip.events[ip.events.len - 1] = ev;
        return;
    }
    ip.events.push(ev);
}

fn events(ip: const IntegrationPicker&) -> const IntegrationPickerEvent[:] {
    ip.events
}

fn clear_events(ip: IntegrationPicker&) {
    ip.events.resize(0);
}

// Return all configured services and their live connection states.
fn services(ip: const IntegrationPicker&) -> const PickerService[:] {
    ip.services
}

// Return the currently selected service id.
fn selected_id(ip: const IntegrationPicker&) -> const u8[:] {
    ip.selected_id_buf
}

// Return the count of services with at least one active connection.
fn connected_count(ip: const IntegrationPicker&) -> i64 {
    var count: i64 = 0;
    var i: i64 = 0;
    while i < ip.services.len {
        if ip.services[i].is_connected() {
            count += 1;
        }
        i += 1;
    }
    count
}

fn query(ip: const IntegrationPicker&) -> const u8[:] {
    kui::text_value(ip.editor)
}

fn show_toast(ip: IntegrationPicker&, msg: const u8[:]) {
    ip.toast_msg = buf128(msg);
    ip.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

fn find_service_index(services: const PickerService[:], id: const u8[:]) -> i64 {
    var i: i64 = 0;
    while i < services.len {
        if services[i].id == id { return i; }
        i += 1;
    }
    -1
}

fn visible_order(services: const PickerService[:], query_str: const u8[:]) -> i64[..20] {
    let conn, avail = partition_services(services, query_str);
    var order: i64[..20] = [];
    var i: i64 = 0;
    while i < conn.len {
        order.push(conn[i]);
        i += 1;
    }
    var j: i64 = 0;
    while j < avail.len {
        order.push(avail[j]);
        j += 1;
    }
    order
}

fn ensure_visible_selection(ip: IntegrationPicker&) {
    let order = visible_order(ip.services, ip.query());
    if order.len == 0 { return; }
    var found = false;
    var i: i64 = 0;
    while i < order.len {
        if ip.services[order[i]].id == ip.selected_id_buf {
            found = true;
            break;
        }
        i += 1;
    }
    if !found {
        ip.selected_id_buf = ip.services[order[0]].id;
    }
}

fn set_query(ip: IntegrationPicker&, text: const u8[:]) {
    kui::set_text(ip.editor, text);
    ip.ensure_visible_selection();
}

fn move_selection(ip: IntegrationPicker&, delta: i64) {
    let order = visible_order(ip.services, ip.query());
    if order.len == 0 { return; }
    var cur_pos: i64 = 0;
    var i: i64 = 0;
    while i < order.len {
        if ip.services[order[i]].id == ip.selected_id_buf {
            cur_pos = i;
            break;
        }
        i += 1;
    }
    let n = order.len;
    let next_pos = ((cur_pos + delta) % n + n) % n;
    let next_id = ip.services[order[next_pos]].id;
    ip.selected_id_buf = next_id;
    ip.emit(IntegrationPickerEvent.Selected { id: next_id });
}

// Toggle Workspace or Personal connection state on service id.
fn toggle_target(ip: IntegrationPicker&, id: const u8[:], target: ConnectionTarget) {
    let idx = find_service_index(ip.services, id);
    if idx < 0 { return; }
    let next = match target {
        Workspace => {
            ip.services[idx].workspace_connected = !ip.services[idx].workspace_connected;
            ip.services[idx].workspace_connected
        },
        Personal => {
            ip.services[idx].personal_connected = !ip.services[idx].personal_connected;
            ip.services[idx].personal_connected
        },
    };
    let sid = ip.services[idx].id;
    ip.emit(IntegrationPickerEvent.ConnectionToggled {
        id: sid,
        target: target,
        connected: next,
    });
}

// Toggle the primary (Workspace) connection of the currently selected service.
fn toggle_selected_primary(ip: IntegrationPicker&) {
    let idx = find_service_index(ip.services, ip.selected_id_buf);
    if idx < 0 { return; }
    let sid = ip.services[idx].id;
    if ip.services[idx].is_connected() {
        ip.services[idx].workspace_connected = false;
        ip.services[idx].personal_connected = false;
        ip.emit(IntegrationPickerEvent.ConnectionToggled {
            id: sid,
            target: ConnectionTarget.Workspace,
            connected: false,
        });
    } else {
        ip.services[idx].workspace_connected = true;
        ip.emit(IntegrationPickerEvent.ConnectionToggled {
            id: sid,
            target: ConnectionTarget.Workspace,
            connected: true,
        });
    }
}

fn sync_language_defaults(ip: IntegrationPicker&, zh: bool) {
    if ip.custom_services { return; }
    if ip.services_lang_zh == zh { return; }
    var old_ids: u8[..40][..20] = [];
    var old_ws: bool[..20] = [];
    var old_ps: bool[..20] = [];
    var i: i64 = 0;
    while i < ip.services.len {
        old_ids.push(ip.services[i].id);
        old_ws.push(ip.services[i].workspace_connected);
        old_ps.push(ip.services[i].personal_connected);
        i += 1;
    }
    var next = default_picker_services(zh);
    var ni: i64 = 0;
    while ni < next.len {
        var oi: i64 = 0;
        while oi < old_ids.len {
            if old_ids[oi] == next[ni].id {
                next[ni].workspace_connected = old_ws[oi];
                next[ni].personal_connected = old_ps[oi];
                break;
            }
            oi += 1;
        }
        ni += 1;
    }
    ip.services = next;
    ip.services_lang_zh = zh;
}

// --- Pre-Render Focus, Pointer & Keyboard Handling (Zero 1-Frame Stale Bugs) ---

fn focus_in_picker(
    ui: const kui_ui::Ui&,
    base: u64,
    pid: const u8[:],
    services: const PickerService[:],
) -> bool {
    let fid = ui.focused_eid;
    if fid == 0 { return true; }
    if fid == base { return true; }
    if fid == card_eid(base) { return true; }
    if fid == back_eid(base) { return true; }
    if fid == search_hit_eid(base) { return true; }
    if fid == search_eid(base) { return true; }
    if fid == list_scroll_eid(base) { return true; }
    if fid == list_surface_eid(base) { return true; }
    var i: i64 = 0;
    while i < services.len {
        let sid = services[i].id;
        if fid == row_eid(base, sid) { return true; }
        if fid == switch_eid(pid, sid, ConnectionTarget.Workspace) { return true; }
        if fid == switch_eid(pid, sid, ConnectionTarget.Personal) { return true; }
        if fid == tile_action_eid(base, sid, ConnectionTarget.Workspace) { return true; }
        if fid == tile_action_eid(base, sid, ConnectionTarget.Personal) { return true; }
        if fid == explore_eid(base, sid) { return true; }
        if fid == detail_scroll_eid(base, sid) { return true; }
        i += 1;
    }
    false
}

fn update(ip: IntegrationPicker&, ui: kui_ui::Ui&, base: u64, pid: const u8[:]) {
    ip.sync_language_defaults(ui.chinese);

    let se = search_eid(base);
    let ph = kui::tr(ui, "Search integrations…", "搜索集成服务…");
    if !ip.editor_init || ip.editor.id != se {
        ip.editor.id = se;
        ip.editor.mode = kui::InputMode.Search;
        ip.editor.placeholder = ph;
        ip.editor_init = true;
    } else {
        ip.editor.placeholder = ph;
    }

    if !ip.started_init {
        ip.started_at = kui_ui::now_secs();
        ip.started_init = true;
    }

    if ip.loading || ip.empty { return; }

    var handled_button_click = false;

    // 1. Search hit focus
    if ui.was_clicked(search_hit_eid(base)) {
        ui.set_focus(se, false);
    }

    // 2. Back button click
    if ip.show_back && ui.was_clicked(back_eid(base)) {
        ip.emit(IntegrationPickerEvent.Back);
        ip.show_toast(kui::tr(ui, "Returned to command menu", "已返回命令面板"));
        handled_button_click = true;
    }

    // 3. Left-list service row clicks + Scope tile switches/buttons + Explore button clicks
    var si: i64 = 0;
    while si < ip.services.len {
        let sid = ip.services[si].id;
        if ui.was_clicked(row_eid(base, sid)) {
            ip.selected_id_buf = sid;
            ip.emit(IntegrationPickerEvent.Selected { id: sid });
        }
        let ws_sw = switch_eid(pid, sid, ConnectionTarget.Workspace);
        let ws_act = tile_action_eid(base, sid, ConnectionTarget.Workspace);
        if ui.was_clicked(ws_sw) || ui.was_clicked(ws_act) {
            ip.toggle_target(sid, ConnectionTarget.Workspace);
            handled_button_click = true;
        }
        let ps_sw = switch_eid(pid, sid, ConnectionTarget.Personal);
        let ps_act = tile_action_eid(base, sid, ConnectionTarget.Personal);
        if ui.was_clicked(ps_sw) || ui.was_clicked(ps_act) {
            ip.toggle_target(sid, ConnectionTarget.Personal);
            handled_button_click = true;
        }
        if ui.was_clicked(explore_eid(base, sid)) {
            let sname = ip.services[si].name;
            ip.emit(IntegrationPickerEvent.Explore { id: sid });
            ip.show_toast(str(
                kui::tr(ui, "Opening ", "正在查看 "),
                sname,
                kui::tr(ui, " integration", " 集成详情"),
            ));
            handled_button_click = true;
        }
        si += 1;
    }

    // 4. Search editor text/cursor input (when focused)
    let edit_ev = kui::edit_input(ip.editor, ui);
    if edit_ev == kui::EditEvent.Changed {
        ip.ensure_visible_selection();
    }

    var toggled_return = false;
    if edit_ev == kui::EditEvent.Submitted && !handled_button_click {
        ip.toggle_selected_primary();
        toggled_return = true;
    }

    // 5. Keyboard shortcuts: Cmd+/, Left (empty query + show_back -> Back), Escape, Up, Down, Return
    if focus_in_picker(ui, base, pid, ip.services) {
        var ei: i64 = 0;
        while ei < ui.events.len {
            let ev = ui.events[ei];
            if ev.kind == kui_ui::UiEventKind.KeyDown {
                let kn = ui.event_key_name(ev);
                let cmd = ev.meta || ev.ctrl;
                if cmd && kn == "/" {
                    ui.set_focus(se, true);
                } else if key_is_left(kn) && ip.show_back && ip.editor.value.len == 0 {
                    ip.emit(IntegrationPickerEvent.Back);
                    ip.show_toast(kui::tr(ui, "Returned to command menu", "已返回命令面板"));
                } else if key_is_escape(kn) {
                    if ip.editor.value.len > 0 {
                        kui::set_text(ip.editor, "");
                        ip.ensure_visible_selection();
                    } else {
                        ip.emit(IntegrationPickerEvent.Closed);
                    }
                } else if key_is_up(kn) {
                    ip.move_selection(-1);
                } else if key_is_down(kn) {
                    ip.move_selection(1);
                } else if key_is_enter(kn) && !handled_button_click && !toggled_return {
                    ip.toggle_selected_primary();
                    toggled_return = true;
                }
            }
            ei += 1;
        }
    }

    // 6. Keep selected_id synchronized with currently visible filtered rows
    ip.ensure_visible_selection();
}

// --- Visual Sub-Components (Extracted Helpers for libtcc -O2 Safety) ---

fn pro_card_shadow_token(dark: bool) -> kgpui::BoxShadow {
    if dark {
        return kui_ui::box_shadow(kgpui::black().opacity(0.38), kui_ui::point(0.0, 2.0), 8.0, -1.0);
    }
    kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 4.0), 12.0, -2.0)
}

fn ip_tactile(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    radius: f32,
    rest_bg: kgpui::Hsla,
    hover_bg: kgpui::Hsla,
    rest_border: kgpui::Hsla,
    hover_border: kgpui::Hsla,
    selected: bool,
    content: kui_ui::El,
    p: kui::ProPalette,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, kui_ui::eid_child(eid, "t-hov"), ui.is_hovered(eid));
    let down = kui::pro_snappy(ui, kui_ui::eid_child(eid, "t-prs"), ui.control_pressed(eid));
    let sel_t = kui::pro_phase(ui, kui_ui::eid_child(eid, "t-sel"), selected, 0.20, 0.20);
    let bg_c = kui::pro_mix_color(rest_bg, hover_bg, max(hov, sel_t * 0.65));
    let bdr_c = kui::pro_mix_color(rest_border, hover_border, max(hov, sel_t));
    var box = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .selected(selected)
        .tab_index(0)
        .relative()
        .flex_none()
        .rounded(radius)
        .bg(bg_c)
        .cursor_pointer()
        .focus_ring(p.focus);
    if bdr_c.a > 0.001 {
        box = box.border_1().border_color(bdr_c);
    }
    box.child(kui_ui::div(ui).relative().top(0.5 * down).child(content))
}

fn render_kbd(ui: kui_ui::Ui&, label: const u8[:], p: kui::ProPalette) -> kui_ui::El {
    let is_ret = label == "↵";
    var box = kui_ui::div(ui)
        .min_w(20.0)
        .h(20.0)
        .px_pad(5.0)
        .flex_none()
        .rounded(5.0)
        .border_1()
        .border_color(p.line_strong)
        .flex_row()
        .items_center()
        .justify_center();
    if is_ret {
        box = box.child(kui::pro_svg(ui, ICON_RETURN_16, 11.0, 16.0, p.muted));
    } else {
        box = box.child(
            kui_ui::text_el(ui, label)
                .text_size(11.0)
                .line_height(16.0)
                .font_medium()
                .text_color(p.muted)
                .whitespace_nowrap()
        );
    }
    box
}

fn build_rings_canvas(
    ui: kui_ui::Ui&,
    w_px: f32,
    h_px: f32,
    is_conn: bool,
    reduced: bool,
    elapsed: f32,
    ring_stroke: kgpui::Hsla,
    accent_col: kgpui::Hsla,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let cx = w_px * 0.5;
    let cy = h_px * 0.5;
    let diams: f32[3] = [90.0, 146.0, 202.0];
    var di: i64 = 0;
    while di < 3 {
        pb.reset();
        pb.add_circle(cx, cy, diams[di] * 0.5, 40);
        pb.stroke_into(dl, 1.0, ring_stroke, true);
        di += 1;
    }
    if is_conn && !reduced {
        let raw_u = elapsed / 2.8;
        let u = raw_u - floor(raw_u);
        let inv = 1.0 - u;
        let sc = 0.9 + 1.7 * (1.0 - inv * inv);
        let alpha = 0.48 * inv;
        let r = 45.0 * sc;
        pb.reset();
        pb.add_circle(cx, cy, r, 44);
        pb.stroke_into(dl, 1.2, accent_col.opacity(alpha), true);
    }
    kui_ui::canvas_el(ui, w_px, h_px, dl.vertices)
}

fn build_service_row(
    ui: kui_ui::Ui&,
    base: u64,
    svc: const PickerService&,
    is_sel: bool,
    pill_ready: bool,
    pill_fill: kgpui::Hsla,
    rm: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let rid = row_eid(base, svc.id);
    let is_conn = svc.is_connected();
    let both_conn = svc.workspace_connected && svc.personal_connected;
    let pressed = ui.is_pressed(rid) && ui.is_hovered(rid);

    var name_el = kui_ui::text_el(ui, svc.name)
        .text_size(13.0)
        .line_height(18.0)
        .text_color(p.ink)
        .truncate();
    if is_sel {
        name_el = name_el.font_medium();
    }

    var row = kui_ui::div(ui)
        .id_u64(rid)
        .role(kgpui::Role.ListItem)
        .aria_label(svc.name)
        .selected(is_sel)
        .relative()
        .w_full()
        .h(44.0)
        .px_pad(8.0)
        .rounded(6.0)
        .flex_row()
        .items_center()
        .gap(10.0)
        .cursor_pointer()
        .child(kui::pro_app_tile(ui, svc.app_mark, 26.0))
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .child(name_el)
                .child(
                    kui_ui::text_el(ui, svc.category)
                        .text_size(11.5)
                        .line_height(15.0)
                        .text_color(p.muted)
                        .truncate()
                )
        );

    if is_sel && !pill_ready {
        row = row.bg(pill_fill);
    } else if !is_sel {
        row = row.hover_bg(p.hover.opacity(0.45));
    }
    if pressed && !rm {
        row = row.top(1.0);
    }

    if is_conn {
        var dots = kui_ui::div(ui)
            .flex_none()
            .flex_row()
            .items_center()
            .gap(3.0)
            .child(kui_ui::div(ui).size(6.0).rounded_full().bg(p.green));
        if both_conn {
            dots = dots.child(kui_ui::div(ui).size(6.0).rounded_full().bg(p.blue));
        }
        row = row.child(dots);
    }
    row
}

fn append_service_group(
    list_in: kui_ui::El,
    ui: kui_ui::Ui&,
    base: u64,
    heading: const u8[:],
    indices: const i64[:],
    services: const PickerService[:],
    selected_id: const u8[:],
    pill_ready: bool,
    pill_fill: kgpui::Hsla,
    rm: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    if indices.len == 0 { return list_in; }
    let head_txt = if ui.chinese { buf48(heading) } else { upper_ascii_buf(heading) };
    var out = list_in.child(
        kui_ui::div(ui)
            .w_full()
            .pt(10.0)
            .pb(4.0)
            .px_pad(8.0)
            .flex_row()
            .items_center()
            .child(
                kui_ui::text_el(ui, head_txt)
                    .text_size(10.0)
                    .line_height(16.0)
                    .font_medium()
                    .text_color(p.muted)
                    .whitespace_nowrap()
            )
    );
    var k: i64 = 0;
    while k < indices.len {
        let idx = indices[k];
        if idx >= 0 && idx < services.len {
            let is_sel = services[idx].id == selected_id;
            out = out.child(build_service_row(ui, base, services[idx], is_sel, pill_ready, pill_fill, rm, p));
        }
        k += 1;
    }
    out
}

fn build_scope_tile(
    ui: kui_ui::Ui&,
    base: u64,
    pid: const u8[:],
    svc: const PickerService&,
    target: ConnectionTarget,
    connected: bool,
    scopes: const u8[:],
    lead_ic: kui::ProIcon,
    p: kui::ProPalette,
    soft_surface: kgpui::Hsla,
    accent_col: kgpui::Hsla,
) -> kui_ui::El {
    let conn_amt = kui_ui::clamp01(kui::pro_spring_f32(
        ui,
        tile_spring_eid(base, svc.id, target),
        if connected { 1.0 } else { 0.0 },
        0.22,
    ));

    let active_bg = if p.dark {
        kgpui::hsla(210.0 / 360.0, 0.85, 0.60, 0.025 + 0.055 * conn_amt)
    } else {
        kgpui::hsla(212.0 / 360.0, 0.90, 0.48, 0.018 + 0.032 * conn_amt)
    };
    let tile_bg = if conn_amt > 0.01 { active_bg } else { soft_surface };
    let tile_border = if conn_amt > 0.01 {
        accent_col.opacity(0.10 + 0.24 * conn_amt)
    } else {
        p.line
    };

    let title_s = target.title(ui);
    let sub_s = target.subtitle(ui);
    let status_lbl = if connected {
        kui::tr(ui, "Connected", "已连接")
    } else {
        kui::tr(ui, "Not connected", "未连接")
    };
    let btn_lbl = if connected {
        kui::tr(ui, "Disconnect", "断开连接")
    } else {
        kui::tr(ui, "Connect", "立即连接")
    };

    let sw_id_s = switch_id_str(pid, svc.id, target);
    let sw_eid = kui_ui::eid_hash(sw_id_s);
    // Counterbalance pro_switch_aria's internal flip when clicked because update() already toggled state.
    let sw_in = if ui.was_clicked(sw_eid) { !connected } else { connected };
    let sw_aria = buf96(str(title_s, " ", svc.name));
    let sw_el, _ = kui::pro_switch_aria(
        ui,
        sw_id_s,
        sw_in,
        sw_aria,
        34.0,
        20.0,
        false,
    );

    let btn_rest_bg = if connected { p.card } else { p.primary };
    let btn_hover_bg = if connected {
        p.hover
    } else if p.dark {
        kgpui::hsla(0.0, 0.0, 1.0, 0.88)
    } else {
        kgpui::hsla(0.0, 0.0, 0.0, 0.84)
    };
    let btn_rest_bdr = if connected { p.line_strong } else { kgpui::transparent_black() };
    let btn_fg = if connected { p.text } else { p.on_primary };

    let act_btn = ip_tactile(
        ui,
        tile_action_eid(base, svc.id, target),
        btn_lbl,
        5.0,
        btn_rest_bg,
        btn_hover_bg,
        btn_rest_bdr,
        p.line_strong,
        false,
        kui_ui::div(ui)
            .h(22.0)
            .px_pad(8.0)
            .flex_row()
            .items_center()
            .justify_center()
            .whitespace_nowrap()
            .child(kui::pro_swap_label(
                ui,
                tile_action_lbl_eid(base, svc.id, target),
                btn_lbl,
                11.0,
                btn_fg,
                true,
            )),
        p,
    );

    let status_row = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(4.0)
        .min_w_0()
        .child(kui::pro_check_draw(
            ui,
            tile_check_eid(base, svc.id, target),
            connected,
            12.0,
            false,
            p.green,
        ))
        .child(kui::pro_swap_label(
            ui,
            tile_status_eid(base, svc.id, target),
            status_lbl,
            11.0,
            if connected { p.green_ink } else { p.muted },
            false,
        ));

    kui_ui::div(ui)
        .flex_1()
        .min_w(152.0)
        .p(10.0)
        .rounded(8.0)
        .bg(tile_bg)
        .border_1()
        .border_color(tile_border)
        .flex_col()
        .gap(6.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .child(kui::pro_icon(ui, lead_ic, 13.5, if connected { accent_col } else { p.muted }))
                        .child(
                            kui_ui::text_el(ui, title_s)
                                .text_size(12.5)
                                .font_medium()
                                .text_color(p.strong)
                                .truncate()
                        )
                )
                .child(sw_el)
        )
        .child(
            kui_ui::text_el(ui, sub_s)
                .text_size(11.0)
                .line_height(15.0)
                .text_color(p.muted)
                .truncate()
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .px_pad(6.0)
                .py_pad(3.0)
                .rounded(5.0)
                .bg(p.chip)
                .child(
                    kui_ui::text_el(ui, scopes)
                        .text_size(10.5)
                        .line_height(14.0)
                        .text_color(p.text)
                        .truncate()
                )
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .pt(2.0)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(6.0)
                .child(status_row)
                .child(act_btn)
        )
}

fn build_capabilities_col(
    ui: kui_ui::Ui&,
    caps: const u8[..128][:],
    p: kui::ProPalette,
) -> kui_ui::El {
    var col = kui_ui::div(ui).w_full().flex_col().gap(3.0);
    var ci: i64 = 0;
    while ci < caps.len {
        col = col.child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_start()
                .gap(7.0)
                .child(
                    kui_ui::div(ui)
                        .mt(3.0)
                        .flex_none()
                        .child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.muted))
                )
                .child(
                    kui_ui::text_el(ui, caps[ci])
                        .flex_1()
                        .min_w_0()
                        .text_size(12.0)
                        .line_height(18.0)
                        .text_color(p.text)
                )
        );
        ci += 1;
    }
    col
}

fn render_loading_state(
    ui: kui_ui::Ui&,
    base: u64,
    started_at: f64,
    width: f32,
    rm: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    if !rm {
        ui.request_animation_frame();
    }
    let elapsed_s = max(0.0, (kui_ui::now_secs() - started_at) as f32);
    let raw_p = elapsed_s / 1.4;
    let phase = raw_p - floor(raw_p);
    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let left_w = min(240.0, max(90.0, width * 0.38));
    let right_w = min(380.0, max(100.0, width - left_w - 36.0));

    kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .px_pad(14.0)
        .py_pad(16.0)
        .flex_row()
        .justify_center()
        .child(
            kui_ui::div(ui)
                .id_u64(card_eid(base))
                .w_full()
                .max_w(660.0)
                .rounded(12.0)
                .bg(card_bg)
                .border_1()
                .border_color(p.line)
                .shadow(pro_card_shadow_token(p.dark))
                .overflow_hidden()
                .flex_col()
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .h(48.0)
                        .px_pad(12.0)
                        .border_b_1()
                        .border_color(p.line)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, 78.0, 20.0, 5.0, phase))
                        .child(kui::pro_skeleton_bar_shimmer(ui, min(200.0, max(80.0, width - 120.0)), 14.0, 4.0, phase + 0.1))
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .h(368.0)
                        .p(12.0)
                        .flex_row()
                        .gap(12.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, left_w, 340.0, 8.0, phase + 0.18))
                        .child(kui::pro_skeleton_bar_shimmer(ui, right_w, 340.0, 8.0, phase + 0.28))
                )
        )
}

fn render_empty_state(ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El {
    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .px_pad(14.0)
        .py_pad(16.0)
        .flex_row()
        .justify_center()
        .child(
            kui_ui::div(ui)
                .id_u64(card_eid(base))
                .w_full()
                .max_w(660.0)
                .rounded(10.0)
                .bg(card_bg)
                .border_1()
                .border_color(p.line)
                .overflow_hidden()
                .child(kui::pro_empty_state(
                    ui,
                    kui::ProIcon.Link,
                    kui::tr(ui, "No integrations available", "暂无可用集成"),
                    kui::tr(
                        ui,
                        "Enable workspace connectors to link SaaS tools from the command menu.",
                        "启用工作区连接器后即可在命令面板中绑定第三方服务。",
                    ),
                ))
        )
}

// --- Main Render ---

fn render(ip: IntegrationPicker&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let pid = ip.id_str();
    let base = kui_ui::eid_hash(pid);

    // 1. Handle ALL clicks, switches, typing, Escape, and keyboard shortcuts BEFORE partitioning & UI build.
    ip.update(ui, base, pid);

    // 2. Measure actual card width via ui.bounds_of(card_eid) with Rust breakpoint (< 560.0).
    let measured = ui.bounds_of(card_eid(base)).size.width;
    let vp_changed = abs(ui.viewport_w - ip.last_vp_w) > 0.5;
    ip.last_vp_w = ui.viewport_w;
    if measured <= 1.0 {
        ui.request_animation_frame();
    }
    let width: f32 = if measured > 10.0 && !vp_changed {
        measured
    } else if ui.viewport_w > 10.0 {
        min(660.0, max(240.0, ui.viewport_w - 28.0))
    } else {
        ip.measured_width
    };
    ip.measured_width = width;
    let stacked = width < 560.0;

    if ip.loading {
        return render_loading_state(ui, base, ip.started_at, width, rm, p);
    }
    if ip.empty {
        return render_empty_state(ui, base, p);
    }

    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let card_border = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.10) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.07) };
    let pill_fill = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.06) };
    let soft_surface = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.025) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.018) };
    let ring_stroke = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.06) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.06) };
    let accent_col = if p.dark { kui_ui::rgb(0x4fb0fe) } else { kui_ui::rgb(0x0060e2).opacity(196.0 / 255.0) };

    let query_str = ip.query();
    let conn_idxs, avail_idxs = partition_services(ip.services, query_str);
    let total_connected = ip.connected_count();
    let total_services = ip.services.len;
    let has_any_visible = conn_idxs.len > 0 || avail_idxs.len > 0;

    // 3. Top search bar with tactile Back button + real measured kui::input_line
    let ph = kui::tr(ui, "Search integrations…", "搜索集成服务…");
    let ed_el = kui::input_line(ui, ip.editor, ph, 13.0, 22.0, p.ink, p.muted, p.accent_soft);

    var search_hit = kui_ui::div(ui)
        .id_u64(search_hit_eid(base))
        .flex_1()
        .min_w_0()
        .h_full()
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .px_pad(6.0)
                .py_pad(2.0)
                .flex_none()
                .rounded(5.0)
                .bg(pill_fill)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Integrations", "集成"))
                        .text_size(12.0)
                        .line_height(16.0)
                        .font_medium()
                        .text_color(p.text)
                        .whitespace_nowrap()
                )
        )
        .child(ed_el);
    if !stacked {
        search_hit = search_hit.child(render_kbd(ui, "⌘/", p));
    }

    var top_bar = kui_ui::div(ui)
        .w_full()
        .h(48.0)
        .flex_none()
        .pl(10.0)
        .pr(12.0)
        .border_b_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(6.0);
    if ip.show_back {
        top_bar = top_bar.child(ip_tactile(
            ui,
            back_eid(base),
            kui::tr(ui, "Back", "返回上级"),
            6.0,
            kgpui::transparent_black(),
            p.hover,
            kgpui::transparent_black(),
            kgpui::transparent_black(),
            false,
            kui_ui::div(ui)
                .size(28.0)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_svg(ui, ICON_BACK, 16.0, 16.0, p.muted)),
            p,
        ));
    }
    top_bar = top_bar.child(search_hit);

    // 4. Left scrollable service list with Connected & Available groups + gliding pro_pill_indicator
    let list_surface = list_surface_eid(base);
    let sel_row = row_eid(base, ip.selected_id_buf);
    let pill_ready = has_any_visible
        && ui.bounds_of(list_surface).size.width >= 1.0
        && ui.bounds_of(sel_row).size.height >= 1.0;

    var list_inner = kui_ui::div(ui)
        .id_u64(list_surface)
        .relative()
        .w_full()
        .flex_col();

    if has_any_visible {
        list_inner = list_inner.child(kui::pro_pill_indicator(
            ui,
            list_surface,
            sel_row,
            6.0,
            pill_fill,
            kgpui::transparent_black(),
            false,
        ));
        list_inner = append_service_group(
            list_inner,
            ui,
            base,
            kui::tr(ui, "Connected", "已连接"),
            conn_idxs,
            ip.services,
            ip.selected_id_buf,
            pill_ready,
            pill_fill,
            rm,
            p,
        );
        list_inner = append_service_group(
            list_inner,
            ui,
            base,
            kui::tr(ui, "Available", "可连接"),
            avail_idxs,
            ip.services,
            ip.selected_id_buf,
            pill_ready,
            pill_fill,
            rm,
            p,
        );
    } else {
        let empty_q = buf128(str(
            kui::tr(ui, "No services matching", "未找到匹配服务"),
            " “",
            query_str,
            "”",
        ));
        list_inner = list_inner.child(
            kui_ui::div(ui)
                .px_pad(10.0)
                .py_pad(18.0)
                .child(kui_ui::text_el(ui, empty_q).text_size(13.0).text_color(p.muted))
        );
    }

    var left_pane = kui_ui::div(ui)
        .id_u64(list_scroll_eid(base))
        .overflow_y_scroll()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .w_full()
                .px_pad(6.0)
                .pb(6.0)
                .flex_col()
                .child(list_inner)
        );
    if stacked {
        left_pane = left_pane.w_full().max_h(180.0).flex_none().border_b_1().border_color(p.line);
    } else {
        left_pane = left_pane.w(236.0).flex_none().h_full().border_r_1().border_color(p.line);
    }

    // 5. Right detail pane with concentric rings banner, Workspace/Personal OAuth tiles & pro_view_transition
    var active_idx = find_service_index(ip.services, ip.selected_id_buf);
    if active_idx < 0 && ip.services.len > 0 {
        active_idx = 0;
    }

    let right_pane = if active_idx >= 0 {
        let svc = ip.services[active_idx];
        let is_conn = svc.is_connected();

        if is_conn && !rm && !stacked {
            ui.request_animation_frame();
        }

        let pair_title = buf96(str(ip.app_name, " + ", svc.name));

        var domain_row = kui_ui::div(ui)
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(
                kui_ui::text_el(ui, svc.domain)
                    .text_size(12.0)
                    .line_height(16.0)
                    .text_color(p.muted)
            );
        if is_conn {
            domain_row = domain_row.child(
                kui_ui::div(ui)
                    .px_pad(5.0)
                    .rounded(4.0)
                    .bg(p.green_soft)
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Active", "已启用"))
                            .text_size(11.0)
                            .line_height(16.0)
                            .font_medium()
                            .text_color(p.green_ink)
                            .whitespace_nowrap()
                    )
            );
        }

        let ws_tile = build_scope_tile(
            ui,
            base,
            pid,
            svc,
            ConnectionTarget.Workspace,
            svc.workspace_connected,
            svc.workspace_scopes,
            kui::ProIcon.Building,
            p,
            soft_surface,
            accent_col,
        );
        let ps_tile = build_scope_tile(
            ui,
            base,
            pid,
            svc,
            ConnectionTarget.Personal,
            svc.personal_connected,
            svc.personal_scopes,
            kui::ProIcon.User,
            p,
            soft_surface,
            accent_col,
        );

        let explore_lbl = kui::tr(ui, "Explore integration", "查看集成详情");
        let explore_btn = ip_tactile(
            ui,
            explore_eid(base, svc.id),
            explore_lbl,
            6.0,
            p.card,
            p.hover,
            p.line_strong,
            p.line_strong,
            false,
            kui_ui::div(ui)
                .h(27.0)
                .pl(10.0)
                .pr(6.0)
                .flex_row()
                .items_center()
                .gap(4.0)
                .child(
                    kui_ui::text_el(ui, explore_lbl)
                        .text_size(12.5)
                        .font_medium()
                        .text_color(p.strong)
                        .whitespace_nowrap()
                )
                .child(kui::pro_svg(ui, ICON_CHEVRON_R, 14.0, 16.0, p.muted)),
            p,
        );

        var detail_body = kui_ui::div(ui)
            .w_full()
            .px_pad(14.0)
            .pt(10.0)
            .pb(12.0)
            .flex_col()
            .gap(8.0)
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_start()
                    .justify_between()
                    .gap(10.0)
                    .child(
                        kui_ui::div(ui)
                            .min_w_0()
                            .flex_col()
                            .child(
                                kui_ui::text_el(ui, pair_title)
                                    .text_size(14.5)
                                    .line_height(22.0)
                                    .font_medium()
                                    .text_color(p.strong)
                            )
                            .child(domain_row)
                    )
            )
            .child(
                kui_ui::text_el(ui, svc.description)
                    .text_size(12.5)
                    .line_height(18.5)
                    .text_color(p.text)
            )
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .flex_wrap()
                    .gap(8.0)
                    .child(ws_tile)
                    .child(ps_tile)
            );

        if !stacked && svc.capabilities.len > 0 {
            detail_body = detail_body.child(build_capabilities_col(ui, svc.capabilities, p));
        }

        detail_body = detail_body.child(
            kui_ui::div(ui)
                .pt(2.0)
                .flex_row()
                .items_center()
                .child(explore_btn)
        );

        let detail_scroll = kui_ui::div(ui)
            .id_u64(detail_scroll_eid(base, svc.id))
            .flex_1()
            .min_h_0()
            .w_full()
            .overflow_y_scroll()
            .flex_col()
            .child(detail_body);

        var detail_content = kui_ui::div(ui)
            .size_full()
            .min_h_0()
            .flex_col();
        if !stacked {
            let b_eid = banner_eid(base);
            let bw_meas = ui.bounds_of(b_eid).size.width;
            let banner_w = if bw_meas > 10.0 {
                bw_meas
            } else {
                max(200.0, width - 256.0)
            };
            let elapsed = max(0.0, (kui_ui::now_secs() - ip.started_at) as f32);

            let art_banner = kui_ui::div(ui)
                .id_u64(b_eid)
                .relative()
                .h(88.0)
                .ml(10.0)
                .mr(10.0)
                .mt(10.0)
                .flex_none()
                .rounded(8.0)
                .bg(soft_surface)
                .border_1()
                .border_color(p.line)
                .overflow_hidden()
                .flex_row()
                .items_center()
                .justify_center()
                .gap(16.0)
                .child(
                    kui_ui::div(ui)
                        .absolute()
                        .inset_0()
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(build_rings_canvas(ui, banner_w, 88.0, is_conn, rm, elapsed, ring_stroke, accent_col))
                )
                .child(
                    kui_ui::div(ui)
                        .relative()
                        .size(42.0)
                        .flex_none()
                        .rounded(10.0)
                        .bg(kui_ui::rgb(0x171717))
                        .border_1()
                        .border_color(kgpui::hsla(0.0, 0.0, 1.0, 0.12))
                        .shadow_sm()
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::kense_mark(ui, 22.0, true))
                )
                .child(
                    kui_ui::div(ui)
                        .relative()
                        .size(28.0)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::pro_svg(ui, ICON_SYNC, 16.0, 16.0, if is_conn { accent_col } else { p.faint }))
                )
                .child(
                    kui_ui::div(ui)
                        .relative()
                        .shadow_sm()
                        .child(kui::pro_app_tile(ui, svc.app_mark, 42.0))
                );
            detail_content = detail_content.child(art_banner);
        }
        detail_content = detail_content.child(detail_scroll);

        let vtx_key = kui_ui::eid_hash(svc.id) as! i64;
        kui_ui::div(ui)
            .flex_1()
            .min_w_0()
            .min_h_0()
            .h_full()
            .overflow_hidden()
            .child(
                kui::pro_view_transition(ui, detail_vtx_eid(base), vtx_key, detail_content)
                    .h_full()
                    .min_h_0()
            )
    } else {
        kui_ui::div(ui).flex_1().min_w_0().min_h_0()
    };

    // 6. Body container (exact Rust heights: stacked 520px, desktop 396px)
    var body = kui_ui::div(ui).w_full().min_h_0().overflow_hidden();
    if stacked {
        body = body.flex_col().h(520.0);
    } else {
        body = body.flex_row().h(396.0);
    }
    body = body.child(left_pane).child(right_pane);

    // 7. Footer with dynamic connected/total count via pro_swap_label + keyboard hints
    let count_text = if ui.chinese {
        buf64(str("已连接 ", total_connected, " / ", total_services, " 项"))
    } else {
        buf64(str(total_connected, " of ", total_services, " connected"))
    };

    var footer = kui_ui::div(ui)
        .w_full()
        .h(40.0)
        .flex_none()
        .bg(card_bg)
        .px_pad(12.0)
        .border_t_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui_ui::div(ui).size(6.0).rounded(2.0).bg(p.green))
                .child(kui::pro_swap_label(ui, footer_count_eid(base), count_text, 12.0, p.muted, false))
        );

    if !stacked {
        footer = footer.child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(render_kbd(ui, "↑", p))
                .child(render_kbd(ui, "↓", p))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "to move", "切换"))
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(p.muted)
                        .whitespace_nowrap()
                )
                .child(render_kbd(ui, "↵", p))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "to switch", "启停"))
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(p.muted)
                        .whitespace_nowrap()
                )
        );
    }

    var root = kui_ui::div(ui)
        .id_u64(base)
        .relative()
        .w_full()
        .px_pad(14.0)
        .py_pad(16.0)
        .flex_row()
        .justify_center()
        .child(
            kui_ui::div(ui)
                .id_u64(card_eid(base))
                .w_full()
                .max_w(660.0)
                .rounded(12.0)
                .bg(card_bg)
                .border_1()
                .border_color(card_border)
                .shadow(pro_card_shadow_token(p.dark))
                .overflow_hidden()
                .flex_col()
                .child(top_bar)
                .child(body)
                .child(footer)
        );

    // Floating animated toast feedback for Back / Explore actions (zero layout shift).
    if ip.toast_msg.len > 0 && ip.toast_timer.started >= 0.0 {
        root = root.child(kui::pro_timed_toast(ui, toast_eid(base), ip.toast_timer, ip.toast_msg));
    }
    root
}

// Backwards-compatible render alias.
fn render_integration_picker(st: IntegrationPicker&, ui: kui_ui::Ui&) -> kui_ui::El {
    render(st, ui)
}

// --- Session-Isolated Preview Demo (previews[16] + per-slot unique editor ID) ---

var previews: IntegrationPicker[16] = [IntegrationPicker {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("integration-picker"); }
    buf48(str("integration-picker-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let picker .= previews[slot];
    if kui_ui::begin_demo(ui, PREVIEW_DEMO_KEYS[slot]) {
        let sid = preview_slot_id(slot);
        init_picker(picker, sid, ui.chinese);
    }
    picker.render(ui)
}
