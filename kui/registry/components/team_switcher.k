// WorkspacePicker — Find and activate a team without leaving the current workspace,
// plus Create workspace and Join with invite inline views.
// Pure-K port of KUI registry/src/components/team_switcher.rs + family_story/operations.rs.

namespace kui_team_switcher;

import std;
import math;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.editor;
import primitives.family;
import primitives.glyph;
import primitives.brand_mark;

const ROW_HEIGHT: f32 = 48.0;
const VISIBLE_ROWS: i64 = 6;

struct Workspace {
    id: u8[..48],
    name: u8[..64],
    plan: u8[..32],
    members: i64 = 1,
    role_en: const u8[:],
    role_zh: const u8[:],
    has_brand: bool = false,
    brand: kui::BrandMark = kui::BrandMark.Linear,
}

enum WorkspaceEvent {
    Switch,
    Create,
    Join,
}

enum Mode {
    Search,
    Create,
    Join,
}

root struct WorkspacePicker {
    id_str: const u8[:],
    teams: Workspace[>..],
    current: i64 = 0,
    open: bool = true,
    mode: Mode = Mode.Search,
    cursor: i64 = 0,
    scroll_top: i64 = 0,
    search: kui::Editor,
    name_ed: kui::Editor,
    invite_ed: kui::Editor,
    info_prefix_en: const u8[:] = "",
    info_prefix_zh: const u8[:] = "",
    info_name: u8[..64],
    has_info: bool = false,
}

fn copy32(s: const u8[:]) -> u8[..32] {
    var out: u8[..32] = [];
    for i in 0..min(s.len, 32) { out.push(s[i]); }
    out
}

fn copy48(s: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    for i in 0..min(s.len, 48) { out.push(s[i]); }
    out
}

fn copy64(s: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    for i in 0..min(s.len, 64) { out.push(s[i]); }
    out
}

fn to_lower_ascii(c: u8) -> u8 {
    if c >= 'A' && c <= 'Z' { return c + 32; }
    c
}

fn contains_ci(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if hay.len < needle.len { return false; }
    for i in 0..(hay.len - needle.len + 1) {
        var ok = true;
        for j in 0..needle.len {
            if to_lower_ascii(hay[i + j]) != to_lower_ascii(needle[j]) {
                ok = false;
                break;
            }
        }
        if ok { return true; }
    }
    false
}

fn trim_slice(s: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    var hi: i64 = s.len;
    while lo < hi && (s[lo] == ' ' || s[lo] == '\t') { lo += 1; }
    while hi > lo && (s[hi - 1] == ' ' || s[hi - 1] == '\t') { hi -= 1; }
    s[lo..hi]
}

fn ws_new(
    name: const u8[:],
    plan: const u8[:],
    members: i64,
    role_en: const u8[:],
    role_zh: const u8[:],
    has_brand: bool,
    brand: kui::BrandMark,
) -> Workspace {
    Workspace {
        id: copy48(name),
        name: copy64(name),
        plan: copy32(plan),
        members: members,
        role_en: role_en,
        role_zh: role_zh,
        has_brand: has_brand,
        brand: brand,
    }
}

fn render_inline_editor(ed: kui::Editor&, ui: kui_ui::Ui&, size_px: f32, ink: kgpui::Hsla, faint: kgpui::Hsla) -> kui_ui::El {
    let focused = ui.is_focused(ed.id);
    let empty = ed.value.len == 0;
    let display = if empty { ed.placeholder } else { ed.value[..] };
    var box = kui_ui::div(ui)
        .id_u64(ed.id)
        .role(if ed.mode == kui::InputMode.Search { kgpui::Role.SearchInput } else { kgpui::Role.TextInput })
        .aria_label(if ed.placeholder.len > 0 { ed.placeholder } else { "Input" })
        .tab_index(0)
        .w_full()
        .h_full()
        .flex_row()
        .items_center()
        .cursor_text()
        .child(
            kui_ui::text_el(ui, display)
                .text_size(size_px)
                .text_color(if empty { faint } else { ink })
                .truncate()
        );
    if focused {
        box = box.child(kui_ui::div(ui).w(1.5).h(size_px + 2.0).ml(1.0).bg(ink));
    }
    box
}

