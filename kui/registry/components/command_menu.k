// CommandMenu — Search-and-run ⌘K command palette with brand logos, shortcut keycaps,
// live Editor filtering, substring match highlighting, gliding selection pill, and footer feedback.
// Source-to-source pure-K port of upstream KUI:
//   - registry/src/components/command_menu.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_command_menu;

import std;
import math;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import primitives.brand_mark;
import primitives.editor;
import components.pro_chrome;

let ICON_RETURN: const u8[:] = "<path d=\"M18 6v4.5a2.5 2.5 0 0 1-2.5 2.5H6m3.5-3.5L6 13l3.5 3.5\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";
let ICON_HELP: const u8[:] = "<path d=\"M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM9.5 9.5a2.5 2.5 0 1 1 3.5 2.3c-.6.3-1 .9-1 1.6v.6M12 17h.01\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.65\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";
let AI_SPARK_SVG: const u8[:] = "<path d=\"M12 2.5c.6 3.9 2.1 6.4 4.4 7.6 1.1.6 2.4.9 4.1 1.1v1.6c-4.6.6-7.3 3-8.5 8.7h-1.6c-.6-3.9-2.1-6.4-4.4-7.6-1.1-.6-2.4-.9-4.1-1.1v-1.6c4.6-.6 7.3-3 8.5-8.7z\" fill=\"currentColor\"/>";

enum CommandVisual {
    App,
    Icon,
    AiSpark,
    HelpCircle,
}

struct CommandItem {
    id: const u8[:],
    label: const u8[:],
    hint: const u8[:] = "",
    visual: CommandVisual = CommandVisual.Icon,
    app_name: const u8[:] = "",
    icon: kui::ProIcon = kui::ProIcon.Terminal,
    key1: const u8[:] = "",
    key2: const u8[:] = "",
    kw1: const u8[:] = "",
    kw2: const u8[:] = "",
    kw3: const u8[:] = "",
    kw4: const u8[:] = "",
    group_idx: i64 = 0,
}

struct CommandGroup {
    id: const u8[:],
    label: const u8[:],
}

enum CommandMenuEvent {
    None,
    Run,
    QueryChanged,
    Highlighted,
    Closed,
}

struct VisibleEntry {
    group_idx: i64,
    item_idx: i64,
    is_fallback: bool,
}

struct CommandMenu {
    id: const u8[:] = "command-menu",
    placeholder: const u8[:] = "",
    active_idx: i64 = 0,
    pressed_idx: i64 = -1,
    has_last_ran: bool = false,
    last_ran_id: u8[..64] = [],
    last_ran_label: u8[..160] = [],
    last_ran_at: f64 = -10.0,
    editor: kui::Editor = kui::Editor { id: 0, .. },
    loading: bool = false,
    empty: bool = false,
    initialized: bool = false,
}

fn cmd_app(
    group_idx: i64,
    id: const u8[:],
    label: const u8[:],
    app_name: const u8[:],
    hint: const u8[:],
    k1: const u8[:],
    k2: const u8[:],
    kw1: const u8[:],
    kw2: const u8[:],
    kw3: const u8[:],
    kw4: const u8[:],
) -> CommandItem {
    CommandItem {
        id: id,
        label: label,
        hint: hint,
        visual: CommandVisual.App,
        app_name: app_name,
        icon: kui::ProIcon.Terminal,
        key1: k1,
        key2: k2,
        kw1: kw1,
        kw2: kw2,
        kw3: kw3,
        kw4: kw4,
        group_idx: group_idx,
    }
}

fn cmd_icon(
    group_idx: i64,
    id: const u8[:],
    label: const u8[:],
    ic: kui::ProIcon,
    k1: const u8[:],
    k2: const u8[:],
    kw1: const u8[:],
    kw2: const u8[:],
    kw3: const u8[:],
) -> CommandItem {
    CommandItem {
        id: id,
        label: label,
        hint: "",
        visual: CommandVisual.Icon,
        app_name: "",
        icon: ic,
        key1: k1,
        key2: k2,
        kw1: kw1,
        kw2: kw2,
        kw3: kw3,
        kw4: "",
        group_idx: group_idx,
    }
}

