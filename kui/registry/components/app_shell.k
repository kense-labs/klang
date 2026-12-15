// Collapsible application frame with workspace sidebar, command search, and tabbed work area.
// Exact pure-K source-to-source port of KUI registry/src/components/app_shell.rs.
// Supports both Inset (rounded panels on a tinted stage) and Flat (edge-to-edge columns split
// by hairlines) layouts, collapsible 48px icon rail, left/right drag resizers with double-click
// reset, responsive <680px mobile drawer and <860px panel collapse, workspace/user popovers,
// live-filtering ⌘K command palette, multi-tab work area with live URL bar, and 5 canonical presets.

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
import primitives.clipboard;
import primitives.editor;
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
    unread: bool = false,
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
    sidebar_width: f32 = 272.0,
    mobile_side_open: bool = false,
    has_work_area: bool = true,
    panel_open: bool = true,
    panel_width: f32 = 360.0,
    panel_dragging: bool = false, panel_drag_x: f32 = 0.0, panel_start: f32 = 360.0,
    side_dragging: bool = false, side_drag_x: f32 = 0.0, side_start: f32 = 272.0,
    back_label: const u8[:] = "",
    header_title: const u8[:] = "",
    custom_workspace: const u8[:] = "",
    cmd_editor: Editor = Editor { id: 0, mode: InputMode.Single, .. },
    url_editor: Editor = Editor { id: 0, mode: InputMode.Single, .. },
    browser_url: u8[..128] = [],
    last_event: AppShellEvent = AppShellEvent.None,
    last_event_arg: u8[..64] = [],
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
                        .child(pro_icon(ui, item.icon, 16.0, if is_act { p.ink } else { p.muted }))
                        .child(kui_ui::text_el(ui, item.label).flex_1().min_w(0.0).text_size(13.0).font_medium().text_color(if is_act { p.ink } else { p.text }).truncate())
                );
            if !is_act {
                row = row.hover_bg(p.hover);
            }
            if item.unread {
                row = row.child(kui_ui::div(ui).size(6.0).flex_none().rounded_full().bg(p.blue));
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

// --- Full upstream AppShell helpers, presets & builders ---

fn emit_shell_event(sh: AppShell&, ev: AppShellEvent, arg: const u8[:] = "") {
    sh.last_event = ev;
    sh.last_event_arg.resize(0);
    let n = min(arg.len, 64);
    if n > 0 { sh.last_event_arg.append(arg[0..n]); }
}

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

fn work_tab_key(slot: i64) -> const u8[:] {
    if slot == 1 { return "terminal"; }
    if slot == 2 { return "browser"; }
    if slot == 3 { return "notes"; }
    if slot == 4 { return "geo"; }
    if slot == 5 { return "tokens"; }
    if slot == 6 { return "checklist"; }
    if slot == 7 { return "budget"; }
    "new-tab"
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
            emit_shell_event(sh, AppShellEvent.OpenTool, work_tab_key(slot));
            return;
        }
    }
    // Replace active tab if it is a blank NewTab
    if sh.active_tab >= 0 && sh.active_tab < sh.tab_count && sh.tab_slots[sh.active_tab] == 0 {
        sh.tab_slots[sh.active_tab] = slot;
        sh.panel_open = true;
        emit_shell_event(sh, AppShellEvent.OpenTool, work_tab_key(slot));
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
    emit_shell_event(sh, AppShellEvent.OpenTool, work_tab_key(slot));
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
        emit_shell_event(sh, AppShellEvent.PanelOpen, "false");
    } else if sh.active_tab >= sh.tab_count {
        sh.active_tab = sh.tab_count - 1;
    }
}

fn app_shell_apply_preset(sh: AppShell&, preset: AppShellPreset) {
    sh.preset = preset;
    sh.custom_workspace = "";
    sh.active_nav = 0;
    match preset {
        Chat => {
            sh.workspace_idx = 0;
            sh.back_label = "";
            sh.side_cards = true;
            sh.has_work_area = true;
            sh.panel_open = true;
        },
        Agent => {
            sh.workspace_idx = 1;
            sh.back_label = "";
            sh.side_cards = false;
            sh.has_work_area = true;
            sh.panel_open = true;
        },
        Settings => {
            sh.workspace_idx = 0;
            sh.back_label = "Settings";
            sh.side_cards = false;
            sh.has_work_area = false;
            sh.panel_open = false;
        },
        Issues => {
            sh.workspace_idx = 2;
            sh.back_label = "";
            sh.side_cards = false;
            sh.has_work_area = false;
            sh.panel_open = false;
        },
        Crm => {
            sh.workspace_idx = 2;
            sh.back_label = "";
            sh.side_cards = false;
            sh.has_work_area = false;
            sh.panel_open = false;
        },
    }
}

fn app_shell_new(id_str: const u8[:] = "app-shell", layout: AppShellLayout = AppShellLayout.Inset) -> AppShell {
    var sh = AppShell {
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
        sidebar_width: 272.0,
        mobile_side_open: false,
        has_work_area: true,
        panel_open: true,
        panel_width: 360.0,
        panel_dragging: false,
        panel_drag_x: 0.0,
        panel_start: 360.0,
        side_dragging: false,
        side_drag_x: 0.0,
        side_start: 272.0,
        back_label: "",
        header_title: "",
        custom_workspace: "",
        tab_slots: [0, -1, -1, -1, -1],
        tab_count: 1,
        active_tab: 0,
        doc_check_mask: 3,
        ..
    };
    let base = kui_ui::eid_hash(id_str);
    sh.cmd_editor = Editor { id: kui_ui::eid_child(base, "cmd-editor"), mode: InputMode.Single, .. };
    sh.url_editor = Editor { id: kui_ui::eid_child(base, "url-editor"), mode: InputMode.Single, .. };
    sh
}

fn app_shell_with_preset(sh: AppShell, preset: AppShellPreset) -> AppShell {
    var out = sh;
    app_shell_apply_preset(out, preset);
    out
}

fn app_shell_with_layout(sh: AppShell, layout: AppShellLayout) -> AppShell {
    var out = sh;
    out.layout = layout;
    out
}

fn app_shell_with_workspace(sh: AppShell, workspace: const u8[:]) -> AppShell {
    var out = sh;
    out.custom_workspace = workspace;
    if workspace == "Acme" { out.workspace_idx = 0; }
    else if workspace == "Fieldwork" { out.workspace_idx = 1; }
    else if workspace == "Northwind" { out.workspace_idx = 2; }
    out
}

fn app_shell_with_active(sh: AppShell, active_idx: i64) -> AppShell {
    var out = sh;
    out.active_nav = max(0, active_idx);
    out
}

fn app_shell_with_side_cards(sh: AppShell, show: bool) -> AppShell {
    var out = sh;
    out.side_cards = show;
    out
}

fn app_shell_with_sidebar_collapsed(sh: AppShell, collapsed: bool) -> AppShell {
    var out = sh;
    out.sidebar_collapsed = collapsed;
    out
}

fn app_shell_with_work_area(sh: AppShell, enabled: bool, open: bool) -> AppShell {
    var out = sh;
    out.has_work_area = enabled;
    out.panel_open = enabled && open;
    out
}

fn app_shell_with_panel_width(sh: AppShell, width: f32) -> AppShell {
    var out = sh;
    out.panel_width = min(520.0, max(240.0, width));
    out
}

fn app_shell_with_back_label(sh: AppShell, label: const u8[:]) -> AppShell {
    var out = sh;
    out.back_label = label;
    out
}

fn app_shell_with_header_title(sh: AppShell, title: const u8[:]) -> AppShell {
    var out = sh;
    out.header_title = title;
    out
}

fn app_shell_set_panel_open(sh: AppShell&, open: bool) {
    sh.panel_open = open;
}

fn app_shell_is_panel_open(sh: const AppShell&) -> bool {
    sh.panel_open
}