fn init_picker(wp: WorkspacePicker&, id: const u8[:] = "team-switcher") {
    wp.id_str = id;
    wp.teams.clear();
    // Exact upstream 8 teams from family_story/operations.rs
    wp.teams.push(ws_new("Linear", "Enterprise", 214, "Admin", "管理员", true, kui::BrandMark.Linear));
    wp.teams.push(ws_new("Vercel", "Pro", 38, "Owner", "所有者", true, kui::BrandMark.Vercel));
    wp.teams.push(ws_new("Stripe", "Enterprise", 1240, "Member", "成员", true, kui::BrandMark.Stripe));
    wp.teams.push(ws_new("Figma", "Organization", 96, "Member", "成员", true, kui::BrandMark.Figma));
    wp.teams.push(ws_new("Supabase", "Team", 52, "Billing", "账务", true, kui::BrandMark.Supabase));
    wp.teams.push(ws_new("Raycast", "Pro", 24, "Guest", "访客", true, kui::BrandMark.Raycast));
    wp.teams.push(ws_new("Design systems", "Team", 18, "Member", "成员", false, kui::BrandMark.Linear));
    wp.teams.push(ws_new("Platform", "Team", 32, "Admin", "管理员", false, kui::BrandMark.Linear));
    wp.current = 0;
    wp.open = true;
    wp.mode = Mode.Search;
    wp.cursor = 0;
    wp.scroll_top = 0;
    wp.search = kui::editor_new("wp-search", kui::InputMode.Search, "Find a workspace");
    wp.name_ed = kui::editor_new("wp-name", kui::InputMode.Single, "e.g. Northwind Labs");
    wp.invite_ed = kui::editor_new("wp-invite", kui::InputMode.Single, "Paste a code or invite link");
    wp.info_prefix_en = "";
    wp.info_prefix_zh = "";
    wp.info_name.clear();
    wp.has_info = false;
}

fn find_matches(wp: WorkspacePicker&, chinese: bool) -> i64[>..] {
    let q = trim_slice(wp.search.text_value());
    var out: i64[>..] = [];
    for i in 0..wp.teams.len {
        let t = wp.teams[i];
        let role = if chinese { t.role_zh } else { t.role_en };
        if q.len == 0 || contains_ci(t.name[..], q) || contains_ci(t.plan[..], q) || contains_ci(role, q) {
            out.push(i);
        }
    }
    out
}

fn avatar_color(idx: i64) -> kgpui::Hsla {
    let palette: u32[6] = [0x5e6ad2, 0x2563eb, 0x059669, 0xd97706, 0xdb2777, 0x7c3aed];
    kui_ui::rgb(palette[idx % 6])
}

fn workspace_mark(ui: kui_ui::Ui&, ws: Workspace&, idx: i64, size_px: f32, r: f32, p: kui::Paint) -> kui_ui::El {
    if ws.has_brand {
        return kui_ui::div(ui)
            .size(size_px)
            .flex_none()
            .rounded(r)
            .bg(p.stage)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::brand_mark_el(ui, ws.brand, 16.0, p.ink));
    }
    let initials: u8[..32] = if ws.name.len >= 2 {
        copy32(ws.name[0..2])
    } else if ws.name.len == 1 {
        copy32(ws.name[0..1])
    } else {
        copy32("W")
    };
    kui_ui::div(ui)
        .size(size_px)
        .flex_none()
        .rounded(r)
        .bg(avatar_color(idx))
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui_ui::text_el(ui, initials[..]).text_size(11.0).font_semibold().text_color(kgpui::white()))
}

fn close_picker(wp: WorkspacePicker&) {
    wp.open = false;
    wp.mode = Mode.Search;
    wp.cursor = 0;
    wp.scroll_top = 0;
    wp.search.set_text("");
    wp.name_ed.set_text("");
    wp.invite_ed.set_text("");
}

fn pick_team(wp: WorkspacePicker&, idx: i64) {
    if idx < 0 || idx >= wp.teams.len { return; }
    wp.current = idx;
    wp.has_info = true;
    wp.info_prefix_en = "Workspace";
    wp.info_prefix_zh = "工作区";
    wp.info_name = copy64(wp.teams[idx].name[..]);
    close_picker(wp);
}

