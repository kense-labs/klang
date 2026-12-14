// SaaS integrations directory with category navigation, status filters, and OAuth/API-key connect dialog.
// Reference: KUI registry/src/components/app_directory.rs.

namespace kui_app_directory;

import std;
import math;
import engine.color;
import engine.geom;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.editor;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

let VERIFIED_ROSETTE_SVG: const u8[:] = "<path d=\"M12 1.2 14.3 3.3 17.4 2.6 18.4 5.6 21.4 6.6 20.7 9.7 22.8 12 20.7 14.3 21.4 17.4 18.4 18.4 17.4 21.4 14.3 20.7 12 22.8 9.7 20.7 6.6 21.4 5.6 18.4 2.6 17.4 3.3 14.3 1.2 12 3.3 9.7 2.6 6.6 5.6 5.6 6.6 2.6 9.7 3.3Z\" fill=\"currentColor\"/><path d=\"m8.2 12.2 2.4 2.4 5.2-5.4\" stroke=\"#ffffff\" stroke-width=\"2\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>";

enum AppAuthKind {
    OAuth,
    ApiKey,
}

enum AppStatusFilter {
    All,
    Connected,
    NotConnected,
    VerifiedOnly,
}

struct AppCategory {
    id: u8[..48],
    label_en: u8[..64],
    label_zh: u8[..64],
    icon: kui::ProIcon,
    bit: i64,
}

struct DirectoryApp {
    id: u8[..48],
    name: u8[..64],
    vendor: u8[..96],
    desc_en: u8[..192],
    desc_zh: u8[..192],
    cat_mask: i64,
    essential: bool,
    verified: bool,
    default_auth: AppAuthKind,
    scope1: u8[..128],
    scope2: u8[..128],
}

enum AppDirectoryEvent {
    None,
    Toggled,
    CategorySelected,
    FilterChanged,
    ConnectOpened,
    LearnMoreClicked,
}

struct AppDirectoryBlock {
    id_str: const u8[:],
    title: const u8[:] = "",
    subtitle: const u8[:] = "",
    apps: DirectoryApp[..48] = [],
    cats: AppCategory[..32] = [],
    search: kui::Editor = kui::Editor { id: 0, .. },
    demo_key: kui::Editor = kui::Editor { id: 0, .. },
    event: AppDirectoryEvent = AppDirectoryEvent.None,
    event_app_idx: i64 = -1,
    loading: bool = false,
    empty: bool = false,
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    active_cat_idx: i64 = 0, // 0=essentials, 1=all, 2..12=11 categories
    status_filter: AppStatusFilter = AppStatusFilter.All,
    filter_menu_open: bool = false,
    connected_mask: i64 = 1, // bit 0 = Slack connected by default
    modal_app_idx: i64 = -1,
    modal_auth: AppAuthKind = AppAuthKind.OAuth,
    toast_code: i64 = 0,
    toast_app_idx: i64 = 0,
}

fn new(id: const u8[:] = "app-directory") -> AppDirectoryBlock {
    var st = AppDirectoryBlock { id_str: id };
    st.apps.append(default_apps());
    st.cats.append(default_categories());
    st.search = kui::editor_new(str(id, "-search"), kui::InputMode.Search);
    st.demo_key = kui::editor_new(str(id, "-demo-key"), kui::InputMode.Password);
    st
}

fn status_from_i64(v: i64) -> AppStatusFilter {
    if v == 1 { AppStatusFilter.Connected }
    else if v == 2 { AppStatusFilter.NotConnected }
    else if v == 3 { AppStatusFilter.VerifiedOnly }
    else { AppStatusFilter.All }
}

fn status_to_i64(s: AppStatusFilter) -> i64 {
    match s {
        All => 0,
        Connected => 1,
        NotConnected => 2,
        VerifiedOnly => 3,
    }
}

fn status_label(ui: const kui_ui::Ui&, s: AppStatusFilter) -> const u8[:] {
    match s {
        All => kui::tr(ui, "All apps", "全部状态"),
        Connected => kui::tr(ui, "Connected", "已连接"),
        NotConnected => kui::tr(ui, "Not connected", "未连接"),
        VerifiedOnly => kui::tr(ui, "Verified", "官方认证"),
    }
}

// Category bits:
// 1=analytics, 2=automation, 4=billing, 8=communication, 16=crm, 32=design,
// 64=development, 128=docs, 256=product, 512=scheduling, 1024=storage
fn default_categories() -> AppCategory[>..] {
    [
        AppCategory { id: "essentials", label_en: "Essentials", label_zh: "精选必备", icon: kui::ProIcon.Star, bit: 0 },
        AppCategory { id: "all", label_en: "All apps", label_zh: "全部应用", icon: kui::ProIcon.Grid, bit: -1 },
        AppCategory { id: "analytics", label_en: "Analytics", label_zh: "数据分析", icon: kui::ProIcon.UsageChart, bit: 1 },
        AppCategory { id: "automation", label_en: "Automation", label_zh: "自动化", icon: kui::ProIcon.Bolt, bit: 2 },
        AppCategory { id: "billing", label_en: "Billing", label_zh: "账单支付", icon: kui::ProIcon.Coins, bit: 4 },
        AppCategory { id: "communication", label_en: "Communication", label_zh: "沟通协作", icon: kui::ProIcon.Thread, bit: 8 },
        AppCategory { id: "crm", label_en: "CRM", label_zh: "客户关系", icon: kui::ProIcon.Users, bit: 16 },
        AppCategory { id: "design", label_en: "Design", label_zh: "设计工具", icon: kui::ProIcon.Sparkles, bit: 32 },
        AppCategory { id: "development", label_en: "Development", label_zh: "研发工程", icon: kui::ProIcon.Code, bit: 64 },
        AppCategory { id: "docs", label_en: "Docs", label_zh: "知识文档", icon: kui::ProIcon.PageDoc, bit: 128 },
        AppCategory { id: "product", label_en: "Product", label_zh: "产品管理", icon: kui::ProIcon.Tasks, bit: 256 },
        AppCategory { id: "scheduling", label_en: "Scheduling", label_zh: "日程会议", icon: kui::ProIcon.Calendar, bit: 512 },
        AppCategory { id: "storage", label_en: "Storage", label_zh: "数据存储", icon: kui::ProIcon.Database, bit: 1024 },
    ]
}