fn app_shell_set_active(sh: AppShell&, active_idx: i64) {
    sh.active_nav = max(0, active_idx);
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

fn trim_ascii_ws(s: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    var hi: i64 = s.len;
    while lo < hi && (s[lo] == ' ' || s[lo] == '\t' || s[lo] == '\r' || s[lo] == '\n') { lo += 1; }
    while hi > lo && (s[hi - 1] == ' ' || s[hi - 1] == '\t' || s[hi - 1] == '\r' || s[hi - 1] == '\n') { hi -= 1; }
    s[lo..hi]
}

fn set_browser_url(sh: AppShell&, raw: const u8[:]) {
    let trimmed = trim_ascii_ws(raw);
    sh.browser_url.resize(0);
    if trimmed.len == 0 { return; }
    if !contains_ci(trimmed, "://") {
        let prefix: const u8[:] = "https://";
        let n_pre = min(prefix.len, 128);
        sh.browser_url.append(prefix[0..n_pre]);
    }
    let rem = max(0, 128 - sh.browser_url.len);
    let n = min(trimmed.len, rem);
    if n > 0 { sh.browser_url.append(trimmed[0..n]); }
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
        let url_display: const u8[:] = if sh.browser_url.len > 0 { sh.browser_url } else { "https://arxiv.org/abs/2611.04102" };
        return kui_ui::div(ui)
            .w_full().p(12.0).flex_col().gap(10.0)
            .child(
                kui_ui::div(ui)
                    .w_full().h(28.0).px_pad(9.0).rounded(7.0).bg(p.chip)
                    .flex_row().items_center().gap(6.0).overflow_hidden()
                    .child(pro_icon(ui, ProIcon.Globe, 13.0, p.faint))
                    .child(kui_ui::text_el(ui, url_display).text_size(11.5).text_color(p.muted).truncate())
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
        // Q3 launch budget Sheet (Delta column uses p.text matching app_shell.rs:2195)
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
                    .child(kui_ui::text_el(ui, c3).w(48.0).flex_none().text_size(11.5).font_mono().text_color(p.text).text_right())
            );
        }
        return kui_ui::div(ui)
            .w_full().p(12.0).flex_col().gap(10.0)
            .child(kui_ui::text_el(ui, "sheets.google.com").text_size(11.5).text_color(p.muted))
            .child(tbl);
    }

    // Default: NewTab with real url_editor
    var tools_card = kui_ui::div(ui)
        .w_full().rounded(10.0).bg(p.card).border_1().border_color(p.line).overflow_hidden().flex_col();
    let t_icons: ProIcon[3] = [ProIcon.Terminal, ProIcon.Globe, ProIcon.Note];
    let t_names: const u8[:][3] = ["Terminal", "Browser", tr(ui, "Notes", "笔记")];
    let t_kbds: const u8[:][3] = ["⌃`", "⌘⇧B", "⌘⇧N"];
    for ti in 0..3 {
        let tid = kui_ui::eid_index(base, 400 + ti);
        var trow = kui_ui::div(ui)
            .id_u64(tid).role(kgpui::Role.Button).tab_index(0)
            .w_full().h(38.0).px_pad(10.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
            .flex_row().items_center().gap(9.0)
            .child(pro_icon(ui, t_icons[ti], 15.0, p.muted))
            .child(kui_ui::text_el(ui, t_names[ti]).flex_1().min_w(0.0).text_size(13.0).font_medium().text_color(p.ink).truncate())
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
    for si in 0..4 {
        let sid = kui_ui::eid_index(base, 420 + si);
        var srow = kui_ui::div(ui)
            .id_u64(sid).role(kgpui::Role.Button).tab_index(0)
            .w_full().py_pad(8.0).px_pad(10.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
            .flex_row().items_center().gap(9.0)
            .child(
                kui_ui::div(ui).size(24.0).flex_none().rounded(6.0).bg(p.chip)
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, s_badges[si]).text_size(11.0).font_medium().text_color(p.muted))
            )
            .child(
                kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                    .child(kui_ui::text_el(ui, s_titles[si]).text_size(12.5).font_medium().text_color(p.ink).truncate())
                    .child(kui_ui::text_el(ui, s_hosts[si]).text_size(11.5).text_color(p.muted).truncate())
            );
        if si > 0 { srow = srow.border_t_1().border_color(p.line_soft); }
        sug_card = sug_card.child(srow);
    }

    let url_focused = ui.is_focused(sh.url_editor.id);
    kui_ui::div(ui)
        .w_full().p(12.0).flex_col().gap(16.0)
        .child(
            kui_ui::div(ui)
                .w_full().h(32.0).px_pad(10.0).rounded(8.0).bg(p.chip).border_1()
                .border_color(if url_focused { p.focus } else { p.line })
                .flex_row().items_center().gap(7.0)
                .child(pro_icon(ui, ProIcon.Search, 13.0, p.faint))
                .child(input_line(
                    ui,
                    sh.url_editor,
                    tr(ui, "Search or enter URL", "搜索或输入网址"),
                    12.5,
                    24.0,
                    p.ink,
                    p.muted,
                    p.accent_soft,
                ))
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
    let base = kui_ui::eid_hash(sh.id_str);
    let cmd_id = kui_ui::eid_child(base, "cmd-editor");
    let url_id = kui_ui::eid_child(base, "url-editor");
    // Handle Ctrl/Cmd+C copy before app_shell_page (no slice params in scope for §5.1).
    if ui.is_focused(cmd_id) || ui.is_focused(url_id) {
        for ev in ui.events {
            if ev.kind == kui_ui::UiEventKind.KeyDown && (ev.ctrl || ev.meta) {
                let k = ui.event_key_name(ev);
                if k == "c" || k == "C" {
                    if ui.is_focused(cmd_id) { clipboard_write(ui, sh.cmd_editor.value); }
                    else if ui.is_focused(url_id) { clipboard_write(ui, sh.url_editor.value); }
                }
            }
        }
    }
    app_shell_page(sh, ui, kui_ui::div(ui), false, base)
}

// Single-line Editor input handler that reads ui immutably (never mutates ui.clipboard_buf),
// so app_shell_page can process live typing for cmd_editor/url_editor with bound slice args (§5.1).
fn shell_edit_input(ed: Editor&, ui: const kui_ui::Ui&) -> EditEvent {
    if ed.disabled || ed.read_only || !ui.is_focused(ed.id) { return EditEvent.None; }
    var ev_out = EditEvent.None;
    ed.cursor = min(ed.value.len, max(0, ed.cursor));
    while ed.cursor > 0 && ed.cursor < ed.value.len && (ed.value[ed.cursor] & 0xc0) == 0x80 { ed.cursor -= 1; }
    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.TextInput {
            if ev.codepoint >= 32 {
                var cp: u8[..256] = [];
                append_utf8(cp, ev.codepoint);
                ed.insert_text(cp);
                ev_out = EditEvent.Changed;
            } else {
                let raw = ui.event_key_name(ev);
                var off: i64 = 0;
                while off < raw.len {
                    let cp_v, nxt = kui_ui::utf8_next(raw, off);
                    off = nxt;
                    if cp_v >= 32 {
                        var cp: u8[..256] = [];
                        append_utf8(cp, cp_v);
                        ed.insert_text(cp);
                        ev_out = EditEvent.Changed;
                    }
                }
            }
        } else if ev.kind == kui_ui::UiEventKind.KeyDown {
            let k = ui.event_key_name(ev);
            if k == "Backspace" || k == "Delete" {
                if ed.select_all {
                    ed.editor_replace(0, ed.value.len, "");
                    ev_out = EditEvent.Changed;
                } else if k == "Backspace" && ed.cursor > 0 {
                    ed.editor_replace(previous_char(ed.value, ed.cursor), ed.cursor, "");
                    ev_out = EditEvent.Changed;
                } else if k == "Delete" && ed.cursor < ed.value.len {
                    ed.editor_replace(ed.cursor, following_char(ed.value, ed.cursor), "");
                    ev_out = EditEvent.Changed;
                }
            } else if k == "Return" {
                ev_out = EditEvent.Submitted;
            } else if k == "Escape" {
                ev_out = EditEvent.Cancelled;
            } else if k == "Left" {
                ed.cursor = if ed.select_all { 0 } else { previous_char(ed.value, ed.cursor) };
                ed.select_all = false;
            } else if k == "Right" {
                ed.cursor = if ed.select_all { ed.value.len } else { following_char(ed.value, ed.cursor) };
                ed.select_all = false;
            } else if k == "Home" {
                ed.cursor = 0; ed.select_all = false;
            } else if k == "End" {
                ed.cursor = ed.value.len; ed.select_all = false;
            } else if (ev.ctrl || ev.meta) && (k == "a" || k == "A") {
                ed.select_all = true;
            } else if (ev.ctrl || ev.meta) && (k == "v" || k == "V") {
                let clip = clipboard_read(ui);
                if clip.len > 0 {
                    ed.insert_text(clip);
                    ev_out = EditEvent.Changed;
                }
            }
        }
    }
    ev_out
}

fn in_handle_bounds(b: kui_ui::Bounds, x: f32, y: f32) -> bool {
    b.size.width > 0.0 && b.size.height > 0.0
        && x >= b.origin.x && x <= b.origin.x + b.size.width
        && y >= b.origin.y && y <= b.origin.y + b.size.height
}

// Bound and standalone shells share left sidebar drag-resizing, double-click reset (272px),
// and smooth width slide interpolation. Guarded per-frame so calling before app_shell_page never double-applies.
fn page_sidebar_width(sh: AppShell&, ui: kui_ui::Ui&, base: u64) -> f32 {
    if ui.viewport_w < 680.0 {
        sh.side_dragging = false;
        return 0.0;
    }
    let handle = kui_ui::eid_child(base, "side-size");
    let frame_key = kui_ui::eid_child(handle, "drag-frame");
    let hb = ui.bounds_of(handle);
    var dragging = sh.side_dragging;
    var already_done = false;
    {
        let df .= ui.state_of(frame_key);
        if df.initialized && df.int_val == ui.frame_index {
            already_done = true;
            dragging = df.bool_val;
        } else {
            df.initialized = true;
            df.int_val = ui.frame_index;
        }
    }
    if !already_done && !sh.sidebar_collapsed {
        for ev in ui.events {
            if ev.kind == kui_ui::UiEventKind.MouseDown && ev.button == 1
                && (ui.is_pressed(handle) || ui.was_clicked(handle) || in_handle_bounds(hb, ev.x, ev.y))
            {
                if ev.clicks >= 2 {
                    sh.sidebar_width = 272.0;
                    sh.side_dragging = false;
                    dragging = true;
                } else {
                    sh.side_drag_x = ev.x;
                    sh.side_start = sh.sidebar_width;
                    sh.side_dragging = true;
                    dragging = true;
                }
            } else if sh.side_dragging && (ev.kind == kui_ui::UiEventKind.MouseMove || ev.kind == kui_ui::UiEventKind.MouseUp) {
                sh.sidebar_width = if ev.cancelled {
                    sh.side_start
                } else {
                    min(380.0, max(220.0, sh.side_start + ev.x - sh.side_drag_x))
                };
                dragging = true;
                if ev.kind == kui_ui::UiEventKind.MouseUp || ev.cancelled {
                    sh.side_dragging = false;
                }
            }
        }
        if ui.double_clicked_eid == handle {
            sh.sidebar_width = 272.0;
            sh.side_dragging = false;
            dragging = true;
        }
        if !ui.mouse_down_left { sh.side_dragging = false; }
        ui.state_of(frame_key).bool_val = dragging;
    } else if sh.sidebar_collapsed {
        sh.side_dragging = false;
    }
    let target: f32 = if sh.sidebar_collapsed { 48.0 } else { sh.sidebar_width };
    let w = control_width(ui, handle, target, 0.25, disabled_motion() || ui.reduced_motion || dragging);
    if w < 62.0 { 48.0 } else { w }
}

