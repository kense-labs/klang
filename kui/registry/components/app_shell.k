// Collapsible application frame with workspace sidebar, command search, and tabbed work area.
// Exact pure-K source-to-source port of KUI registry/src/components/app_shell.rs.
// Supports both Inset (rounded panels on a tinted stage) and Flat (edge-to-edge columns split
// by hairlines) layouts, collapsible 48px icon rail, workspace/user popovers, command palette,
// multi-tab work area (NewTab, Terminal, Browser, Notes, Document, Sheet), and 5 canonical presets.

namespace kui;

import std;
import engine.color;
import engine.motion;
import engine.text;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import .pro_chrome;

// Visual framing mode of AppShell.
enum AppShellLayout {
    Inset,
    Flat,
}

// Built-in sidebar navigation presets used across KUI Pro screens.
enum AppShellPreset {
    Chat,
    Agent,
    Settings,
    Issues,
    Crm,
}

// One clickable row in the AppShell sidebar (preserved contract for all 38 Pro screens).
struct ShellNavItem {
    id: const u8[:],
    label: const u8[:],
    icon: ProIcon = ProIcon.Grid,
    badge: const u8[:] = "",
}

// Titled or untitled section of ShellNavItem entries in the sidebar.
struct ShellNavGroup {
    heading: const u8[:] = "",
    start_idx: i64 = 0,
    count: i64 = 0,
}

// Built-in artifact or tool tab kinds inside the right-hand work area.
enum WorkTabKind {
    NewTab,
    Terminal,
    Browser,
    Notes,
    Document,
    Sheet,
}

// One open tab in the AppShell work area.
struct WorkTab {
    id: const u8[:],
    title: const u8[:],
    icon: ProIcon = ProIcon.Globe,
    kind: WorkTabKind = WorkTabKind.NewTab,
    doc_key: const u8[:] = "",
}

// Events emitted by AppShell when the user navigates or toggles areas.
enum AppShellEvent {
    None,
    Navigate,
    Back,
    OpenTool,
    SidebarCollapsed,
    PanelOpen,
}

enum DragEdge {
    Left,
    Right,
}

// Interactive state and layout configuration for AppShell.
struct AppShell {
    id_str: const u8[:],
    layout: AppShellLayout = AppShellLayout.Inset,
    preset: AppShellPreset = AppShellPreset.Chat,
    workspace_idx: i64 = 0, // 0=Acme, 1=Fieldwork, 2=Northwind
    active_nav: i64 = 0,
    side_cards: bool = true,
    news_count: i64 = 2,
    guide_open: bool = false,
    guide_mask: i64 = 1, // bit 0..3: Create workspace initially checked (13% done)
    ws_menu_open: bool = false,
    user_menu_open: bool = false,
    cmd_open: bool = false,
    sidebar_collapsed: bool = false,
    sidebar_width: f32 = 248.0,
    mobile_side_open: bool = false,
    has_work_area: bool = true,
    panel_open: bool = true,
    panel_width: f32 = 310.0,
    panel_dragging: bool = false, panel_drag_x: f32 = 0.0, panel_start: f32 = 360.0,
    // Up to 5 open tabs encoded by tool slot ids (0=new-tab, 1=terminal, 2=browser, 3=notes, 4=geo, 5=tokens, 6=checklist, 7=budget)
    tab_slots: i64[5] = [0, -1, -1, -1, -1],
    tab_count: i64 = 1,
    active_tab: i64 = 0,
    doc_check_mask: i64 = 3, // checklist items state
}

// Render full KUI Pro AppShell (sidebar + header + body). Returns (El, clicked_nav_idx or -1).
// Preserved exact public signature used by all 38 Pro screens.
fn render_app_shell(
    ui: kui_ui::Ui&,
    shell_id: const u8[:],
    workspace: const u8[:],
    nav_items: const ShellNavItem[:],
    active_idx: i64&,
    sidebar_open: bool&,
    content: kui_ui::El,
    flat: bool = false,
) -> kui_ui::El, i64 {
    let p = pro_palette();
    let r = surface_radius();
    let rm = disabled_motion();
    let base = kui_ui::eid_hash(shell_id);
    let persist_id = kui_ui::eid_child(base, "shell-persist");
    let toggle_id = kui_ui::eid_child(base, "sidebar-toggle");
    let expand_id = kui_ui::eid_child(base, "sidebar-expand");

    // Persist active_idx & sidebar_open inside Ui so all 38 Pro Screens retain sidebar state even in stateless demos
    {
        let ps .= ui.state_of(persist_id);
        if !ps.initialized {
            ps.initialized = true;
            ps.int_val = active_idx;
            ps.bool_val = sidebar_open;
            ps.primary_slide.reset(if sidebar_open { 1.0 } else { 0.0 });
        } else {
            active_idx = ps.int_val;
            sidebar_open = ps.bool_val;
        }
    }

    if ui.was_clicked(toggle_id) || ui.was_clicked(expand_id) {
        sidebar_open = !sidebar_open;
    }

    var clicked_nav: i64 = -1;
    for i in 0..nav_items.len {
        let nid = kui_ui::eid_child(base, nav_items[i].id);
        if ui.was_clicked(nid) {
            active_idx = i;
            clicked_nav = i;
        }
    }

    var open_t: f32 = if sidebar_open { 1.0 } else { 0.0 };
    var anim = false;
    {
        let ps .= ui.state_of(persist_id);
        ps.int_val = active_idx;
        ps.bool_val = sidebar_open;
        ps.primary_slide.duration(if sidebar_open { 1.0 } else { 0.0 }, 0.24, rm);
        let ov, oa = ps.primary_slide.value(rm);
        open_t = kui_ui::clamp01(ov);
        anim = oa;
    }
    if anim { ui.request_animation_frame(); }

    var shell = kui_ui::div(ui)
        .size_full()
        .flex_row()
        .bg(p.page);

    if open_t > 0.02 {
        var side = kui_ui::div(ui)
            .w(212.0 * open_t)
            .h_full()
            .min_h(0.0)
            .flex_none()
            .overflow_hidden()
            .opacity(open_t)
            .flex_col()
            .gap(4.0)
            .p(12.0)
            .bg(if flat { p.side_tint } else { p.page })
            .when(flat) { it.border_r_1().border_color(p.line) }
            .child(
                kui_ui::div(ui)
                    .flex_none()
                    .flex_row().items_center().justify_between().pb(10.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_1().min_w(0.0)
                            .flex_row().items_center().gap(8.0)
                            .child(pro_person_avatar(ui, workspace, 22.0, true))
                            .child(kui_ui::text_el(ui, workspace).flex_1().min_w(0.0).text_size(14.0).font_semibold().text_color(p.ink).truncate())
                    )
                    .child(
                        kui_ui::div(ui)
                            .id_u64(toggle_id)
                            .role(kgpui::Role.Button)
                            .aria_label(tr(ui, "Toggle sidebar", "切换侧边栏"))
                            .tab_index(0)
                            .size(28.0)
                            .flex_none()
                            .flex_row().items_center().justify_center()
                            .rounded(7.0)
                            .hover_bg(p.hover)
                            .cursor_pointer()
                            .child(pro_icon(ui, ProIcon.SidebarLeft, 15.0, p.muted))
                    )
            );

        var nav_scroll = kui_ui::div(ui)
            .flex_1()
            .min_h(0.0)
            .w_full()
            .overflow_y_scroll()
            .flex_col()
            .gap(4.0);

        for i in 0..nav_items.len {
            let item = nav_items[i];
            let nid = kui_ui::eid_child(base, item.id);
            let is_act = active_idx == i;
            var row = kui_ui::div(ui)
                .id_u64(nid)
                .role(kgpui::Role.Button)
                .aria_label(item.label)
                .tab_index(0)
                .selected(is_act)
                .flex_none()
                .h(30.0)
                .px_pad(8.0)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(6.0)
                .rounded(8.0)
                .bg(if is_act { p.select } else { kgpui::transparent_black() })
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(
                    kui_ui::div(ui)
                        .flex_1().min_w(0.0)
                        .flex_row().items_center().gap(8.0)
                        .child(pro_icon(ui, item.icon, 15.0, if is_act { p.ink } else { p.muted }))
                        .child(kui_ui::text_el(ui, item.label).flex_1().min_w(0.0).text_size(13.0).font_medium().text_color(if is_act { p.ink } else { p.text }).truncate())
                );
            if !is_act {
                row = row.hover_bg(p.hover);
            }
            if item.badge.len > 0 {
                row = row.child(
                    kui_ui::div(ui)
                        .flex_none().px_pad(6.0).h(18.0).rounded_full().bg(p.chip)
                        .flex_row().items_center().justify_center()
                        .child(kui_ui::text_el(ui, item.badge).text_size(11.0).text_color(p.faint).whitespace_nowrap())
                );
            }
            nav_scroll = nav_scroll.child(row);
        }
        side = side.child(nav_scroll);
        shell = shell.child(side);
    }

    var main_pane = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .h_full()
        .flex_col()
        .bg(p.panel);
    if !flat {
        main_pane = main_pane.m(8.0).rounded(12.0).border_1().border_color(p.line).overflow_hidden();
    }
    if !sidebar_open {
        main_pane = main_pane.child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row().items_center().gap(8.0).px_pad(12.0).py_pad(8.0).border_b_1().border_color(p.line)
                .child(
                    kui_ui::div(ui)
                        .id_u64(expand_id)
                        .role(kgpui::Role.Button)
                        .aria_label(tr(ui, "Expand sidebar", "展开侧边栏"))
                        .tab_index(0)
                        .size(28.0)
                        .flex_none()
                        .flex_row().items_center().justify_center()
                        .rounded(7.0)
                        .hover_bg(p.hover)
                        .cursor_pointer()
                        .child(pro_icon(ui, ProIcon.SidebarLeft, 15.0, p.muted))
                )
                .child(kui_ui::text_el(ui, workspace).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
        );
    }
    main_pane = main_pane.child(content);
    shell = shell.child(main_pane);
    return shell, clicked_nav;
}

// --- Full upstream AppShell helpers & interactive demo ---

fn workspace_name(idx: i64) -> const u8[:] {
    if idx == 1 { return "Fieldwork"; }
    if idx == 2 { return "Northwind"; }
    "Acme"
}