fn submit_form(wp: WorkspacePicker&, ui: kui_ui::Ui&) {
    match wp.mode {
        Create => {
            let v = trim_slice(wp.name_ed.text_value());
            if v.len == 0 { return; }
            wp.teams.push(ws_new(v, "Team", 1, "Owner", "所有者", false, kui::BrandMark.Linear));
            wp.current = wp.teams.len - 1;
            wp.has_info = true;
            wp.info_prefix_en = "Created workspace";
            wp.info_prefix_zh = "已创建工作区";
            wp.info_name = copy64(v);
            close_picker(wp);
        },
        Join => {
            let v = trim_slice(wp.invite_ed.text_value());
            if v.len == 0 { return; }
            let nm = kui::tr(ui, "Invited workspace", "受邀工作区");
            wp.teams.push(ws_new(nm, "Team", 1, "Member", "成员", false, kui::BrandMark.Linear));
            wp.current = wp.teams.len - 1;
            wp.has_info = true;
            wp.info_prefix_en = "Joined demo workspace";
            wp.info_prefix_zh = "已加入示例工作区";
            wp.info_name = copy64(nm);
            close_picker(wp);
        },
        Search => {
            let matches = find_matches(wp, ui.chinese);
            if wp.cursor >= 0 && wp.cursor < matches.len {
                pick_team(wp, matches[wp.cursor]);
            } else if wp.cursor == matches.len {
                let q = trim_slice(wp.search.text_value());
                wp.mode = Mode.Create;
                if matches.len == 0 && q.len > 0 { wp.name_ed.set_text(q); }
                ui.set_focus(wp.name_ed.id);
            } else {
                wp.mode = Mode.Join;
                ui.set_focus(wp.invite_ed.id);
            }
        },
    }
}