fn default_apps() -> DirectoryApp[>..] {
    [
        DirectoryApp {
            id: "slack", name: "Slack", vendor: "Salesforce",
            desc_en: "Route approvals, incident alerts and daily digests into shared channels.",
            desc_zh: "将审批请求、故障告警与每日摘要推送至团队共享频道。",
            cat_mask: 8 | 2, essential: true, verified: true, default_auth: AppAuthKind.OAuth,
            scope1: "Post messages and interactive approval cards in channels",
            scope2: "Read channel threads when @mentioned by team members",
        },
        DirectoryApp {
            id: "notion", name: "Notion", vendor: "Notion Labs",
            desc_en: "Search wiki pages, sync meeting notes and draft specs in team databases.",
            desc_zh: "检索知识库页面、同步会议纪要并在团队数据库中起草方案。",
            cat_mask: 128 | 256, essential: true, verified: true, default_auth: AppAuthKind.OAuth,
            scope1: "Read pages and databases shared with the workspace integration",
            scope2: "Create and update structured doc drafts",
        },
        DirectoryApp {
            id: "linear", name: "Linear", vendor: "Linear Orbit",
            desc_en: "Create triaged issues, update cycle status and link customer threads.",
            desc_zh: "自动创建分诊工单、更新迭代进度并关联客户反馈线程。",
            cat_mask: 256 | 64, essential: true, verified: true, default_auth: AppAuthKind.OAuth,
            scope1: "Read teams, cycles, projects and issue comments",
            scope2: "Create issues and update triage labels",
        },
        DirectoryApp {
            id: "figma", name: "Figma", vendor: "Figma, Inc.",
            desc_en: "Pull frame previews, inspect design tokens and sync component comments.",
            desc_zh: "拉取画板预览、检视设计令牌并同步组件评审评论。",
            cat_mask: 32 | 256, essential: true, verified: true, default_auth: AppAuthKind.OAuth,
            scope1: "Read workspace metadata and member directory",
            scope2: "Post grounded updates and receive webhook events",
        },
        DirectoryApp {
            id: "github", name: "GitHub", vendor: "GitHub, Inc.",
            desc_en: "Link pull requests, inspect CI checks and draft release changelogs.",
            desc_zh: "关联拉取请求、检查 CI 构建状态并生成版本发布日志。",
            cat_mask: 64, essential: true, verified: true, default_auth: AppAuthKind.OAuth,
            scope1: "Read pull requests, commit statuses and release tags",
            scope2: "Open review comments and draft release notes",
        },
        DirectoryApp {
            id: "stripe", name: "Stripe", vendor: "Stripe, Inc.",
            desc_en: "Monitor subscription MRR, invoice status and refund webhooks live.",
            desc_zh: "实时追踪订阅经常性收入、账单状态与退款 Webhook 事件。",
            cat_mask: 4 | 1, essential: true, verified: true, default_auth: AppAuthKind.ApiKey,
            scope1: "Read customers, invoices, subscriptions and credit notes",
            scope2: "Receive real-time billing webhook events",
        },
        DirectoryApp {
            id: "google-calendar", name: "Google Calendar", vendor: "Google Workspace",
            desc_en: "Check availability, prep meeting briefs and schedule customer reviews.",
            desc_zh: "查询成员空闲时段、准备会前简报并安排客户复盘会议。",
            cat_mask: 512, essential: true, verified: true, default_auth: AppAuthKind.OAuth,
            scope1: "Read workspace metadata and member directory",
            scope2: "Post grounded updates and receive webhook events",
        },
        DirectoryApp {
            id: "hubspot", name: "HubSpot", vendor: "HubSpot, Inc.",
            desc_en: "Enrich company records, log call outcomes and track deal stage velocity.",
            desc_zh: "补全企业客户档案、记录通话结果并追踪商机阶段流转。",
            cat_mask: 16 | 1, essential: true, verified: true, default_auth: AppAuthKind.OAuth,
            scope1: "Read workspace metadata and member directory",
            scope2: "Post grounded updates and receive webhook events",
        },
        DirectoryApp {
            id: "gmail", name: "Gmail", vendor: "Google Workspace",
            desc_en: "Draft grounded customer replies and organize shared inbox threads.",
            desc_zh: "起草有据可查的客户邮件回复并整理共享收件箱会话。",
            cat_mask: 8, essential: false, verified: true, default_auth: AppAuthKind.OAuth,
            scope1: "Read workspace metadata and member directory",
            scope2: "Post grounded updates and receive webhook events",
        },
        DirectoryApp {
            id: "google-drive", name: "Google Drive", vendor: "Google Workspace",
            desc_en: "Index shared folders, spreadsheets and signed PDF agreements.",
            desc_zh: "索引共享文件夹、财务电子表格与已签署的 PDF 协议。",
            cat_mask: 1024 | 128, essential: false, verified: true, default_auth: AppAuthKind.OAuth,
            scope1: "Read workspace metadata and member directory",
            scope2: "Post grounded updates and receive webhook events",
        },
        DirectoryApp {
            id: "supabase", name: "Supabase", vendor: "Supabase, Inc.",
            desc_en: "Query read-only Postgres views, auth events and storage buckets.",
            desc_zh: "安全查询只读 Postgres 视图、认证事件与存储桶元数据。",
            cat_mask: 1024 | 64, essential: false, verified: true, default_auth: AppAuthKind.ApiKey,
            scope1: "Read workspace metadata and member directory",
            scope2: "Post grounded updates and receive webhook events",
        },
        DirectoryApp {
            id: "jira", name: "Jira", vendor: "Atlassian",
            desc_en: "Synchronize enterprise engineering backlogs, epics and SLA timers.",
            desc_zh: "双向同步企业研发需求池、史诗任务与 SLA 时效指标。",
            cat_mask: 256 | 64, essential: false, verified: true, default_auth: AppAuthKind.OAuth,
            scope1: "Read workspace metadata and member directory",
            scope2: "Post grounded updates and receive webhook events",
        },
        DirectoryApp {
            id: "vercel", name: "Vercel", vendor: "Vercel, Inc.",
            desc_en: "Inspect preview deployments, build logs and edge function latency.",
            desc_zh: "检视预览环境部署、构建日志与边缘函数响应延迟。",
            cat_mask: 64 | 2, essential: false, verified: true, default_auth: AppAuthKind.OAuth,
            scope1: "Read workspace metadata and member directory",
            scope2: "Post grounded updates and receive webhook events",
        },
        DirectoryApp {
            id: "postgres", name: "Postgres", vendor: "PostgreSQL Global",
            desc_en: "Connect a read-replica warehouse for live financial and usage queries.",
            desc_zh: "连接只读分析副本以支持实时财务与产品用量查询。",
            cat_mask: 1 | 1024, essential: false, verified: false, default_auth: AppAuthKind.ApiKey,
            scope1: "Read workspace metadata and member directory",
            scope2: "Post grounded updates and receive webhook events",
        },
        DirectoryApp {
            id: "intercom", name: "Intercom", vendor: "Intercom, Inc.",
            desc_en: "Sync messenger conversations, CSAT ratings and VIP account tags.",
            desc_zh: "同步在线客服会话、满意度评分与重点客户标签。",
            cat_mask: 16 | 8, essential: false, verified: true, default_auth: AppAuthKind.OAuth,
            scope1: "Read workspace metadata and member directory",
            scope2: "Post grounded updates and receive webhook events",
        },
        DirectoryApp {
            id: "zendesk", name: "Zendesk", vendor: "Zendesk, Inc.",
            desc_en: "Triage support queues, attach internal notes and route escalations.",
            desc_zh: "智能分诊客服队列、附加上下文内部备注并转交升级工单。",
            cat_mask: 8 | 2, essential: false, verified: true, default_auth: AppAuthKind.OAuth,
            scope1: "Read workspace metadata and member directory",
            scope2: "Post grounded updates and receive webhook events",
        },
        DirectoryApp {
            id: "zoom", name: "Zoom", vendor: "Zoom Video",
            desc_en: "Import cloud call recordings and transcripts into client timelines.",
            desc_zh: "自动导入云端通话录音与转写文本至客户时间线。",
            cat_mask: 512 | 8, essential: false, verified: true, default_auth: AppAuthKind.OAuth,
            scope1: "Read workspace metadata and member directory",
            scope2: "Post grounded updates and receive webhook events",
        },
        DirectoryApp {
            id: "retool", name: "Retool", vendor: "Retool, Inc.",
            desc_en: "Trigger internal admin workflows and back-office credit approvals.",
            desc_zh: "触发内部运营管理流与后台账单贷项审批操作。",
            cat_mask: 2 | 4, essential: false, verified: true, default_auth: AppAuthKind.ApiKey,
            scope1: "Read workspace metadata and member directory",
            scope2: "Post grounded updates and receive webhook events",
        },
    ]
}

