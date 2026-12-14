// AgentChatRail — Four-column double-sidebar AI search chat with 52px icon rail,
// project chat switcher, web-grounded conversation thread, and interactive spreadsheet/sources panel.
// Faithful pure-K source-to-source port of KUI registry/src/components/agent_chat_rail.rs.

namespace kui_agent_chat_rail;

import std;
import math;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.editor;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

let SVG_RAIL_CHATS: const u8[:] = "<path d=\"M21.5 12C21.5 17.25 17.25 21.5 12 21.5C10.37 21.5 8.84 21.09 7.5 20.37C5.63 19.36 4.37 20.3 3.27 20.47C2.9 20.5 2.59 19.9 2.69 19.61C3.13 18.58 3.53 16.64 2.98 15C2.67 14.06 2.5 13.05 2.5 12C2.5 6.75 6.75 2.5 12 2.5C17.25 2.5 21.5 6.75 21.5 12Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><circle cx=\"8\" cy=\"12\" r=\"1\" fill=\"currentColor\"></circle><circle cx=\"12\" cy=\"12\" r=\"1\" fill=\"currentColor\"></circle><circle cx=\"16\" cy=\"12\" r=\"1\" fill=\"currentColor\"></circle>";
let SVG_RAIL_RUNS: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"10\" stroke=\"currentColor\" stroke-width=\"1.9\"></circle><path d=\"M15.95 12.39C15.77 13.02 14.93 13.46 13.26 14.35C11.65 15.21 10.84 15.63 10.19 15.46C9.48 15.07 9 14.2 9 12C9 9.8 9.48 8.93 10.19 8.54C10.84 8.37 11.65 8.79 13.26 9.65C14.93 10.54 15.77 10.98 15.95 11.61C16.02 11.86 16.02 12.14 15.95 12.39Z\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let SVG_RAIL_PLUG: const u8[:] = "<path d=\"M15.5 2V6M8.5 6V2\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"1.9\"></path><path d=\"M6 7.6C5.94 6.74 6.64 6 7.53 6H16.47C17.36 6 18.06 6.74 18 7.6L17.81 10C17.68 11.7 17.1 13.35 16.13 14.78L15.53 15.66C14.96 16.5 14.01 17 12.98 17H11.02C9.99 17 9.04 16.5 8.47 15.66L7.87 14.78C6.9 13.35 6.32 11.7 6.19 10L6 7.6Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M12 17V22M11 9H13\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"1.9\"></path>";
let SVG_HAND_APPROVAL: const u8[:] = "<path d=\"M52.5305 32.6557V24.8463C52.5305 22.1016 54.7555 19.8766 57.5001 19.8766C60.2448 19.8766 62.4698 22.1016 62.4698 24.8463V42.027C62.4698 53.3194 53.3154 62.4735 42.0233 62.4735H34.2388M22.7127 39.7552L15.94 31.8537C14.8314 30.5602 13.2129 29.8159 11.5094 29.8159H11.1235C8.11379 29.8159 5.67395 32.2558 5.67395 35.2655C5.67395 36.3412 5.99241 37.393 6.58919 38.2881L16.4118 53.0221C20.3482 58.9269 26.9753 62.4735 34.0719 62.4735\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M52.534 24.1378V16.3284C52.534 13.5837 50.3091 11.3588 47.5644 11.3588C44.8197 11.3588 42.5948 13.5837 42.5948 16.3284V29.8174\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M42.5958 29.8198V10.6513C42.5958 7.90661 40.3708 5.68163 37.6262 5.68163C34.8815 5.68163 32.6565 7.90661 32.6565 10.6513V28.4\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M32.6576 28.3975V16.3284C32.6576 13.5837 30.4326 11.3588 27.6879 11.3588C24.9433 11.3588 22.7183 13.5837 22.7183 16.3284V39.7567\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
let SVG_FILE_DOC: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.45\"></path><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"></path><path d=\"M4 6.6h4M4 8.6h2.6\" stroke=\"currentColor\" stroke-width=\"1.1\" stroke-linecap=\"round\"></path>";
let SVG_FILE_SHEET: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.45\"></path><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"></path><rect x=\"3.4\" y=\"5.6\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"6.3\" y=\"5.6\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"3.4\" y=\"7.8\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"6.3\" y=\"7.8\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect>";
let SVG_REDO: const u8[:] = "<path d=\"M13 6H8.5C6.01 6 4 8.01 4 10.5C4 12.99 6.01 15 8.5 15H20\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M17 12C17 12 20 14.21 20 15C20 15.79 17 18 17 18\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let SVG_THUMB_UP: const u8[:] = "<path d=\"M7 11V19C7 19.55 6.55 20 6 20H4C3.45 20 3 19.55 3 19V12C3 11.45 3.45 11 4 11H7ZM7 11L10.6 4.7C11.1 3.8 12.3 3.6 13.1 4.2C13.7 4.7 13.9 5.5 13.7 6.3L12.8 10H18.4C19.8 10 20.8 11.3 20.4 12.7L18.9 18.2C18.6 19.3 17.6 20 16.5 20H9C7.9 20 7 19.1 7 18\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
let SVG_THUMB_DOWN: const u8[:] = "<path d=\"M7 13V5C7 4.45 6.55 4 6 4H4C3.45 4 3 4.45 3 5V12C3 12.55 3.45 13 4 13H7ZM7 13L10.6 19.3C11.1 20.2 12.3 20.4 13.1 19.8C13.7 19.3 13.9 18.5 13.7 17.7L12.8 14H18.4C19.8 14 20.8 12.7 20.4 11.3L18.9 5.8C18.6 4.7 17.6 4 16.5 4H9C7.9 4 7 4.9 7 6\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
let SVG_INSERT_ROW: const u8[:] = "<rect x=\"3\" y=\"4\" width=\"18\" height=\"16\" rx=\"2.5\" stroke=\"currentColor\" stroke-width=\"1.8\"></rect><path d=\"M3 10H21M12 13V17M10 15H14\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\"></path>";
let SVG_INSERT_COL: const u8[:] = "<rect x=\"3\" y=\"4\" width=\"18\" height=\"16\" rx=\"2.5\" stroke=\"currentColor\" stroke-width=\"1.8\"></rect><path d=\"M9 4V20M15 10V14M13 12H17\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\"></path>";

enum RailSection {
    Chats,
    Tasks,
    Runs,
    Folders,
    Integrations,
}

enum ProjectFilter {
    All,
    SummerCollection,
    Brand,
    Hiring,
    Research,
}

enum RailApprovalMode {
    RequestApproval,
    ApproveEdits,
    AutoRun,
}

struct RailThreadEntry {
    id: const u8[:],
    title: const u8[:],
    project: i64, // 0=none, 1=SummerCollection, 2=Brand, 3=Hiring, 4=Research
    pinned: bool,
}

struct State {
    id_str: const u8[:],
    workspace_idx: i64 = 0,       // 0=Fieldwork, 1=Acme, 2=Northwind
    rail_section: i64 = 0,        // 0..4
    project_filter: i64 = 0,      // 0..4
    expanded_projects: i64 = 1,   // bit 0..3 (Summer collection open by default)
    active_thread: i64 = 1,       // 0..8 (1="Best fabric for a summer overshirt")
    chat_col_open: bool = true,
    panel_open: bool = true,
    active_art_tab: i64 = 0,      // 0=fabric-comparison.csv, 1=sources.md
    tools1_open: bool = false,
    tools2_open: bool = false,
    fb1: i64 = 0,                 // 0=none, 1=up, 2=down
    fb2: i64 = 0,
    popover_id: i64 = 0,          // 0=none, 1=ws, 2=project, 3=notif, 4=account, 5=add, 6=appr, 7=model
    unread_notif: bool = true,
    active_model: i64 = 0,        // 0..3
    approval_mode: i64 = 0,       // 0..2
    sheet_sort_mode: i64 = 0,     // 0=default, 1=asc, 2=desc
    sheet_sel_r: i64 = 1,         // 0..5
    sheet_sel_c: i64 = 0,         // 0..3
    sheet_bold_mask: i64 = 15,    // bits for header row + selected toggle
    source_checks: i64 = 3,       // [true, true, false]
    extra_sent: bool = false,
}