fn workspace_letter(idx: i64) -> const u8[:] {
    if idx == 1 { return "F"; }
    if idx == 2 { return "N"; }
    "A"
}

fn preset_user_email(preset: AppShellPreset) -> const u8[:] {
    match preset {
        Agent => "alex@fieldwork.co",
        _ => "alex@acme.ai",
    }
}

fn work_tab_title(ui: const kui_ui::Ui&, slot: i64) -> const u8[:] {
    if slot == 1 { return "Terminal"; }
    if slot == 2 { return "Browser"; }
    if slot == 3 { return tr(ui, "Notes", "笔记"); }
    if slot == 4 { return "GEO: Generative Engine..."; }
    if slot == 5 { return "Design tokens – naming"; }
    if slot == 6 { return "Q3 launch checklist"; }
    if slot == 7 { return "Q3 launch budget"; }
    tr(ui, "New tab", "新标签页")
}

fn work_tab_icon(slot: i64) -> ProIcon {
    if slot == 1 { return ProIcon.Terminal; }
    if slot == 2 { return ProIcon.Globe; }
    if slot == 3 { return ProIcon.Note; }
    if slot == 4 || slot == 5 { return ProIcon.PageDoc; }
    if slot == 6 || slot == 7 { return ProIcon.ClipboardDoc; }
    ProIcon.Globe
}

fn open_work_slot(sh: AppShell&, slot: i64) {
    // Focus existing tab if already open
    for i in 0..sh.tab_count {
        if sh.tab_slots[i] == slot {
            sh.active_tab = i;
            sh.panel_open = true;
            return;
        }
    }
    // Replace active tab if it is a blank NewTab
    if sh.active_tab >= 0 && sh.active_tab < sh.tab_count && sh.tab_slots[sh.active_tab] == 0 {
        sh.tab_slots[sh.active_tab] = slot;
        sh.panel_open = true;
        return;
    }
    if sh.tab_count < 5 {
        sh.tab_slots[sh.tab_count] = slot;
        sh.active_tab = sh.tab_count;
        sh.tab_count += 1;
    } else {
        sh.tab_slots[sh.active_tab] = slot;
    }
    sh.panel_open = true;
}

fn add_blank_tab(sh: AppShell&) {
    if sh.tab_count < 5 {
        sh.tab_slots[sh.tab_count] = 0;
        sh.active_tab = sh.tab_count;
        sh.tab_count += 1;
    } else {
        sh.tab_slots[4] = 0;
        sh.active_tab = 4;
    }
    sh.panel_open = true;
}

fn close_work_tab(sh: AppShell&, idx: i64) {
    if idx < 0 || idx >= sh.tab_count { return; }
    for i in idx..(sh.tab_count - 1) {
        sh.tab_slots[i] = sh.tab_slots[i + 1];
    }
    sh.tab_slots[sh.tab_count - 1] = -1;
    sh.tab_count -= 1;
    if sh.tab_count <= 0 {
        sh.panel_open = false;
        sh.tab_slots[0] = 0;
        sh.tab_count = 1;
        sh.active_tab = 0;
    } else if sh.active_tab >= sh.tab_count {
        sh.active_tab = sh.tab_count - 1;
    }
}

fn app_shell_new(id_str: const u8[:] = "app-shell", layout: AppShellLayout = AppShellLayout.Inset) -> AppShell {
    AppShell {
        id_str: id_str,
        layout: layout,
        preset: AppShellPreset.Chat,
        workspace_idx: 0,
        active_nav: 0,
        side_cards: true,
        news_count: 2,
        guide_open: false,
        guide_mask: 1,
        ws_menu_open: false,
        user_menu_open: false,
        cmd_open: false,
        sidebar_collapsed: false,
        sidebar_width: 248.0,
        has_work_area: true,
        panel_open: true,
        panel_width: 310.0,
        tab_slots: [0, -1, -1, -1, -1],
        tab_count: 1,
        active_tab: 0,
        doc_check_mask: 3,
    }
}

fn build_preset_nav(
    ui: const kui_ui::Ui&,
    preset: AppShellPreset,
    items: ShellNavItem[>..]&,
    groups: ShellNavGroup[>..]&,
) {
    match preset {
        Chat => {
            items.push(ShellNavItem { id: "new-chat", label: tr(ui, "New chat", "新建对话"), icon: ProIcon.NewChat, badge: "" });
            items.push(ShellNavItem { id: "folders", label: tr(ui, "Folders", "文件夹"), icon: ProIcon.Folder, badge: "" });
            items.push(ShellNavItem { id: "integrations", label: tr(ui, "Integrations", "集成"), icon: ProIcon.Grid, badge: "" });
            groups.push(ShellNavGroup { heading: "", start_idx: 0, count: 3 });

            items.push(ShellNavItem { id: "q3", label: tr(ui, "Q3 Campaign", "Q3 推广活动"), icon: ProIcon.ProjectFolder, badge: "" });
            items.push(ShellNavItem { id: "brand", label: tr(ui, "Brand assets", "品牌资产"), icon: ProIcon.ProjectFolder, badge: "" });
            items.push(ShellNavItem { id: "hiring", label: tr(ui, "Hiring", "团队招新"), icon: ProIcon.ProjectFolder, badge: "" });
            items.push(ShellNavItem { id: "research", label: tr(ui, "Research", "研究"), icon: ProIcon.ProjectFolder, badge: "" });
            groups.push(ShellNavGroup { heading: tr(ui, "Projects", "项目"), start_idx: 3, count: 4 });
        },
        Agent => {
            items.push(ShellNavItem { id: "thread", label: tr(ui, "Thread", "会话"), icon: ProIcon.Thread, badge: "" });
            items.push(ShellNavItem { id: "inbox", label: tr(ui, "Inbox", "收件箱"), icon: ProIcon.Inbox, badge: "5" });
            items.push(ShellNavItem { id: "tasks", label: tr(ui, "Tasks", "任务"), icon: ProIcon.Tasks, badge: "" });
            items.push(ShellNavItem { id: "memory", label: tr(ui, "Memory", "记忆"), icon: ProIcon.Memory, badge: "" });
            groups.push(ShellNavGroup { heading: "", start_idx: 0, count: 4 });

            items.push(ShellNavItem { id: "schedules", label: tr(ui, "Schedules", "定时计划"), icon: ProIcon.Calendar, badge: "" });
            items.push(ShellNavItem { id: "activity", label: tr(ui, "Activity", "活动记录"), icon: ProIcon.Activity, badge: "" });
            items.push(ShellNavItem { id: "usage", label: tr(ui, "Usage", "用量统计"), icon: ProIcon.UsageChart, badge: "" });
            items.push(ShellNavItem { id: "permissions", label: tr(ui, "Permissions", "权限策略"), icon: ProIcon.Shield, badge: "" });
            items.push(ShellNavItem { id: "settings", label: tr(ui, "Settings", "设置"), icon: ProIcon.Settings, badge: "" });
            groups.push(ShellNavGroup { heading: tr(ui, "Workspace", "工作区"), start_idx: 4, count: 5 });
        },
        Settings => {
            items.push(ShellNavItem { id: "profile", label: tr(ui, "Profile", "个人资料"), icon: ProIcon.User, badge: "" });
            items.push(ShellNavItem { id: "preferences", label: tr(ui, "Preferences", "偏好设置"), icon: ProIcon.Sliders, badge: "" });
            items.push(ShellNavItem { id: "notifications", label: tr(ui, "Notifications", "通知"), icon: ProIcon.Bell, badge: "" });
            items.push(ShellNavItem { id: "privacy", label: tr(ui, "Privacy", "隐私"), icon: ProIcon.Shield, badge: "" });
            groups.push(ShellNavGroup { heading: tr(ui, "Personal", "个人"), start_idx: 0, count: 4 });

            items.push(ShellNavItem { id: "general", label: tr(ui, "General", "常规"), icon: ProIcon.Building, badge: "" });
            items.push(ShellNavItem { id: "members", label: tr(ui, "Members", "成员与团队"), icon: ProIcon.Users, badge: "" });
            items.push(ShellNavItem { id: "models", label: tr(ui, "Models", "模型"), icon: ProIcon.Sparkles, badge: "" });
            items.push(ShellNavItem { id: "security", label: tr(ui, "Security", "安全"), icon: ProIcon.KeyLock, badge: "" });
            items.push(ShellNavItem { id: "billing", label: tr(ui, "Billing", "账单与订阅"), icon: ProIcon.CreditCard, badge: "" });
            groups.push(ShellNavGroup { heading: tr(ui, "Workspace", "工作区"), start_idx: 4, count: 5 });
        },
        Issues => {
            items.push(ShellNavItem { id: "inbox", label: tr(ui, "Inbox", "收件箱"), icon: ProIcon.Inbox, badge: "3" });
            items.push(ShellNavItem { id: "activity", label: tr(ui, "Activity", "动态"), icon: ProIcon.Activity, badge: "2" });
            items.push(ShellNavItem { id: "my-issues", label: tr(ui, "My issues", "我的问题"), icon: ProIcon.Tasks, badge: "" });
            groups.push(ShellNavGroup { heading: "", start_idx: 0, count: 3 });

            items.push(ShellNavItem { id: "board", label: tr(ui, "Board", "看板"), icon: ProIcon.Grid, badge: "" });
            items.push(ShellNavItem { id: "projects", label: tr(ui, "Projects", "项目"), icon: ProIcon.Folder, badge: "" });
            groups.push(ShellNavGroup { heading: tr(ui, "Workspace", "工作区"), start_idx: 3, count: 2 });
        },
        Crm => {
            items.push(ShellNavItem { id: "home", label: tr(ui, "Home", "首页"), icon: ProIcon.Home, badge: "" });
            items.push(ShellNavItem { id: "campaigns", label: tr(ui, "Campaigns", "活动"), icon: ProIcon.Megaphone, badge: "" });
            items.push(ShellNavItem { id: "companies", label: tr(ui, "Companies", "公司客户"), icon: ProIcon.Building, badge: "" });
            items.push(ShellNavItem { id: "deals", label: tr(ui, "Deals", "商机"), icon: ProIcon.Coins, badge: "" });
            items.push(ShellNavItem { id: "analytics", label: tr(ui, "Analytics", "分析"), icon: ProIcon.UsageChart, badge: "" });
            items.push(ShellNavItem { id: "settings", label: tr(ui, "Settings", "设置"), icon: ProIcon.Settings, badge: "" });
            groups.push(ShellNavGroup { heading: "", start_idx: 0, count: 6 });
        },
    }
}