fn app_matches_cat(app: const DirectoryApp&, cat_bit: i64) -> bool {
    if cat_bit == 0 { return app.essential; }
    if cat_bit == -1 { return true; }
    (app.cat_mask & cat_bit) != 0
}

fn app_matches_status(connected: bool, verified: bool, st: AppStatusFilter) -> bool {
    match st {
        All => true,
        Connected => connected,
        NotConnected => !connected,
        VerifiedOnly => verified,
    }
}

fn with_apps(st: AppDirectoryBlock&, apps: const DirectoryApp[:], connected: i64 = 0) {
    st.apps.clear();
    st.apps.append(apps[0..min(48, apps.len)]);
    st.connected_mask = connected;
    st.modal_app_idx = -1;
    st.demo_key.set_text("");
    st.toast_code = 0;
}

fn with_categories(st: AppDirectoryBlock&, cats: const AppCategory[:]) {
    st.cats.resize(2);
    for cat in cats {
        if cat.bit > 0 && st.cats.len < 32 { st.cats.push(cat); }
    }
    st.active_cat_idx = 0;
}

fn connected_count(st: const AppDirectoryBlock&) -> i64 {
    var n: i64 = 0;
    for i in 0..st.apps.len { if (st.connected_mask & (1 << i)) != 0 { n += 1; } }
    n
}

fn category_count(st: const AppDirectoryBlock&, index: i64) -> i64 {
    var n: i64 = 0;
    for app in st.apps { if app_matches_cat(app, st.cats[index].bit) { n += 1; } }
    n
}

fn query(st: const AppDirectoryBlock&) -> const u8[:] {
    let text = st.search.text_value();
    var lo: i64 = 0;
    var hi = text.len;
    while lo < hi && text[lo] <= 32 { lo += 1; }
    while hi > lo && text[hi-1] <= 32 { hi -= 1; }
    text[lo..hi]
}

fn matches_query(st: const AppDirectoryBlock&, app: const DirectoryApp&, q: const u8[:], zh: bool) -> bool {
    if q.len == 0 { return app_matches_cat(app, st.cats[st.active_cat_idx].bit); }
    if kui::contains_ci(app.name, q) || kui::contains_ci(app.vendor, q) ||
       kui::contains_ci(app.desc_en, q) || (zh && kui::contains_ci(app.desc_zh, q)) { return true; }
    for cat in st.cats {
        if cat.bit > 0 && app_matches_cat(app, cat.bit) && kui::contains_ci(cat.id, q) { return true; }
    }
    false
}

fn visible_app_indices(st: const AppDirectoryBlock&, zh: bool) -> i64[>..] {
    let q = st.query();
    var indices: i64[>..] = [];
    for i in 0..st.apps.len {
        let connected = (st.connected_mask & (1 << i)) != 0;
        if app_matches_status(connected, st.apps[i].verified, st.status_filter) && st.matches_query(st.apps[i], q, zh) {
            indices.push(i);
        }
    }
    indices
}

fn toggle_app(st: AppDirectoryBlock&, i: i64) {
    if i < 0 || i >= st.apps.len { return; }
    st.connected_mask ^= 1 << i;
    st.event = AppDirectoryEvent.Toggled;
    st.event_app_idx = i;
    st.toast_timer = kui::ProToastTimer { started: kui_ui::now_secs() };
    st.toast_app_idx = i;
    st.toast_code = if (st.connected_mask & (1 << i)) != 0 { 1 } else { 2 };
}

fn dismiss(st: AppDirectoryBlock&, ui: kui_ui::Ui&) {
    st.modal_app_idx = -1;
    st.demo_key.set_text("");
    ui.clear_focus();
}