fn new(id: const u8[:] = "agent-chat-rail") -> State {
    State {
        id_str: id,
        workspace_idx: 0,
        rail_section: 0,
        project_filter: 0,
        expanded_projects: 1,
        active_thread: 1,
        chat_col_open: true,
        panel_open: true,
        active_art_tab: 0,
        tools1_open: false,
        tools2_open: false,
        fb1: 0,
        fb2: 0,
        popover_id: 0,
        unread_notif: true,
        active_model: 0,
        approval_mode: 0,
        sheet_sort_mode: 0,
        sheet_sel_r: 1,
        sheet_sel_c: 0,
        sheet_bold_mask: 15,
        source_checks: 3,
        extra_sent: false,
    }
}

fn workspace_name(idx: i64) -> const u8[:] {
    match idx {
        1 => "Acme",
        2 => "Northwind",
        _ => "Fieldwork",
    }
}

fn workspace_initial(idx: i64) -> const u8[:] {
    match idx {
        1 => "A",
        2 => "N",
        _ => "F",
    }
}

fn section_label(ui: kui_ui::Ui&, idx: i64) -> const u8[:] {
    match idx {
        1 => kui::tr(ui, "Tasks", "任务"),
        2 => kui::tr(ui, "Runs", "运行"),
        3 => kui::tr(ui, "Folders", "文件夹"),
        4 => kui::tr(ui, "Integrations", "集成"),
        _ => kui::tr(ui, "Chats", "对话"),
    }
}

fn project_label(ui: kui_ui::Ui&, idx: i64) -> const u8[:] {
    match idx {
        1 => "Summer collection",
        2 => "Brand",
        3 => "Hiring",
        4 => "Research",
        _ => kui::tr(ui, "All projects", "全部项目"),
    }
}

fn approval_label(ui: kui_ui::Ui&, idx: i64) -> const u8[:] {
    match idx {
        1 => kui::tr(ui, "Approve safe edits", "批准安全编辑"),
        2 => kui::tr(ui, "Auto-run searches", "自动执行检索"),
        _ => kui::tr(ui, "Request approval", "请求审批"),
    }
}

fn model_name(idx: i64) -> const u8[:] {
    match idx {
        1 => "Claude Sonnet 4.5",
        2 => "GPT-5",
        3 => "Gemini 2.5 Pro",
        _ => "Auto",
    }
}

fn thread_entry(idx: i64) -> RailThreadEntry {
    match idx {
        0 => RailThreadEntry { id: "tone-of-voice", title: "Tone of voice, in five rules", project: 0, pinned: true },
        1 => RailThreadEntry { id: "best-fabric", title: "Best fabric for a summer overshirt", project: 1, pinned: false },
        2 => RailThreadEntry { id: "colour-names", title: "Colour names for the linen line", project: 1, pinned: false },
        3 => RailThreadEntry { id: "size-chart", title: "Size chart for relaxed fits", project: 1, pinned: false },
        4 => RailThreadEntry { id: "brand-typography", title: "Tone & typography guide", project: 2, pinned: false },
        5 => RailThreadEntry { id: "textile-sourcer", title: "Senior textile sourcer", project: 3, pinned: false },
        6 => RailThreadEntry { id: "mill-lead-times", title: "Portuguese mill lead times", project: 4, pinned: false },
        7 => RailThreadEntry { id: "packing-lisbon", title: "Packing list for Lisbon", project: 0, pinned: false },
        _ => RailThreadEntry { id: "reply-agency", title: "Reply to the agency", project: 0, pinned: false },
    }
}

fn render_purple_pixel_avatar(ui: kui_ui::Ui&, p: kui::ProPalette) -> kui_ui::El {
    let cells: bool[9] = [true, false, true, false, true, false, true, false, true];
    var col = kui_ui::div(ui).size(14.0).flex_none().flex_col().justify_center().gap(1.5);
    for r in 0..3 {
        var row = kui_ui::div(ui).flex_row().items_center().justify_center().gap(1.5);
        for c in 0..3 {
            let on = cells[r * 3 + c];
            row = row.child(kui_ui::div(ui).size(2.8).rounded(0.8).bg(if on { p.purple } else { kgpui::transparent_black() }));
        }
        col = col.child(row);
    }
    col
}

fn render_rail_icon(ui: kui_ui::Ui&, sec: i64, col: kgpui::Hsla) -> kui_ui::El {
    match sec {
        0 => kui_ui::svg_el(ui, SVG_RAIL_CHATS, 17.0, 24.0, col),
        1 => kui::pro_icon(ui, kui::ProIcon.Tasks, 17.0, col),
        2 => kui_ui::svg_el(ui, SVG_RAIL_RUNS, 17.0, 24.0, col),
        3 => kui::pro_icon(ui, kui::ProIcon.Folder, 17.0, col),
        _ => kui_ui::svg_el(ui, SVG_RAIL_PLUG, 17.0, 24.0, col),
    }
}

fn render_icon_rail(st: State&, ui: kui_ui::Ui&, base: u64) -> kui_ui::El {
    let p = kui::pro_palette();
    let ws_btn_id = kui_ui::eid_child(base, "rail-ws-btn");
    let notif_id = kui_ui::eid_child(base, "rail-notif");
    let acct_id = kui_ui::eid_child(base, "rail-account");
    if ui.was_clicked(ws_btn_id) { st.popover_id = if st.popover_id == 1 { 0 } else { 1 }; }
    if ui.was_clicked(notif_id) {
        st.popover_id = if st.popover_id == 3 { 0 } else { 3 };
        st.unread_notif = false;
    }
    if ui.was_clicked(acct_id) { st.popover_id = if st.popover_id == 4 { 0 } else { 4 }; }

    var top = kui_ui::div(ui).flex_col().items_center().gap(4.0)
        .child(
            kui_ui::div(ui).id_u64(ws_btn_id).role(kgpui::Role.Button).aria_label(workspace_name(st.workspace_idx)).tab_index(0)
                .size(30.0).rounded(9.0).bg(p.panel).border_1().border_color(p.line_strong).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, workspace_initial(st.workspace_idx)).text_size(12.0).font_semibold().text_color(p.ink))
        )
        .child(kui_ui::div(ui).w(18.0).h(1.0).mt(4.0).mb(4.0).bg(p.line));

    for ri in 0..5 {
        let sid = kui_ui::eid_index(kui_ui::eid_child(base, "rail-sec"), ri);
        if ui.was_clicked(sid) {
            if st.rail_section == ri {
                st.chat_col_open = !st.chat_col_open;
            } else {
                st.rail_section = ri;
                st.chat_col_open = true;
            }
        }
        let act = st.rail_section == ri;
        top = top.child(
            kui_ui::div(ui).id_u64(sid).role(kgpui::Role.Button).aria_label(section_label(ui, ri)).tab_index(0)
                .size(34.0).rounded(9.0).bg(if act { p.select } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(render_rail_icon(ui, ri, if act { p.ink } else { p.muted }))
        );
    }

    var bell = kui_ui::div(ui).id_u64(notif_id).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Notifications", "通知")).tab_index(0)
        .relative().size(34.0).rounded(9.0).bg(if st.popover_id == 3 { p.select } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer()
        .flex_row().items_center().justify_center()
        .child(kui::pro_icon(ui, kui::ProIcon.Bell, 17.0, if st.popover_id == 3 { p.ink } else { p.muted }));
    if st.unread_notif {
        bell = bell.child(kui_ui::div(ui).absolute().top(7.0).right(7.0).size(6.0).rounded_full().bg(p.blue).border_1().border_color(p.page));
    }

    let bottom = kui_ui::div(ui).flex_col().items_center().gap(4.0)
        .child(bell)
        .child(
            kui_ui::div(ui).size(34.0).rounded(9.0).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.Settings, 17.0, p.muted))
        )
        .child(
            kui_ui::div(ui).id_u64(acct_id).role(kgpui::Role.Button).aria_label("Alex Morgan").tab_index(0)
                .size(34.0).rounded_full().hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(kui::pro_person_avatar(ui, "Alex Morgan", 24.0))
        );

    kui_ui::div(ui).w(48.0).h_full().py_pad(10.0).flex_none().flex_col().items_center().justify_between()
        .child(top)
        .child(bottom)
}