fn to_ascii_lower(b: u8) -> u8 {
    if b >= 65 && b <= 90 { b + 32 } else { b }
}

fn to_ascii_upper_into(src: const u8[:], out: u8[>..]&) {
    for i in 0..src.len {
        let ch = src[i];
        if ch >= 97 && ch <= 122 {
            out.push(ch - 32);
        } else {
            out.push(ch);
        }
    }
}

fn trim_spaces(s: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    var hi: i64 = s.len;
    while lo < hi && (s[lo] == 32 || s[lo] == 9) { lo += 1; }
    while hi > lo && (s[hi - 1] == 32 || s[hi - 1] == 9) { hi -= 1; }
    s[lo..hi]
}

fn find_ci_at(hay: const u8[:], needle: const u8[:], start: i64) -> i64 {
    if needle.len == 0 || start + needle.len > hay.len { return -1; }
    for i in start..(hay.len - needle.len + 1) {
        var ok = true;
        for j in 0..needle.len {
            if to_ascii_lower(hay[i + j]) != to_ascii_lower(needle[j]) {
                ok = false;
                break;
            }
        }
        if ok { return i; }
    }
    -1
}

fn contains_ci_str(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    find_ci_at(hay, needle, 0) >= 0
}

fn render_highlighted_text(
    ui: kui_ui::Ui&,
    text: const u8[:],
    query: const u8[:],
    fg: kgpui::Hsla,
    mark_bg: kgpui::Hsla,
) -> kui_ui::El {
    let q = trim_spaces(query);
    if q.len == 0 || text.len == 0 {
        return kui_ui::text_el(ui, text).text_size(13.0).text_color(fg).truncate();
    }
    let first_hit = find_ci_at(text, q, 0);
    if first_hit < 0 {
        return kui_ui::text_el(ui, text).text_size(13.0).text_color(fg).truncate();
    }
    var row = kui_ui::div(ui).flex_row().items_center().overflow_hidden();
    var cursor: i64 = 0;
    var seg_count: i64 = 0;
    while cursor < text.len && seg_count < 16 {
        let hit = find_ci_at(text, q, cursor);
        if hit < 0 {
            row = row.child(
                kui_ui::text_el(ui, text[cursor..text.len]).text_size(13.0).text_color(fg).whitespace_nowrap()
            );
            break;
        }
        if hit > cursor {
            row = row.child(
                kui_ui::text_el(ui, text[cursor..hit]).text_size(13.0).text_color(fg).whitespace_nowrap()
            );
            seg_count += 1;
        }
        let end = hit + q.len;
        row = row.child(
            kui_ui::div(ui)
                .px_pad(1.5)
                .rounded(3.0)
                .bg(mark_bg)
                .flex_none()
                .child(kui_ui::text_el(ui, text[hit..end]).text_size(13.0).text_color(fg).whitespace_nowrap())
        );
        seg_count += 1;
        cursor = end;
    }
    row
}

fn render_keycap(ui: kui_ui::Ui&, label: const u8[:], active: bool, p: const kui::ProPalette&) -> kui_ui::El {
    let fg = if active { p.text } else { p.muted };
    let is_ret = label == "↵" || label == "enter" || label == "return";
    var box = kui_ui::div(ui)
        .min_w(20.0)
        .h(20.0)
        .px_pad(5.0)
        .flex_none()
        .rounded(5.0)
        .bg(p.chip)
        .border_1()
        .border_color(p.line_strong)
        .flex_row()
        .items_center()
        .justify_center();
    if is_ret {
        box = box.child(kui_ui::svg_el(ui, ICON_RETURN, 12.0, 24.0, fg));
    } else {
        box = box.child(kui_ui::text_el(ui, label).text_size(11.0).font_medium().text_color(fg).whitespace_nowrap());
    }
    box
}

fn render_app_tile_cmd(ui: kui_ui::Ui&, app_name: const u8[:], size_px: f32, p: const kui::ProPalette&) -> kui_ui::El {
    if contains_ci_str(app_name, "calendar") {
        let bdr = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.065) };
        return kui_ui::div(ui)
            .size(size_px)
            .flex_none()
            .rounded(5.0)
            .bg(p.logo_tile)
            .border_1()
            .border_color(bdr)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.Calendar, 12.5, p.blue));
    }
    kui::pro_app_tile(ui, app_name, size_px)
}