fn update_modal(st: AppDirectoryBlock&, ui: kui_ui::Ui&, base: u64) {
    if ui.key_pressed_named("Escape") || ui.was_clicked(kui_ui::eid_child(base, "backdrop")) ||
        ui.was_clicked(kui_ui::eid_hash(str(st.id_str, "-mcls"))) || ui.was_clicked(kui_ui::eid_hash(str(st.id_str, "-mcan"))) {
        st.dismiss(ui);
        return;
    }
    if ui.was_clicked(kui_ui::eid_index(base, 150)) { st.modal_auth = AppAuthKind.OAuth; }
    if ui.was_clicked(kui_ui::eid_index(base, 151)) { st.modal_auth = AppAuthKind.ApiKey; }
    var submit = ui.was_clicked(kui_ui::eid_hash(str(st.id_str, "-mok")));
    if st.modal_auth == AppAuthKind.ApiKey {
        if ui.was_clicked(kui_ui::eid_child(base, "key-field")) { ui.set_focus(st.demo_key.id); }
        // The preview models editing with masked characters only. No token is needed for the local action.
        if kui::edit_input(st.demo_key, ui, true) == kui::EditEvent.Submitted { submit = true; }
    }
    if submit {
        let index = st.modal_app_idx;
        if (st.connected_mask & (1 << index)) == 0 { st.toggle_app(index); }
        st.dismiss(ui);
    }
}

fn update(st: AppDirectoryBlock&, ui: kui_ui::Ui&, base: u64) {
    st.event = AppDirectoryEvent.None;
    st.event_app_idx = -1;
    if st.loading { return; }
    if st.empty || st.apps.len == 0 {
        if ui.was_clicked(kui_ui::eid_hash(str(st.id_str, "-restore"))) {
            st.with_apps(default_apps(), 1);
            st.empty = false;
            st.with_categories(default_categories());
            st.search.set_text("");
            st.status_filter = AppStatusFilter.All;
        }
        return;
    }
    if st.modal_app_idx >= 0 { st.update_modal(ui, base); return; }
    if ui.key_pressed_named("Escape") {
        if st.filter_menu_open { st.filter_menu_open = false; }
        else if ui.is_focused(st.search.id) {
            if st.search.value.len > 0 { st.search.set_text(""); } else { ui.clear_focus(); }
        }
        return;
    }
    if ui.was_clicked(kui_ui::eid_index(base, 2)) { st.filter_menu_open = !st.filter_menu_open; return; }
    if st.filter_menu_open {
        for i in 0..4 {
            if ui.was_clicked(kui_ui::eid_index(base, 10+i)) {
                st.status_filter = status_from_i64(i);
                st.event = AppDirectoryEvent.FilterChanged;
                st.filter_menu_open = false;
                return;
            }
        }
        if ui.clicked_eid != 0 { st.filter_menu_open = false; }
    }
    if ui.was_clicked(kui_ui::eid_child(base, "search-bar")) { ui.set_focus(st.search.id); }
    if ui.was_clicked(kui_ui::eid_index(base, 3)) {
        st.search.set_text("");
        ui.clear_focus();
    }
    if ui.is_focused(st.search.id) {
        let _ = kui::edit_input(st.search, ui);
    } else {
        for ev in ui.events {
            if (ev.kind == kui_ui::UiEventKind.TextInput && ev.codepoint == 47) || ui.key_pressed_named("/") {
                ui.set_focus(st.search.id);
                break;
            }
        }
    }
    if ui.was_clicked(kui_ui::eid_index(base, 1)) {
        st.toast_code = 3;
        st.toast_timer = kui::ProToastTimer { started: kui_ui::now_secs() };
        st.event = AppDirectoryEvent.LearnMoreClicked;
    }
    if ui.was_clicked(kui_ui::eid_hash(str(st.id_str, "-rstf"))) {
        st.search.set_text("");
        st.status_filter = AppStatusFilter.All;
        st.active_cat_idx = 1;
    }
    for i in 0..st.cats.len {
        if (ui.was_clicked(kui_ui::eid_index(base, 20+i)) || (i == 1 && ui.was_clicked(kui_ui::eid_child(base, "browse")))) && st.active_cat_idx != i {
            st.active_cat_idx = i;
            st.event = AppDirectoryEvent.CategorySelected;
        }
    }
    for i in 0..st.apps.len {
        if !ui.was_clicked(kui_ui::eid_index(base, 100+i)) { continue; }
        if (st.connected_mask & (1 << i)) != 0 { st.toggle_app(i); }
        else {
            st.modal_app_idx = i;
            st.modal_auth = st.apps[i].default_auth;
            st.demo_key.set_text("");
            st.event = AppDirectoryEvent.ConnectOpened;
            st.event_app_idx = i;
            ui.clear_focus();
        }
        return;
    }
}

fn header(st: const AppDirectoryBlock&, ui: kui_ui::Ui&, base: u64, single: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let name = if st.title.len > 0 { st.title } else { kui::tr(ui, "Integrations", "集成目录") };
    let caption = if st.subtitle.len > 0 { st.subtitle } else { kui::tr(ui, "Connect the tools your team already works in.", "连接团队日常办公所使用的第三方工具与数据源。") };
    var row = kui_ui::div(ui).w_full().flex_none();
    var info = kui_ui::div(ui).flex_col().gap(4.0).min_w_0();
    if single { row = row.flex_col().gap(6.0); info = info.w_full(); }
    else { row = row.flex_row().items_start().justify_between().gap(24.0); info = info.flex_1(); }
    let link = kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 1)).role(kgpui::Role.Link).tab_index(0)
        .flex_row().items_center().gap(2.0).cursor_pointer().flex_none().focus_ring(p.focus)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Learn more", "了解更多")).text_size(13.0).line_height(20.0).font_medium().text_color(p.accent_info).whitespace_nowrap())
        .child(kui::pro_icon(ui, kui::ProIcon.ExternalArrow, 12.0, p.accent_info));
    info = info.child(kui_ui::text_el(ui, name).text_size(24.0).line_height(32.0).font_semibold().text_color(p.strong))
        .child(kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().gap_x(6.0)
            .child(kui_ui::text_el(ui, caption).text_size(13.0).line_height(20.0).text_color(p.text)).child(link));
    let count = str(st.connected_count(), kui::tr(ui, " connected", " 已连接"));
    row.child(info).child(kui_ui::div(ui).flex_none().mt(if single { 0.0 } else { 6.0 }).h(20.0).flex_row().items_center()
        .child(kui::pro_swap_label(ui, kui_ui::eid_child(base, "count"), count, 13.0, p.muted, true)))
}