fn render_thread_row(st: State&, ui: kui_ui::Ui&, base: u64, idx: i64, indented: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let e = thread_entry(idx);
    let tid = kui_ui::eid_index(kui_ui::eid_child(base, "rthread"), idx);
    if ui.was_clicked(tid) {
        st.active_thread = idx;
        st.popover_id = 0;
    }
    let act = st.active_thread == idx;
    kui_ui::div(ui).id_u64(tid).role(kgpui::Role.Button).tab_index(0)
        .h(28.0).pl(if indented { 22.0 } else { 8.0 }).pr(8.0).rounded(7.0).cursor_pointer()
        .bg(if act { p.select } else { kgpui::transparent_black() }).hover_bg(p.hover)
        .flex_row().items_center()
        .child(kui_ui::text_el(ui, e.title).text_size(12.0).font_medium().text_color(if act { p.ink } else { p.text }).truncate())
}

fn render_chat_column(st: State&, ui: kui_ui::Ui&, base: u64, col_w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let psw_id = kui_ui::eid_child(base, "proj-switcher");
    let new_id = kui_ui::eid_child(base, "side-new-chat");
    if ui.was_clicked(psw_id) { st.popover_id = if st.popover_id == 2 { 0 } else { 2 }; }
    if ui.was_clicked(new_id) { st.active_thread = 1; st.extra_sent = false; }

    let head = kui_ui::div(ui).h(30.0).px_pad(2.0).flex_none().flex_row().items_center().justify_between().gap(4.0)
        .child(
            kui_ui::div(ui).id_u64(psw_id).role(kgpui::Role.Button).tab_index(0)
                .h(26.0).px_pad(6.0).rounded(7.0).bg(if st.popover_id == 2 { p.hover } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().gap(4.0).flex_1().min_w_0()
                .child(kui_ui::text_el(ui, project_label(ui, st.project_filter)).text_size(12.5).font_medium().text_color(p.ink).truncate())
                .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 11.5, p.muted))
        )
        .child(kui::pro_icon(ui, kui::ProIcon.Search, 14.0, p.muted));

    let new_btn = kui_ui::div(ui).id_u64(new_id).role(kgpui::Role.Button).tab_index(0)
        .h(28.0).px_pad(8.0).rounded(7.0).hover_bg(p.hover).cursor_pointer()
        .flex_row().items_center().gap(7.0)
        .child(kui::pro_icon(ui, kui::ProIcon.NewChat, 14.0, p.muted))
        .child(kui_ui::text_el(ui, kui::tr(ui, "New chat", "新建对话")).text_size(12.5).text_color(p.ink));

    var groups = kui_ui::div(ui).w_full().flex_col().gap(10.0);
    if st.project_filter == 0 {
        // Pinned
        groups = groups.child(
            kui_ui::div(ui).w_full().flex_col().gap(2.0)
                .child(kui_ui::div(ui).px_pad(8.0).pb(2.0).child(kui_ui::text_el(ui, kui::tr(ui, "Pinned", "已置顶")).text_size(11.0).font_medium().text_color(p.faint)))
                .child(render_thread_row(st, ui, base, 0, false))
        );
        // Projects
        var proj_sec = kui_ui::div(ui).w_full().flex_col().gap(2.0)
            .child(kui_ui::div(ui).px_pad(8.0).pb(2.0).child(kui_ui::text_el(ui, kui::tr(ui, "Projects", "项目")).text_size(11.0).font_medium().text_color(p.faint)));
        for pi in 0..4 {
            let fid = kui_ui::eid_index(kui_ui::eid_child(base, "proj-folder"), pi);
            if ui.was_clicked(fid) { st.expanded_projects = st.expanded_projects ^ (1 << pi); }
            let open = ((st.expanded_projects >> pi) & 1) == 1;
            let ic = if pi == 0 { kui::ProIcon.ProjectFolder } else { kui::ProIcon.Folder };
            proj_sec = proj_sec.child(
                kui_ui::div(ui).id_u64(fid).role(kgpui::Role.Button).expanded(open).tab_index(0)
                    .h(28.0).px_pad(8.0).rounded(7.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(7.0)
                    .child(kui::pro_icon(ui, ic, 14.0, if open { p.ink } else { p.muted }))
                    .child(kui_ui::text_el(ui, project_label(ui, pi + 1)).text_size(12.0).text_color(if open { p.ink } else { p.text }).truncate())
            );
            if open {
                for ti in 0..9 {
                    if thread_entry(ti).project == pi + 1 {
                        proj_sec = proj_sec.child(render_thread_row(st, ui, base, ti, true));
                    }
                }
            }
        }
        groups = groups.child(proj_sec);
        // Loose Chats
        groups = groups.child(
            kui_ui::div(ui).w_full().flex_col().gap(2.0)
                .child(kui_ui::div(ui).px_pad(8.0).pb(2.0).child(kui_ui::text_el(ui, kui::tr(ui, "Chats", "对话")).text_size(11.0).font_medium().text_color(p.faint)))
                .child(render_thread_row(st, ui, base, 7, false))
                .child(render_thread_row(st, ui, base, 8, false))
        );
    } else {
        var scoped = kui_ui::div(ui).w_full().flex_col().gap(2.0)
            .child(kui_ui::div(ui).px_pad(8.0).pb(2.0).child(kui_ui::text_el(ui, project_label(ui, st.project_filter)).text_size(11.0).font_medium().text_color(p.faint)));
        for ti in 0..9 {
            if thread_entry(ti).project == st.project_filter {
                scoped = scoped.child(render_thread_row(st, ui, base, ti, false));
            }
        }
        groups = groups.child(scoped);
    }

    kui_ui::div(ui).w(col_w).h_full().py_pad(10.0).px_pad(7.0).flex_none()
        .bg(p.side_tint).border_r_1().border_color(p.line).flex_col().gap(8.0).overflow_hidden()
        .child(head)
        .child(new_btn)
        .child(kui_ui::div(ui).flex_1().min_h_0().overflow_y_scroll().child(groups))
}

fn sheet_cell(sort_mode: i64, r: i64, c: i64) -> const u8[:] {
    // Row 0 = header, rows 1..4 = data (sorted by Fabric name if sort_mode 1/2), row 5 = blank
    if r == 0 {
        return match c { 0 => "Fabric", 1 => "Weight (gsm)", 2 => "Breathes", _ => "Creases" };
    }
    if r >= 5 { return ""; }
    let order_def: i64[4] = [0, 1, 2, 3];
    let order_asc: i64[4] = [2, 3, 0, 1]; // Cotton poplin, Cotton seersucker, Linen, Linen-cotton 55/45
    let order_dsc: i64[4] = [1, 0, 3, 2];
    let idx = if sort_mode == 1 { order_asc[r - 1] } else if sort_mode == 2 { order_dsc[r - 1] } else { order_def[r - 1] };
    match idx {
        0 => match c { 0 => "Linen", 1 => "150–190", 2 => "Best", _ => "A lot" },
        1 => match c { 0 => "Linen-cotton 55/45", 1 => "160–180", 2 => "Very well", _ => "Some" },
        2 => match c { 0 => "Cotton poplin", 1 => "110–130", 2 => "Well", _ => "Little" },
        _ => match c { 0 => "Cotton seersucker", 1 => "140–160", 2 => "Very well", _ => "Hardly" },
    }
}