fn render_work_tab_body(sh: AppShell&, ui: kui_ui::Ui&, base: u64, slot: i64, p: ProPalette) -> kui_ui::El {
    if slot == 1 {
        // Terminal
        return kui_ui::div(ui)
            .w_full().p(14.0).flex_col().gap(8.0)
            .child(
                kui_ui::div(ui)
                    .w_full().rounded(9.0).bg(p.chip).p(12.0).flex_col().gap(5.0)
                    .child(kui_ui::text_el(ui, "$ cargo test -p kense-kui").font_mono().text_size(11.5).text_color(p.muted))
                    .child(kui_ui::text_el(ui, "   Compiling kense-kui v0.1.0").font_mono().text_size(11.5).text_color(p.green_ink))
                    .child(kui_ui::text_el(ui, "test result: ok. 394 passed; 0 failed").font_mono().text_size(11.5).text_color(p.ink))
                    .child(kui_ui::text_el(ui, "$ kui doctor — ok: gpui =0.3.10").font_mono().text_size(11.5).text_color(p.blue))
            );
    }
    if slot == 2 {
        // Browser
        return kui_ui::div(ui)
            .w_full().p(12.0).flex_col().gap(10.0)
            .child(
                kui_ui::div(ui)
                    .w_full().h(28.0).px_pad(9.0).rounded(7.0).bg(p.chip)
                    .flex_row().items_center().gap(6.0).overflow_hidden()
                    .child(pro_icon(ui, ProIcon.Globe, 13.0, p.faint))
                    .child(kui_ui::text_el(ui, "https://arxiv.org/abs/2611.04102").text_size(11.5).text_color(p.muted).truncate())
            )
            .child(
                kui_ui::div(ui)
                    .w_full().rounded(10.0).bg(p.card).border_1().border_color(p.line).p(14.0)
                    .flex_col().gap(6.0)
                    .child(kui_ui::text_el(ui, "GEO: Generative Engine Optimization").text_size(13.5).font_medium().text_color(p.ink))
                    .child(kui_ui::text_el(ui, "Structured citations and direct quantitative claims raise answer inclusion across LLM retrieval pipelines.").text_size(12.0).line_height(18.0).text_color(p.text))
            );
    }
    if slot == 3 {
        // Notes
        return kui_ui::div(ui)
            .w_full().p(14.0).flex_col().gap(8.0)
            .child(kui_ui::text_el(ui, tr(ui, "Scratchpad", "随手记")).text_size(14.0).font_medium().text_color(p.ink))
            .child(
                kui_ui::div(ui)
                    .w_full().rounded(9.0).bg(p.card).border_1().border_color(p.line).p(12.0)
                    .flex_col().gap(5.0)
                    .child(kui_ui::text_el(ui, tr(ui, "Launch notes:", "发布备忘：")).text_size(12.5).font_medium().text_color(p.ink))
                    .child(kui_ui::text_el(ui, tr(ui, "• Confirm partner logos before Friday", "• 周五前确认合作方标志")).text_size(12.0).text_color(p.text))
                    .child(kui_ui::text_el(ui, tr(ui, "• Share updated Q3 spend table with finance", "• 与财务同步最新 Q3 预算表")).text_size(12.0).text_color(p.text))
            );
    }
    if slot == 4 {
        // GEO Document
        return kui_ui::div(ui)
            .w_full().p(14.0).flex_col().gap(10.0)
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(8.0)
                    .child(pro_app_tile(ui, "arxiv.org", 26.0))
                    .child(
                        kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                            .child(kui_ui::text_el(ui, "GEO: Generative Engine Optimization").text_size(13.0).font_medium().text_color(p.ink))
                            .child(kui_ui::text_el(ui, "arxiv.org").text_size(11.5).text_color(p.muted))
                    )
            )
            .child(kui_ui::text_el(ui, "Generative engines synthesize cited answers from structured sources rather than ranking ten blue links.").text_size(12.0).line_height(18.5).text_color(p.text))
            .child(kui_ui::text_el(ui, "Adding verifiable statistics, concise schema headings, and primary quotes improved source visibility by 38% across evaluated benchmarks.").text_size(12.0).line_height(18.5).text_color(p.text));
    }
    if slot == 5 {
        // Design tokens Document
        let checks: const u8[:][3] = [
            "Audit resting border hairlines in dark mode",
            "Verify 3:1 keyboard focus rings on inset rows",
            "Freeze ambient loops under reduced motion",
        ];
        let done_flags: bool[3] = [true, true, false];
        var col = kui_ui::div(ui)
            .w_full().p(14.0).flex_col().gap(10.0)
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(8.0)
                    .child(pro_app_tile(ui, "notion.so", 26.0))
                    .child(
                        kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                            .child(kui_ui::text_el(ui, "Design tokens – naming guide").text_size(13.0).font_medium().text_color(p.ink))
                            .child(kui_ui::text_el(ui, "notion.so").text_size(11.5).text_color(p.muted))
                    )
            )
            .child(kui_ui::text_el(ui, "Semantic surface roles (--panel, --card, --tray, --chip) decouple product screens from light and dark hex values.").text_size(12.0).line_height(18.5).text_color(p.text));
        for ci in 0..3 {
            let done = done_flags[ci];
            col = col.child(
                kui_ui::div(ui).flex_row().items_center().gap(7.0)
                    .child(pro_icon(ui, if done { ProIcon.Check } else { ProIcon.Clock }, 13.0, if done { p.green } else { p.faint }))
                    .child(kui_ui::text_el(ui, checks[ci]).text_size(12.0).text_color(if done { p.muted } else { p.ink }))
            );
        }
        return col;
    }
    if slot == 6 {
        // Q3 launch checklist Document
        let checks: const u8[:][4] = [
            "Verify webhook idempotency under retry",
            "Approve customer migration email draft",
            "Enable EU model routing fallback",
            "Publish full changelog note",
        ];
        var col = kui_ui::div(ui)
            .w_full().p(14.0).flex_col().gap(10.0)
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(8.0)
                    .child(pro_app_tile(ui, "linear.app", 26.0))
                    .child(
                        kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                            .child(kui_ui::text_el(ui, "Q3 launch checklist").text_size(13.0).font_medium().text_color(p.ink))
                            .child(kui_ui::text_el(ui, "linear.app").text_size(11.5).text_color(p.muted))
                    )
            )
            .child(kui_ui::text_el(ui, "Owner: Alex Morgan · Target window: Thursday 09:00 UTC").text_size(12.0).line_height(18.0).text_color(p.text));
        for ci in 0..4 {
            let cid = kui_ui::eid_index(base, 500 + ci);
            if ui.was_clicked(cid) {
                sh.doc_check_mask = sh.doc_check_mask ^ (1 << ci);
            }
            let done = ((sh.doc_check_mask >> ci) & 1) == 1;
            col = col.child(
                kui_ui::div(ui)
                    .id_u64(cid).role(kgpui::Role.CheckBox).tab_index(0).checked(done)
                    .w_full().py_pad(3.0).px_pad(4.0).rounded(5.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(7.0)
                    .child(pro_icon(ui, if done { ProIcon.Check } else { ProIcon.Clock }, 13.0, if done { p.green } else { p.faint }))
                    .child(kui_ui::text_el(ui, checks[ci]).text_size(12.0).text_color(if done { p.muted } else { p.ink }))
            );
        }
        return col;
    }
    if slot == 7 {
        // Q3 launch budget Sheet
        let r0: const u8[:][4] = ["Product Hunt & launch video", "$18,000", "$17,400", "-$600"];
        let r1: const u8[:][4] = ["Partner integrations co-marketing", "$24,500", "$24,500", "$0"];
        let r2: const u8[:][4] = ["Developer docs & benchmarks", "$12,000", "$11,250", "-$750"];
        let r3: const u8[:][4] = ["Total", "$54,500", "$53,150", "-$1,350"];
        var tbl = kui_ui::div(ui)
            .w_full().rounded(8.0).border_1().border_color(p.line).overflow_hidden().flex_col()
            .child(
                kui_ui::div(ui).w_full().bg(p.chip).px_pad(8.0).h(28.0).flex_row().items_center().gap(4.0)
                    .child(kui_ui::text_el(ui, "Channel").flex_1().min_w(0.0).text_size(11.0).font_medium().text_color(p.muted).truncate())
                    .child(kui_ui::text_el(ui, "Planned").w(54.0).flex_none().text_size(11.0).font_medium().text_color(p.muted).text_right())
                    .child(kui_ui::text_el(ui, "Committed").w(60.0).flex_none().text_size(11.0).font_medium().text_color(p.muted).text_right())
                    .child(kui_ui::text_el(ui, "Delta").w(48.0).flex_none().text_size(11.0).font_medium().text_color(p.muted).text_right())
            );
        for ri in 0..4 {
            let c0 = if ri == 0 { r0[0] } else if ri == 1 { r1[0] } else if ri == 2 { r2[0] } else { r3[0] };
            let c1 = if ri == 0 { r0[1] } else if ri == 1 { r1[1] } else if ri == 2 { r2[1] } else { r3[1] };
            let c2 = if ri == 0 { r0[2] } else if ri == 1 { r1[2] } else if ri == 2 { r2[2] } else { r3[2] };
            let c3 = if ri == 0 { r0[3] } else if ri == 1 { r1[3] } else if ri == 2 { r2[3] } else { r3[3] };
            tbl = tbl.child(
                kui_ui::div(ui).w_full().px_pad(8.0).h(30.0).border_t_1().border_color(p.line_soft).flex_row().items_center().gap(4.0)
                    .child(kui_ui::text_el(ui, c0).flex_1().min_w(0.0).text_size(11.5).text_color(p.ink).truncate())
                    .child(kui_ui::text_el(ui, c1).w(54.0).flex_none().text_size(11.5).font_mono().text_color(p.text).text_right())
                    .child(kui_ui::text_el(ui, c2).w(60.0).flex_none().text_size(11.5).font_mono().text_color(p.text).text_right())
                    .child(kui_ui::text_el(ui, c3).w(48.0).flex_none().text_size(11.5).font_mono().text_color(p.green_ink).text_right())
            );
        }
        return kui_ui::div(ui)
            .w_full().p(12.0).flex_col().gap(10.0)
            .child(kui_ui::text_el(ui, "sheets.google.com").text_size(11.5).text_color(p.muted))
            .child(tbl);
    }

    // Default: NewTab
    var tools_card = kui_ui::div(ui)
        .w_full().rounded(10.0).bg(p.card).border_1().border_color(p.line).overflow_hidden().flex_col();
    let t_icons: ProIcon[3] = [ProIcon.Terminal, ProIcon.Globe, ProIcon.Note];
    let t_names: const u8[:][3] = ["Terminal", "Browser", tr(ui, "Notes", "笔记")];
    let t_kbds: const u8[:][3] = ["⌃`", "⌘⇧B", "⌘⇧N"];
    let t_slots: i64[3] = [1, 2, 3];
    for ti in 0..3 {
        let tid = kui_ui::eid_index(base, 400 + ti);
        if ui.was_clicked(tid) { open_work_slot(sh, t_slots[ti]); }
        var trow = kui_ui::div(ui)
            .id_u64(tid).role(kgpui::Role.Button).tab_index(0)
            .w_full().h(36.0).px_pad(10.0).hover_bg(p.hover).cursor_pointer()
            .flex_row().items_center().gap(9.0)
            .child(pro_icon(ui, t_icons[ti], 14.0, p.muted))
            .child(kui_ui::text_el(ui, t_names[ti]).flex_1().min_w(0.0).text_size(12.5).font_medium().text_color(p.ink).truncate())
            .child(
                kui_ui::div(ui).flex_none().px_pad(5.0).h(18.0).rounded(4.0).bg(p.chip)
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, t_kbds[ti]).text_size(10.5).font_mono().text_color(p.faint).whitespace_nowrap())
            );
        if ti > 0 { trow = trow.border_t_1().border_color(p.line_soft); }
        tools_card = tools_card.child(trow);
    }

    var sug_card = kui_ui::div(ui)
        .w_full().rounded(10.0).bg(p.card).border_1().border_color(p.line).overflow_hidden().flex_col();
    let s_badges: const u8[:][4] = ["A", "N", "L", "S"];
    let s_titles: const u8[:][4] = [
        "GEO: Generative Engine Optimization",
        "Design tokens – naming guide",
        "Q3 launch checklist",
        "Q3 launch budget",
    ];
    let s_hosts: const u8[:][4] = ["arxiv.org", "notion.so", "linear.app", "sheets.google.com"];
    let s_slots: i64[4] = [4, 5, 6, 7];
    for si in 0..4 {
        let sid = kui_ui::eid_index(base, 420 + si);
        if ui.was_clicked(sid) { open_work_slot(sh, s_slots[si]); }
        var srow = kui_ui::div(ui)
            .id_u64(sid).role(kgpui::Role.Button).tab_index(0)
            .w_full().py_pad(7.0).px_pad(10.0).hover_bg(p.hover).cursor_pointer()
            .flex_row().items_center().gap(9.0)
            .child(
                kui_ui::div(ui).size(24.0).flex_none().rounded(6.0).bg(p.chip)
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, s_badges[si]).text_size(11.0).font_medium().text_color(p.muted))
            )
            .child(
                kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                    .child(kui_ui::text_el(ui, s_titles[si]).text_size(12.0).font_medium().text_color(p.ink).truncate())
                    .child(kui_ui::text_el(ui, s_hosts[si]).text_size(11.0).text_color(p.muted).truncate())
            );
        if si > 0 { srow = srow.border_t_1().border_color(p.line_soft); }
        sug_card = sug_card.child(srow);
    }

    kui_ui::div(ui)
        .w_full().p(12.0).flex_col().gap(14.0)
        .child(
            kui_ui::div(ui)
                .w_full().h(32.0).px_pad(10.0).rounded(8.0).bg(p.chip).border_1().border_color(p.line)
                .flex_row().items_center().gap(7.0)
                .child(pro_icon(ui, ProIcon.Search, 13.0, p.faint))
                .child(kui_ui::text_el(ui, tr(ui, "Search or enter URL", "搜索或输入网址")).text_size(12.0).text_color(p.muted).truncate())
        )
        .child(
            kui_ui::div(ui).w_full().flex_col().gap(4.0)
                .child(kui_ui::text_el(ui, tr(ui, "Tools", "工具")).px_pad(4.0).text_size(11.5).text_color(p.faint))
                .child(tools_card)
        )
        .child(
            kui_ui::div(ui).w_full().flex_col().gap(4.0)
                .child(kui_ui::text_el(ui, tr(ui, "Suggested", "推荐资料")).px_pad(4.0).text_size(11.5).text_color(p.faint))
                .child(sug_card)
        )
}