fn tools(st: const AppDirectoryBlock&, ui: kui_ui::Ui&, base: u64) -> kui_ui::El {
    let p = kui::pro_palette();
    var field = kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "search-bar")).cursor_text()
        .flex_1().min_w_0().h(32.0).px_pad(10.0).rounded(8.0).bg(p.chip).border_1().border_color(p.line)
        .flex_row().items_center().gap(8.0).child(kui::pro_icon(ui, kui::ProIcon.Search, 14.0, p.muted))
        .child(kui::input_line(ui, st.search, kui::tr(ui, "Search apps...", "搜索集成应用..."), 13.0, 22.0, p.ink, p.muted, p.accent_soft));
    if st.search.value.len > 0 {
        field = field.child(kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 3)).tab_index(0).role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Clear search", "清空搜索")).cursor_pointer().size(22.0).rounded(6.0)
            .hover_bg(p.hover).flex_row().items_center().justify_center().child(kui::pro_icon(ui, kui::ProIcon.Close, 12.0, p.muted)));
    }
    let active = st.status_filter != AppStatusFilter.All;
    let label = if active { status_label(ui, st.status_filter) } else { kui::tr(ui, "Filter", "筛选") };
    let btn = kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 2)).role(kgpui::Role.Button).tab_index(0)
        .h(32.0).px_pad(11.0).rounded(8.0).focus_ring(p.focus).selected(st.filter_menu_open)
        .bg(if active { p.accent_soft } else { p.card })
        .hover_bg(if active { p.accent_info.opacity(0.20) } else { p.chip_hover })
        .border_1().border_color(if active { p.accent_info.opacity(0.28) } else { p.line_strong })
        .flex_row().items_center().gap(6.0).cursor_pointer().flex_none()
        .child(kui::pro_icon(ui, kui::ProIcon.Filter, 13.5, if active { p.accent_info } else { p.muted }))
        .child(kui::pro_swap_label(ui, kui_ui::eid_child(base, "filter-label"), label, 13.0, if active { p.accent_info } else { p.ink }, true));
    kui_ui::div(ui).w_full().flex_none().mt(22.0).flex_row().items_center().gap(8.0).child(field).child(btn)
}

fn filter_menu(st: const AppDirectoryBlock&, ui: kui_ui::Ui&, base: u64, amount: f32, inset: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let trigger = ui.bounds_of(kui_ui::eid_index(base, 2));
    let y = trigger.origin.y - ui.bounds_of(base).origin.y + 38.0;
    var menu = kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "menu")).role(kgpui::Role.Menu)
        .absolute().right(inset).top(y + 5.0 * (1.0-amount)).opacity(amount)
        .w(188.0).p(4.0).rounded(8.0).bg(p.card).border_1().border_color(p.line_strong).shadow_lg().flex_col().gap(1.0);
    for i in 0..4 {
        let filter = status_from_i64(i);
        let checked = st.status_filter == filter;
        var label = kui_ui::text_el(ui, status_label(ui, filter)).text_size(13.0).text_color(p.ink);
        if checked { label = label.font_medium(); }
        let id = kui_ui::eid_index(base, 10+i);
        menu = menu.child(kui_ui::div(ui).id_u64(id).role(kgpui::Role.Button).tab_index(0)
            .selected(checked).w_full().h(28.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).focus_ring(p.focus)
            .cursor_pointer().flex_row().items_center().justify_between().gap(8.0)
            .child(label).child(kui::pro_check_draw(ui, kui_ui::eid_child(id, "check"), checked, 14.0, false, p.accent_info)));
    }
    menu
}

fn navigation(st: const AppDirectoryBlock&, ui: kui_ui::Ui&, base: u64, side: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let id = kui_ui::eid_child(base, "categories");
    let strip = kui_ui::eid_child(id, "strip");
    var nav = kui_ui::div(ui).id_u64(strip).relative().flex_none();
    if side { nav = nav.w(184.0).flex_col().gap(2.0); }
    else { nav = nav.flex_row().items_center().gap(4.0); }
    let selected = kui_ui::eid_index(base, 20+st.active_cat_idx);
    nav = nav.child(kui::pro_pill_indicator(ui, strip, selected, 6.0, p.chip, kgpui::transparent_black(), false));
    for i in 0..st.cats.len {
        let cat = st.cats[i];
        let active = i == st.active_cat_idx;
        let label = kui::tr(ui, cat.label_en, cat.label_zh);
        var name = kui_ui::text_el(ui, label).text_size(13.0).text_color(if active { p.ink } else { p.text }).whitespace_nowrap();
        if active { name = name.font_medium(); }
        if side { name = name.flex_1().min_w_0().truncate(); }
        var item = kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 20+i)).role(kgpui::Role.Tab).tab_index(0)
            .aria_label(str(label, " (", st.category_count(i), ")")).selected(active).flex_none()
            .h(28.0).px_pad(8.0).rounded(6.0).focus_ring(p.focus).cursor_pointer()
            .hover_bg(if active { kgpui::transparent_black() } else { p.hover }).flex_row().items_center().gap(8.0)
            .child(kui::pro_icon(ui, cat.icon, 13.5, if active { p.ink } else { p.muted })).child(name);
        if side { item = item.w_full().child(kui_ui::text_el(ui, str(st.category_count(i))).text_size(12.0).text_color(p.faint)); }
        nav = nav.child(item);
    }
    if side { return nav; }
    kui_ui::div(ui).id_u64(id).w_full().h(30.0).pb(2.0).overflow_x_scroll().flex_none().flex_row().child(nav)
}