fn render_artifacts_panel(st: State&, ui: kui_ui::Ui&, base: u64, panel_w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let close_id = kui_ui::eid_child(base, "close-artifacts-btn");
    if ui.was_clicked(close_id) { st.panel_open = false; }

    let tab0_id = kui_ui::eid_child(base, "art-tab-0");
    let tab1_id = kui_ui::eid_child(base, "art-tab-1");
    if ui.was_clicked(tab0_id) { st.active_art_tab = 0; }
    if ui.was_clicked(tab1_id) { st.active_art_tab = 1; }

    let panel_head = kui_ui::div(ui).h(36.0).px_pad(8.0).flex_none().border_b_1().border_color(p.line_soft)
        .flex_row().items_center().justify_between().gap(4.0)
        .child(
            kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(3.0).overflow_hidden()
                .child(
                    kui_ui::div(ui).id_u64(tab0_id).role(kgpui::Role.Tab).selected(st.active_art_tab == 0).tab_index(0)
                        .h(25.0).px_pad(7.0).rounded(6.0).bg(if st.active_art_tab == 0 { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer()
                        .flex_row().items_center().gap(5.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.ClipboardDoc, 12.0, if st.active_art_tab == 0 { p.ink } else { p.muted }))
                        .child(kui_ui::text_el(ui, "fabric-comparison.csv").text_size(11.5).font_medium().text_color(if st.active_art_tab == 0 { p.ink } else { p.muted }).truncate())
                )
                .child(
                    kui_ui::div(ui).id_u64(tab1_id).role(kgpui::Role.Tab).selected(st.active_art_tab == 1).tab_index(0)
                        .h(25.0).px_pad(7.0).rounded(6.0).bg(if st.active_art_tab == 1 { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer()
                        .flex_row().items_center().gap(5.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.PageDoc, 12.0, if st.active_art_tab == 1 { p.ink } else { p.muted }))
                        .child(kui_ui::text_el(ui, "sources.md").text_size(11.5).font_medium().text_color(if st.active_art_tab == 1 { p.ink } else { p.muted }).whitespace_nowrap())
                )
        )
        .child(
            kui_ui::div(ui).id_u64(close_id).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Close artifacts", "收起产物面板")).tab_index(0)
                .size(24.0).flex_none().rounded(6.0).hover_bg(p.hover).cursor_pointer().flex_row().items_center().justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.SidebarRight, 13.5, p.muted))
        );

    var body = kui_ui::div(ui).w_full().flex_col();
    if st.active_art_tab == 0 {
        let sort_asc_id = kui_ui::eid_child(base, "sh-sort-asc");
        let sort_dsc_id = kui_ui::eid_child(base, "sh-sort-desc");
        let bold_id = kui_ui::eid_child(base, "sh-bold");
        let undo_id = kui_ui::eid_child(base, "sh-undo");
        if ui.was_clicked(sort_asc_id) { st.sheet_sort_mode = 1; }
        if ui.was_clicked(sort_dsc_id) { st.sheet_sort_mode = 2; }
        if ui.was_clicked(undo_id) { st.sheet_sort_mode = 0; }
        let cell_bit = (st.sheet_sel_r & 3) * 4 + (st.sheet_sel_c & 3);
        if ui.was_clicked(bold_id) { st.sheet_bold_mask = st.sheet_bold_mask ^ (1 << cell_bit); }

        let cbase = kui_ui::eid_child(base, "sh-cell");
        for ri in 0..6 {
            for ci in 0..4 {
                if ui.was_clicked(kui_ui::eid_index(cbase, ri * 4 + ci)) {
                    st.sheet_sel_r = ri;
                    st.sheet_sel_c = ci;
                }
            }
        }
        let col_letters: const u8[:][4] = ["A", "B", "C", "D"];
        let cell_ref = str(col_letters[st.sheet_sel_c & 3], st.sheet_sel_r + 1);
        let cell_val = sheet_cell(st.sheet_sort_mode, st.sheet_sel_r, st.sheet_sel_c);
        let is_bold = ((st.sheet_bold_mask >> cell_bit) & 1) == 1;

        let toolbar = kui_ui::div(ui).px_pad(10.0).pb(8.0).border_b_1().border_color(p.line)
            .flex_row().flex_wrap().items_center().gap(3.0)
            .child(kui_ui::div(ui).id_u64(undo_id).role(kgpui::Role.Button).tab_index(0).size(24.0).rounded(6.0).hover_bg(p.hover).cursor_pointer().flex_row().items_center().justify_center().child(kui::pro_icon(ui, kui::ProIcon.Undo, 12.5, p.muted)))
            .child(kui_ui::div(ui).size(24.0).rounded(6.0).opacity(0.45).flex_row().items_center().justify_center().child(kui_ui::svg_el(ui, SVG_REDO, 12.5, 24.0, p.muted)))
            .child(kui_ui::div(ui).w(1.0).h(14.0).ml(2.0).mr(2.0).bg(p.line))
            .child(
                kui_ui::div(ui).id_u64(bold_id).role(kgpui::Role.Button).tab_index(0).size(24.0).rounded(6.0)
                    .bg(if is_bold { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, "B").text_size(12.0).font_bold().text_color(if is_bold { p.ink } else { p.muted }))
            )
            .child(kui_ui::div(ui).h(24.0).px_pad(4.0).flex_row().items_center().gap(2.0).child(kui_ui::text_el(ui, "Aa").text_size(11.5).text_color(p.muted)).child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 10.0, p.faint)))
            .child(kui_ui::div(ui).w(1.0).h(14.0).ml(2.0).mr(2.0).bg(p.line))
            .child(kui_ui::div(ui).id_u64(sort_asc_id).role(kgpui::Role.Button).tab_index(0).h(24.0).px_pad(5.0).rounded(6.0).bg(if st.sheet_sort_mode == 1 { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer().flex_row().items_center().child(kui_ui::text_el(ui, "A↓").text_size(11.0).font_medium().text_color(p.muted)))
            .child(kui_ui::div(ui).id_u64(sort_dsc_id).role(kgpui::Role.Button).tab_index(0).h(24.0).px_pad(5.0).rounded(6.0).bg(if st.sheet_sort_mode == 2 { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer().flex_row().items_center().child(kui_ui::text_el(ui, "Z↓").text_size(11.0).font_medium().text_color(p.muted)))
            .child(kui_ui::div(ui).w(1.0).h(14.0).ml(2.0).mr(2.0).bg(p.line))
            .child(kui_ui::div(ui).size(24.0).rounded(6.0).flex_row().items_center().justify_center().child(kui_ui::svg_el(ui, SVG_INSERT_ROW, 12.5, 24.0, p.muted)))
            .child(kui_ui::div(ui).size(24.0).rounded(6.0).flex_row().items_center().justify_center().child(kui_ui::svg_el(ui, SVG_INSERT_COL, 12.5, 24.0, p.muted)));

        let formula_bar = kui_ui::div(ui).ml(12.0).mr(12.0).mt(9.0).mb(9.0).h(26.0).rounded(6.0).border_1().border_color(p.line_strong)
            .flex_row().items_center()
            .child(kui_ui::div(ui).w(40.0).h_full().border_r_1().border_color(p.line_strong).flex_row().items_center().justify_center().child(kui_ui::text_el(ui, cell_ref).text_size(11.5).font_mono().text_color(p.ink)))
            .child(kui_ui::div(ui).w(22.0).flex_row().items_center().justify_center().child(kui_ui::text_el(ui, "fx").text_size(11.5).text_color(p.faint)))
            .child(kui_ui::div(ui).flex_1().min_w_0().px_pad(6.0).child(kui_ui::text_el(ui, cell_val).text_size(11.5).text_color(p.ink).truncate()));

        let rim_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.025) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.02) };
        let act_rim = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.055) };
        let col_ws: f32[4] = [96.0, 74.0, 62.0, 56.0];
        var col_hdr = kui_ui::div(ui).h(22.0).bg(rim_bg).border_t_1().border_b_1().border_color(p.line).flex_row().items_center()
            .child(kui_ui::div(ui).w(22.0).h_full().flex_none().border_r_1().border_color(p.line));
        for ci in 0..4 {
            let act_c = ci == st.sheet_sel_c;
            col_hdr = col_hdr.child(
                kui_ui::div(ui).w(col_ws[ci]).h_full().flex_none().bg(if act_c { act_rim } else { kgpui::transparent_black() })
                    .border_r_1().border_color(p.line).flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, col_letters[ci]).text_size(10.5).font_medium().text_color(if act_c { p.ink } else { p.faint }))
            );
        }
        var grid = kui_ui::div(ui).flex_col().child(col_hdr);
        for ri in 0..6 {
            let act_r = ri == st.sheet_sel_r;
            var r_el = kui_ui::div(ui).h(25.0).border_b_1().border_color(p.line_soft).flex_row().items_center()
                .child(
                    kui_ui::div(ui).w(22.0).h_full().flex_none().bg(if act_r { act_rim } else { rim_bg })
                        .border_r_1().border_color(p.line).flex_row().items_center().justify_center()
                        .child(kui_ui::text_el(ui, str(ri + 1)).text_size(10.5).text_color(if act_r { p.ink } else { p.faint }))
                );
            for ci in 0..4 {
                let sel = ri == st.sheet_sel_r && ci == st.sheet_sel_c;
                let cb = (ri < 4) && (((st.sheet_bold_mask >> (ri * 4 + ci)) & 1) == 1);
                var cel = kui_ui::div(ui).id_u64(kui_ui::eid_index(cbase, ri * 4 + ci)).role(kgpui::Role.Button).tab_index(0)
                    .w(col_ws[ci]).h_full().flex_none().px_pad(6.0).border_r_1().border_color(p.line_soft)
                    .bg(if sel { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center();
                if sel { cel = cel.border_1().border_color(p.blue); }
                var txt = kui_ui::text_el(ui, sheet_cell(st.sheet_sort_mode, ri, ci)).text_size(11.0).text_color(p.ink).truncate();
                if cb { txt = txt.font_semibold(); }
                r_el = r_el.child(cel.child(txt));
            }
            grid = grid.child(r_el);
        }

        body = body
            .child(
                kui_ui::div(ui).px_pad(12.0).pt(12.0).pb(9.0).flex_row().items_center().gap(9.0)
                    .child(kui_ui::div(ui).size(26.0).flex_none().rounded(7.0).bg(p.chip).flex_row().items_center().justify_center().child(kui_ui::svg_el(ui, SVG_FILE_SHEET, 12.0, 12.0, p.green)))
                    .child(
                        kui_ui::div(ui).flex_col().gap(1.0)
                            .child(kui_ui::text_el(ui, "fabric-comparison.csv").text_size(12.5).font_medium().text_color(p.ink))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Just now", "刚刚")).text_size(11.0).text_color(p.muted))
                    )
            )
            .child(toolbar)
            .child(formula_bar)
            .child(kui_ui::div(ui).w_full().overflow_x_scroll().child(grid))
            .child(
                kui_ui::div(ui).h(26.0).px_pad(12.0).flex_row().items_center().justify_end()
                    .child(kui_ui::text_el(ui, str("4 ", kui::tr(ui, "fabrics compared", "种面料对比"))).text_size(11.0).text_color(p.muted))
            );
    } else {
        // sources.md
        let srcs: const u8[:][3] = ["Masters of Linen", "Albini 1876 Mill Spec", "Portuguese Atelier Guide"];
        let notes: const u8[:][3] = [
            "Flax hollow fibres wick 20% moisture before feeling damp; 150–190 gsm is standard shirting-to-overshirt territory.",
            "55% linen / 45% long-staple cotton cuts crease recovery angles in half while retaining 84% of pure linen airflow.",
            "Unlined open-front overshirts hang cleanly at 180–200 gsm without clinging to 160 gsm combed cotton T-shirts.",
        ];
        let chks: const u8[:][3] = [
            "Prefer 55/45 linen-cotton at 160–180 gsm for all-day drape",
            "Step up to 180–200 gsm when worn open over a jersey tee",
            "Specify enzyme wash to soften first-wear handfeel",
        ];
        var sec = kui_ui::div(ui).w_full().p(12.0).flex_col().gap(12.0)
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(9.0)
                    .child(kui_ui::div(ui).size(26.0).flex_none().rounded(7.0).bg(p.chip).flex_row().items_center().justify_center().child(kui_ui::svg_el(ui, SVG_FILE_DOC, 12.0, 12.0, p.blue)))
                    .child(
                        kui_ui::div(ui).flex_col().gap(1.0)
                            .child(kui_ui::text_el(ui, "sources.md").text_size(12.5).font_medium().text_color(p.ink))
                            .child(kui_ui::text_el(ui, "Just now · 4 web sources").text_size(11.0).text_color(p.muted))
                    )
            )
            .child(kui_ui::div(ui).pt(8.0).border_t_1().border_color(p.line_soft).child(kui_ui::text_el(ui, "Summer Overshirt Fabric Notes").text_size(14.0).font_medium().text_color(p.ink)));
        for i in 0..3 {
            sec = sec.child(
                kui_ui::div(ui).pl(9.0).border_l_1().border_color(p.line_strong).flex_col().gap(2.0)
                    .child(kui_ui::text_el(ui, srcs[i]).text_size(11.5).font_medium().text_color(p.ink))
                    .child(kui_ui::text_el(ui, notes[i]).text_size(11.5).line_height(17.5).text_color(p.text))
            );
        }
        for ci in 0..3 {
            let cid = kui_ui::eid_index(kui_ui::eid_child(base, "src-chk"), ci);
            if ui.was_clicked(cid) { st.source_checks = st.source_checks ^ (1 << ci); }
            let done = ((st.source_checks >> ci) & 1) == 1;
            var bx = kui_ui::div(ui).size(14.0).flex_none().rounded(4.0).border_1()
                .border_color(if done { p.ink } else { p.line_strong }).bg(if done { p.ink } else { p.card })
                .flex_row().items_center().justify_center();
            if done { bx = bx.child(kui::pro_icon(ui, kui::ProIcon.Check, 10.0, p.card)); }
            sec = sec.child(
                kui_ui::div(ui).id_u64(cid).role(kgpui::Role.CheckBox).checked(done).tab_index(0)
                    .py_pad(2.0).rounded(5.0).hover_bg(p.hover).cursor_pointer().flex_row().items_center().gap(7.0)
                    .child(bx)
                    .child(kui_ui::text_el(ui, chks[ci]).text_size(11.5).text_color(if done { p.muted } else { p.ink }))
            );
        }
        body = body.child(sec);
    }

    kui_ui::div(ui).w(panel_w).h_full().flex_none().rounded(12.0).bg(p.panel).border_1().border_color(p.line)
        .overflow_hidden().flex_col()
        .child(panel_head)
        .child(kui_ui::div(ui).flex_1().min_h_0().overflow_y_scroll().child(body))
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(st.id_str);
    let draft_id = kui_ui::eid_child(base, "rcmp-draft");
    let extra_id = kui_ui::eid_child(base, "rcmp-extra");

    let wide = ui.viewport_w >= 960.0;
    let show_panel = st.panel_open && (wide || !st.chat_col_open);
    let show_chat_col = st.chat_col_open && (wide || !show_panel);
    let chat_col_w: f32 = if wide { 210.0 } else { 184.0 };
    let panel_w: f32 = if wide { 312.0 } else { 270.0 };

    let tog_chat_id = kui_ui::eid_child(base, "toggle-chat-rail-btn");
    let open_art_id = kui_ui::eid_child(base, "open-artifacts-btn");
    if ui.was_clicked(tog_chat_id) { st.chat_col_open = !st.chat_col_open; }
    if ui.was_clicked(open_art_id) {
        st.panel_open = true;
        if !wide { st.chat_col_open = false; }
    }

    // Message interactions
    let t1_id = kui_ui::eid_child(base, "tools-head-1");
    let t2_id = kui_ui::eid_child(base, "tools-head-2");
    let chip0_id = kui_ui::eid_child(base, "msg-chip-0");
    let chip1_id = kui_ui::eid_child(base, "msg-chip-1");
    let up1_id = kui_ui::eid_child(base, "r-up-1");
    let dn1_id = kui_ui::eid_child(base, "r-down-1");
    if ui.was_clicked(t1_id) { st.tools1_open = !st.tools1_open; }
    if ui.was_clicked(t2_id) { st.tools2_open = !st.tools2_open; }
    if ui.was_clicked(chip0_id) { st.active_art_tab = 0; st.panel_open = true; if !wide { st.chat_col_open = false; } }
    if ui.was_clicked(chip1_id) { st.active_art_tab = 1; st.panel_open = true; if !wide { st.chat_col_open = false; } }
    if ui.was_clicked(up1_id) { st.fb1 = if st.fb1 == 1 { 0 } else { 1 }; }
    if ui.was_clicked(dn1_id) { st.fb1 = if st.fb1 == 2 { 0 } else { 2 }; }

    // Main thread content
    var thread = kui_ui::div(ui).w_full().max_w(640.0).flex_col().gap(20.0);
    if st.active_thread == 1 {
        // Turn 1: User + Assistant with 3 tools & 2 artifacts
        var t1_box = kui_ui::div(ui).w_full().flex_col().items_start().gap(4.0)
            .child(
                kui_ui::div(ui).id_u64(t1_id).role(kgpui::Role.Button).expanded(st.tools1_open).tab_index(0)
                    .h(24.0).px_pad(6.0).ml(-6.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(6.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 12.5, p.green))
                    .child(kui_ui::text_el(ui, "Ran 3 tools · 3.1s").text_size(12.0).text_color(p.muted))
                    .child(kui::pro_icon(ui, if st.tools1_open { kui::ProIcon.ChevronDown } else { kui::ProIcon.ChevronRight }, 11.0, p.faint))
            );
        if st.tools1_open {
            t1_box = t1_box.child(
                kui_ui::div(ui).ml(6.0).pl(10.0).border_l_1().border_color(p.line).flex_col().gap(3.0).w_full()
                    .child(kui_ui::div(ui).flex_row().items_center().gap(6.0).child(kui::pro_icon(ui, kui::ProIcon.Globe, 12.0, p.faint)).child(kui_ui::div(ui).flex_1().min_w_0().child(kui_ui::text_el(ui, "Searched web: linen vs cotton blend gsm summer overshirt").text_size(11.5).text_color(p.text).truncate())).child(kui_ui::text_el(ui, "1.1s").text_size(11.0).text_color(p.faint)))
                    .child(kui_ui::div(ui).flex_row().items_center().gap(6.0).child(kui::pro_icon(ui, kui::ProIcon.PageDoc, 12.0, p.faint)).child(kui_ui::div(ui).flex_1().min_w_0().child(kui_ui::text_el(ui, "Read 4 textile mill specification sheets").text_size(11.5).text_color(p.text).truncate())).child(kui_ui::text_el(ui, "1.2s").text_size(11.0).text_color(p.faint)))
                    .child(kui_ui::div(ui).flex_row().items_center().gap(6.0).child(kui::pro_icon(ui, kui::ProIcon.ClipboardDoc, 12.0, p.faint)).child(kui_ui::div(ui).flex_1().min_w_0().child(kui_ui::text_el(ui, "Wrote fabric-comparison.csv and sources.md").text_size(11.5).text_color(p.text).truncate())).child(kui_ui::text_el(ui, "0.8s").text_size(11.0).text_color(p.faint)))
            );
        }

        var t2_box = kui_ui::div(ui).w_full().flex_col().items_start().gap(4.0)
            .child(
                kui_ui::div(ui).id_u64(t2_id).role(kgpui::Role.Button).expanded(st.tools2_open).tab_index(0)
                    .h(24.0).px_pad(6.0).ml(-6.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(6.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 12.5, p.green))
                    .child(kui_ui::text_el(ui, "Ran 1 tool · 1.2s").text_size(12.0).text_color(p.muted))
                    .child(kui::pro_icon(ui, if st.tools2_open { kui::ProIcon.ChevronDown } else { kui::ProIcon.ChevronRight }, 11.0, p.faint))
            );
        if st.tools2_open {
            t2_box = t2_box.child(
                kui_ui::div(ui).ml(6.0).pl(10.0).border_l_1().border_color(p.line).flex_row().items_center().gap(6.0).w_full()
                    .child(kui::pro_icon(ui, kui::ProIcon.Globe, 12.0, p.faint))
                    .child(kui_ui::div(ui).flex_1().min_w_0().child(kui_ui::text_el(ui, "Searched web: overshirt gsm open drape over t-shirt").text_size(11.5).text_color(p.text).truncate()))
                    .child(kui_ui::text_el(ui, "1.2s").text_size(11.0).text_color(p.faint))
            );
        }

        thread = thread
            .child(
                kui_ui::div(ui).w_full().flex_row().justify_end()
                    .child(kui_ui::div(ui).max_w(440.0).px_pad(14.0).py_pad(8.0).rounded(16.0).bg(p.chip)
                        .child(kui_ui::text_el(ui, "What's the best fabric for a summer overshirt – linen, cotton or a blend?").text_size(13.0).line_height(20.0).text_color(p.ink)))
            )
            .child(
                kui_ui::div(ui).w_full().flex_col().items_start().gap(10.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(7.0)
                            .child(render_purple_pixel_avatar(ui, p))
                            .child(kui_ui::text_el(ui, "Assistant").text_size(12.5).font_medium().text_color(p.ink))
                            .child(kui_ui::text_el(ui, "9:04 AM").text_size(11.5).text_color(p.faint))
                    )
                    .child(t1_box)
                    .child(kui_ui::text_el(ui, "Linen breathes best – it pulls moisture off the skin and dries fast, which is why it feels cool on a hot day. The trade-off is creasing: a pure linen overshirt looks lived-in after an hour.").text_size(13.0).line_height(20.5).text_color(p.ink))
                    .child(kui_ui::text_el(ui, "For an overshirt I'd take a linen-cotton blend around 55/45 at 160–180 gsm: it keeps most of the coolness, creases far less and is soft from the first wear. Pure linen if the relaxed look is the point; seersucker if it has to look sharp all day.").text_size(13.0).line_height(20.5).text_color(p.ink))
                    .child(
                        kui_ui::div(ui).flex_row().flex_wrap().gap(6.0)
                            .child(
                                kui_ui::div(ui).id_u64(chip0_id).role(kgpui::Role.Button).tab_index(0)
                                    .h(25.0).pl(7.0).pr(9.0).rounded(6.0).bg(p.chip).hover_bg(p.chip_hover).cursor_pointer()
                                    .flex_row().items_center().gap(5.0)
                                    .child(kui_ui::svg_el(ui, SVG_FILE_SHEET, 12.0, 12.0, p.green))
                                    .child(kui_ui::text_el(ui, "fabric-comparison.csv").text_size(11.5).text_color(p.ink).whitespace_nowrap())
                            )
                            .child(
                                kui_ui::div(ui).id_u64(chip1_id).role(kgpui::Role.Button).tab_index(0)
                                    .h(25.0).pl(7.0).pr(9.0).rounded(6.0).bg(p.chip).hover_bg(p.chip_hover).cursor_pointer()
                                    .flex_row().items_center().gap(5.0)
                                    .child(kui_ui::svg_el(ui, SVG_FILE_DOC, 12.0, 12.0, p.blue))
                                    .child(kui_ui::text_el(ui, "sources.md").text_size(11.5).text_color(p.ink).whitespace_nowrap())
                            )
                    )
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(2.0)
                            .child(kui_ui::div(ui).id_u64(up1_id).role(kgpui::Role.Button).tab_index(0).size(24.0).rounded(6.0).bg(if st.fb1 == 1 { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer().flex_row().items_center().justify_center().child(kui_ui::svg_el(ui, SVG_THUMB_UP, 12.5, 24.0, if st.fb1 == 1 { p.green_ink } else { p.muted })))
                            .child(kui_ui::div(ui).id_u64(dn1_id).role(kgpui::Role.Button).tab_index(0).size(24.0).rounded(6.0).bg(if st.fb1 == 2 { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer().flex_row().items_center().justify_center().child(kui_ui::svg_el(ui, SVG_THUMB_DOWN, 12.5, 24.0, if st.fb1 == 2 { p.red_ink } else { p.muted })))
                    )
            )
            .child(
                kui_ui::div(ui).w_full().flex_row().justify_end()
                    .child(kui_ui::div(ui).max_w(440.0).px_pad(14.0).py_pad(8.0).rounded(16.0).bg(p.chip)
                        .child(kui_ui::text_el(ui, "Which weight for a shirt you can wear open over a T-shirt?").text_size(13.0).line_height(20.0).text_color(p.ink)))
            )
            .child(
                kui_ui::div(ui).w_full().flex_col().items_start().gap(10.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(7.0)
                            .child(render_purple_pixel_avatar(ui, p))
                            .child(kui_ui::text_el(ui, "Assistant").text_size(12.5).font_medium().text_color(p.ink))
                            .child(kui_ui::text_el(ui, "9:08 AM").text_size(11.5).text_color(p.faint))
                    )
                    .child(t2_box)
                    .child(kui_ui::text_el(ui, "Go a little heavier than a shirt: 180–200 gsm. It hangs straight when it's open, doesn't cling to the T-shirt underneath and still breathes – under 160 gsm it starts to look like a shirt you forgot to button.").text_size(13.0).line_height(20.5).text_color(p.ink))
            );
    } else {
        let cur_t = thread_entry(st.active_thread);
        thread = thread
            .child(
                kui_ui::div(ui).w_full().flex_row().justify_end()
                    .child(kui_ui::div(ui).px_pad(14.0).py_pad(8.0).rounded(16.0).bg(p.chip).child(kui_ui::text_el(ui, cur_t.title).text_size(13.0).text_color(p.ink)))
            )
            .child(
                kui_ui::div(ui).w_full().flex_col().items_start().gap(10.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(7.0)
                            .child(render_purple_pixel_avatar(ui, p))
                            .child(kui_ui::text_el(ui, "Assistant").text_size(12.5).font_medium().text_color(p.ink))
                            .child(kui_ui::text_el(ui, "9:14 AM").text_size(11.5).text_color(p.faint))
                    )
                    .child(kui_ui::text_el(ui, str("Pulled the latest project notes and web references for \"", cur_t.title, "\".")).text_size(13.0).line_height(20.5).text_color(p.ink))
            );
    }

    if st.extra_sent {
        let q = ui.read_text_state(extra_id, "Compare enzyme-washed linen against Japanese seersucker");
        thread = thread
            .child(kui_ui::div(ui).w_full().flex_row().justify_end().child(kui_ui::div(ui).max_w(420.0).px_pad(14.0).py_pad(8.0).rounded(16.0).bg(p.chip).child(kui_ui::text_el(ui, q).text_size(13.0).text_color(p.ink))))
            .child(kui_ui::text_el(ui, str("Checked current textile specs using ", model_name(st.active_model), ": holds shape cleanly at 175 gsm with enzyme-washed pre-shrink.")).text_size(13.0).line_height(20.5).text_color(p.ink));
    }

    // Composer
    let ph = kui::tr(ui, "Ask anything – it searches the web", "提问任意内容——自动联网检索");
    let draft_buf = ui.read_text_state(draft_id, "");
    var ed = kui::editor_new(str(st.id_str, "-ed"), kui::InputMode.InlineSingle, ph);
    ed.set_text(draft_buf);
    let ev = ed.handle_input(ui);
    if ev == kui::EditEvent.Changed {
        ui.write_text_state(draft_id, ed.text_value());
    } else if ev == kui::EditEvent.Submitted {
        let txt = ed.text_value();
        if txt.len > 0 {
            ui.write_text_state(extra_id, txt);
            ui.write_text_state(draft_id, "");
            st.extra_sent = true;
            ed.set_text("");
        }
    }
    let cur_draft = ed.text_value();
    let can_send = cur_draft.len > 0;

    let appr_btn_id = kui_ui::eid_child(base, "rcmp-approval");
    let mdl_btn_id = kui_ui::eid_child(base, "rcmp-model");
    let send_btn_id = kui_ui::eid_child(base, "rcmp-send");
    if ui.was_clicked(appr_btn_id) { st.approval_mode = (st.approval_mode + 1) % 3; }
    if ui.was_clicked(mdl_btn_id) { st.active_model = (st.active_model + 1) % 4; }
    if ui.was_clicked(send_btn_id) && can_send {
        ui.write_text_state(extra_id, cur_draft);
        ui.write_text_state(draft_id, "");
        st.extra_sent = true;
    }

    let focused = ui.is_focused(ed.id);
    var ed_box = kui_ui::div(ui).id_u64(ed.id).role(kgpui::Role.TextInput).aria_label(ph).tab_index(0)
        .w_full().min_h(32.0).px_pad(4.0).cursor_text().flex_row().items_center()
        .child(kui_ui::text_el(ui, if cur_draft.len > 0 { cur_draft } else { ph }).text_size(12.5).text_color(if cur_draft.len > 0 { p.ink } else { p.faint }));
    if focused { ed_box = ed_box.child(kui_ui::div(ui).w(1.5).h(14.0).ml(1.0).bg(p.primary)); }

    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { p.card };
    let composer = kui_ui::div(ui).w_full().max_w(640.0).rounded(14.0).bg(card_bg).border_1().border_color(p.line)
        .pt(10.0).px_pad(10.0).pb(8.0).flex_col().gap(9.0)
        .child(ed_box)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(6.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(4.0)
                        .child(kui_ui::div(ui).size(26.0).rounded(7.0).hover_bg(p.hover).cursor_pointer().flex_row().items_center().justify_center().child(kui::pro_icon(ui, kui::ProIcon.Plus, 14.0, p.muted)))
                        .child(
                            kui_ui::div(ui).id_u64(appr_btn_id).role(kgpui::Role.Button).tab_index(0)
                                .h(26.0).px_pad(7.0).rounded(7.0).hover_bg(p.hover).cursor_pointer()
                                .flex_row().items_center().gap(5.0)
                                .child(kui_ui::svg_el(ui, SVG_HAND_APPROVAL, 14.0, 68.155, p.muted))
                                .child(kui_ui::text_el(ui, approval_label(ui, st.approval_mode)).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                        )
                )
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(4.0).flex_none()
                        .child(
                            kui_ui::div(ui).id_u64(mdl_btn_id).role(kgpui::Role.Button).tab_index(0)
                                .h(26.0).px_pad(7.0).rounded(7.0).hover_bg(p.hover).cursor_pointer()
                                .flex_row().items_center().gap(4.0)
                                .child(kui_ui::text_el(ui, model_name(st.active_model)).text_size(12.0).text_color(p.ink).whitespace_nowrap())
                                .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 12.0, p.muted))
                        )
                        .child(
                            kui_ui::div(ui).id_u64(send_btn_id).role(kgpui::Role.Button).tab_index(0)
                                .size(26.0).rounded(7.0).bg(if can_send { p.primary } else { p.chip }).when(can_send) { it.cursor_pointer() }
                                .flex_row().items_center().justify_center()
                                .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 14.5, if can_send { p.on_primary } else { p.faint }))
                        )
                )
        );

    var top_chrome = kui_ui::div(ui).h(36.0).px_pad(10.0).flex_none().flex_row().items_center().justify_between()
        .child(
            kui_ui::div(ui).id_u64(tog_chat_id).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Toggle chat rail", "切换会话栏")).tab_index(0)
                .size(26.0).rounded(7.0).bg(if show_chat_col { p.select } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.SidebarLeft, 14.0, if show_chat_col { p.ink } else { p.muted }))
        );
    if !show_panel {
        top_chrome = top_chrome.child(
            kui_ui::div(ui).id_u64(open_art_id).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Open artifacts", "打开产物面板")).tab_index(0)
                .size(26.0).rounded(7.0).hover_bg(p.hover).cursor_pointer().flex_row().items_center().justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.SidebarRight, 14.0, p.muted))
        );
    }

    let main_col = kui_ui::div(ui).flex_1().min_w_0().h_full().bg(p.panel).flex_col().overflow_hidden()
        .child(top_chrome)
        .child(
            kui_ui::div(ui).flex_1().min_h_0().overflow_y_scroll().px_pad(if wide { 20.0 } else { 14.0 }).py_pad(10.0)
                .flex_col().items_center()
                .child(thread)
        )
        .child(kui_ui::div(ui).w_full().flex_none().px_pad(if wide { 18.0 } else { 10.0 }).pb(12.0).pt(6.0).flex_row().justify_center().child(composer));

    var middle_card = kui_ui::div(ui).flex_1().min_w_0().h_full().rounded(12.0).bg(p.panel).border_1().border_color(p.line).overflow_hidden().flex_row();
    if show_chat_col {
        middle_card = middle_card.child(render_chat_column(st, ui, base, chat_col_w));
    }
    middle_card = middle_card.child(main_col);

    var stage_right = kui_ui::div(ui).flex_1().min_w_0().h_full().py_pad(8.0).pr(8.0).flex_row().gap(8.0)
        .child(middle_card);
    if show_panel {
        stage_right = stage_right.child(render_artifacts_panel(st, ui, base, panel_w));
    }

    var root = kui_ui::div(ui).relative().size_full().bg(p.page).overflow_hidden().flex_row()
        .child(render_icon_rail(st, ui, base))
        .child(stage_right);

    // Popovers from rail & project switcher
    if st.popover_id == 1 {
        var pop = kui_ui::div(ui).absolute().top(44.0).left(12.0).w(196.0).p(5.0).rounded(11.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md().flex_col().gap(2.0)
            .child(kui_ui::div(ui).px_pad(8.0).py_pad(4.0).child(kui_ui::text_el(ui, kui::tr(ui, "Workspaces", "工作区")).text_size(11.5).text_color(p.faint)));
        for wi in 0..3 {
            let oid = kui_ui::eid_index(kui_ui::eid_child(base, "ws-opt"), wi);
            if ui.was_clicked(oid) { st.workspace_idx = wi; st.popover_id = 0; }
            let cur = st.workspace_idx == wi;
            var r = kui_ui::div(ui).id_u64(oid).role(kgpui::Role.Button).tab_index(0)
                .h(28.0).px_pad(8.0).rounded(7.0).bg(if cur { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, workspace_name(wi)).text_size(12.5).text_color(p.ink));
            if cur { r = r.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)); }
            pop = pop.child(r);
        }
        root = root.child(pop);
    } else if st.popover_id == 2 {
        var pop = kui_ui::div(ui).absolute().top(48.0).left(56.0).w(204.0).p(5.0).rounded(11.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md().flex_col().gap(2.0);
        for pi in 0..5 {
            let oid = kui_ui::eid_index(kui_ui::eid_child(base, "pf-opt"), pi);
            if ui.was_clicked(oid) { st.project_filter = pi; st.popover_id = 0; }
            let sel = st.project_filter == pi;
            var r = kui_ui::div(ui).id_u64(oid).role(kgpui::Role.Button).tab_index(0)
                .h(28.0).px_pad(8.0).rounded(7.0).bg(if sel { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, project_label(ui, pi)).text_size(12.5).text_color(p.ink));
            if sel { r = r.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)); }
            pop = pop.child(r);
        }
        root = root.child(pop);
    } else if st.popover_id == 3 {
        root = root.child(
            kui_ui::div(ui).absolute().bottom(80.0).left(54.0).w(256.0).p(10.0).rounded(12.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md().flex_col().gap(6.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Notifications", "通知")).text_size(12.0).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, "Portuguese mill lead times finished indexing 4 spec sheets.").text_size(12.0).line_height(17.5).text_color(p.text))
        );
    } else if st.popover_id == 4 {
        root = root.child(
            kui_ui::div(ui).absolute().bottom(12.0).left(54.0).w(196.0).p(6.0).rounded(12.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md().flex_col().gap(2.0)
                .child(kui_ui::div(ui).px_pad(8.0).py_pad(4.0).child(kui_ui::text_el(ui, "Alex Morgan").text_size(12.0).font_medium().text_color(p.ink)))
                .child(kui_ui::div(ui).h(28.0).px_pad(8.0).rounded(7.0).hover_bg(p.hover).flex_row().items_center().child(kui_ui::text_el(ui, kui::tr(ui, "Profile", "个人资料")).text_size(12.0).text_color(p.text)))
                .child(kui_ui::div(ui).h(28.0).px_pad(8.0).rounded(7.0).hover_bg(p.hover).flex_row().items_center().child(kui_ui::text_el(ui, kui::tr(ui, "Keyboard shortcuts", "快捷键")).text_size(12.0).text_color(p.text)))
                .child(kui_ui::div(ui).h(28.0).px_pad(8.0).rounded(7.0).hover_bg(p.hover).flex_row().items_center().child(kui_ui::text_el(ui, kui::tr(ui, "Sign out", "退出登录")).text_size(12.0).text_color(p.text)))
        );
    }
    root
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid1 = kui_ui::eid_hash("demo:agent-chat-rail:s1");
    let sid2 = kui_ui::eid_hash("demo:agent-chat-rail:s2");
    let sid3 = kui_ui::eid_hash("demo:agent-chat-rail:s3");
    var st = new("agent-chat-rail");
    {
        let r1 .= ui.state_of(sid1);
        if r1.initialized {
            let v1 = r1.int_val;
            st.workspace_idx = v1 & 3;
            st.rail_section = (v1 >> 2) & 7;
            st.project_filter = (v1 >> 5) & 7;
            st.expanded_projects = (v1 >> 8) & 15;
            st.active_thread = (v1 >> 12) & 15;
            st.popover_id = (v1 >> 16) & 7;
            st.active_model = (v1 >> 19) & 3;
            st.approval_mode = (v1 >> 21) & 3;
            st.chat_col_open = !r1.bool_val;
        }
    }
    {
        let r2 .= ui.state_of(sid2);
        if r2.initialized {
            let v2 = r2.int_val;
            st.active_art_tab = v2 & 1;
            st.sheet_sort_mode = (v2 >> 1) & 3;
            st.sheet_sel_r = (v2 >> 3) & 7;
            st.sheet_sel_c = (v2 >> 6) & 3;
            st.source_checks = (v2 >> 8) & 7;
            st.fb1 = (v2 >> 11) & 3;
            st.fb2 = (v2 >> 13) & 3;
            st.panel_open = !r2.bool_val;
        }
    }
    {
        let r3 .= ui.state_of(sid3);
        if r3.initialized {
            let f = r3.int_val;
            st.tools1_open = (f & 1) == 1;
            st.tools2_open = ((f >> 1) & 1) == 1;
            st.unread_notif = ((f >> 2) & 1) == 1;
            st.extra_sent = ((f >> 3) & 1) == 1;
            st.sheet_bold_mask = (f >> 4) & 65535;
        }
    }
    let el = st.render(ui);
    {
        let w1 .= ui.state_of(sid1);
        w1.initialized = true;
        w1.int_val = (st.workspace_idx & 3)
            | ((st.rail_section & 7) << 2)
            | ((st.project_filter & 7) << 5)
            | ((st.expanded_projects & 15) << 8)
            | ((st.active_thread & 15) << 12)
            | ((st.popover_id & 7) << 16)
            | ((st.active_model & 3) << 19)
            | ((st.approval_mode & 3) << 21);
        w1.bool_val = !st.chat_col_open;
    }
    {
        let w2 .= ui.state_of(sid2);
        w2.initialized = true;
        w2.int_val = (st.active_art_tab & 1)
            | ((st.sheet_sort_mode & 3) << 1)
            | ((st.sheet_sel_r & 7) << 3)
            | ((st.sheet_sel_c & 3) << 6)
            | ((st.source_checks & 7) << 8)
            | ((st.fb1 & 3) << 11)
            | ((st.fb2 & 3) << 13);
        w2.bool_val = !st.panel_open;
    }
    {
        let w3 .= ui.state_of(sid3);
        w3.initialized = true;
        w3.int_val = (if st.tools1_open { 1 } else { 0 })
            | ((if st.tools2_open { 1 } else { 0 }) << 1)
            | ((if st.unread_notif { 1 } else { 0 }) << 2)
            | ((if st.extra_sent { 1 } else { 0 }) << 3)
            | ((st.sheet_bold_mask & 65535) << 4);
    }
    el
}