fn app_shell_render(sh: AppShell&, ui: kui_ui::Ui&) -> kui_ui::El {
    app_shell_page(sh,ui,kui_ui::div(ui),false,kui_ui::eid_hash(sh.id_str))
}

// Bound pages share the workspace switcher, account, shortcuts and progress cards.
// The reserved inset and sidebar width are also used by the page's responsive layout.
fn page_sidebar_width(sh: AppShell&, ui: kui_ui::Ui&, base: u64) -> f32 {
    if ui.viewport_w < 680.0 { return 0.0; }
    let handle = kui_ui::eid_child(base,"side-size");
    if ui.is_pressed(handle) && ui.mouse_down_left && !sh.sidebar_collapsed {
        sh.sidebar_width = min(380.0,max(220.0,ui.mouse_pos.x));
    }
    let target: f32 = if sh.sidebar_collapsed { 48.0 } else { sh.sidebar_width };
    let w = control_width(ui,handle,target,0.25,disabled_motion() || ui.reduced_motion || ui.is_pressed(handle));
    if w < 62.0 { 48.0 } else { w }
}

// The page and shell use the same sampled width. Dragging bypasses interpolation.
fn page_panel_width(sh: AppShell&, ui: kui_ui::Ui&, base: u64) -> f32 {
    if ui.viewport_w < 860.0 { sh.panel_dragging = false; return 0.0; }
    let handle = kui_ui::eid_child(base,"panel-size");
    if ui.was_clicked(kui_ui::eid_child(base,"fold-panel")) { sh.panel_open = false; }
    if ui.was_clicked(kui_ui::eid_child(base,"reopen-panel")) { sh.panel_open = true; }
    var dragging = sh.panel_dragging;
    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.MouseDown && ev.button == 1 && (ui.is_pressed(handle) || ui.was_clicked(handle)) {
            sh.panel_drag_x = ev.x;
            sh.panel_start = sh.panel_width;
            sh.panel_dragging = ev.clicks < 2;
            if !sh.panel_dragging { sh.panel_width = 360.0; }
            dragging = true;
        }
        if sh.panel_dragging && (ev.kind == kui_ui::UiEventKind.MouseMove || ev.kind == kui_ui::UiEventKind.MouseUp) {
            sh.panel_width = if ev.cancelled {sh.panel_start} else {min(520.0,max(280.0,sh.panel_start+sh.panel_drag_x-ev.x))};
            if ev.kind == kui_ui::UiEventKind.MouseUp || ev.cancelled { sh.panel_dragging = false; }
        }
    }
    if !ui.mouse_down_left { sh.panel_dragging = false; }
    let target: f32 = if sh.panel_open {sh.panel_width} else {0.0};
    let w = control_width(ui,handle,target,0.26,disabled_motion() || ui.reduced_motion || dragging);
    if w > 1.0 {w} else {0.0}
}

fn inspector_panel(sh: AppShell&, ui: kui_ui::Ui&, base: u64, title: const u8[:], icon: ProIcon, content: kui_ui::El) -> kui_ui::El {
    let p = pro_palette();
    let head = kui_ui::div(ui).h(44.0).w_full().flex_none().px_pad(12.0).border_b_1().border_color(p.line_soft)
        .flex_row().items_center().justify_between().gap(8.0)
        .child(kui_ui::div(ui).h(28.0).min_w_0().max_w(sh.panel_width-76.0).rounded(8.0).bg(p.chip).px_pad(8.0)
            .flex_row().items_center().gap(6.0).child(pro_icon(ui,icon,13.0,p.muted).flex_none())
            .child(kui_ui::text_el(ui,title).min_w_0().text_size(12.5).font_medium().text_color(p.ink).truncate()))
        .child(kui_ui::div(ui).id_u64(kui_ui::eid_child(base,"fold-panel")).role(kgpui::Role.Button).tab_index(0)
            .aria_label(tr(ui,"Fold work area","收起工作区")).size(28.0).flex_none().rounded(8.0).hover_bg(p.hover)
            .focus_ring(p.focus).cursor_pointer().flex_row().items_center().justify_center()
            .child(pro_icon(ui,ProIcon.SidebarRight,15.0,p.muted)));
    let body = pro_view_transition(ui,kui_ui::eid_child(base,"insp-tx"),kui_ui::eid_hash(title) as i64,content);
    kui_ui::div(ui).w(sh.panel_width).h_full().flex_none().py_pad(8.0).pl(4.0).pr(8.0)
        .child(kui_ui::div(ui).size_full().min_h_0().flex_col().overflow_hidden().bg(p.panel)
            .rounded(8.0).border_1().border_color(p.line).child(head)
            .child(kui_ui::div(ui).id_u64(kui_ui::eid_child(base,"custom-panel-scroll")).flex_1().min_h_0()
                .w_full().overflow_y_scroll().flex_col().child(body.flex_none())))
}