fn set_last_ran(st: CommandMenu&, id: const u8[:], label: const u8[:], hint: const u8[:], is_fallback: bool, query: const u8[:], now: f64) {
    st.has_last_ran = true;
    st.last_ran_at = now;
    st.last_ran_id.resize(0);
    let id_n = min(id.len, 64);
    if id_n > 0 { st.last_ran_id.append(id[0..id_n]); }

    st.last_ran_label.resize(0);
    var buf: u8[>..] = [];
    buf.append(label);
    if is_fallback {
        buf.append(": “");
        buf.append(query);
        buf.append("”");
    } else if hint.len > 0 {
        buf.append(" · ");
        buf.append(hint);
    }
    let ln = min(buf.len, 160);
    if ln > 0 { st.last_ran_label.append(buf[0..ln]); }
}

fn render_command_menu(st: CommandMenu&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(st.id);
    let now = kui_ui::now_secs();
    let zh = ui.chinese;

    let card_w = min(600.0, max(280.0, ui.viewport_w - 28.0));
    let compact = card_w < 480.0;
    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let card_border = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.10) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.08) };
    let pill_fill = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.06) };
    let mark_bg = if p.dark {
        kgpui::hsla(218.0 / 360.0, 1.0, 0.65, 0.25)
    } else {
        kgpui::hsla(214.0 / 360.0, 1.0, 0.44, 0.13)
    };
    let card_sh = kui_ui::box_shadow(
        kgpui::black().opacity(if p.dark { 0.42 } else { 0.12 }),
        kui_ui::point(0.0, 14.0),
        34.0,
        -4.0,
    );

    if st.loading {
        return kui_ui::div(ui)
            .id_u64(base)
            .w_full()
            .flex_row()
            .justify_center()
            .child(
                kui_ui::div(ui)
                    .w(card_w)
                    .rounded(12.0)
                    .bg(card_bg)
                    .border_1()
                    .border_color(p.line)
                    .shadow(card_sh)
                    .overflow_hidden()
                    .flex_col()
                    .child(
                        kui_ui::div(ui)
                            .h(48.0)
                            .px_pad(14.0)
                            .border_b_1()
                            .border_color(p.line)
                            .flex_row()
                            .items_center()
                            .gap(12.0)
                            .child(kui::pro_skeleton_bar(ui, 16.0, 16.0))
                            .child(kui::pro_skeleton_bar(ui, 210.0, 14.0))
                    )
                    .child(
                        kui_ui::div(ui)
                            .p(12.0)
                            .flex_col()
                            .gap(10.0)
                            .child(kui::pro_skeleton_bar(ui, 84.0, 10.0))
                            .child(kui::pro_skeleton_bar(ui, max(120.0, card_w - 24.0), 32.0))
                            .child(kui::pro_skeleton_bar(ui, max(120.0, card_w - 24.0), 32.0))
                            .child(kui::pro_skeleton_bar(ui, max(120.0, card_w - 24.0), 32.0))
                            .child(kui::pro_skeleton_bar(ui, max(120.0, card_w - 24.0), 32.0))
                    )
            );
    }

    if st.empty {
        return kui_ui::div(ui)
            .id_u64(base)
            .w_full()
            .flex_row()
            .justify_center()
            .child(
                kui_ui::div(ui)
                    .w(card_w)
                    .rounded(12.0)
                    .bg(card_bg)
                    .border_1()
                    .border_color(p.line)
                    .shadow(card_sh)
                    .child(kui::pro_empty_state(
                        ui,
                        kui::ProIcon.Terminal,
                        kui::tr(ui, "No commands registered", "暂无可用命令"),
                        kui::tr(
                            ui,
                            "Register workspace or integration commands to search and launch them from one bar.",
                            "注册工作区或集成应用命令后即可在此快速检索执行。",
                        ),
                    ))
            );
    }

    // Initialize search editor
    let search_eid = kui_ui::eid_child(base, "search-editor");
    let ph = if st.placeholder.len > 0 {
        st.placeholder
    } else {
        kui::tr(ui, "Type a command or search…", "输入命令或搜索…")
    };
    if !st.initialized {
        st.editor = kui::Editor { id: search_eid, mode: kui::InputMode.Search, placeholder: ph, .. };
        st.active_idx = 0;
        st.initialized = true;
    } else {
        st.editor.placeholder = ph;
    }

    let search_row_eid = kui_ui::eid_child(base, "search-row");
    let clear_eid = kui_ui::eid_child(base, "clear-q");
    if ui.was_clicked(search_row_eid) {
        ui.focused_eid = search_eid;
    }
    if ui.was_clicked(clear_eid) {
        kui::set_text(st.editor, "");
        st.active_idx = 0;
        ui.focused_eid = search_eid;
    }

    let edit_ev = kui::handle_input(st.editor, ui);
    if edit_ev == kui::EditEvent.Changed {
        st.active_idx = 0;
    }

    // Build exact upstream 4 groups & 16 default commands
    let groups: CommandGroup[4] = [
        CommandGroup { id: "suggestions", label: kui::tr(ui, "Suggestions", "快捷建议") },
        CommandGroup { id: "share", label: kui::tr(ui, "Share", "协作流转") },
        CommandGroup { id: "general", label: kui::tr(ui, "General", "常用操作") },
        CommandGroup { id: "goto", label: kui::tr(ui, "Go to", "前往页面") },
    ];

    let items: CommandItem[16] = [
        cmd_app(0, "write-email", kui::tr(ui, "Write an email", "撰写邮件"), "gmail", "Gmail", "⌘", "1", "mail", "compose", "email", "draft"),
        cmd_app(0, "create-issue", kui::tr(ui, "Create an issue", "新建工作项"), "linear", "Linear", "⌘", "2", "bug", "ticket", "task", "linear"),
        cmd_app(0, "open-pr", kui::tr(ui, "Open pull request", "创建合并请求"), "github", "GitHub", "⌘", "3", "pull request", "branch", "merge", "repo"),
        cmd_app(0, "post-update", kui::tr(ui, "Post an update", "同步团队进展"), "slack", "#team-updates", "⌘", "4", "slack", "channel", "message", "status"),
        cmd_app(0, "create-page", kui::tr(ui, "Create a spec page", "新建知识库文档"), "notion", "Notion", "⌘", "5", "wiki", "notes", "doc", "spec"),
        cmd_app(1, "schedule-meeting", kui::tr(ui, "Schedule a meeting", "预约评审日历"), "google calendar", "Google Calendar", "", "", "calendar", "invite", "sync", "call"),
        cmd_app(1, "add-crm", kui::tr(ui, "Add contact to CRM", "添加客户联系人"), "hubspot", "HubSpot", "", "", "crm", "lead", "deal", "customer"),
        cmd_icon(2, "new-doc", kui::tr(ui, "New document", "新建空白文稿"), kui::ProIcon.PageDoc, "N", "", "create", "blank", "document"),
        cmd_icon(2, "invite-member", kui::tr(ui, "Invite teammate", "邀请团队成员"), kui::ProIcon.Users, "I", "", "member", "share", "team"),
        cmd_icon(2, "import-files", kui::tr(ui, "Import files", "导入本地文件"), kui::ProIcon.Upload, "U", "", "upload", "csv", "pdf"),
        cmd_icon(2, "toggle-theme", kui::tr(ui, "Switch theme", "切换深浅外观"), kui::ProIcon.Sparkles, "⌘", "J", "dark", "light", "appearance"),
        cmd_icon(3, "go-home", kui::tr(ui, "Home", "工作台首页"), kui::ProIcon.Home, "G", "H", "dashboard", "start", "overview"),
        cmd_icon(3, "go-inbox", kui::tr(ui, "Inbox", "收件箱"), kui::ProIcon.Inbox, "G", "I", "messages", "unread", "notifications"),
        cmd_icon(3, "go-analytics", kui::tr(ui, "Analytics", "数据洞察"), kui::ProIcon.UsageChart, "G", "A", "metrics", "reports", "usage"),
        cmd_icon(3, "go-settings", kui::tr(ui, "Settings", "系统设置"), kui::ProIcon.Settings, "G", "S", "preferences", "workspace", "account"),
        CommandItem {
            id: "go-help",
            label: kui::tr(ui, "Help & shortcuts", "帮助与快捷键"),
            hint: "",
            visual: CommandVisual.HelpCircle,
            app_name: "",
            icon: kui::ProIcon.Globe,
            key1: "?",
            key2: "",
            kw1: "documentation",
            kw2: "docs",
            kw3: "shortcuts",
            kw4: "support",
            group_idx: 3,
        },
    ];

    // Copy query into owned buffer so borrows on st.editor are released
    var query_buf: u8[>..] = [];
    let q_raw = kui::text_value(st.editor);
    if q_raw.len > 0 { query_buf.append(q_raw); }
    let q_trimmed = trim_spaces(query_buf);

    // Filter matching entries + fallback Ask assistant
    var vis: VisibleEntry[20] = [VisibleEntry { group_idx: 0, item_idx: 0, is_fallback: false }; 20];
    var vis_len: i64 = 0;

    for i in 0..16 {
        let it = items[i];
        let g_lbl = groups[it.group_idx].label;
        let matched = q_trimmed.len == 0
            || contains_ci_str(g_lbl, q_trimmed)
            || contains_ci_str(it.label, q_trimmed)
            || (it.hint.len > 0 && contains_ci_str(it.hint, q_trimmed))
            || (it.kw1.len > 0 && contains_ci_str(it.kw1, q_trimmed))
            || (it.kw2.len > 0 && contains_ci_str(it.kw2, q_trimmed))
            || (it.kw3.len > 0 && contains_ci_str(it.kw3, q_trimmed))
            || (it.kw4.len > 0 && contains_ci_str(it.kw4, q_trimmed));
        if matched && vis_len < 19 {
            vis[vis_len] = VisibleEntry { group_idx: it.group_idx, item_idx: i, is_fallback: false };
            vis_len += 1;
        }
    }
    if q_trimmed.len > 0 && vis_len < 20 {
        vis[vis_len] = VisibleEntry { group_idx: 4, item_idx: -1, is_fallback: true };
        vis_len += 1;
    }

    if vis_len == 0 {
        st.active_idx = 0;
    } else {
        st.active_idx = max(0, min(vis_len - 1, st.active_idx));
    }

    // Keyboard navigation & shortcuts (Up, Down, Tab, Home, End, Enter, Escape, Cmd+1..5)
    var run_v_idx: i64 = -1;
    if edit_ev == kui::EditEvent.Submitted && vis_len > 0 {
        run_v_idx = st.active_idx;
    }
    for ei in 0..ui.events.len {
        let ev = ui.events[ei];
        if ev.kind == kui_ui::UiEventKind.KeyDown {
            let k = ui.event_key_name(ev);
            let cmd = ev.meta || ev.ctrl;
            if cmd && !ev.alt && !ev.shift {
                var slot: i64 = -1;
                if k == "1" { slot = 0; }
                else if k == "2" { slot = 1; }
                else if k == "3" { slot = 2; }
                else if k == "4" { slot = 3; }
                else if k == "5" { slot = 4; }
                if slot >= 0 && slot < 5 {
                    let it = items[slot];
                    set_last_ran(st, it.id, it.label, it.hint, false, q_trimmed, now);
                    for vi in 0..vis_len {
                        if !vis[vi].is_fallback && vis[vi].item_idx == slot {
                            st.active_idx = vi;
                            break;
                        }
                    }
                } else if k == "k" || k == "K" {
                    ui.focused_eid = search_eid;
                }
            } else if k == "ArrowUp" && vis_len > 0 {
                st.active_idx = (st.active_idx + vis_len - 1) % vis_len;
            } else if k == "ArrowDown" && vis_len > 0 {
                st.active_idx = (st.active_idx + 1) % vis_len;
            } else if k == "Tab" && vis_len > 0 {
                // Jump to next/previous group start
                let cur_g = vis[st.active_idx].group_idx;
                var g_starts: i64[8] = [0; 8];
                var g_ids: i64[8] = [0; 8];
                var g_cnt: i64 = 0;
                for vi in 0..vis_len {
                    if g_cnt == 0 || g_ids[g_cnt - 1] != vis[vi].group_idx {
                        if g_cnt < 8 {
                            g_ids[g_cnt] = vis[vi].group_idx;
                            g_starts[g_cnt] = vi;
                            g_cnt += 1;
                        }
                    }
                }
                if g_cnt > 1 {
                    var pos: i64 = 0;
                    for gi in 0..g_cnt {
                        if g_ids[gi] == cur_g { pos = gi; break; }
                    }
                    let nxt = if ev.shift { (pos + g_cnt - 1) % g_cnt } else { (pos + 1) % g_cnt };
                    st.active_idx = g_starts[nxt];
                }
            } else if k == "Home" && q_trimmed.len == 0 && vis_len > 0 {
                st.active_idx = 0;
            } else if k == "End" && q_trimmed.len == 0 && vis_len > 0 {
                st.active_idx = vis_len - 1;
            } else if k == "Enter" && vis_len > 0 {
                run_v_idx = st.active_idx;
            } else if k == "Escape" {
                if query_buf.len > 0 {
                    kui::set_text(st.editor, "");
                    st.active_idx = 0;
                }
            }
        }
    }

    // Check pointer hover & click on visible rows
    for vi in 0..vis_len {
        let row_eid = kui_ui::eid_index(kui_ui::eid_child(base, "cmd-row"), vi);
        if ui.hovered_eid == row_eid && st.active_idx != vi {
            st.active_idx = vi;
        }
        if ui.was_clicked(row_eid) {
            run_v_idx = vi;
        }
    }

    if run_v_idx >= 0 && run_v_idx < vis_len {
        st.active_idx = run_v_idx;
        let ve = vis[run_v_idx];
        if ve.is_fallback {
            let ask_lbl = kui::tr(ui, "Ask assistant", "询问 AI 助手");
            set_last_ran(st, "ask", ask_lbl, "", true, q_trimmed, now);
        } else {
            let it = items[ve.item_idx];
            set_last_ran(st, it.id, it.label, it.hint, false, q_trimmed, now);
        }
    }

    // Compute exact deterministic Y position of active row for the smooth gliding selection pill
    // Section header = pt(10) + line(16) + pb(4) = 30px; Row = 36px
    var target_pill_y: f32 = 30.0;
    var scan_y: f32 = 0.0;
    var scan_g: i64 = -1;
    for vi in 0..vis_len {
        if vis[vi].group_idx != scan_g {
            scan_g = vis[vi].group_idx;
            scan_y += 30.0;
        }
        if vi == st.active_idx {
            target_pill_y = scan_y;
            break;
        }
        scan_y += 36.0;
    }

    let pill_sid = kui_ui::eid_child(base, "active-pill-slide");
    var pill_y = target_pill_y;
    var pill_anim = false;
    {
        let ps .= ui.state_of(pill_sid);
        if !ps.initialized {
            ps.primary_slide.reset(target_pill_y);
            ps.initialized = true;
        } else {
            ps.primary_slide.duration(target_pill_y, 0.22, rm);
        }
        let pv, pa = ps.primary_slide.value(rm);
        pill_y = pv;
        pill_anim = pa;
    }
    if pill_anim { ui.request_animation_frame(); }

    // Recent execution confirmation window (2.5s)
    let recent_age = (now - st.last_ran_at) as f32;
    let has_recent_done = st.has_last_ran && recent_age >= 0.0 && recent_age < 2.5;
    if has_recent_done && !rm {
        ui.request_animation_frame();
    }

    // Top search bar (48px)
    let ed_focused = ui.focused_eid == search_eid;
    var ed_el = kui_ui::div(ui)
        .id_u64(search_eid)
        .role(kgpui::Role.SearchInput)
        .aria_label(kui::tr(ui, "Command", "搜索命令"))
        .tab_index(0)
        .flex_1()
        .min_w(0.0)
        .h(22.0)
        .flex_row()
        .items_center()
        .cursor_text();
    if query_buf.len == 0 {
        ed_el = ed_el.child(kui_ui::text_el(ui, ph).text_size(13.0).text_color(p.muted).truncate());
    } else {
        ed_el = ed_el.child(kui_ui::text_el(ui, query_buf).text_size(13.0).text_color(p.ink).truncate());
    }
    if ed_focused {
        ed_el = ed_el.child(kui_ui::div(ui).w(1.5).h(15.0).ml(1.0).flex_none().bg(p.primary));
    }

    var search_bar = kui_ui::div(ui)
        .id_u64(search_row_eid)
        .w_full()
        .h(48.0)
        .pl(14.0)
        .pr(12.0)
        .border_b_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(12.0)
        .child(kui::pro_icon(ui, kui::ProIcon.Search, 16.0, p.muted))
        .child(ed_el);

    if query_buf.len > 0 {
        search_bar = search_bar.child(
            kui_ui::div(ui)
                .id_u64(clear_eid)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Clear search", "清空搜索"))
                .tab_index(0)
                .size(22.0)
                .flex_none()
                .rounded(5.0)
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui::pro_icon(ui, kui::ProIcon.Close, 13.0, p.muted))
        );
    }
    if !compact {
        search_bar = search_bar.child(
            kui_ui::div(ui)
                .w(22.0)
                .h(20.0)
                .flex_none()
                .rounded(5.0)
                .bg(p.chip)
                .border_1()
                .border_color(p.line_strong)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::svg_el(ui, ICON_RETURN, 12.0, 24.0, p.muted))
        );
    }

    // Grouped command list with gliding pill behind rows
    var inner_col = kui_ui::div(ui)
        .relative()
        .w_full()
        .flex_col();

    if vis_len > 0 {
        inner_col = inner_col.child(
            kui_ui::div(ui)
                .absolute()
                .left(0.0)
                .right(0.0)
                .top(pill_y)
                .h(36.0)
                .rounded(6.0)
                .bg(pill_fill)
        );
    }

    var cur_g: i64 = -1;
    for vi in 0..vis_len {
        let ve = vis[vi];
        if ve.group_idx != cur_g {
            cur_g = ve.group_idx;
            let raw_g = if ve.is_fallback {
                kui::tr(ui, "Assistant", "智能助手")
            } else {
                groups[cur_g].label
            };
            var head_buf: u8[>..] = [];
            if zh { head_buf.append(raw_g); } else { to_ascii_upper_into(raw_g, head_buf); }
            inner_col = inner_col.child(
                kui_ui::div(ui)
                    .w_full()
                    .h(30.0)
                    .pt(10.0)
                    .pb(4.0)
                    .px_pad(8.0)
                    .flex_row()
                    .items_center()
                    .child(kui_ui::text_el(ui, head_buf).text_size(10.5).font_medium().text_color(p.muted).whitespace_nowrap())
            );
        }

        let is_active = vi == st.active_idx;
        let row_eid = kui_ui::eid_index(kui_ui::eid_child(base, "cmd-row"), vi);

        // Prepare lead visual, title, hint, keys
        var row_content = kui_ui::div(ui)
            .w_full()
            .h(36.0)
            .px_pad(8.0)
            .flex_row()
            .items_center()
            .gap(10.0);

        if ve.is_fallback {
            let spark_bdr = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.08) };
            let spark_tile = kui_ui::div(ui)
                .size(20.0)
                .flex_none()
                .rounded(5.0)
                .bg(p.logo_tile)
                .border_1()
                .border_color(spark_bdr)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::svg_el(ui, AI_SPARK_SVG, 13.0, 24.0, kui_ui::rgb(0x7C5CFF)));

            let ask_lbl = kui::tr(ui, "Ask assistant", "询问 AI 助手");
            var q_hint: u8[>..] = [];
            q_hint.append("“");
            q_hint.append(q_trimmed);
            q_hint.append("”");

            var text_row = kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui_ui::text_el(ui, ask_lbl).text_size(13.0).text_color(p.ink).whitespace_nowrap());
            if !compact {
                text_row = text_row.child(kui_ui::text_el(ui, q_hint).text_size(13.0).text_color(p.muted).truncate());
            }

            row_content = row_content.child(spark_tile).child(text_row);
            if !compact {
                row_content = row_content.child(render_keycap(ui, "↵", is_active, p));
            }
            inner_col = inner_col.child(
                kui_ui::div(ui)
                    .id_u64(row_eid)
                    .role(kgpui::Role.ListItem)
                    .aria_label(ask_lbl)
                    .w_full()
                    .h(36.0)
                    .rounded(6.0)
                    .flex_row()
                    .items_center()
                    .cursor_pointer()
                    .child(row_content)
            );
        } else {
            let it = items[ve.item_idx];
            let icon_fg = if is_active { p.ink } else { p.muted };
            let lead = match it.visual {
                App => render_app_tile_cmd(ui, it.app_name, 20.0, p),
                Icon => kui_ui::div(ui)
                    .size(20.0)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui::pro_icon(ui, it.icon, 16.0, icon_fg)),
                HelpCircle => kui_ui::div(ui)
                    .size(20.0)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui_ui::svg_el(ui, ICON_HELP, 16.0, 24.0, icon_fg)),
                AiSpark => kui_ui::div(ui)
                    .size(20.0)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui_ui::svg_el(ui, AI_SPARK_SVG, 13.0, 24.0, kui_ui::rgb(0x7C5CFF))),
            };

            var mid = kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(render_highlighted_text(ui, it.label, q_trimmed, p.ink, mark_bg));
            if !compact && it.hint.len > 0 {
                mid = mid.child(render_highlighted_text(ui, it.hint, q_trimmed, p.muted, mark_bg));
            }

            row_content = row_content.child(lead).child(mid);
            if !compact && (it.key1.len > 0 || it.key2.len > 0) {
                var krow = kui_ui::div(ui).flex_none().flex_row().items_center().gap(2.0);
                if it.key1.len > 0 { krow = krow.child(render_keycap(ui, it.key1, is_active, p)); }
                if it.key2.len > 0 { krow = krow.child(render_keycap(ui, it.key2, is_active, p)); }
                row_content = row_content.child(krow);
            }

            let is_flashing = st.has_last_ran && st.last_ran_id == it.id && recent_age < 0.14;
            var row_el = kui_ui::div(ui)
                .id_u64(row_eid)
                .role(kgpui::Role.ListItem)
                .aria_label(it.label)
                .w_full()
                .h(36.0)
                .rounded(6.0)
                .flex_row()
                .items_center()
                .cursor_pointer()
                .child(row_content);
            if is_flashing {
                row_el = row_el.bg(if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.06) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.05) });
            }
            inner_col = inner_col.child(row_el);
        }
    }

    let list_max_h = min(360.0, max(220.0, ui.viewport_h - 148.0));
    let list_area = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(base, "cmd-scroll"))
        .w_full()
        .max_h(list_max_h)
        .px_pad(4.0)
        .pb(4.0)
        .overflow_y_scroll()
        .child(inner_col);

    // Footer tray
    var card = kui_ui::div(ui)
        .w(card_w)
        .rounded(12.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .shadow(card_sh)
        .overflow_hidden()
        .flex_col()
        .child(search_bar)
        .child(list_area);

    let show_footer = !compact || has_recent_done;
    if show_footer {
        var foot_left = kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(6.0);
        if has_recent_done {
            var done_buf: u8[>..] = [];
            done_buf.append(kui::tr(ui, "Ran", "已执行"));
            done_buf.append(" ");
            done_buf.append(st.last_ran_label);
            foot_left = foot_left
                .child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.green))
                .child(kui_ui::text_el(ui, done_buf).text_size(12.0).font_medium().text_color(p.ink).truncate());
        } else if !compact {
            foot_left = foot_left
                .child(render_keycap(ui, "Tab", false, p))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "to jump between sections", "跨分组跳转"))
                        .text_size(12.0)
                        .text_color(p.muted)
                        .truncate()
                );
        }

        var footer = kui_ui::div(ui)
            .w_full()
            .h(40.0)
            .px_pad(12.0)
            .border_t_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(12.0)
            .child(foot_left);

        if !compact {
            footer = footer.child(
                kui_ui::div(ui)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .gap(2.0)
                            .child(render_keycap(ui, "⌘", false, p))
                            .child(render_keycap(ui, "K", false, p))
                    )
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "to open", "随时唤起"))
                            .text_size(12.0)
                            .text_color(p.muted)
                            .whitespace_nowrap()
                    )
            );
        }
        card = card.child(footer);
    }

    kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .py_pad(12.0)
        .px_pad(14.0)
        .flex_row()
        .justify_center()
        .child(card)
}

var g_cmd_menu = CommandMenu { id: "command-menu", .. };

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    render_command_menu(g_cmd_menu, ui)
}