fn render(wp: WorkspacePicker&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let base = kui_ui::eid_hash(wp.id_str);

    let trigger_id = kui_ui::eid_child(base, "workspace");
    let create_btn_id = kui_ui::eid_child(base, "create");
    let join_btn_id = kui_ui::eid_child(base, "join");
    let back_id = kui_ui::eid_child(base, "back");
    let cancel_id = kui_ui::eid_child(base, "cancel");
    let submit_id = kui_ui::eid_child(base, "submit");
    let list_id = kui_ui::eid_child(base, "teams-list");

    if ui.was_clicked(trigger_id) {
        if wp.open {
            close_picker(wp);
        } else {
            wp.open = true;
            wp.mode = Mode.Search;
            ui.set_focus(wp.search.id);
        }
    }

    wp.search.placeholder = kui::tr(ui, "Find a workspace", "搜索工作区");
    wp.name_ed.placeholder = kui::tr(ui, "e.g. Northwind Labs", "例如，松林工作室");
    wp.invite_ed.placeholder = kui::tr(ui, "Paste a code or invite link", "粘贴邀请码或链接");

    if wp.open {
        match wp.mode {
            Search => {
                let ev = wp.search.handle_input(ui);
                match ev {
                    Changed => {
                        wp.cursor = 0;
                        wp.scroll_top = 0;
                    },
                    Submitted => submit_form(wp, ui),
                    Cancelled => {
                        if wp.search.text_value().len > 0 {
                            wp.search.set_text("");
                            wp.cursor = 0;
                        } else {
                            close_picker(wp);
                        }
                    },
                    _ => {},
                }
                if ui.was_clicked(create_btn_id) {
                    wp.mode = Mode.Create;
                    wp.name_ed.set_text("");
                    ui.set_focus(wp.name_ed.id);
                }
                if ui.was_clicked(join_btn_id) {
                    wp.mode = Mode.Join;
                    wp.invite_ed.set_text("");
                    ui.set_focus(wp.invite_ed.id);
                }
            },
            Create => {
                let ev = wp.name_ed.handle_input(ui);
                match ev {
                    Submitted => submit_form(wp, ui),
                    Cancelled => { wp.mode = Mode.Search; wp.name_ed.set_text(""); },
                    _ => {},
                }
                if ui.was_clicked(back_id) || ui.was_clicked(cancel_id) {
                    wp.mode = Mode.Search;
                    wp.name_ed.set_text("");
                }
                if ui.was_clicked(submit_id) { submit_form(wp, ui); }
            },
            Join => {
                let ev = wp.invite_ed.handle_input(ui);
                match ev {
                    Submitted => submit_form(wp, ui),
                    Cancelled => { wp.mode = Mode.Search; wp.invite_ed.set_text(""); },
                    _ => {},
                }
                if ui.was_clicked(back_id) || ui.was_clicked(cancel_id) {
                    wp.mode = Mode.Search;
                    wp.invite_ed.set_text("");
                }
                if ui.was_clicked(submit_id) { submit_form(wp, ui); }
            },
        }
    }

    // Handle team row clicks & scrolling in Search mode
    let is_search = match wp.mode { Search => true, _ => false };
    if wp.open && is_search {
        let matches = find_matches(wp, ui.chinese);
        let max_scroll = max(0, matches.len - VISIBLE_ROWS);
        let wy = ui.wheel_delta_y();
        if ui.hovered_eid == list_id && abs(wy) > 0.1 {
            let delta: i64 = if wy < 0.0 { 1 } else { -1 };
            wp.scroll_top = clamp(wp.scroll_top + delta, 0, max_scroll);
        }
        let total_nav = matches.len + 2;
        if ui.is_focused(wp.search.id) && total_nav > 0 {
            if ui.key_pressed_named("down") {
                wp.cursor = (wp.cursor + 1) % total_nav;
            } else if ui.key_pressed_named("up") {
                wp.cursor = (wp.cursor + total_nav - 1) % total_nav;
            }
        }
        let s_end = min(matches.len, wp.scroll_top + VISIBLE_ROWS);
        for mi in wp.scroll_top..s_end {
            let tidx = matches[mi];
            let tid = kui_ui::eid_index(kui_ui::eid_child(base, "team"), tidx);
            if ui.was_clicked(tid) {
                pick_team(wp, tidx);
                break;
            }
        }
    }

    let fit_w: f32 = min(360.0, max(280.0, ui.viewport_w - 40.0));
    let cur_idx = clamp(wp.current, 0, max(0, wp.teams.len - 1));
    let cur_team = wp.teams[cur_idx];
    let cur_sub = str(cur_team.plan[..], " · ", cur_team.members, " ", kui::tr(ui, "members", "名成员"));

    let trigger = kui_ui::div(ui)
        .id_u64(trigger_id)
        .role(kgpui::Role.Button)
        .aria_label(cur_team.name[..])
        .tab_index(0)
        .w_full()
        .px_pad(10.0)
        .py_pad(8.0)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .shadow_sm()
        .flex_row()
        .items_center()
        .gap(10.0)
        .cursor_pointer()
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .child(workspace_mark(ui, cur_team, cur_idx, 28.0, r, p))
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .flex_col()
                .gap(1.0)
                .child(kui_ui::text_el(ui, cur_team.name[..]).text_size(13.5).font_medium().text_color(p.ink).truncate())
                .child(kui_ui::text_el(ui, cur_sub).text_size(11.5).text_color(p.secondary).truncate())
        )
        .child(kui::glyph_icon(ui, kui::Glyph.Down, 14.0, p.secondary));

    var root = kui_ui::div(ui)
        .id_u64(base)
        .w(fit_w)
        .flex_col()
        .gap(8.0)
        .child(trigger);

    if wp.open {
        var menu = kui_ui::div(ui)
            .id_u64(kui_ui::eid_child(base, "teams"))
            .w_full()
            .p(8.0)
            .rounded(r)
            .bg(p.panel)
            .border_1()
            .border_color(p.line)
            .shadow_md()
            .flex_col()
            .gap(8.0);

        match wp.mode {
            Search => {
                let matches = find_matches(wp, ui.chinese);
                let max_scroll = max(0, matches.len - VISIBLE_ROWS);
                wp.scroll_top = clamp(wp.scroll_top, 0, max_scroll);
                let s_end = min(matches.len, wp.scroll_top + VISIBLE_ROWS);

                let search_bar = kui_ui::div(ui)
                    .w_full()
                    .h(34.0)
                    .px_pad(8.0)
                    .border_b_1()
                    .border_color(if ui.is_focused(wp.search.id) { p.ink } else { p.line })
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .child(kui::glyph_icon(ui, kui::Glyph.Search, 15.0, p.secondary))
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w(0.0)
                            .child(render_inline_editor(wp.search, ui, 13.0, p.ink, p.faint))
                    );

                var list = kui_ui::div(ui)
                    .id_u64(list_id)
                    .role(kgpui::Role.ListBox)
                    .aria_label(kui::tr(ui, "Workspaces", "工作区"))
                    .w_full()
                    .flex_col()
                    .gap(2.0);

                for mi in wp.scroll_top..s_end {
                    let tidx = matches[mi];
                    let t = wp.teams[tidx];
                    let tid = kui_ui::eid_index(kui_ui::eid_child(base, "team"), tidx);
                    let is_cur = tidx == wp.current;
                    let is_hi = mi == wp.cursor;

                    var row_el = kui_ui::div(ui)
                        .id_u64(tid)
                        .role(kgpui::Role.ListBoxOption)
                        .aria_label(t.name[..])
                        .tab_index(0)
                        .w_full()
                        .h(ROW_HEIGHT)
                        .px_pad(8.0)
                        .rounded(r)
                        .bg(if is_hi { p.stage } else { kgpui::transparent_black() })
                        .hover_bg(p.hover)
                        .flex_row()
                        .items_center()
                        .gap(10.0)
                        .cursor_pointer()
                        .child(workspace_mark(ui, t, tidx, 28.0, r, p))
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w(0.0)
                                .flex_col()
                                .gap(1.0)
                                .child(kui_ui::text_el(ui, t.name[..]).text_size(13.5).font_medium().text_color(p.ink).truncate())
                                .child(kui_ui::text_el(ui, t.plan[..]).text_size(11.5).text_color(p.secondary).truncate())
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_none()
                                .px_pad(7.0)
                                .py_pad(2.0)
                                .rounded(r)
                                .bg(p.stage)
                                .border_1()
                                .border_color(p.line)
                                .child(
                                    kui_ui::text_el(ui, kui::tr(ui, t.role_en, t.role_zh))
                                        .text_size(11.0)
                                        .text_color(p.secondary)
                                        .whitespace_nowrap()
                                )
                        );
                    if is_cur {
                        row_el = row_el.child(kui::glyph_icon(ui, kui::Glyph.Check, 14.0, p.ink));
                    }
                    list = list.child(row_el);
                }

                let footer = kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .flex_wrap()
                    .items_center()
                    .gap(6.0)
                    .child(
                        kui_ui::div(ui)
                            .id_u64(create_btn_id)
                            .role(kgpui::Role.Button)
                            .tab_index(0)
                            .h(30.0)
                            .px_pad(10.0)
                            .rounded(r)
                            .bg(if wp.cursor == matches.len { p.stage } else { p.panel })
                            .border_1()
                            .border_color(p.line)
                            .flex_row()
                            .items_center()
                            .cursor_pointer()
                            .hover_bg(p.hover)
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Create workspace", "创建工作区")).text_size(12.5).text_color(p.ink).whitespace_nowrap())
                    )
                    .child(
                        kui_ui::div(ui)
                            .id_u64(join_btn_id)
                            .role(kgpui::Role.Button)
                            .tab_index(0)
                            .h(30.0)
                            .px_pad(10.0)
                            .rounded(r)
                            .bg(if wp.cursor == matches.len + 1 { p.stage } else { p.panel })
                            .border_1()
                            .border_color(p.line)
                            .flex_row()
                            .items_center()
                            .cursor_pointer()
                            .hover_bg(p.hover)
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Join with invite", "使用邀请加入")).text_size(12.5).text_color(p.ink).whitespace_nowrap())
                    );

                menu = menu
                    .child(search_bar)
                    .child(list)
                    .child(kui_ui::div(ui).w_full().h(1.0).bg(p.line))
                    .child(footer);
            },
            Create => {
                let draft = trim_slice(wp.name_ed.text_value());
                let ready = draft.len > 0;
                let preview_name = if ready { draft } else { kui::tr(ui, "Untitled workspace", "未命名工作区") };
                let init_ch: u8[..32] = if preview_name.len >= 1 { copy32(preview_name[0..1]) } else { copy32("W") };

                menu = menu
                    .child(
                        kui_ui::div(ui)
                            .w_full()
                            .flex_row()
                            .items_center()
                            .gap(8.0)
                            .child(
                                kui_ui::div(ui)
                                    .id_u64(back_id)
                                    .role(kgpui::Role.Button)
                                    .aria_label(kui::tr(ui, "Back to workspaces", "返回工作区列表"))
                                    .tab_index(0)
                                    .size(28.0)
                                    .rounded(r)
                                    .flex_row()
                                    .items_center()
                                    .justify_center()
                                    .cursor_pointer()
                                    .hover_bg(p.hover)
                                    .child(kui::glyph_icon(ui, kui::Glyph.Undo, 14.0, p.secondary))
                            )
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Create workspace", "创建工作区")).text_size(14.0).font_semibold().text_color(p.ink))
                    )
                    .child(kui_ui::div(ui).w_full().h(1.0).bg(p.line))
                    .child(
                        kui_ui::div(ui)
                            .w_full()
                            .flex_row()
                            .items_center()
                            .gap(10.0)
                            .child(
                                kui_ui::div(ui)
                                    .size(36.0)
                                    .flex_none()
                                    .rounded(r)
                                    .bg(avatar_color(wp.teams.len))
                                    .flex_row()
                                    .items_center()
                                    .justify_center()
                                    .child(kui_ui::text_el(ui, init_ch[..]).text_size(14.0).font_semibold().text_color(kgpui::white()))
                            )
                            .child(
                                kui_ui::div(ui)
                                    .flex_1()
                                    .min_w(0.0)
                                    .flex_col()
                                    .gap(1.0)
                                    .child(kui_ui::text_el(ui, preview_name).text_size(13.5).font_medium().text_color(p.ink).truncate())
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Team plan · You are the owner", "Team 方案 · 你是所有者")).text_size(12.0).text_color(p.secondary))
                            )
                    )
                    .child(
                        kui_ui::div(ui)
                            .w_full()
                            .flex_col()
                            .gap(6.0)
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Workspace name", "工作区名称")).text_size(12.5).font_medium().text_color(p.ink))
                            .child(
                                kui_ui::div(ui)
                                    .w_full()
                                    .h(34.0)
                                    .px_pad(10.0)
                                    .rounded(r)
                                    .bg(p.stage)
                                    .border_1()
                                    .border_color(if ui.is_focused(wp.name_ed.id) { p.ink } else { p.line })
                                    .flex_row()
                                    .items_center()
                                    .child(render_inline_editor(wp.name_ed, ui, 13.0, p.ink, p.faint))
                            )
                    )
                    .child(kui_ui::div(ui).w_full().h(1.0).bg(p.line))
                    .child(
                        kui_ui::div(ui)
                            .w_full()
                            .flex_row()
                            .justify_end()
                            .gap(6.0)
                            .child(
                                kui_ui::div(ui)
                                    .id_u64(cancel_id)
                                    .role(kgpui::Role.Button)
                                    .tab_index(0)
                                    .h(32.0)
                                    .px_pad(12.0)
                                    .rounded(r)
                                    .border_1()
                                    .border_color(p.line)
                                    .flex_row()
                                    .items_center()
                                    .cursor_pointer()
                                    .hover_bg(p.hover)
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Cancel", "取消")).text_size(12.5).text_color(p.ink).whitespace_nowrap())
                            )
                            .child(
                                kui_ui::div(ui)
                                    .id_u64(submit_id)
                                    .role(kgpui::Role.Button)
                                    .tab_index(if ready { 0 } else { -1 })
                                    .h(32.0)
                                    .px_pad(12.0)
                                    .rounded(r)
                                    .bg(p.bright)
                                    .opacity(if ready { 1.0 } else { 0.45 })
                                    .flex_row()
                                    .items_center()
                                    .cursor_pointer()
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Create workspace", "创建工作区")).text_size(12.5).font_medium().text_color(p.inverse).whitespace_nowrap())
                            )
                    );
            },
            Join => {
                let ready = trim_slice(wp.invite_ed.text_value()).len > 0;
                menu = menu
                    .child(
                        kui_ui::div(ui)
                            .w_full()
                            .flex_row()
                            .items_center()
                            .gap(8.0)
                            .child(
                                kui_ui::div(ui)
                                    .id_u64(back_id)
                                    .role(kgpui::Role.Button)
                                    .aria_label(kui::tr(ui, "Back to workspaces", "返回工作区列表"))
                                    .tab_index(0)
                                    .size(28.0)
                                    .rounded(r)
                                    .flex_row()
                                    .items_center()
                                    .justify_center()
                                    .cursor_pointer()
                                    .hover_bg(p.hover)
                                    .child(kui::glyph_icon(ui, kui::Glyph.Undo, 14.0, p.secondary))
                            )
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Join workspace", "加入工作区")).text_size(14.0).font_semibold().text_color(p.ink))
                    )
                    .child(kui_ui::div(ui).w_full().h(1.0).bg(p.line))
                    .child(
                        kui_ui::div(ui)
                            .w_full()
                            .flex_col()
                            .gap(6.0)
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Invite code or link", "邀请码或邀请链接")).text_size(12.5).font_medium().text_color(p.ink))
                            .child(
                                kui_ui::div(ui)
                                    .w_full()
                                    .h(34.0)
                                    .px_pad(10.0)
                                    .rounded(r)
                                    .bg(p.stage)
                                    .border_1()
                                    .border_color(if ui.is_focused(wp.invite_ed.id) { p.ink } else { p.line })
                                    .flex_row()
                                    .items_center()
                                    .child(render_inline_editor(wp.invite_ed, ui, 13.0, p.ink, p.faint))
                            )
                            .child(
                                kui_ui::text_el(
                                    ui,
                                    kui::tr(
                                        ui,
                                        "Use the code or link from your workspace invitation.",
                                        "粘贴工作区邀请中提供的邀请码或链接。"
                                    )
                                )
                                    .text_size(12.0)
                                    .text_color(p.secondary)
                            )
                    )
                    .child(kui_ui::div(ui).w_full().h(1.0).bg(p.line))
                    .child(
                        kui_ui::div(ui)
                            .w_full()
                            .flex_row()
                            .justify_end()
                            .gap(6.0)
                            .child(
                                kui_ui::div(ui)
                                    .id_u64(cancel_id)
                                    .role(kgpui::Role.Button)
                                    .tab_index(0)
                                    .h(32.0)
                                    .px_pad(12.0)
                                    .rounded(r)
                                    .border_1()
                                    .border_color(p.line)
                                    .flex_row()
                                    .items_center()
                                    .cursor_pointer()
                                    .hover_bg(p.hover)
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Cancel", "取消")).text_size(12.5).text_color(p.ink).whitespace_nowrap())
                            )
                            .child(
                                kui_ui::div(ui)
                                    .id_u64(submit_id)
                                    .role(kgpui::Role.Button)
                                    .tab_index(if ready { 0 } else { -1 })
                                    .h(32.0)
                                    .px_pad(12.0)
                                    .rounded(r)
                                    .bg(p.bright)
                                    .opacity(if ready { 1.0 } else { 0.45 })
                                    .flex_row()
                                    .items_center()
                                    .cursor_pointer()
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Join workspace", "加入工作区")).text_size(12.5).font_medium().text_color(p.inverse).whitespace_nowrap())
                            )
                    );
            },
        }
        root = root.child(menu);
    }

    if wp.has_info {
        let info_txt = str(kui::tr(ui, wp.info_prefix_en, wp.info_prefix_zh), " · ", wp.info_name[..]);
        root = root.child(kui_ui::text_el(ui, info_txt).text_size(12.0).text_color(p.secondary));
    }

    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .child(root)
}

var g_wp: WorkspacePicker = WorkspacePicker {
    id_str: "demo-team-switcher",
    teams: [],
    current: 0,
    open: true,
    mode: Mode.Search,
    cursor: 0,
    scroll_top: 0,
    search: kui::Editor { id: 0, .. },
    name_ed: kui::Editor { id: 0, .. },
    invite_ed: kui::Editor { id: 0, .. },
    info_prefix_en: "",
    info_prefix_zh: "",
    info_name: [],
    has_info: false,
};
var g_wp_init: bool = false;

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    if !g_wp_init {
        init_picker(g_wp, "demo-team-switcher");
        g_wp_init = true;
    }
    render(g_wp, ui)
}