fn app_shell_page(sh: AppShell&, ui: kui_ui::Ui&, page: kui_ui::El, bound: bool, base: u64,
                  workspace: const u8[:] = "Acme", user: const u8[:] = "Alex Morgan", email: const u8[:] = "alex@acme.ai",
                  items: const ShellNavItem[:] = [], groups: const ShellNavGroup[:] = [],
                  inspector_idx: i32 = -1, inspector_w: f32 = 0.0) -> kui_ui::El {
    let p = pro_palette();
    let is_flat = sh.layout == AppShellLayout.Flat;
    let mobile = bound && ui.viewport_w < 680.0;
    let mobile_btn = kui_ui::eid_child(base,"mobile-open");
    let scrim_btn = kui_ui::eid_child(base,"mobile-scrim");
    if mobile && ui.was_clicked(mobile_btn) { sh.mobile_side_open = true; }
    if !mobile || ui.was_clicked(scrim_btn) || ui.key_pressed_named("Escape") { sh.mobile_side_open = false; }
    let drawer = pro_phase(ui,kui_ui::eid_child(base,"mobile-drawer"),sh.mobile_side_open,0.24,0.16);
    let compact_vw = ui.viewport_w < 960.0;
    let side_w: f32 = if mobile { min(sh.sidebar_width,ui.viewport_w-40.0) } else if bound { sh.page_sidebar_width(ui,base) } else if sh.sidebar_collapsed { 48.0 } else if compact_vw { 208.0 } else { 248.0 };
    let panel_w: f32 = if compact_vw { 256.0 } else { 316.0 };

    // Build nav items & groups for active preset
    var nav_items: ShellNavItem[>..] = [];
    var nav_groups: ShellNavGroup[>..] = [];
    if bound && items.len > 0 && groups.len > 0 {
        nav_items.append(items);
        nav_groups.append(groups);
    } else { build_preset_nav(ui, sh.preset, nav_items, nav_groups); }
    if bound && items.len == 0 && sh.preset == AppShellPreset.Issues {
        nav_items[2].icon = ProIcon.User;
        nav_items.push(ShellNavItem { id: "prob-reset", label: "Password reset emails failing", icon: ProIcon.Mail });
        nav_items.push(ShellNavItem { id: "prob-pay", label: "Payments failing for some users", icon: ProIcon.CreditCard });
        nav_items.push(ShellNavItem { id: "prob-dash", label: "Dashboard loads slowly", icon: ProIcon.Settings });
        nav_groups[0].count = 5;
        nav_groups[1] = ShellNavGroup { heading: tr(ui,"Problems","问题专题"), start_idx: 5, count: 3 };
    }
    if sh.active_nav >= nav_items.len { sh.active_nav = 0; }

    let ws = if bound && sh.workspace_idx == 0 { workspace } else { workspace_name(sh.workspace_idx) };
    let _,first_end = kui_ui::utf8_next(ws,0);
    let ws_letter = if bound && ws.len > 0 { ws[0..first_end] } else { workspace_letter(sh.workspace_idx) };
    let user_email = if bound { email } else { preset_user_email(sh.preset) };
    let active_label = if nav_items.len > 0 { nav_items[sh.active_nav].label } else { tr(ui, "New chat", "新建对话") };

    // Handle top-level button clicks
    let ws_btn_id = kui_ui::eid_child(base, "ws-btn");
    let toggle_side_id = kui_ui::eid_child(base, "toggle-side");
    let expand_rail_id = kui_ui::eid_child(base, "expand-rail");
    let side_search_id = kui_ui::eid_child(base, "side-search");
    let dismiss_news_id = kui_ui::eid_child(base, "dismiss-news");
    let changelog_id = kui_ui::eid_child(base, "changelog-link");
    let guide_head_id = kui_ui::eid_child(base, "guide-head");
    let user_btn_id = kui_ui::eid_child(base, "user-btn");
    let fold_panel_id = kui_ui::eid_child(base, "fold-panel");
    let reopen_panel_id = kui_ui::eid_child(base, "reopen-panel");
    let plus_tab_id = kui_ui::eid_child(base, "wtab-plus");
    let cmd_close_id = kui_ui::eid_child(base, "cmd-backdrop");

    if ui.was_clicked(ws_btn_id) {
        sh.ws_menu_open = !sh.ws_menu_open;
        sh.user_menu_open = false;
    }
    if ui.was_clicked(toggle_side_id) {
        if mobile { sh.mobile_side_open = false; }
        else { sh.sidebar_collapsed = !sh.sidebar_collapsed; }
        ui.request_animation_frame();
        sh.ws_menu_open = false;
        sh.user_menu_open = false;
    }
    if ui.was_clicked(expand_rail_id) {
        sh.sidebar_collapsed = false;
    }
    if ui.was_clicked(side_search_id) {
        sh.cmd_open = !sh.cmd_open;
        sh.ws_menu_open = false;
        sh.user_menu_open = false;
    }
    if ui.was_clicked(dismiss_news_id) && sh.news_count > 0 {
        sh.news_count -= 1;
    }
    if ui.was_clicked(changelog_id) {
        open_work_slot(sh, 5);
    }
    if ui.was_clicked(guide_head_id) {
        sh.guide_open = !sh.guide_open;
    }
    if ui.was_clicked(user_btn_id) {
        sh.user_menu_open = !sh.user_menu_open;
        sh.ws_menu_open = false;
    }
    if ui.was_clicked(fold_panel_id) {
        sh.panel_open = false;
    }
    if ui.was_clicked(reopen_panel_id) {
        sh.panel_open = true;
    }
    if ui.was_clicked(plus_tab_id) {
        add_blank_tab(sh);
    }
    if ui.was_clicked(cmd_close_id) {
        sh.cmd_open = false;
    }

    // Check nav item clicks
    for ni in 0..nav_items.len {
        let nid = kui_ui::eid_index(base, 100 + ni);
        if ui.was_clicked(nid) {
            sh.active_nav = ni;
            sh.mobile_side_open = false;
        }
    }
    // Check guide step clicks
    for gi in 0..4 {
        let gid = kui_ui::eid_index(base, 200 + gi);
        if ui.was_clicked(gid) {
            sh.guide_mask = sh.guide_mask ^ (1 << gi);
        }
    }
    // Check workspace switcher options
    for wi in 0..3 {
        let wid = kui_ui::eid_index(base, 220 + wi);
        if ui.was_clicked(wid) {
            sh.workspace_idx = wi;
            sh.ws_menu_open = false;
        }
    }
    // Check user menu options
    for umi in 0..3 {
        let umid = kui_ui::eid_index(base, 240 + umi);
        if ui.was_clicked(umid) {
            sh.user_menu_open = false;
            if umi == 1 && nav_items.len > 2 { sh.active_nav = 2; }
        }
    }
    // Check tab switches & closes
    for ti in 0..sh.tab_count {
        let tid = kui_ui::eid_index(base, 300 + ti);
        let xid = kui_ui::eid_index(base, 320 + ti);
        if ui.was_clicked(xid) {
            close_work_tab(sh, ti);
            break;
        }
        if ui.was_clicked(tid) {
            sh.active_tab = ti;
        }
    }
    // Check command palette item clicks
    for ci in 0..nav_items.len {
        let cid = kui_ui::eid_index(base, 350 + ci);
        if ui.was_clicked(cid) {
            sh.active_nav = ci;
            sh.cmd_open = false;
        }
    }

    let rail = if bound { side_w <= 62.0 } else { sh.sidebar_collapsed };
    // --- Sidebar ---
    let compact_vh = ui.viewport_h < 560.0;
    var side = kui_ui::div(ui)
        .w(side_w).h_full().flex_none().p(10.0).pb(8.0)
        .bg(if is_flat { p.side_tint } else { p.page })
        .overflow_hidden()
        .flex_col().min_h(0.0);
    if is_flat {
        side = side.border_r_1().border_color(p.line);
    }

    // Sidebar top workspace header (hidden when Flat has its continuous top bar)
    if !is_flat {
        var ws_trigger = kui_ui::div(ui)
            .id_u64(ws_btn_id).role(kgpui::Role.Button).tab_index(0)
            .h(30.0).px_pad(6.0).rounded(8.0).hover_bg(p.hover).cursor_pointer()
            .flex_row().items_center().gap(6.0)
            .child(
                kui_ui::div(ui)
                    .size(18.0).flex_none().rounded(5.0)
                    .bg(if p.dark { kui_ui::rgb(0x2a2a2e) } else { kui_ui::rgb(0xffffff) })
                    .border_1().border_color(p.line_strong)
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, ws_letter).text_size(10.5).font_semibold().text_color(p.ink))
            );
        if !rail {
            ws_trigger = ws_trigger
                .child(kui_ui::text_el(ui, ws).text_size(14.0).font_medium().text_color(p.ink).whitespace_nowrap())
                .child(pro_icon(ui, ProIcon.ChevronDown, 13.0, p.faint));
        }

        var head_row = kui_ui::div(ui).w_full().h(30.0).flex_none().flex_row().items_center().justify_between().gap(4.0)
            .child(ws_trigger);
        if !rail {
            head_row = head_row.child(
                kui_ui::div(ui)
                    .id_u64(toggle_side_id).role(kgpui::Role.Button).aria_label(tr(ui, "Collapse sidebar", "收起侧边栏")).tab_index(0)
                    .size(28.0).flex_none().rounded(7.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().justify_center()
                    .child(pro_icon(ui, ProIcon.SidebarLeft, 15.0, p.muted))
            );
        }
        side = side.child(head_row);
    }

    if rail && !is_flat {
        side = side.child(
            kui_ui::div(ui)
                .id_u64(expand_rail_id).role(kgpui::Role.Button).aria_label(tr(ui, "Expand sidebar", "展开侧边栏")).tab_index(0)
                .mt(4.0).size(28.0).flex_none().rounded(7.0).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(pro_icon(ui, ProIcon.SidebarLeft, 15.0, p.muted))
        );
    }

    // Search trigger button
    var search_btn = kui_ui::div(ui)
        .id_u64(side_search_id).role(kgpui::Role.Button).tab_index(0)
        .mt(if is_flat { 2.0 } else { 10.0 })
        .w_full().h(30.0).px_pad(8.0).rounded(8.0).bg(p.card).border_1().border_color(p.line)
        .hover_bg(p.hover).cursor_pointer()
        .flex_none().flex_row().items_center().gap(8.0)
        .child(pro_icon(ui, ProIcon.Search, 14.0, p.faint));
    if !rail {
        search_btn = search_btn
            .child(kui_ui::text_el(ui, tr(ui, "Search...", "搜索...")).flex_1().min_w(0.0).text_size(12.5).text_color(p.muted).truncate())
            .child(
                kui_ui::div(ui).flex_none().px_pad(5.0).h(18.0).rounded(4.0).border_1().border_color(p.line_strong)
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, "⌘K").text_size(10.0).font_mono().text_color(p.faint).whitespace_nowrap())
            );
    }
    side = side.child(search_btn);

    // Nav groups list (scrollable viewport strictly above bottom footer cards)
    let nav_row_h: f32 = if compact_vh { 27.0 } else { 30.0 };
    var nav_col = kui_ui::div(ui)
        .mt(if compact_vh { 6.0 } else { 10.0 }).flex_1().min_h(0.0).w_full().overflow_y_scroll()
        .flex_col().gap(if compact_vh { 6.0 } else if inspector_idx >= 0 {16.0} else { 10.0 });
    for gi in 0..nav_groups.len {
        let g = nav_groups[gi];
        var grp = kui_ui::div(ui).w_full().flex_none().flex_col().gap(if bound { 1.0 } else { 2.0 });
        if g.heading.len > 0 {
            if rail {
                grp = grp.child(kui_ui::div(ui).mt(4.0).mb(4.0).ml(4.0).h(1.0).w(20.0).bg(p.line_strong));
            } else {
                grp = grp.child(
                    kui_ui::text_el(ui, g.heading)
                        .mt(if gi == 0 { 0.0 } else { 2.0 }).mb(if inspector_idx >= 0 {5.0} else {2.0}).px_pad(6.0)
                        .text_size(11.5).text_color(p.faint).truncate()
                );
            }
        }
        for k in 0..g.count {
            let ni = g.start_idx + k;
            let item = nav_items[ni];
            let is_act = sh.active_nav == ni;
            var nrow = kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(base, 100 + ni))
                .role(kgpui::Role.Button).aria_label(item.label).tab_index(0).selected(is_act)
                .flex_none().w_full().h(nav_row_h).px_pad(7.0).rounded(8.0)
                .bg(if is_act { p.select } else { kgpui::transparent_black() })
                .cursor_pointer().focus_ring(p.focus)
                .flex_row().items_center().gap(8.0)
                .child(pro_icon(ui, item.icon, 15.0, if is_act { p.ink } else { p.muted }));
            if !is_act { nrow = nrow.hover_bg(p.hover); }
            if !rail {
                nrow = nrow.child(
                    kui_ui::text_el(ui, item.label)
                        .flex_1().min_w(0.0).truncate().text_size(13.0)
                        .font_weight(if is_act { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                        .text_color(if is_act { p.ink } else { p.text })
                );
                if item.badge.len > 0 {
                    nrow = nrow.child(kui_ui::text_el(ui, item.badge).flex_none().text_size(11.5).text_color(p.faint).whitespace_nowrap());
                }
            }
            grp = grp.child(nrow);
        }
        nav_col = nav_col.child(grp);
    }
    side = side.child(nav_col);

    // Sidebar footer cards (changelog stack + getting started + user menu + user row)
    var foot = kui_ui::div(ui)
        .flex_none().w_full().pt(if compact_vh { 6.0 } else { 8.0 })
        .bg(if is_flat { p.side_tint } else { p.page })
        .overflow_hidden()
        .flex_col().gap(if compact_vh { 5.0 } else { 7.0 });
    if sh.side_cards && !rail {
        if sh.news_count > 0 {
            var stack = kui_ui::div(ui).w_full().flex_col();
            if sh.news_count > 1 {
                stack = stack.child(
                    kui_ui::div(ui).ml(8.0).mr(8.0).h(5.0).rounded_tl(7.0).rounded_tr(7.0)
                        .bg(p.card).border_t_1().border_l_1().border_r_1().border_color(p.line)
                );
            }
            let news_title = if sh.news_count > 1 {
                tr(ui, "Shared folders", "共享文件夹")
            } else {
                tr(ui, "Parallel background runs", "并行后台运行")
            };
            stack = stack.child(
                kui_ui::div(ui)
                    .w_full().rounded(11.0).bg(p.card).border_1().border_color(p.line).overflow_hidden().flex_col()
                    .child(
                        kui_ui::div(ui).w_full().p(if compact_vh { 8.0 } else { 9.0 }).py_pad(if compact_vh { 8.0 } else if bound { 12.0 } else { 9.0 }).flex_col().gap(3.0)
                            .child(
                                kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(4.0)
                                    .child(kui_ui::text_el(ui, str(tr(ui, "New in ", "最新于 "), ws)).flex_1().min_w(0.0).truncate().text_size(11.0).font_medium().text_color(p.blue))
                                    .child(
                                        kui_ui::div(ui)
                                            .id_u64(dismiss_news_id).role(kgpui::Role.Button).tab_index(0)
                                            .size(18.0).flex_none().rounded(5.0).hover_bg(p.hover).cursor_pointer()
                                            .flex_row().items_center().justify_center()
                                            .child(pro_icon(ui, ProIcon.Close, 11.0, p.faint))
                                    )
                            )
                            .child(kui_ui::text_el(ui, news_title).w_full().truncate().text_size(12.5).font_medium().text_color(p.ink))
                    )
                    .child(
                        kui_ui::div(ui)
                            .id_u64(changelog_id).role(kgpui::Role.Button).tab_index(0)
                            .w_full().h(if compact_vh { 28.0 } else if bound { 34.0 } else { 30.0 }).px_pad(9.0).border_t_1().border_color(p.line_soft)
                            .hover_bg(p.hover).cursor_pointer()
                            .flex_row().items_center().justify_between().gap(4.0)
                            .child(kui_ui::text_el(ui, tr(ui, "Full changelog", "完整更新日志")).flex_1().min_w(0.0).truncate().text_size(11.5).text_color(p.muted))
                            .child(pro_icon(ui, ProIcon.ChevronRight, 11.0, p.faint))
                    )
            );
            foot = foot.child(stack);
        }

        // Getting started progress card
        var done_n: i64 = 0;
        for bi in 0..4 { if ((sh.guide_mask >> bi) & 1) == 1 { done_n += 1; } }
        let pct: i64 = if done_n == 0 { 0 } else if done_n == 1 { 13 } else if done_n == 2 { 50 } else if done_n == 3 { 75 } else { 100 };
        var guide_card = kui_ui::div(ui)
            .w_full().rounded(11.0).bg(p.card).border_1().border_color(p.line).p(if compact_vh { 8.0 } else { 9.0 }).flex_col().gap(5.0)
            .child(
                kui_ui::div(ui)
                    .id_u64(guide_head_id).role(kgpui::Role.Button).tab_index(0)
                    .w_full().flex_col().gap(if bound { 6.0 } else { 3.0 }).cursor_pointer()
                    .child(
                        kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(4.0)
                            .child(kui_ui::text_el(ui, tr(ui, "Getting started", "快速上手")).flex_1().min_w(0.0).truncate().text_size(12.5).font_medium().text_color(p.ink))
                            .child(pro_icon(ui, if sh.guide_open { ProIcon.ChevronDown } else { ProIcon.ChevronRight }, 11.0, p.faint))
                    )
                    .child(
                        kui_ui::div(ui).w_full().overflow_hidden().flex_row().items_center().gap(4.0)
                            .child(kui_ui::text_el(ui, str(pct, "% ", tr(ui, "done ·", "完成 ·"))).flex_none().text_size(11.5).text_color(p.muted).whitespace_nowrap())
                            .child(kui_ui::text_el(ui, tr(ui, "Great start!", "开局顺利！")).flex_1().min_w(0.0).truncate().text_size(11.5).text_color(p.blue))
                    )
                    .child(kui_ui::div(ui).mt(2.0).w_full().child(pro_spring_bar(ui, max(0.06, (pct as f32) / 100.0), p.blue, 4.0)))
            );
        if sh.guide_open {
            let steps: const u8[:][4] = [
                tr(ui, "Create workspace", "创建工作区"),
                tr(ui, "Connect first integration", "连接首个应用"),
                tr(ui, "Invite a teammate", "邀请团队成员"),
                tr(ui, "Run your first task", "运行首个任务"),
            ];
            var g_list = kui_ui::div(ui).w_full().pt(5.0).border_t_1().border_color(p.line_soft).flex_col().gap(3.0);
            for si in 0..4 {
                let chk = ((sh.guide_mask >> si) & 1) == 1;
                var box_el = kui_ui::div(ui)
                    .size(14.0).flex_none().rounded(4.0).border_1()
                    .border_color(if chk { p.blue } else { p.line_strong })
                    .bg(if chk { p.blue } else { kgpui::transparent_black() })
                    .flex_row().items_center().justify_center();
                if chk { box_el = box_el.child(pro_icon(ui, ProIcon.Check, 10.0, kgpui::white())); }
                g_list = g_list.child(
                    kui_ui::div(ui)
                        .id_u64(kui_ui::eid_index(base, 200 + si)).role(kgpui::Role.CheckBox).tab_index(0).checked(chk)
                        .w_full().h(23.0).px_pad(4.0).rounded(5.0).hover_bg(p.hover).cursor_pointer()
                        .flex_row().items_center().gap(7.0)
                        .child(box_el)
                        .child(kui_ui::text_el(ui, steps[si]).flex_1().min_w(0.0).text_size(11.5).text_color(if chk { p.muted } else { p.ink }).truncate())
                );
            }
            guide_card = guide_card.child(g_list);
        }
        foot = foot.child(guide_card);
    }

    // User menu card (expanded above user row)
    if sh.user_menu_open && !rail {
        let um_icons: ProIcon[3] = [ProIcon.Sliders, ProIcon.Grid, ProIcon.Settings];
        let um_labels: const u8[:][3] = [
            tr(ui, "Preferences", "偏好设置"),
            tr(ui, "Integrations", "集成"),
            tr(ui, "Workspace settings", "工作区设置"),
        ];
        var um_card = kui_ui::div(ui)
            .w_full().p(5.0).rounded(11.0).bg(p.card).border_1().border_color(p.line_strong).flex_col().gap(2.0)
            .child(
                kui_ui::div(ui).w_full().px_pad(8.0).py_pad(6.0).border_b_1().border_color(p.line)
                    .flex_row().items_center().gap(8.0)
                    .child(pro_person_avatar(ui, user, 26.0))
                    .child(
                        kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                            .child(kui_ui::text_el(ui, user).text_size(12.0).font_medium().text_color(p.ink).truncate())
                            .child(kui_ui::text_el(ui, user_email).text_size(11.0).text_color(p.muted).truncate())
                    )
            );
        for umi in 0..3 {
            um_card = um_card.child(
                kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(base, 240 + umi)).role(kgpui::Role.MenuItem).tab_index(0)
                    .w_full().h(26.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(8.0)
                    .child(pro_icon(ui, um_icons[umi], 13.0, p.muted))
                    .child(kui_ui::text_el(ui, um_labels[umi]).text_size(12.0).text_color(p.text).truncate())
            );
        }
        foot = foot.child(um_card);
    }

    // Account footer row
    var user_row = kui_ui::div(ui).mt(if bound && !compact_vh { 10.0 } else { 0.0 })
        .id_u64(user_btn_id).role(kgpui::Role.Button).tab_index(0)
        .w_full().h(32.0).px_pad(6.0).rounded(8.0).hover_bg(p.hover).cursor_pointer()
        .flex_row().items_center().gap(7.0)
        .child(pro_person_avatar(ui, user, 21.0));
    if !rail {
        user_row = user_row
            .child(kui_ui::text_el(ui, user).flex_1().min_w(0.0).truncate().text_size(12.5).font_medium().text_color(p.ink))
            .child(pro_icon(ui, ProIcon.ChevronDown, 12.0, p.faint));
    }
    foot = foot.child(user_row);
    side = side.child(foot);

    // --- Main Center Canvas ---
    let subtitle = if is_flat {
        tr(ui, "The flat shell brings both sidebars and the scroll container – put any screen inside.", "扁平外壳包含两侧边栏与独立滚动容器——可将任意业务页面置入其中。")
    } else {
        tr(ui, "The shell brings both sidebars and the scroll container – put any screen inside.", "内嵌外壳包含两侧边栏与独立滚动容器——可将任意业务页面置入其中。")
    };

    var main_card = kui_ui::div(ui)
        .relative().size_full().bg(p.panel).overflow_hidden().flex_col().items_center().justify_center().p(24.0).gap(10.0)
        .child(
            kui_ui::div(ui)
                .size(38.0).flex_none().rounded(10.0).bg(p.chip).border_1().border_color(p.line)
                .flex_row().items_center().justify_center()
                .child(pro_icon(ui, ProIcon.PageDoc, 17.0, p.muted))
        )
        .child(kui_ui::text_el(ui, tr(ui, "Your page goes here", "在此放置你的页面内容")).text_size(13.5).font_medium().text_color(p.strong))
        .child(kui_ui::text_el(ui, subtitle).max_w(280.0).text_size(12.5).line_height(18.5).text_color(p.muted).text_center());

    if bound {
        main_card = kui_ui::div(ui).relative().size_full().min_h(0.0).bg(p.panel).overflow_hidden().flex_col().child(page);
        if mobile {
            main_card = main_card.child(kui_ui::div(ui).id_u64(mobile_btn).role(kgpui::Role.Button)
                .aria_label(tr(ui,"Open sidebar","打开侧边栏")).tab_index(0).absolute().top(8.0).left(8.0).size(30.0)
                .rounded(8.0).hover_bg(p.hover).cursor_pointer().flex_row().items_center().justify_center()
                .child(pro_icon(ui,ProIcon.SidebarLeft,16.0,p.muted)));
        }
    }
    if !is_flat {
        main_card = main_card.rounded(if bound { 8.0 } else { 12.0 }).border_1().border_color(p.line);
    }
    if sh.has_work_area && !sh.panel_open && !is_flat {
        main_card = main_card.child(
            kui_ui::div(ui)
                .id_u64(reopen_panel_id).role(kgpui::Role.Button).aria_label(tr(ui, "Open work area", "打开工作区")).tab_index(0)
                .absolute().top(10.0).right(10.0).size(28.0).rounded(7.0).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(pro_icon(ui, ProIcon.SidebarRight, 15.0, p.muted))
        );
    }

    var main_wrap = kui_ui::div(ui).flex_1().min_w(0.0).h_full().child(main_card);
    if !is_flat {
        main_wrap = main_wrap.py_pad(8.0).pr(if sh.has_work_area && sh.panel_open && (inspector_idx < 0 || ui.viewport_w >= 860.0) { 4.0 } else { 8.0 });
    }

    if mobile { main_wrap = main_wrap.pl(8.0); }

    // --- Right-hand Multi-Tab Work Area ---
    let cur_slot = if sh.active_tab >= 0 && sh.active_tab < sh.tab_count { sh.tab_slots[sh.active_tab] } else { 0 };
    let work_body = render_work_tab_body(sh, ui, base, cur_slot, p);

    var work_inner = kui_ui::div(ui).size_full().bg(p.panel).overflow_hidden().flex_col();
    if is_flat {
        work_inner = work_inner.border_l_1().border_color(p.line);
    } else {
        work_inner = work_inner.rounded(12.0).border_1().border_color(p.line);
        // Tab strip for Inset work area
        var tabs_left = kui_ui::div(ui).flex_1().min_w(0.0).overflow_hidden().flex_row().items_center().gap(3.0);
        for ti in 0..sh.tab_count {
            let tslot = sh.tab_slots[ti];
            let sel = ti == sh.active_tab;
            var tab_pill = kui_ui::div(ui)
                .h(28.0).pl(8.0).pr(5.0).rounded(7.0)
                .bg(if sel { p.chip } else { kgpui::transparent_black() })
                .flex_row().items_center().gap(5.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(kui_ui::eid_index(base, 300 + ti)).role(kgpui::Role.Tab).tab_index(0).selected(sel)
                        .flex_row().items_center().gap(5.0).cursor_pointer()
                        .child(pro_icon(ui, work_tab_icon(tslot), 13.0, if sel { p.ink } else { p.muted }))
                        .child(kui_ui::text_el(ui, work_tab_title(ui, tslot)).max_w(108.0).truncate().text_size(12.0).font_weight(if sel { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular }).text_color(if sel { p.ink } else { p.muted }).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(kui_ui::eid_index(base, 320 + ti)).role(kgpui::Role.Button).aria_label("Close tab").tab_index(0)
                        .size(16.0).flex_none().rounded(4.0).hover_bg(p.hover).cursor_pointer()
                        .flex_row().items_center().justify_center()
                        .child(pro_icon(ui, ProIcon.Close, 10.0, p.faint))
                );
            if !sel { tab_pill = tab_pill.hover_bg(p.hover); }
            tabs_left = tabs_left.child(tab_pill);
        }
        tabs_left = tabs_left.child(
            kui_ui::div(ui)
                .id_u64(plus_tab_id).role(kgpui::Role.Button).aria_label(tr(ui, "New tab", "新标签页")).tab_index(0)
                .size(26.0).flex_none().rounded(7.0).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(pro_icon(ui, ProIcon.Plus, 13.0, p.muted))
        );

        let tab_strip = kui_ui::div(ui)
            .w_full().h(40.0).flex_none().px_pad(10.0).border_b_1().border_color(p.line_soft)
            .flex_row().items_center().justify_between().gap(4.0)
            .child(tabs_left)
            .child(
                kui_ui::div(ui)
                    .id_u64(fold_panel_id).role(kgpui::Role.Button).aria_label(tr(ui, "Close work area", "关闭工作区")).tab_index(0)
                    .size(28.0).flex_none().rounded(7.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().justify_center()
                    .child(pro_icon(ui, ProIcon.SidebarRight, 15.0, p.muted))
            );
        work_inner = work_inner.child(tab_strip);
    }
    work_inner = work_inner.child(
        kui_ui::div(ui).flex_1().min_h(0.0).w_full().overflow_y_scroll().child(work_body)
    );

    var work_outer = kui_ui::div(ui).w(panel_w).h_full().flex_none().child(work_inner);
    if !is_flat {
        work_outer = work_outer.py_pad(8.0).pr(8.0).pl(4.0);
    }

    // --- Assemble Root ---
    var root = kui_ui::div(ui)
        .relative().size_full().bg(p.page).overflow_hidden().flex_col();

    // Continuous 48px flat top bar (when Flat layout)
    if is_flat {
        var left_bar = kui_ui::div(ui)
            .w(side_w).h_full().flex_none().px_pad(10.0).bg(p.side_tint).border_r_1().border_color(p.line)
            .flex_row().items_center().justify_between().overflow_hidden();
        if !rail {
            left_bar = left_bar.child(
                kui_ui::div(ui)
                    .id_u64(ws_btn_id).role(kgpui::Role.Button).tab_index(0)
                    .flex_row().items_center().gap(6.0).px_pad(4.0).h(28.0).rounded(7.0).hover_bg(p.hover).cursor_pointer()
                    .child(
                        kui_ui::div(ui)
                            .size(18.0).flex_none().rounded(5.0)
                            .bg(if p.dark { kui_ui::rgb(0x2a2a2e) } else { kui_ui::rgb(0xffffff) })
                            .border_1().border_color(p.line_strong)
                            .flex_row().items_center().justify_center()
                            .child(kui_ui::text_el(ui, ws_letter).text_size(10.5).font_semibold().text_color(p.ink))
                    )
                    .child(kui_ui::text_el(ui, ws).text_size(13.5).font_medium().text_color(p.ink).whitespace_nowrap())
                    .child(pro_icon(ui, ProIcon.ChevronDown, 12.0, p.faint))
            );
        }
        left_bar = left_bar.child(
            kui_ui::div(ui)
                .id_u64(toggle_side_id).role(kgpui::Role.Button).aria_label(tr(ui, "Toggle sidebar", "切换侧边栏")).tab_index(0)
                .size(28.0).flex_none().rounded(7.0).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(pro_icon(ui, ProIcon.SidebarLeft, 15.0, p.muted))
        );

        var mid_actions = kui_ui::div(ui).flex_row().items_center().gap(4.0)
            .child(
                kui_ui::div(ui).size(28.0).rounded(7.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().justify_center()
                    .child(pro_icon(ui, ProIcon.Link, 14.0, p.muted))
            )
            .child(
                kui_ui::div(ui).size(28.0).rounded(7.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().justify_center()
                    .child(pro_icon(ui, ProIcon.MoreHorizontal, 14.0, p.muted))
            );
        if sh.has_work_area && !sh.panel_open {
            mid_actions = mid_actions.child(
                kui_ui::div(ui)
                    .id_u64(reopen_panel_id).role(kgpui::Role.Button).aria_label(tr(ui, "Open work area", "打开工作区")).tab_index(0)
                    .size(28.0).rounded(7.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().justify_center()
                    .child(pro_icon(ui, ProIcon.SidebarRight, 15.0, p.muted))
            );
        }

        let mid_bar = kui_ui::div(ui)
            .flex_1().min_w(0.0).h_full().px_pad(16.0).bg(p.panel)
            .flex_row().items_center().justify_between()
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(5.0)
                    .child(kui_ui::text_el(ui, active_label).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
                    .child(pro_icon(ui, ProIcon.ChevronDown, 12.0, p.faint))
            )
            .child(mid_actions);

        var top_bar = kui_ui::div(ui)
            .w_full().h(48.0).flex_none().border_b_1().border_color(p.line).flex_row().items_center()
            .child(left_bar)
            .child(mid_bar);

        if sh.has_work_area && sh.panel_open {
            top_bar = top_bar.child(
                kui_ui::div(ui)
                    .w(panel_w).h_full().flex_none().px_pad(12.0).bg(p.panel).border_l_1().border_color(p.line)
                    .flex_row().items_center().justify_between()
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(4.0).min_w(0.0)
                            .child(
                                kui_ui::div(ui).h(28.0).px_pad(8.0).rounded(7.0).bg(p.chip)
                                    .flex_row().items_center().gap(6.0)
                                    .child(pro_icon(ui, work_tab_icon(cur_slot), 13.0, p.muted))
                                    .child(kui_ui::text_el(ui, work_tab_title(ui, cur_slot)).max_w(130.0).truncate().text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
                            )
                            .child(
                                kui_ui::div(ui)
                                    .id_u64(plus_tab_id).role(kgpui::Role.Button).aria_label(tr(ui, "New tab", "新标签页")).tab_index(0)
                                    .size(26.0).flex_none().rounded(7.0).hover_bg(p.hover).cursor_pointer()
                                    .flex_row().items_center().justify_center()
                                    .child(pro_icon(ui, ProIcon.Plus, 13.0, p.muted))
                            )
                    )
                    .child(
                        kui_ui::div(ui)
                            .id_u64(fold_panel_id).role(kgpui::Role.Button).aria_label(tr(ui, "Close work area", "关闭工作区")).tab_index(0)
                            .size(28.0).flex_none().rounded(7.0).hover_bg(p.hover).cursor_pointer()
                            .flex_row().items_center().justify_center()
                            .child(pro_icon(ui, ProIcon.SidebarRight, 15.0, p.muted))
                    )
            );
        }
        root = root.child(top_bar);
    }

    var body_row = kui_ui::div(ui).flex_1().min_h(0.0).w_full().flex_row();
    if !mobile { body_row = body_row.child(side); }
    body_row = body_row.child(main_wrap);
    if inspector_idx >= 0 {
        if inspector_w > 1.0 && ui.viewport_w >= 860.0 {
            body_row = body_row.child(kui_ui::div(ui).w(inspector_w).h_full().flex_none().overflow_hidden()
                .opacity(min(1.0,inspector_w/sh.panel_width)).child(kui_ui::El {ui:ui,idx:inspector_idx}));
        }
    } else if sh.has_work_area && sh.panel_open {
        body_row = body_row.child(work_outer);
    }
    root = root.child(body_row);
    if inspector_idx >= 0 && inspector_w > 1.0 && sh.panel_open {
        root = root.child(kui_ui::div(ui).id_u64(kui_ui::eid_child(base,"panel-size")).absolute()
            .right(inspector_w-3.0).w(6.0).top(0.0).bottom(0.0).hover_bg(p.line_strong).cursor_ew_resize());
    }

    if bound && !mobile && !rail {
        root = root.child(kui_ui::div(ui).id_u64(kui_ui::eid_child(base,"side-size"))
            .absolute().left(side_w-3.0).w(6.0).top(0.0).bottom(0.0).cursor_ew_resize());
    }
    if mobile && drawer > 0.001 {
        let progress = pro_ease(drawer);
        root = root.child(kui_ui::div(ui).id_u64(scrim_btn).absolute().overlay().inset_0().z_index(18)
            .bg(kgpui::hsla(0.0,0.0,0.0,0.45*progress)).flex_row()
            .child(side.id_u64(kui_ui::eid_child(base,"drawer-body")).relative().left(-side_w*(1.0-progress)).border_r_1().border_color(p.line_strong)));
    }

    // Workspace switcher popover
    if sh.ws_menu_open {
        let ws_opts: const u8[:][3] = ["Acme", "Fieldwork", "Northwind"];
        var ws_pop = kui_ui::div(ui)
            .absolute().overlay().z_index(20)
            .top(44.0).left(12.0).w(220.0).p(5.0).rounded(11.0)
            .bg(p.card).border_1().border_color(p.line_strong).shadow_md().flex_col().gap(2.0)
            .child(kui_ui::text_el(ui, tr(ui, "Workspaces", "工作区")).px_pad(8.0).py_pad(4.0).text_size(11.5).text_color(p.faint));
        for wi in 0..3 {
            let is_cur = if bound { ws_opts[wi] == ws } else { sh.workspace_idx == wi };
            var wrow = kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(base, 220 + wi)).role(kgpui::Role.MenuItem).tab_index(0)
                .w_full().h(30.0).px_pad(8.0).rounded(7.0).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, ws_opts[wi]).text_size(13.0).text_color(p.ink));
            if is_cur { wrow = wrow.child(pro_icon(ui, ProIcon.Check, 13.0, p.ink)); }
            ws_pop = ws_pop.child(wrow);
        }
        root = root.child(ws_pop);
    }

    // Command palette modal (⌘K)
    if sh.cmd_open {
        var cmd_rows = kui_ui::div(ui).w_full().p(6.0).flex_col().gap(2.0);
        let lim = min(7, nav_items.len);
        for ci in 0..lim {
            let item = nav_items[ci];
            cmd_rows = cmd_rows.child(
                kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(base, 350 + ci)).role(kgpui::Role.ListBoxOption).tab_index(0)
                    .w_full().h(32.0).px_pad(10.0).rounded(7.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(9.0)
                    .child(pro_icon(ui, item.icon, 15.0, p.muted))
                    .child(kui_ui::text_el(ui, item.label).text_size(13.0).text_color(p.ink))
            );
        }
        let scrim = if p.dark { kgpui::hsla(0.0, 0.0, 0.0, 0.45) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.16) };
        root = root.child(
            kui_ui::div(ui)
                .id_u64(cmd_close_id).absolute().overlay().z_index(30).inset_0()
                .bg(scrim).pt(64.0).px_pad(16.0).flex_row().justify_center().items_start()
                .child(
                    kui_ui::div(ui)
                        .w_full().max_w(480.0).rounded(12.0).bg(p.card).border_1().border_color(p.line_strong).shadow_lg().overflow_hidden().flex_col()
                        .child(
                            kui_ui::div(ui)
                                .w_full().h(42.0).px_pad(12.0).border_b_1().border_color(p.line)
                                .flex_row().items_center().gap(8.0)
                                .child(pro_icon(ui, ProIcon.Search, 15.0, p.muted))
                                .child(kui_ui::text_el(ui, tr(ui, "Jump to screen, project or command…", "跳转到页面、项目或命令…")).flex_1().min_w(0.0).text_size(13.0).text_color(p.muted).truncate())
                                .child(
                                    kui_ui::div(ui).flex_none().px_pad(5.0).h(18.0).rounded(4.0).bg(p.chip)
                                        .flex_row().items_center().justify_center()
                                        .child(kui_ui::text_el(ui, "ESC").text_size(10.5).font_mono().text_color(p.faint))
                                )
                        )
                        .child(cmd_rows)
                )
        );
    }

    root
}

// Interactive KUI Pro AppShell demo (Inset & Flat framing).
fn app_shell_demo(ui: kui_ui::Ui&, flat: bool = false) -> kui_ui::El {
    let key = if flat { "demo:app-shell-flat" } else { "demo:app-shell" };
    let sid1 = kui_ui::eid_hash(str(key, ":s1"));
    let sid2 = kui_ui::eid_hash(str(key, ":s2"));
    let sid3 = kui_ui::eid_hash(str(key, ":s3"));

    var sh = app_shell_new(if flat { "app-shell-flat" } else { "app-shell" }, if flat { AppShellLayout.Flat } else { AppShellLayout.Inset });
    {
        let r1 .= ui.state_of(sid1);
        if r1.initialized {
            let v = r1.int_val;
            sh.workspace_idx = v & 3;
            sh.active_nav = (v >> 2) & 15;
            sh.news_count = (v >> 6) & 3;
            sh.guide_mask = (v >> 8) & 15;
            sh.doc_check_mask = (v >> 12) & 15;
            sh.sidebar_collapsed = ((v >> 16) & 1) == 1;
            sh.panel_open = ((v >> 17) & 1) == 1;
            sh.guide_open = ((v >> 18) & 1) == 1;
            sh.ws_menu_open = ((v >> 19) & 1) == 1;
            sh.user_menu_open = ((v >> 20) & 1) == 1;
            sh.cmd_open = ((v >> 21) & 1) == 1;
        }
    }
    {
        let r2 .= ui.state_of(sid2);
        if r2.initialized {
            let v2 = r2.int_val;
            sh.tab_count = max(1, min(5, v2 & 7));
            sh.active_tab = max(0, min(sh.tab_count - 1, (v2 >> 3) & 7));
            for i in 0..5 {
                let raw = (v2 >> (6 + i * 4)) & 15;
                sh.tab_slots[i] = if raw == 15 { -1 } else { raw };
            }
        }
    }
    let _ = sid3;

    let el = app_shell_render(sh, ui);

    {
        let r1 .= ui.state_of(sid1);
        r1.initialized = true;
        var v: i64 = (sh.workspace_idx & 3)
            | ((sh.active_nav & 15) << 2)
            | ((sh.news_count & 3) << 6)
            | ((sh.guide_mask & 15) << 8)
            | ((sh.doc_check_mask & 15) << 12);
        if sh.sidebar_collapsed { v = v | (1 << 16); }
        if sh.panel_open { v = v | (1 << 17); }
        if sh.guide_open { v = v | (1 << 18); }
        if sh.ws_menu_open { v = v | (1 << 19); }
        if sh.user_menu_open { v = v | (1 << 20); }
        if sh.cmd_open { v = v | (1 << 21); }
        r1.int_val = v;
    }
    {
        let r2 .= ui.state_of(sid2);
        r2.initialized = true;
        var v2: i64 = (sh.tab_count & 7) | ((sh.active_tab & 7) << 3);
        for i in 0..5 {
            let enc = if sh.tab_slots[i] < 0 { 15 } else { sh.tab_slots[i] & 15 };
            v2 = v2 | (enc << (6 + i * 4));
        }
        r2.int_val = v2;
    }
    el
}