fn connect_button(st: const AppDirectoryBlock&, ui: kui_ui::Ui&, base: u64, index: i64) -> kui_ui::El {
    let p = kui::pro_palette();
    let id = kui_ui::eid_index(base, 100 + index);
    let connected = (st.connected_mask & (1 << index)) != 0;
    let hover = kui::pro_snappy(ui, kui_ui::eid_child(id, "hover"), ui.is_hovered(id) && st.modal_app_idx < 0);
    let press = kui::pro_snappy(ui, kui_ui::eid_child(id, "press"), ui.is_pressed(id));
    let t = kui::pro_phase(ui, kui_ui::eid_child(id, "connected"), connected, 0.24, 0.24);
    let bg = kui::pro_mix_color(kui::pro_mix_color(p.card, p.chip_hover, hover), kui::pro_mix_color(p.green_soft, p.red_soft, hover), t);
    let edge = kui::pro_mix_color(p.line_strong, kui::pro_mix_color(p.green.opacity(0.24), p.red.opacity(0.28), hover), t);
    let fg = kui::pro_mix_color(p.ink, kui::pro_mix_color(p.green_ink, p.red_ink, hover), t);
    let action = if connected { kui::tr(ui, "Disconnect", "断开连接") } else { kui::tr(ui, "Connect", "连接") };
    let label = if connected && hover <= 0.45 { kui::tr(ui, "Connected", "已连接") } else { action };
    var btn = kui_ui::div(ui).id_u64(id).role(kgpui::Role.Button).aria_label(str(action, " ", st.apps[index].name))
        .tab_index(0).focus_ring(p.focus).cursor_pointer().relative().top(0.5 * press)
        .h(28.0).px_pad(9.0).rounded(8.0).bg(bg).border_1().border_color(edge).flex_none().flex_row().items_center().gap(6.0);
    if connected || t > 0.01 {
        btn = btn.child(kui_ui::div(ui).relative().size(14.0).flex_row().items_center().justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.Link, 12.0, fg).opacity(t * (1.0 - hover)))
            .child(kui::pro_icon(ui, kui::ProIcon.Close, 12.5, fg).absolute().left(0.75).top(0.75).opacity(t * hover)));
    }
    btn.child(kui::pro_swap_label(ui, kui_ui::eid_child(id, "label"), label, 12.5, fg, true))
}

fn card(st: const AppDirectoryBlock&, ui: kui_ui::Ui&, base: u64, index: i64) -> kui_ui::El {
    let p = kui::pro_palette();
    let app = st.apps[index];
    let id = kui_ui::eid_child(kui_ui::eid_child(base, "card"), app.id);
    let hover = kui::pro_snappy(ui, kui_ui::eid_child(id, "hover"), st.modal_app_idx < 0 && (ui.is_hovered(id) || ui.is_hovered(kui_ui::eid_index(base, 100 + index))));
    var name = kui_ui::div(ui).flex_row().items_center().gap(4.0).min_w_0()
        .child(kui_ui::text_el(ui, app.name).text_size(13.0).line_height(20.0).font_medium().text_color(p.strong).truncate());
    if app.verified { name = name.child(kui_ui::svg_el(ui, VERIFIED_ROSETTE_SVG, 13.5, 24.0, p.accent_info).flex_none()); }
    let top = kui_ui::div(ui).w_full().min_w_0().flex_row().gap(10.0).items_center()
        .child(kui::pro_app_tile(ui, app.name, 34.0))
        .child(kui_ui::div(ui).flex_1().min_w_0().flex_col().child(name)
            .child(kui_ui::text_el(ui, app.vendor).text_size(12.0).line_height(16.0).text_color(p.muted).truncate()));
    let body = kui_ui::div(ui).relative().top(-0.6 * hover).flex_1().min_w_0().flex_col().justify_between()
        .child(kui_ui::div(ui).w_full().flex_col().child(top)
            .child(kui_ui::text_el(ui, kui::tr(ui, app.desc_en, app.desc_zh)).w_full().mt(12.0).mb(16.0)
                .min_h(40.0).text_size(13.0).line_height(20.0).text_color(p.text)))
        .child(kui_ui::div(ui).flex_row().child(st.connect_button(ui, base, index)));
    kui_ui::div(ui).id_u64(id).flex_1().min_w_0().rounded(8.0).p(15.0)
        .bg(kui::pro_mix_color(p.card, p.ink, 0.018 * hover)).border_1().border_color(kui::pro_mix_color(p.line, p.line_strong, hover))
        .flex_col().child(body)
}

fn discover(st: const AppDirectoryBlock&, ui: kui_ui::Ui&, base: u64) -> kui_ui::El {
    let p = kui::pro_palette();
    var stack = kui_ui::div(ui).flex_none().flex_row().items_center();
    for app in ["Gmail", "Google Drive", "Supabase"] {
        stack = stack.child(kui_ui::div(ui).ml(if app == "Gmail" { 0.0 } else { -6.0 }).p(1.5).rounded(7.0).bg(p.card)
            .child(kui::pro_app_tile(ui, app, 24.0)));
    }
    let caption = if ui.chinese { str("探索全部 ", st.apps.len, " 款集成应用") } else { str("Explore ", max(1, st.apps.len - st.category_count(0)), " more integrations") };
    let browse = kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "browse")).tab_index(0).role(kgpui::Role.Button)
        .h(28.0).pl(10.0).pr(8.0).rounded(8.0).focus_ring(p.focus).cursor_pointer().hover_bg(p.chip_hover).border_1().border_color(p.line_strong)
        .flex_row().items_center().gap(4.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Browse all", "查看全部")).text_size(12.5).font_medium().text_color(p.ink))
        .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 13.0, p.muted));
    kui_ui::div(ui).flex_1().min_w_0().p(16.0).rounded(8.0).border_1().border_color(p.line).bg(p.card).flex_col().justify_between()
        .child(kui_ui::div(ui).flex_col().gap(10.0)
            .child(kui_ui::div(ui).flex_row().items_center().justify_between().gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "More in directory", "更多目录集成")).text_size(13.0).font_medium().text_color(p.strong)).child(stack))
            .child(kui_ui::text_el(ui, caption).text_size(13.0).line_height(20.0).text_color(p.text)))
        .child(kui_ui::div(ui).flex_row().mt(16.0).child(browse))
}