// The page and shell use the same sampled width. Dragging and double-click reset (360px) bypass interpolation.
fn page_panel_width(sh: AppShell&, ui: kui_ui::Ui&, base: u64) -> f32 {
    if ui.viewport_w < 860.0 {
        sh.panel_dragging = false;
        return 0.0;
    }
    let handle = kui_ui::eid_child(base, "panel-size");
    if ui.was_clicked(kui_ui::eid_child(base, "fold-panel")) { sh.panel_open = false; }
    if ui.was_clicked(kui_ui::eid_child(base, "reopen-panel")) { sh.panel_open = true; }
    let frame_key = kui_ui::eid_child(handle, "drag-frame");
    let hb = ui.bounds_of(handle);
    var dragging = sh.panel_dragging;
    var already_done = false;
    {
        let df .= ui.state_of(frame_key);
        if df.initialized && df.int_val == ui.frame_index {
            already_done = true;
            dragging = df.bool_val;
        } else {
            df.initialized = true;
            df.int_val = ui.frame_index;
        }
    }
    if !already_done {
        for ev in ui.events {
            if ev.kind == kui_ui::UiEventKind.MouseDown && ev.button == 1
                && (ui.is_pressed(handle) || ui.was_clicked(handle) || in_handle_bounds(hb, ev.x, ev.y))
            {
                if ev.clicks >= 2 {
                    sh.panel_width = 360.0;
                    sh.panel_dragging = false;
                    dragging = true;
                } else {
                    sh.panel_drag_x = ev.x;
                    sh.panel_start = sh.panel_width;
                    sh.panel_dragging = true;
                    dragging = true;
                }
            } else if sh.panel_dragging && (ev.kind == kui_ui::UiEventKind.MouseMove || ev.kind == kui_ui::UiEventKind.MouseUp) {
                sh.panel_width = if ev.cancelled {
                    sh.panel_start
                } else {
                    min(520.0, max(280.0, sh.panel_start + sh.panel_drag_x - ev.x))
                };
                dragging = true;
                if ev.kind == kui_ui::UiEventKind.MouseUp || ev.cancelled {
                    sh.panel_dragging = false;
                }
            }
        }
        if ui.double_clicked_eid == handle {
            sh.panel_width = 360.0;
            sh.panel_dragging = false;
            dragging = true;
        }
        if !ui.mouse_down_left { sh.panel_dragging = false; }
        ui.state_of(frame_key).bool_val = dragging;
    }
    let target: f32 = if sh.panel_open { sh.panel_width } else { 0.0 };
    let w = control_width(ui, handle, target, 0.26, disabled_motion() || ui.reduced_motion || dragging);
    if w > 1.0 { w } else { 0.0 }
}

fn inspector_panel(sh: AppShell&, ui: kui_ui::Ui&, base: u64, title: const u8[:], icon: ProIcon, content: kui_ui::El) -> kui_ui::El {
    let p = pro_palette();
    let body = pro_view_transition(ui, kui_ui::eid_child(base, "insp-tx"), kui_ui::eid_hash(title) as i64, content);
    if sh.layout == AppShellLayout.Flat {
        return kui_ui::div(ui)
            .w(sh.panel_width).h_full().flex_none()
            .bg(p.panel).border_l_1().border_color(p.line).flex_col()
            .child(
                kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "custom-panel-flat-scroll"))
                    .flex_1().min_h_0().w_full().overflow_y_scroll().flex_col().child(body.flex_none())
            );
    }
    let head = kui_ui::div(ui).h(44.0).w_full().flex_none().px_pad(12.0).border_b_1().border_color(p.line_soft)
        .flex_row().items_center().justify_between().gap(8.0)
        .child(kui_ui::div(ui).h(28.0).min_w_0().max_w(max(120.0, sh.panel_width - 76.0)).rounded(7.0).bg(p.chip).px_pad(8.0)
            .flex_row().items_center().gap(6.0).child(pro_icon(ui, icon, 13.0, p.muted).flex_none())
            .child(kui_ui::text_el(ui, title).min_w_0().text_size(12.5).font_medium().text_color(p.ink).truncate()))
        .child(kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "fold-panel")).role(kgpui::Role.Button).tab_index(0)
            .aria_label(tr(ui, "Fold work area", "收起工作区")).size(28.0).flex_none().rounded(7.0).hover_bg(p.hover)
            .focus_ring(p.focus).cursor_pointer().flex_row().items_center().justify_center()
            .child(pro_icon(ui, ProIcon.SidebarRight, 15.0, p.muted)));
    kui_ui::div(ui).w(sh.panel_width).h_full().flex_none().py_pad(8.0).pl(4.0).pr(8.0)
        .child(kui_ui::div(ui).size_full().min_h_0().flex_col().overflow_hidden().bg(p.panel)
            .rounded(12.0).border_1().border_color(p.line).child(head)
            .child(kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "custom-panel-scroll")).flex_1().min_h_0()
                .w_full().overflow_y_scroll().flex_col().child(body.flex_none())))
}