fn results(st: const AppDirectoryBlock&, ui: kui_ui::Ui&, base: u64, cols: i64) -> kui_ui::El {
    let p = kui::pro_palette();
    let ids = st.visible_app_indices(ui.chinese);
    let cat = st.cats[st.active_cat_idx];
    let searching = st.query().len > 0;
    let extra = !searching && st.active_cat_idx == 0 && st.status_filter == AppStatusFilter.All && ids.len > 0;
    let total = ids.len + (if extra { 1 } else { 0 });
    var grid = kui_ui::div(ui).w_full().flex_col().gap(12.0);
    if total == 0 {
        let reset, _ = kui::pro_btn(ui, str(st.id_str, "-rstf"), kui::tr(ui, "Reset filters", "重置筛选"), kui::ProBtnStyle.Secondary, 28.0);
        grid = grid.rounded(8.0).bg(p.subtle).border_1().border_color(p.line).items_center().pb(22.0)
            .child(kui::pro_empty_state(ui, kui::ProIcon.Search, kui::tr(ui, "No matching apps", "没有匹配的集成应用"),
                kui::tr(ui, "Try clearing the search query or switching to All apps.", "请尝试清空搜索关键词或切换至“全部应用”查看。")))
            .child(reset);
    }
    var start: i64 = 0;
    while start < total {
        var row = kui_ui::div(ui).w_full().flex_row().items_stretch().gap(12.0);
        for i in 0..cols {
            let pos = start+i;
            var cell = kui_ui::div(ui).flex_1().min_w_0().flex_col();
            if pos < ids.len { cell = cell.child(st.card(ui, base, ids[pos])); }
            else if pos == ids.len && extra { cell = cell.child(st.discover(ui, base)); }
            row = row.child(cell);
        }
        grid = grid.child(row);
        start += cols;
    }
    let title = if searching { kui::tr(ui, "Search results", "搜索结果") } else { kui::tr(ui, cat.label_en, cat.label_zh) };
    let key = st.active_cat_idx * 4 + status_to_i64(st.status_filter);
    var main = kui_ui::div(ui).min_w_0().flex_col().gap(12.0);
    if cols == 3 { main = main.flex_1(); } else { main = main.w_full().flex_none(); }
    main.child(kui_ui::div(ui).h(21.0).flex_row().items_center().gap(6.0)
            .child(kui::pro_swap_label(ui, kui_ui::eid_child(base, "heading"), title, 13.0, p.strong, true))
            .child(kui::pro_swap_label(ui, kui_ui::eid_child(base, "visible-count"), str(ids.len), 12.0, p.muted)))
        .child(kui::pro_view_transition(ui, kui_ui::eid_child(base, "grid"), key, grid))
}

fn auth_body(st: const AppDirectoryBlock&, ui: kui_ui::Ui&, base: u64) -> kui_ui::El {
    let p = kui::pro_palette();
    let app = st.apps[st.modal_app_idx];
    if st.modal_auth == AppAuthKind.OAuth {
        var scopes = kui_ui::div(ui).w_full().flex_col().gap(6.0);
        for i in 0..2 {
            let scope = if i == 0 { app.scope1 } else { app.scope2 };
            if scope.len == 0 { continue; }
            scopes = scopes.child(kui_ui::div(ui).w_full().flex_row().items_start().gap(8.0)
                .child(kui::pro_check_draw(ui, kui_ui::eid_index(base, 175+i), true, 14.0, false, p.green).mt(2.0))
                .child(kui_ui::text_el(ui, scope).flex_1().min_w_0().text_size(12.5).line_height(18.0).text_color(p.text)));
        }
        return kui_ui::div(ui).w_full().mt(14.0).p(12.0).rounded(8.0).bg(p.subtle).border_1().border_color(p.line).flex_col().gap(8.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Requested permissions", "请求的工作区权限")).text_size(11.5).line_height(17.0).font_medium().text_color(p.muted))
            .child(scopes);
    }
    kui_ui::div(ui).w_full().mt(14.0).flex_col().gap(6.0).min_h(85.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Secret token or API key", "安全密钥或访问令牌")).text_size(12.0).line_height(18.0).font_medium().text_color(p.ink))
        .child(kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "key-field")).w_full().h(34.0).px_pad(10.0).rounded(8.0)
            .bg(p.subtle).border_1().border_color(p.line_strong).cursor_text().flex_row().items_center().gap(8.0)
            .child(kui::pro_icon(ui, kui::ProIcon.KeyLock, 14.0, p.muted))
            .child(kui::input_line(ui, st.demo_key, kui::tr(ui, "Enter a demo token...", "输入演示密钥…"), 13.0, 22.0, p.ink, p.muted, p.accent_soft)))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Demo only. Do not enter a real API key.", "仅供演示，请勿输入真实密钥。")).text_size(11.5).line_height(17.0).text_color(p.muted))
}

fn modal(st: const AppDirectoryBlock&, ui: kui_ui::Ui&, base: u64, t: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let app = st.apps[st.modal_app_idx];
    let oauth = st.modal_auth == AppAuthKind.OAuth;
    let index: i64 = if oauth { 0 } else { 1 };
    let track = kui_ui::eid_child(base, "auth");
    var tabs = kui_ui::div(ui).id_u64(track).relative().w_full().p(2.0).mt(14.0).rounded(8.0).bg(p.chip).flex_row()
        .child(kui::pro_pill_indicator(ui, track, kui_ui::eid_index(base, 150+index), 6.0, if p.dark { kui_ui::rgb(0x2c2c2e) } else { kgpui::white() }, p.line, true));
    for i in 0..2 {
        let label = if i == 0 { kui::tr(ui, "OAuth 2.0", "OAuth 授权") } else { kui::tr(ui, "API Key", "API 密钥") };
        tabs = tabs.child(kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 150+i)).role(kgpui::Role.Tab).tab_index(0).selected(i == index)
            .flex_1().h(26.0).rounded(6.0).hover_bg(if i == index { kgpui::transparent_black() } else { p.hover }).focus_ring(p.focus)
            .flex_row().items_center().justify_center().cursor_pointer()
            .child(kui_ui::text_el(ui, label).text_size(12.5).font_medium().text_color(if i == index { p.ink } else { p.text })));
    }
    let close, _ = kui::pro_icon_btn(ui, str(st.id_str, "-mcls"), kui::ProIcon.Close, kui::tr(ui, "Close dialog", "关闭弹窗"), 28.0);
    let cancel, _ = kui::pro_btn(ui, str(st.id_str, "-mcan"), kui::tr(ui, "Cancel", "取消"), kui::ProBtnStyle.Secondary, 28.0);
    let action = if oauth { str(kui::tr(ui, "Authorize ", "授权连接 "), app.name) } else { str(kui::tr(ui, "Save & connect", "保存并连接")) };
    let confirm, _ = kui::pro_btn_icon(ui, str(st.id_str, "-mok"), kui::ProIcon.Check, action, kui::ProBtnStyle.Primary, 28.0);
    let name = str(kui::tr(ui, "Connect ", "连接 "), app.name);
    let title = kui_ui::div(ui).w_full().flex_row().items_center().gap(12.0)
        .child(kui::pro_app_tile(ui, app.name, 38.0))
        .child(kui_ui::div(ui).flex_1().min_w_0().flex_col()
            .child(kui_ui::text_el(ui, name).text_size(15.0).line_height(25.0).font_medium().text_color(p.strong).truncate())
            .child(kui_ui::text_el(ui, app.vendor).text_size(12.0).line_height(18.0).text_color(p.muted).truncate()))
        .child(close);
    let dialog = kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "dialog")).role(kgpui::Role.Dialog).aria_label(name)
        .relative().top(8.0 * (1.0-t)).opacity(t).w(min(400.0, ui.viewport_w - 32.0)).flex_none().p(20.0).rounded(8.0)
        .bg(p.card).border_1().border_color(p.line_strong).shadow_lg().flex_col()
        .child(title).child(tabs)
        .child(kui::pro_view_transition(ui, kui_ui::eid_child(base, "auth-body"), index, st.auth_body(ui, base)))
        .child(kui_ui::div(ui).w_full().mt(18.0).flex_row().justify_end().items_center().gap(8.0).child(cancel).child(confirm));
    kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "backdrop")).absolute().inset_0()
        .bg(kgpui::hsla(0.0, 0.0, 0.0, (if p.dark { 0.56 } else { 0.32 }) * t))
        .p(16.0).flex_row().items_center().justify_center().child(dialog)
}