fn app_shell_page(sh: AppShell&, ui: kui_ui::Ui&, page: kui_ui::El, bound: bool, base: u64,
                  workspace: const u8[:] = "Acme", user: const u8[:] = "Alex Morgan", email: const u8[:] = "alex@acme.ai",
                  items: const ShellNavItem[:] = [], groups: const ShellNavGroup[:] = [],
                  inspector_idx: i32 = -1, inspector_w: f32 = 0.0) -> kui_ui::El {
    let p = pro_palette();
    let is_flat = sh.layout == AppShellLayout.Flat;
    let mobile = ui.viewport_w < 680.0;
    let medium = ui.viewport_w < 860.0;

    // Reset per-frame emitted event before processing this frame's inputs
    sh.last_event = AppShellEvent.None;
    sh.last_event_arg.resize(0);

    // Ensure embedded editors have stable ElementIds tied to `base`
    let cmd_ed_id = kui_ui::eid_child(base, "cmd-editor");
    if sh.cmd_editor.id != cmd_ed_id {
        sh.cmd_editor.id = cmd_ed_id;
        sh.cmd_editor.mode = InputMode.Single;
    }
    let url_ed_id = kui_ui::eid_child(base, "url-editor");
    if sh.url_editor.id != url_ed_id {
        sh.url_editor.id = url_ed_id;
        sh.url_editor.mode = InputMode.Single;
    }

    // ElementIds for shell controls
    let mobile_btn = kui_ui::eid_child(base, "mobile-open");
    let scrim_btn = kui_ui::eid_child(base, "mobile-scrim");
    let ws_btn_id = kui_ui::eid_child(base, "ws-btn");
    let ws_scrim_id = kui_ui::eid_child(base, "ws-scrim");
    let back_btn_id = kui_ui::eid_child(base, "back-btn");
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
    let cmd_card_id = kui_ui::eid_child(base, "cmd-card");

    // Detect global shell keyboard shortcuts (Cmd/Ctrl+K and Escape)
    var cmd_k_pressed = false;
    var esc_pressed = false;
    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.KeyDown {
            let k = ui.event_key_name(ev);
            if (ev.meta || ev.ctrl) && (k == "k" || k == "K") {
                cmd_k_pressed = true;
            } else if k == "Escape" {
                esc_pressed = true;
            }
        }
    }

    if !mobile {
        sh.mobile_side_open = false;
    } else if ui.was_clicked(mobile_btn) {
        sh.mobile_side_open = true;
        sh.ws_menu_open = false;
        sh.user_menu_open = false;
    }
    if ui.was_clicked(scrim_btn) {
        sh.mobile_side_open = false;
    }

    if cmd_k_pressed {
        sh.cmd_open = !sh.cmd_open;
        sh.ws_menu_open = false;
        sh.user_menu_open = false;
        if sh.cmd_open {
            sh.cmd_editor.set_text("");
            ui.set_focus(sh.cmd_editor.id, false);
        } else if ui.is_focused(sh.cmd_editor.id) {
            ui.clear_focus();
        }
    }
    if esc_pressed && (sh.cmd_open || sh.ws_menu_open || sh.user_menu_open || sh.mobile_side_open) {
        sh.cmd_open = false;
        sh.ws_menu_open = false;
        sh.user_menu_open = false;
        sh.mobile_side_open = false;
        if ui.is_focused(sh.cmd_editor.id) { ui.clear_focus(); }
    }

    // Handle top-level button clicks
    if ui.was_clicked(back_btn_id) {
        emit_shell_event(sh, AppShellEvent.Back, sh.back_label);
    }
    if ui.was_clicked(ws_btn_id) {
        sh.ws_menu_open = !sh.ws_menu_open;
        sh.user_menu_open = false;
    }
    if ui.was_clicked(ws_scrim_id) {
        sh.ws_menu_open = false;
    }
    if ui.was_clicked(toggle_side_id) {
        if mobile {
            sh.mobile_side_open = !sh.mobile_side_open;
        } else {
            sh.sidebar_collapsed = !sh.sidebar_collapsed;
            emit_shell_event(sh, AppShellEvent.SidebarCollapsed, if sh.sidebar_collapsed { "true" } else { "false" });
        }
        ui.request_animation_frame();
        sh.ws_menu_open = false;
        sh.user_menu_open = false;
    }
    if ui.was_clicked(expand_rail_id) {
        sh.sidebar_collapsed = false;
        emit_shell_event(sh, AppShellEvent.SidebarCollapsed, "false");
        ui.request_animation_frame();
    }
    if ui.was_clicked(side_search_id) {
        sh.cmd_open = !sh.cmd_open;
        sh.ws_menu_open = false;
        sh.user_menu_open = false;
        if sh.cmd_open {
            sh.cmd_editor.set_text("");
            ui.set_focus(sh.cmd_editor.id, false);
        } else if ui.is_focused(sh.cmd_editor.id) {
            ui.clear_focus();
        }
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
        emit_shell_event(sh, AppShellEvent.PanelOpen, "false");
    }
    if ui.was_clicked(reopen_panel_id) {
        sh.panel_open = true;
        emit_shell_event(sh, AppShellEvent.PanelOpen, "true");
    }
    if ui.was_clicked(plus_tab_id) {
        add_blank_tab(sh);
    }
    if ui.was_clicked(cmd_close_id) {
        sh.cmd_open = false;
        if ui.is_focused(sh.cmd_editor.id) { ui.clear_focus(); }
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
            sh.custom_workspace = "";
            sh.ws_menu_open = false;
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
    // Check NewTab tool & suggested item clicks + url_editor input BEFORE building nav_items/nav_groups
    if inspector_idx < 0 && sh.has_work_area && sh.panel_open && !medium {
        let t_slots: i64[3] = [1, 2, 3];
        for ti in 0..3 {
            if ui.was_clicked(kui_ui::eid_index(base, 400 + ti)) {
                open_work_slot(sh, t_slots[ti]);
            }
        }
        let s_slots: i64[4] = [4, 5, 6, 7];
        for si in 0..4 {
            if ui.was_clicked(kui_ui::eid_index(base, 420 + si)) {
                open_work_slot(sh, s_slots[si]);
            }
        }
        let pre_slot = if sh.active_tab >= 0 && sh.active_tab < sh.tab_count { sh.tab_slots[sh.active_tab] } else { 0 };
        if pre_slot == 0 {
            let url_ev = shell_edit_input(sh.url_editor, ui);
            if url_ev == EditEvent.Submitted {
                let trimmed = trim_ascii_ws(sh.url_editor.value);
                if trimmed.len > 0 {
                    set_browser_url(sh, trimmed);
                    sh.url_editor.set_text("");
                    ui.clear_focus();
                    open_work_slot(sh, 2);
                }
            } else if url_ev == EditEvent.Cancelled {
                ui.clear_focus();
            }
        }
    }

    // Command palette live text editing BEFORE building nav_items/nav_groups
    var cmd_ev = EditEvent.None;
    if sh.cmd_open {
        cmd_ev = shell_edit_input(sh.cmd_editor, ui);
        if cmd_ev == EditEvent.Cancelled {
            sh.cmd_open = false;
            ui.clear_focus();
        }
    }

    // Build nav items & groups for active preset
    var nav_items: ShellNavItem[>..] = [];
    var nav_groups: ShellNavGroup[>..] = [];
    if bound && items.len > 0 && groups.len > 0 {
        nav_items.append(items);
        nav_groups.append(groups);
    } else {
        build_preset_nav(ui, sh.preset, nav_items, nav_groups);
    }
    if bound && items.len == 0 && sh.preset == AppShellPreset.Issues {
        nav_items[2].icon = ProIcon.User;
        nav_items.push(ShellNavItem { id: "prob-reset", label: "Password reset emails failing", icon: ProIcon.Mail });
        nav_items.push(ShellNavItem { id: "prob-pay", label: "Payments failing for some users", icon: ProIcon.CreditCard });
        nav_items.push(ShellNavItem { id: "prob-dash", label: "Dashboard loads slowly", icon: ProIcon.Settings });
        nav_groups[0].count = 5;
        nav_groups[1] = ShellNavGroup { heading: tr(ui, "Problems", "问题专题"), start_idx: 5, count: 3 };
    }
    if sh.active_nav >= nav_items.len { sh.active_nav = 0; }

    // Check nav item clicks
    for ni in 0..nav_items.len {
        let nid = kui_ui::eid_index(base, 100 + ni);
        if ui.was_clicked(nid) {
            sh.active_nav = ni;
            sh.mobile_side_open = false;
            emit_shell_event(sh, AppShellEvent.Navigate, nav_items[ni].label);
        }
    }
    // Check user menu options
    let um_labels: const u8[:][3] = [
        tr(ui, "Preferences", "偏好设置"),
        tr(ui, "Integrations", "集成"),
        tr(ui, "Workspace settings", "工作区设置"),
    ];
    for umi in 0..3 {
        let umid = kui_ui::eid_index(base, 240 + umi);
        if ui.was_clicked(umid) {
            sh.user_menu_open = false;
            emit_shell_event(sh, AppShellEvent.Navigate, um_labels[umi]);
            for ni in 0..nav_items.len {
                if nav_items[ni].label == um_labels[umi] {
                    sh.active_nav = ni;
                    break;
                }
            }
        }
    }
    // Command palette Enter submit + item clicks
    if sh.cmd_open && cmd_ev == EditEvent.Submitted {
        for ci in 0..nav_items.len {
            let it = nav_items[ci];
            if sh.cmd_editor.value.len == 0
                || contains_ci(it.label, sh.cmd_editor.value)
                || contains_ci(it.id, sh.cmd_editor.value)
            {
                sh.active_nav = ci;
                sh.cmd_open = false;
                ui.clear_focus();
                emit_shell_event(sh, AppShellEvent.Navigate, it.label);
                break;
            }
        }
    }
    for ci in 0..nav_items.len {
        let cid = kui_ui::eid_index(base, 350 + ci);
        if ui.was_clicked(cid) {
            sh.active_nav = ci;
            sh.cmd_open = false;
            if ui.is_focused(sh.cmd_editor.id) { ui.clear_focus(); }
            emit_shell_event(sh, AppShellEvent.Navigate, nav_items[ci].label);
        }
    }

    // Sample smooth sidebar / work-area widths and presence phases
    let drawer = pro_phase(ui, kui_ui::eid_child(base, "mobile-drawer"), sh.mobile_side_open, 0.24, 0.16);
    let ws_amt = pro_phase(ui, kui_ui::eid_child(base, "ws-pres"), sh.ws_menu_open, 0.18, 0.12);
    let cmd_amt = pro_phase(ui, kui_ui::eid_child(base, "cmd-pres"), sh.cmd_open, 0.22, 0.14);
    let side_w: f32 = if mobile { min(sh.sidebar_width, ui.viewport_w - 40.0) } else { sh.page_sidebar_width(ui, base) };
    let rail = !mobile && side_w <= 62.0;
    let work_panel_w: f32 = if inspector_idx < 0 && sh.has_work_area { sh.page_panel_width(ui, base) } else { 0.0 };
    let right_panel_visible = if inspector_idx >= 0 {
        inspector_w > 1.0 && !medium
    } else {
        sh.has_work_area && work_panel_w > 1.0 && !medium
    };

    let ws: const u8[:] = if sh.custom_workspace.len > 0 {
        sh.custom_workspace
    } else if bound && sh.workspace_idx == 0 {
        workspace
    } else {
        workspace_name(sh.workspace_idx)
    };
    let _, first_end = kui_ui::utf8_next(ws, 0);
    let ws_letter: const u8[:] = if ws.len > 0 { ws[0..first_end] } else { workspace_letter(sh.workspace_idx) };
    let user_email = if bound { email } else { preset_user_email(sh.preset) };
    let active_label = if nav_items.len > 0 { nav_items[sh.active_nav].label } else { tr(ui, "New chat", "新建对话") };
    let back_display: const u8[:] = if sh.back_label == "Settings" {
        tr(ui, "Settings", "设置")
    } else {
        sh.back_label
    };
    let show_back = sh.back_label.len > 0;

    // --- Sidebar (only constructed when inline on desktop OR mobile drawer is mounted) ---
    let build_side = !mobile || drawer > 0.001;
    var side = kui_ui::div(ui);
    if build_side {
        let guide_amt = pro_phase(ui, kui_ui::eid_child(base, "guide-fold-phase"), sh.guide_open && sh.side_cards && !rail, 0.24, 0.18);
        let um_amt = pro_phase(ui, kui_ui::eid_child(base, "um-fold-phase"), sh.user_menu_open && !rail, 0.22, 0.16);

        side = kui_ui::div(ui)
            .w(side_w).h_full().flex_none().p(10.0).pb(8.0)
            .bg(if is_flat { p.side_tint } else { p.page })
            .overflow_hidden()
            .flex_col().min_h(0.0);
        if is_flat {
            side = side.border_r_1().border_color(p.line);
        }

        // Sidebar top header (hidden on desktop Flat which has its continuous 48px top bar; shown in mobile drawer)
        if !is_flat || mobile {
            var head_row = kui_ui::div(ui)
                .w_full().h(30.0).flex_none()
                .flex_row().items_center().justify_between().gap(4.0);
            if show_back {
                if !rail {
                    head_row = head_row.child(
                        kui_ui::div(ui)
                            .id_u64(back_btn_id).role(kgpui::Role.Button).aria_label(back_display).tab_index(0)
                            .h(30.0).px_pad(6.0).rounded(8.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                            .flex_row().items_center().gap(5.0)
                            .child(pro_icon(ui, ProIcon.ChevronLeft, 14.0, p.muted))
                            .child(kui_ui::text_el(ui, back_display).text_size(14.0).font_medium().text_color(p.strong).whitespace_nowrap())
                    );
                } else {
                    head_row = head_row.child(kui_ui::div(ui));
                }
                head_row = head_row.child(
                    kui_ui::div(ui)
                        .id_u64(toggle_side_id).role(kgpui::Role.Button)
                        .aria_label(tr(ui, "Toggle sidebar", "切换侧边栏")).tab_index(0)
                        .size(28.0).flex_none().rounded(7.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                        .flex_row().items_center().justify_center()
                        .child(pro_icon(ui, ProIcon.SidebarLeft, 15.0, p.muted))
                );
            } else {
                var ws_trigger = kui_ui::div(ui)
                    .id_u64(ws_btn_id).role(kgpui::Role.Button).aria_label(ws).tab_index(0)
                    .h(30.0).px_pad(6.0).rounded(8.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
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
                head_row = head_row.child(ws_trigger);
                if !rail {
                    head_row = head_row.child(
                        kui_ui::div(ui)
                            .id_u64(toggle_side_id).role(kgpui::Role.Button)
                            .aria_label(tr(ui, "Collapse sidebar", "收起侧边栏")).tab_index(0)
                            .size(28.0).flex_none().rounded(7.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                            .flex_row().items_center().justify_center()
                            .child(pro_icon(ui, ProIcon.SidebarLeft, 15.0, p.muted))
                    );
                }
            }
            side = side.child(head_row);
        }

        if rail && !is_flat && !show_back {
            side = side.child(
                kui_ui::div(ui)
                    .id_u64(expand_rail_id).role(kgpui::Role.Button).aria_label(tr(ui, "Expand sidebar", "展开侧边栏")).tab_index(0)
                    .mt(4.0).size(28.0).flex_none().rounded(7.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                    .flex_row().items_center().justify_center()
                    .child(pro_icon(ui, ProIcon.SidebarLeft, 15.0, p.muted))
            );
        }

        // Search trigger button
        var search_btn = kui_ui::div(ui)
            .id_u64(side_search_id).role(kgpui::Role.Button).aria_label(tr(ui, "Search...", "搜索...")).tab_index(0)
            .mt(if is_flat && !mobile { 4.0 } else { 10.0 })
            .w_full().h(30.0).px_pad(8.0).rounded(8.0).bg(p.card).border_1().border_color(p.line)
            .hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
            .flex_none().flex_row().items_center().gap(8.0)
            .child(pro_icon(ui, ProIcon.Search, 14.0, p.faint));
        if !rail {
            search_btn = search_btn
                .child(kui_ui::text_el(ui, tr(ui, "Search...", "搜索...")).flex_1().min_w(0.0).text_size(13.0).text_color(p.muted).truncate())
                .child(
                    kui_ui::div(ui).flex_none().px_pad(5.0).h(18.0).rounded(4.0).border_1().border_color(p.line_strong)
                        .flex_row().items_center().justify_center()
                        .child(kui_ui::text_el(ui, "⌘K").text_size(10.5).font_mono().text_color(p.faint).whitespace_nowrap())
                );
        }
        side = side.child(search_btn);

        // Nav groups list with sliding pro_pill_indicator inside scrollable viewport
        let nav_surface_id = kui_ui::eid_child(base, if mobile { "m-nav-pill" } else { "nav-pill" });
        let active_nav_eid = kui_ui::eid_index(base, 100 + sh.active_nav);
        let nav_pill_ready = nav_items.len > 0
            && ui.bounds_of(nav_surface_id).size.width >= 1.0
            && ui.bounds_of(active_nav_eid).size.height >= 1.0;

        var nav_inner = kui_ui::div(ui)
            .id_u64(nav_surface_id)
            .relative().w_full().flex_none()
            .flex_col().gap(if inspector_idx >= 0 { 14.0 } else { 10.0 });
        if nav_items.len > 0 {
            nav_inner = nav_inner.child(pro_pill_indicator(
                ui,
                nav_surface_id,
                active_nav_eid,
                8.0,
                p.select,
                kgpui::transparent_black(),
                false,
            ));
        }

        for gi in 0..nav_groups.len {
            let g = nav_groups[gi];
            var grp = kui_ui::div(ui).w_full().flex_none().flex_col().gap(1.0);
            if g.heading.len > 0 {
                if rail {
                    grp = grp.child(kui_ui::div(ui).mt(6.0).mb(6.0).ml(4.0).h(1.0).w(24.0).bg(p.line_strong));
                } else {
                    grp = grp.child(
                        kui_ui::text_el(ui, g.heading)
                            .mt(if gi == 0 { 0.0 } else { 6.0 }).mb(4.0).px_pad(6.0)
                            .text_size(12.0).text_color(p.faint).truncate()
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
                    .relative().flex_none().w_full().h(30.0).px_pad(7.0).rounded(8.0)
                    .bg(if is_act && !nav_pill_ready { p.select } else { kgpui::transparent_black() })
                    .cursor_pointer().focus_ring(p.focus)
                    .flex_row().items_center().gap(8.0)
                    .child(pro_icon(ui, item.icon, 16.0, if is_act { p.ink } else { p.muted }));
                if !is_act { nrow = nrow.hover_bg(p.hover); }
                if !rail {
                    nrow = nrow.child(
                        kui_ui::text_el(ui, item.label)
                            .flex_1().min_w(0.0).truncate().text_size(13.0)
                            .font_weight(if is_act { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                            .text_color(if is_act { p.ink } else { p.text })
                    );
                    if item.unread {
                        nrow = nrow.child(
                            kui_ui::div(ui)
                                .id_u64(kui_ui::eid_index(base, 160 + ni))
                                .size(6.0).flex_none().rounded_full().bg(p.blue)
                        );
                    }
                    if item.badge.len > 0 {
                        nrow = nrow.child(kui_ui::text_el(ui, item.badge).flex_none().text_size(12.0).text_color(p.faint).whitespace_nowrap());
                    }
                }
                grp = grp.child(nrow);
            }
            nav_inner = nav_inner.child(grp);
        }

        let nav_col = kui_ui::div(ui)
            .id_u64(kui_ui::eid_child(base, if mobile { "m-side-nav" } else { "side-nav" }))
            .mt(10.0).flex_1().min_h(0.0).w_full().overflow_y_scroll()
            .flex_col()
            .child(nav_inner);
        side = side.child(nav_col);

        // Sidebar footer cards (changelog stack + getting started + user menu + user row)
        var foot = kui_ui::div(ui)
            .flex_none().w_full().pt(8.0)
            .bg(if is_flat { p.side_tint } else { p.page })
            .overflow_hidden()
            .flex_col().gap(8.0);
        if sh.side_cards && !rail {
            if sh.news_count > 0 {
                var stack = kui_ui::div(ui).w_full().flex_col();
                if sh.news_count > 1 {
                    stack = stack.child(
                        kui_ui::div(ui).ml(8.0).mr(8.0).h(6.0).rounded_tl(8.0).rounded_tr(8.0)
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
                            kui_ui::div(ui).w_full().p(10.0).flex_col().gap(3.0)
                                .child(
                                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(4.0)
                                        .child(kui_ui::text_el(ui, str(tr(ui, "New in ", "最新于 "), ws)).flex_1().min_w(0.0).truncate().text_size(11.5).font_medium().text_color(p.blue))
                                        .child(
                                            kui_ui::div(ui)
                                                .id_u64(dismiss_news_id).role(kgpui::Role.Button).aria_label(tr(ui, "Dismiss", "关闭")).tab_index(0)
                                                .size(18.0).flex_none().rounded(5.0).hover_bg(p.hover).cursor_pointer()
                                                .flex_row().items_center().justify_center()
                                                .child(pro_icon(ui, ProIcon.Close, 11.0, p.faint))
                                        )
                                )
                                .child(kui_ui::text_el(ui, news_title).w_full().truncate().text_size(13.0).font_medium().text_color(p.ink))
                        )
                        .child(
                            kui_ui::div(ui)
                                .id_u64(changelog_id).role(kgpui::Role.Button).tab_index(0)
                                .w_full().h(32.0).px_pad(10.0).border_t_1().border_color(p.line_soft)
                                .hover_bg(p.hover).cursor_pointer()
                                .flex_row().items_center().justify_between().gap(4.0)
                                .child(kui_ui::text_el(ui, tr(ui, "Full changelog", "完整更新日志")).flex_1().min_w(0.0).truncate().text_size(12.0).text_color(p.muted))
                                .child(pro_icon(ui, ProIcon.ChevronRight, 12.0, p.faint))
                        )
                );
                foot = foot.child(stack);
            }

            // Getting started progress card with spring bar & folded checklist with strikethrough
            var done_n: i64 = 0;
            for bi in 0..4 { if ((sh.guide_mask >> bi) & 1) == 1 { done_n += 1; } }
            let pct: i64 = if done_n == 0 { 0 } else if done_n == 1 { 13 } else if done_n == 2 { 50 } else if done_n == 3 { 75 } else { 100 };
            var guide_card = kui_ui::div(ui)
                .w_full().rounded(11.0).bg(p.card).border_1().border_color(p.line).p(10.0).flex_col().gap(5.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(guide_head_id).role(kgpui::Role.Button).tab_index(0)
                        .w_full().flex_col().gap(3.0).cursor_pointer()
                        .child(
                            kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(4.0)
                                .child(kui_ui::text_el(ui, tr(ui, "Getting started", "快速上手")).flex_1().min_w(0.0).truncate().text_size(13.0).font_medium().text_color(p.ink))
                                .child(pro_icon(ui, if sh.guide_open { ProIcon.ChevronDown } else { ProIcon.ChevronRight }, 12.0, p.faint))
                        )
                        .child(
                            kui_ui::div(ui).w_full().overflow_hidden().flex_row().items_center().gap(4.0)
                                .child(kui_ui::text_el(ui, str(pct, "% ", tr(ui, "done ·", "完成 ·"))).flex_none().text_size(12.0).text_color(p.muted).whitespace_nowrap())
                                .child(kui_ui::text_el(ui, tr(ui, "Great start!", "开局顺利！")).flex_1().min_w(0.0).truncate().text_size(12.0).text_color(p.blue))
                        )
                        .child(
                            kui_ui::div(ui).mt(3.0).w_full().child(pro_spring_bar_keyed(
                                ui,
                                kui_ui::eid_child(base, "guide-pbar"),
                                max(0.06, (pct as f32) / 100.0),
                                p.blue,
                                p.tray,
                                4.0,
                                2.0,
                            ))
                        )
                );
            if guide_amt > 0.001 {
                let steps: const u8[:][4] = [
                    tr(ui, "Create workspace", "创建工作区"),
                    tr(ui, "Connect first integration", "连接首个应用"),
                    tr(ui, "Invite a teammate", "邀请团队成员"),
                    tr(ui, "Run your first task", "运行首个任务"),
                ];
                var g_list = kui_ui::div(ui).w_full().pt(6.0).border_t_1().border_color(p.line_soft).flex_col().gap(4.0);
                for si in 0..4 {
                    let chk = ((sh.guide_mask >> si) & 1) == 1;
                    var box_el = kui_ui::div(ui)
                        .size(14.0).flex_none().rounded(4.0).border_1()
                        .border_color(if chk { p.blue } else { p.line_strong })
                        .bg(if chk { p.blue } else { kgpui::transparent_black() })
                        .flex_row().items_center().justify_center();
                    if chk { box_el = box_el.child(pro_icon(ui, ProIcon.Check, 10.0, kgpui::white())); }

                    var step_txt_wrap = kui_ui::div(ui)
                        .relative().min_w(0.0)
                        .child(
                            kui_ui::text_el(ui, steps[si])
                                .text_size(12.0)
                                .text_color(if chk { p.muted } else { p.ink })
                                .truncate()
                        );
                    if chk {
                        step_txt_wrap = step_txt_wrap.child(
                            kui_ui::div(ui)
                                .id_u64(kui_ui::eid_index(base, 210 + si))
                                .absolute().left(0.0).right(0.0).top(8.5).h(1.0)
                                .bg(p.muted)
                        );
                    }
                    let step_lbl = kui_ui::div(ui)
                        .flex_1().min_w(0.0).overflow_hidden().flex_row().items_center()
                        .child(step_txt_wrap);

                    g_list = g_list.child(
                        kui_ui::div(ui)
                            .id_u64(kui_ui::eid_index(base, 200 + si)).role(kgpui::Role.CheckBox).tab_index(0).checked(chk)
                            .w_full().h(24.0).px_pad(4.0).rounded(5.0).hover_bg(p.hover).cursor_pointer()
                            .flex_row().items_center().gap(7.0)
                            .child(box_el)
                            .child(step_lbl)
                    );
                }
                guide_card = guide_card.child(pro_fold(
                    ui,
                    kui_ui::eid_child(base, "guide-fold"),
                    guide_amt,
                    116.0,
                    g_list,
                ));
            }
            foot = foot.child(guide_card);
        }

        // User menu card with spring fold above user row
        if um_amt > 0.001 && !rail {
            let um_icons: ProIcon[3] = [ProIcon.Sliders, ProIcon.Grid, ProIcon.Settings];
            var um_card = kui_ui::div(ui)
                .w_full().p(5.0).rounded(11.0).bg(p.card).border_1().border_color(p.line_strong).flex_col().gap(2.0)
                .child(
                    kui_ui::div(ui).w_full().px_pad(8.0).py_pad(6.0).border_b_1().border_color(p.line)
                        .flex_row().items_center().gap(8.0)
                        .child(pro_person_avatar(ui, user, 28.0))
                        .child(
                            kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                                .child(kui_ui::text_el(ui, user).text_size(12.5).font_medium().text_color(p.ink).truncate())
                                .child(kui_ui::text_el(ui, user_email).text_size(11.5).text_color(p.muted).truncate())
                        )
                );
            for umi in 0..3 {
                um_card = um_card.child(
                    kui_ui::div(ui)
                        .id_u64(kui_ui::eid_index(base, 240 + umi)).role(kgpui::Role.MenuItem).tab_index(0)
                        .w_full().h(28.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                        .flex_row().items_center().gap(8.0)
                        .child(pro_icon(ui, um_icons[umi], 14.0, p.muted))
                        .child(kui_ui::text_el(ui, um_labels[umi]).text_size(12.5).text_color(p.text).truncate())
                );
            }
            foot = foot.child(pro_fold(
                ui,
                kui_ui::eid_child(base, "um-fold"),
                um_amt,
                146.0,
                um_card,
            ));
        }

        // Account footer row
        var user_row = kui_ui::div(ui)
            .id_u64(user_btn_id).role(kgpui::Role.Button).aria_label(user).tab_index(0)
            .w_full().h(34.0).px_pad(6.0).rounded(8.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
            .flex_row().items_center().gap(7.0)
            .child(pro_person_avatar(ui, user, 21.0));
        if !rail {
            user_row = user_row
                .child(kui_ui::text_el(ui, user).flex_1().min_w(0.0).truncate().text_size(13.0).font_medium().text_color(p.ink))
                .child(pro_icon(ui, ProIcon.ChevronDown, 12.0, p.faint));
        }
        foot = foot.child(user_row);
        side = side.child(foot);
    }

    // --- Main Center Canvas ---
    let subtitle = if is_flat {
        tr(ui, "The flat shell brings both sidebars and the scroll container – put any screen inside.", "扁平外壳包含两侧边栏与独立滚动容器——可将任意业务页面置入其中。")
    } else {
        tr(ui, "The shell brings both sidebars and the scroll container – put any screen inside.", "内嵌外壳包含两侧边栏与独立滚动容器——可将任意业务页面置入其中。")
    };

    let page_body = if bound {
        page
    } else {
        kui_ui::div(ui)
            .size_full().flex_col().items_center().justify_center().p(32.0).gap(10.0)
            .child(
                kui_ui::div(ui)
                    .size(38.0).flex_none().rounded(10.0).bg(p.chip).border_1().border_color(p.line)
                    .flex_row().items_center().justify_center()
                    .child(pro_icon(ui, ProIcon.PageDoc, 17.0, p.muted))
            )
            .child(kui_ui::text_el(ui, tr(ui, "Your page goes here", "在此放置你的页面内容")).text_size(13.5).font_medium().text_color(p.strong))
            .child(kui_ui::text_el(ui, subtitle).max_w(280.0).text_size(12.5).line_height(18.5).text_color(p.muted).text_center())
    };

    var main_card = kui_ui::div(ui)
        .relative().size_full().min_h(0.0).bg(p.panel).overflow_hidden().flex_col()
        .child(page_body);

    if mobile && !is_flat && !sh.mobile_side_open {
        main_card = main_card.child(
            kui_ui::div(ui)
                .id_u64(mobile_btn).role(kgpui::Role.Button)
                .aria_label(tr(ui, "Open sidebar", "打开侧边栏")).tab_index(0)
                .absolute().top(10.0).left(10.0).size(28.0)
                .rounded(7.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(pro_icon(ui, ProIcon.SidebarLeft, 15.0, p.muted))
        );
    }
    if !is_flat {
        main_card = main_card.rounded(12.0).border_1().border_color(p.line);
    }
    if sh.has_work_area && !sh.panel_open && !is_flat {
        main_card = main_card.child(
            kui_ui::div(ui)
                .id_u64(reopen_panel_id).role(kgpui::Role.Button).aria_label(tr(ui, "Open work area", "打开工作区")).tab_index(0)
                .absolute().top(10.0).right(10.0).size(28.0).rounded(7.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(pro_icon(ui, ProIcon.SidebarRight, 15.0, p.muted))
        );
    }

    var main_wrap = kui_ui::div(ui).flex_1().min_w(0.0).h_full().child(main_card);
    if !is_flat {
        main_wrap = main_wrap.py_pad(8.0).pr(if right_panel_visible { 4.0 } else { 8.0 });
        if mobile { main_wrap = main_wrap.pl(8.0); }
    }

    // --- Right-hand Multi-Tab Work Area (built only when visible and no bound inspector) ---
    let cur_slot = if sh.active_tab >= 0 && sh.active_tab < sh.tab_count { sh.tab_slots[sh.active_tab] } else { 0 };
    var work_outer = kui_ui::div(ui);
    if inspector_idx < 0 && sh.has_work_area && work_panel_w > 1.0 && !medium {
        let work_body = render_work_tab_body(sh, ui, base, cur_slot, p);
        let tab_tx_key: i64 = sh.active_tab * 32 + cur_slot + 1;
        let anim_work_body = pro_view_transition(ui, kui_ui::eid_child(base, "wtab-body-tx"), tab_tx_key, work_body);

        var work_inner = kui_ui::div(ui).size_full().bg(p.panel).overflow_hidden().flex_col();
        if is_flat {
            work_inner = work_inner.border_l_1().border_color(p.line);
        } else {
            work_inner = work_inner.rounded(12.0).border_1().border_color(p.line);
            let wtab_surface_id = kui_ui::eid_child(base, "wtab-pill");
            let active_wtab_pill_id = kui_ui::eid_index(base, 310 + sh.active_tab);
            let wtab_pill_ready = sh.tab_count > 0
                && ui.bounds_of(wtab_surface_id).size.width >= 1.0
                && ui.bounds_of(active_wtab_pill_id).size.height >= 1.0;

            var tabs_left = kui_ui::div(ui)
                .id_u64(wtab_surface_id)
                .relative().flex_1().min_w(0.0).overflow_hidden().flex_row().items_center().gap(3.0);
            if sh.tab_count > 0 {
                tabs_left = tabs_left.child(pro_pill_indicator(
                    ui,
                    wtab_surface_id,
                    active_wtab_pill_id,
                    7.0,
                    p.chip,
                    kgpui::transparent_black(),
                    false,
                ));
            }
            for ti in 0..sh.tab_count {
                let tslot = sh.tab_slots[ti];
                let sel = ti == sh.active_tab;
                var tab_pill = kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(base, 310 + ti))
                    .relative().h(28.0).min_w(44.0).max_w(148.0).flex_shrink(1.0)
                    .pl(8.0).pr(5.0).rounded(7.0)
                    .bg(if sel && !wtab_pill_ready { p.chip } else { kgpui::transparent_black() })
                    .flex_row().items_center().gap(5.0)
                    .child(
                        kui_ui::div(ui)
                            .id_u64(kui_ui::eid_index(base, 300 + ti)).role(kgpui::Role.Tab).tab_index(0).selected(sel)
                            .flex_1().min_w(0.0).flex_row().items_center().gap(5.0).cursor_pointer()
                            .child(pro_icon(ui, work_tab_icon(tslot), 13.0, if sel { p.ink } else { p.muted }).flex_none())
                            .child(kui_ui::text_el(ui, work_tab_title(ui, tslot)).flex_1().min_w(0.0).truncate().text_size(12.5).font_weight(if sel { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular }).text_color(if sel { p.ink } else { p.muted }).whitespace_nowrap())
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

            let tab_strip = kui_ui::div(ui)
                .w_full().h(40.0).flex_none().px_pad(10.0).border_b_1().border_color(p.line_soft)
                .flex_row().items_center().justify_between().gap(4.0)
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(3.0)
                        .child(tabs_left)
                        .child(
                            kui_ui::div(ui)
                                .id_u64(plus_tab_id).role(kgpui::Role.Button).aria_label(tr(ui, "New tab", "新标签页")).tab_index(0)
                                .size(26.0).flex_none().rounded(7.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                                .flex_row().items_center().justify_center()
                                .child(pro_icon(ui, ProIcon.Plus, 13.0, p.muted))
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(fold_panel_id).role(kgpui::Role.Button).aria_label(tr(ui, "Close work area", "关闭工作区")).tab_index(0)
                        .size(28.0).flex_none().rounded(7.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                        .flex_row().items_center().justify_center()
                        .child(pro_icon(ui, ProIcon.SidebarRight, 15.0, p.muted))
                );
            work_inner = work_inner.child(tab_strip);
        }
        work_inner = work_inner.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(base, "work-body"))
                .flex_1().min_h(0.0).w_full().overflow_y_scroll().flex_col()
                .child(anim_work_body.flex_none())
        );

        work_outer = kui_ui::div(ui).w(sh.panel_width).h_full().flex_none().child(work_inner);
        if !is_flat {
            work_outer = work_outer.py_pad(8.0).pr(8.0).pl(4.0);
        }
    }

    // --- Assemble Root ---
    var root = kui_ui::div(ui)
        .relative().size_full().bg(p.page).overflow_hidden().flex_col();

    // Continuous 48px flat top bar (when Flat layout)
    if is_flat {
        let flat_left_w: f32 = if mobile { 48.0 } else { side_w };
        var left_bar = kui_ui::div(ui)
            .id_u64(kui_ui::eid_child(base, "flat-left-bar"))
            .w(flat_left_w).h_full().flex_none().px_pad(10.0).bg(p.side_tint).border_r_1().border_color(p.line)
            .flex_row().items_center().justify_between().overflow_hidden();
        if !mobile && !rail {
            if show_back {
                left_bar = left_bar.child(
                    kui_ui::div(ui)
                        .id_u64(back_btn_id).role(kgpui::Role.Button).aria_label(back_display).tab_index(0)
                        .flex_row().items_center().gap(5.0).px_pad(6.0).h(30.0).rounded(8.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                        .child(pro_icon(ui, ProIcon.ChevronLeft, 14.0, p.muted))
                        .child(kui_ui::text_el(ui, back_display).text_size(14.0).font_medium().text_color(p.strong).whitespace_nowrap())
                );
            } else {
                left_bar = left_bar.child(
                    kui_ui::div(ui)
                        .id_u64(ws_btn_id).role(kgpui::Role.Button).aria_label(ws).tab_index(0)
                        .flex_row().items_center().gap(6.0).px_pad(4.0).h(28.0).rounded(7.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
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
        }
        left_bar = left_bar.child(
            kui_ui::div(ui)
                .id_u64(if mobile { mobile_btn } else { toggle_side_id })
                .role(kgpui::Role.Button)
                .aria_label(tr(ui, "Toggle sidebar", "切换侧边栏"))
                .tab_index(0)
                .size(28.0).flex_none().rounded(7.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(pro_icon(ui, ProIcon.SidebarLeft, 15.0, p.muted))
        );

        var mid_actions = kui_ui::div(ui).flex_row().items_center().gap(4.0)
            .child(
                kui_ui::div(ui)
                    .id_u64(kui_ui::eid_child(base, "flat-share"))
                    .role(kgpui::Role.Button)
                    .aria_label(tr(ui, "Share", "分享"))
                    .tab_index(0)
                    .size(28.0).rounded(7.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                    .flex_row().items_center().justify_center()
                    .child(pro_icon(ui, ProIcon.Link, 14.0, p.muted))
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(kui_ui::eid_child(base, "flat-more"))
                    .role(kgpui::Role.Button)
                    .aria_label(tr(ui, "More", "更多"))
                    .tab_index(0)
                    .size(28.0).rounded(7.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                    .flex_row().items_center().justify_center()
                    .child(pro_icon(ui, ProIcon.MoreHorizontal, 14.0, p.muted))
            );
        if sh.has_work_area && !sh.panel_open {
            mid_actions = mid_actions.child(
                kui_ui::div(ui)
                    .id_u64(reopen_panel_id).role(kgpui::Role.Button).aria_label(tr(ui, "Open work area", "打开工作区")).tab_index(0)
                    .size(28.0).rounded(7.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                    .flex_row().items_center().justify_center()
                    .child(pro_icon(ui, ProIcon.SidebarRight, 15.0, p.muted))
            );
        }

        let bar_title: const u8[:] = if sh.header_title.len > 0 { sh.header_title } else { active_label };
        let mid_bar = kui_ui::div(ui)
            .flex_1().min_w(0.0).h_full().px_pad(16.0).bg(p.panel)
            .flex_row().items_center().justify_between()
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(5.0).min_w(0.0)
                    .child(kui_ui::text_el(ui, bar_title).text_size(13.0).font_medium().text_color(p.ink).truncate())
                    .child(pro_icon(ui, ProIcon.ChevronDown, 12.0, p.faint))
            )
            .child(mid_actions);

        var top_bar = kui_ui::div(ui)
            .id_u64(kui_ui::eid_child(base, "flat-top-bar"))
            .w_full().h(48.0).flex_none().border_b_1().border_color(p.line).flex_row().items_center()
            .child(left_bar)
            .child(mid_bar);

        let flat_right_w: f32 = if inspector_idx >= 0 { inspector_w } else { work_panel_w };
        if sh.has_work_area && flat_right_w > 1.0 && !medium {
            top_bar = top_bar.child(
                kui_ui::div(ui)
                    .w(flat_right_w).h_full().flex_none().overflow_hidden()
                    .child(
                        kui_ui::div(ui)
                            .w(sh.panel_width).h_full().flex_none().px_pad(12.0).bg(p.panel).border_l_1().border_color(p.line)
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
                                            .size(26.0).flex_none().rounded(7.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                                            .flex_row().items_center().justify_center()
                                            .child(pro_icon(ui, ProIcon.Plus, 13.0, p.muted))
                                    )
                            )
                            .child(
                                kui_ui::div(ui)
                                    .id_u64(fold_panel_id).role(kgpui::Role.Button).aria_label(tr(ui, "Close work area", "关闭工作区")).tab_index(0)
                                    .size(28.0).flex_none().rounded(7.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                                    .flex_row().items_center().justify_center()
                                    .child(pro_icon(ui, ProIcon.SidebarRight, 15.0, p.muted))
                            )
                    )
            );
        }
        root = root.child(top_bar);
    }

    var body_row = kui_ui::div(ui).flex_1().min_h(0.0).w_full().flex_row();
    if !mobile { body_row = body_row.child(side.id_u64(kui_ui::eid_child(base, "side-pane"))); }
    body_row = body_row.child(main_wrap);
    if inspector_idx >= 0 {
        if inspector_w > 1.0 && !medium {
            body_row = body_row.child(
                kui_ui::div(ui).w(inspector_w).h_full().flex_none().overflow_hidden()
                    .opacity(min(1.0, inspector_w / max(1.0, sh.panel_width)))
                    .child(kui_ui::El { ui: ui, idx: inspector_idx })
            );
        }
    } else if sh.has_work_area && work_panel_w > 1.0 && !medium {
        body_row = body_row.child(
            kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "work-pane"))
                .w(work_panel_w).h_full().flex_none().overflow_hidden()
                .opacity(min(1.0, work_panel_w / max(1.0, sh.panel_width)))
                .child(work_outer)
        );
    }
    root = root.child(body_row);

    // Drag resizer handles (enabled for BOTH bound & standalone on desktop!)
    let resize_top: f32 = if is_flat { 48.0 } else { 0.0 };
    let active_right_w: f32 = if inspector_idx >= 0 { inspector_w } else { work_panel_w };
    if right_panel_visible && sh.panel_open && active_right_w > 1.0 {
        root = root.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(base, "panel-size"))
                .absolute().right(active_right_w - 3.0).w(6.0).top(resize_top).bottom(0.0)
                .hover_bg(p.line_strong).cursor_ew_resize()
        );
    }
    if !mobile && !rail {
        root = root.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(base, "side-size"))
                .absolute().left(side_w - 3.0).w(6.0).top(resize_top).bottom(0.0)
                .hover_bg(p.line_strong).cursor_ew_resize()
        );
    }

    // Mobile sidebar drawer overlay with slide + scrim fade (non-interactive when closing)
    if mobile && drawer > 0.001 {
        let progress = pro_ease(drawer);
        var drawer_scrim = kui_ui::div(ui)
            .absolute().overlay().inset_0().z_index(18)
            .bg(kgpui::hsla(0.0, 0.0, 0.0, 0.45 * progress)).flex_row()
            .child(
                side.id_u64(kui_ui::eid_child(base, "drawer-body"))
                    .relative().left(-side_w * (1.0 - progress))
                    .border_r_1().border_color(p.line_strong)
            );
        if sh.mobile_side_open {
            drawer_scrim = drawer_scrim.id_u64(scrim_btn);
        }
        root = root.child(drawer_scrim);
    }

    // Workspace switcher popover with smooth pro_phase presence + click-outside scrim
    if ws_amt > 0.001 {
        let ws_opts: const u8[:][3] = ["Acme", "Fieldwork", "Northwind"];
        var ws_pop = kui_ui::div(ui)
            .absolute()
            .top(44.0 - 5.0 * (1.0 - ws_amt)).left(12.0).w(230.0).p(5.0).rounded(11.0)
            .bg(p.card).border_1().border_color(p.line_strong).shadow_md().opacity(ws_amt).flex_col().gap(2.0)
            .child(kui_ui::text_el(ui, tr(ui, "Workspaces", "工作区")).px_pad(8.0).py_pad(4.0).text_size(11.5).text_color(p.faint));
        if sh.ws_menu_open {
            ws_pop = ws_pop.id_u64(kui_ui::eid_child(base, "ws-popover"));
        }
        for wi in 0..3 {
            let is_cur = ws_opts[wi] == ws;
            var wrow = kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(base, 220 + wi)).role(kgpui::Role.MenuItem).tab_index(0)
                .w_full().h(30.0).px_pad(8.0).rounded(7.0).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, ws_opts[wi]).text_size(13.0).text_color(p.ink));
            if is_cur { wrow = wrow.child(pro_icon(ui, ProIcon.Check, 13.0, p.ink)); }
            ws_pop = ws_pop.child(wrow);
        }
        var ws_layer = kui_ui::div(ui)
            .absolute().overlay().z_index(20).inset_0()
            .child(ws_pop);
        if sh.ws_menu_open {
            ws_layer = ws_layer.id_u64(ws_scrim_id);
        }
        root = root.child(ws_layer);
    }

    // Command palette modal (⌘K) with smooth pro_phase presence, real cmd_editor & non-closing card click
    if cmd_amt > 0.001 {
        var cmd_rows = kui_ui::div(ui).w_full().p(6.0).flex_col().gap(2.0);
        var shown: i64 = 0;
        for ci in 0..nav_items.len {
            if shown >= 7 { break; }
            let item = nav_items[ci];
            if sh.cmd_editor.value.len == 0
                || contains_ci(item.label, sh.cmd_editor.value)
                || contains_ci(item.id, sh.cmd_editor.value)
            {
                cmd_rows = cmd_rows.child(
                    kui_ui::div(ui)
                        .id_u64(kui_ui::eid_index(base, 350 + ci)).role(kgpui::Role.ListBoxOption).tab_index(0)
                        .w_full().h(32.0).px_pad(10.0).rounded(7.0).hover_bg(p.hover).cursor_pointer()
                        .flex_row().items_center().gap(9.0)
                        .child(pro_icon(ui, item.icon, 15.0, p.muted))
                        .child(kui_ui::text_el(ui, item.label).text_size(13.0).text_color(p.ink))
                );
                shown += 1;
            }
        }
        if shown == 0 {
            cmd_rows = cmd_rows.child(
                kui_ui::div(ui).w_full().h(36.0).px_pad(10.0).flex_row().items_center()
                    .child(kui_ui::text_el(ui, tr(ui, "No matching commands", "无匹配命令")).text_size(12.5).text_color(p.muted))
            );
        }
        let scrim_max: f32 = if p.dark { 0.45 } else { 0.16 };
        var cmd_card = kui_ui::div(ui)
            .w_full().max_w(520.0).rounded(12.0).bg(p.card).border_1().border_color(p.line_strong)
            .shadow_lg().opacity(cmd_amt).overflow_hidden().flex_col()
            .child(
                kui_ui::div(ui)
                    .w_full().h(42.0).px_pad(12.0).border_b_1().border_color(p.line)
                    .flex_row().items_center().gap(8.0)
                    .child(pro_icon(ui, ProIcon.Search, 15.0, p.muted))
                    .child(input_line(
                        ui,
                        sh.cmd_editor,
                        tr(ui, "Jump to screen, project or command…", "跳转到页面、项目或命令…"),
                        13.0,
                        28.0,
                        p.ink,
                        p.muted,
                        p.accent_soft,
                    ))
                    .child(
                        kui_ui::div(ui).flex_none().px_pad(5.0).h(18.0).rounded(4.0).bg(p.chip)
                            .flex_row().items_center().justify_center()
                            .child(kui_ui::text_el(ui, "ESC").text_size(10.5).font_mono().text_color(p.faint))
                    )
            )
            .child(cmd_rows);
        if sh.cmd_open {
            cmd_card = cmd_card.id_u64(cmd_card_id);
            ui.nodes[cmd_card.idx].style.stop_propagation = true;
        }
        var cmd_backdrop = kui_ui::div(ui)
            .absolute().overlay().z_index(30).inset_0()
            .bg(kgpui::hsla(0.0, 0.0, 0.0, scrim_max * cmd_amt))
            .pt(72.0 + 8.0 * (1.0 - cmd_amt)).px_pad(16.0)
            .flex_row().justify_center().items_start()
            .child(cmd_card);
        if sh.cmd_open {
            cmd_backdrop = cmd_backdrop.id_u64(cmd_close_id);
        }
        root = root.child(cmd_backdrop);
    }

    root
}

// Session-isolated demo previews for Inset and Flat AppShell (lean BSS, zero bitpacking loss).
var inset_previews: AppShell[16] = [AppShell { id_str: "app-shell", .. }; 16];
var flat_previews: AppShell[16] = [AppShell { id_str: "app-shell-flat", layout: AppShellLayout.Flat, .. }; 16];

// Interactive KUI Pro AppShell demo (Inset & Flat framing).
fn app_shell_demo(ui: kui_ui::Ui&, flat: bool = false) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    if flat {
        let sh .= flat_previews[slot];
        if ui.begin_demo("app-shell:flat") {
            sh = app_shell_new("app-shell-flat", AppShellLayout.Flat);
        }
        return app_shell_render(sh, ui);
    }
    let sh .= inset_previews[slot];
    if ui.begin_demo("app-shell:inset") {
        sh = app_shell_new("app-shell", AppShellLayout.Inset);
    }
    app_shell_render(sh, ui)
}