fn skeleton(ui: kui_ui::Ui&, cols: i64) -> kui_ui::El {
    let p = kui::pro_palette();
    let motion = !ui.reduced_motion && !kui::disabled_motion();
    let phase = if motion { (kui_ui::now_secs() % 1.4) as f32 / 1.4 } else { 0.0 };
    if motion { ui.request_animation_frame(); }
    var rows = kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(12.0);
    for r in 0..2 {
        var row = kui_ui::div(ui).w_full().flex_row().gap(12.0);
        for c in 0..cols {
            let a = if motion { 0.8 + 0.2 * cos((phase + (r*cols+c)*0.1)*6.2831853) } else { 1.0 };
            row = row.child(kui_ui::div(ui).flex_1().min_w_0().rounded(8.0).p(16.0).bg(p.card).border_1().border_color(p.line)
                .flex_col().gap(12.0).opacity(a)
                .child(kui_ui::div(ui).flex_row().items_center().gap(10.0).child(kui::pro_skeleton_bar(ui, 32.0, 32.0))
                    .child(kui_ui::div(ui).flex_col().gap(5.0).child(kui::pro_skeleton_bar(ui, 88.0, 13.0)).child(kui::pro_skeleton_bar(ui, 64.0, 10.0))))
                .child(kui::pro_skeleton_bar(ui, 150.0, 12.0)).child(kui::pro_skeleton_bar(ui, 72.0, 26.0)));
        }
        rows = rows.child(row);
    }
    var body = kui_ui::div(ui).w_full().flex_row().gap(24.0);
    if cols == 3 {
        var side = kui_ui::div(ui).w(184.0).flex_col().gap(6.0);
        for i in 0..7 { side = side.child(kui::pro_skeleton_bar(ui, 154.0, 24.0)); }
        body = body.child(side);
    }
    kui_ui::div(ui).w_full().py_pad(8.0).flex_col().gap(20.0)
        .child(kui_ui::div(ui).w_full().flex_row().justify_between().child(kui::pro_skeleton_bar(ui, 160.0, 22.0)).child(kui::pro_skeleton_bar(ui, 80.0, 14.0)))
        .child(kui::pro_skeleton_bar(ui, 320.0, 32.0)).child(body.child(rows))
}

fn render(st: AppDirectoryBlock&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(st.id_str);
    let side = ui.viewport_w > 960.0;
    let single = ui.viewport_w <= 560.0;
    let cols: i64 = if side { 3 } else if single { 1 } else { 2 };
    st.update(ui, base);
    if st.loading { return skeleton(ui, cols); }
    if st.empty || st.apps.len == 0 {
        let restore, _ = kui::pro_btn(ui, str(st.id_str, "-restore"), kui::tr(ui, "Load default directory", "载入默认集成目录"));
        return kui_ui::div(ui).w_full().flex_col().items_center().pb(24.0).rounded(8.0).bg(p.panel).border_1().border_color(p.line)
            .child(kui::pro_empty_state(ui, kui::ProIcon.Grid, kui::tr(ui, "No integrations available", "暂无可用集成应用"),
                kui::tr(ui, "Add apps to the directory so workspace members can connect their tools.", "请先添加应用，以便工作区成员连接常用工具。")))
            .child(restore);
    }
    let inset = if single { 16.0 } else { 36.0 };
    var body = kui_ui::div(ui).w_full().flex_none();
    if side { body = body.mt(24.0).flex_row().items_start().gap(32.0); }
    else { body = body.mt(18.0).flex_col().gap(16.0); }
    body = body.child(st.navigation(ui, base, side)).child(st.results(ui, base, cols));
    var root = kui_ui::div(ui).id_u64(base).relative().w_full().min_w_0().flex_none()
        .px_pad(inset).py_pad(if single { 20.0 } else { 32.0 }).flex_col()
        .child(st.header(ui, base, single)).child(st.tools(ui, base)).child(body);
    let menu_t = kui::pro_phase(ui, kui_ui::eid_child(base, "menu-presence"), st.filter_menu_open, 0.20, 0.15);
    if menu_t > 0.001 || st.filter_menu_open { root = root.child(st.filter_menu(ui, base, menu_t, inset)); }
    let modal_t = kui::pro_phase(ui, kui_ui::eid_child(base, "modal-presence"), st.modal_app_idx >= 0, 0.22, 0.0);
    if st.modal_app_idx >= 0 { root = root.child(st.modal(ui, base, kui::pro_ease(modal_t))); }
    if st.toast_code > 0 {
        let name = if st.toast_app_idx < st.apps.len { st.apps[st.toast_app_idx].name } else { "" };
        let msg = if st.toast_code == 1 { str(kui::tr(ui, "Connected ", "已连接 "), name) }
            else if st.toast_code == 2 { str(kui::tr(ui, "Disconnected ", "已断开 "), name) }
            else { str(kui::tr(ui, "Demo only. No credentials are saved.", "仅供演示，不保存凭证。")) };
        root = root.child(kui::pro_timed_toast(ui, kui_ui::eid_child(base, "toast"), st.toast_timer, msg));
    }
    root
}

var previews: AppDirectoryBlock[24] = [AppDirectoryBlock { id_str: "app-directory" }; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let st .= previews[ui.preview_slot];
    if kui_ui::begin_demo(ui, "demo:app-directory:session") { st = new(); }
    st.render(ui)
}
