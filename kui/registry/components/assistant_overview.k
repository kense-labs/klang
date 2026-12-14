// AssistantOverview — AI workspace overview with KUI brand header, tool-enabled prompt composer,
// 40-week interactive activity heatmap, recent chats, credit usage meter, generated files, and monthly stats.
// Faithful pure-K source-to-source port of KUI registry/src/components/assistant_overview.rs.

namespace kui_assistant_overview;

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
import components.app_shell;

let HAND_APPROVAL_SVG: const u8[:] = "<path d=\"M52.5305 32.6557V24.8463C52.5305 22.1016 54.7555 19.8766 57.5001 19.8766C60.2448 19.8766 62.4698 22.1016 62.4698 24.8463V42.027C62.4698 53.3194 53.3154 62.4735 42.0233 62.4735H34.2388M22.7127 39.7552L15.94 31.8537C14.8314 30.5602 13.2129 29.8159 11.5094 29.8159H11.1235C8.11379 29.8159 5.67395 32.2558 5.67395 35.2655C5.67395 36.3412 5.99241 37.393 6.58919 38.2881L16.4118 53.0221C20.3482 58.9269 26.9753 62.4735 34.0719 62.4735\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M52.534 24.1378V16.3284C52.534 13.5837 50.3091 11.3588 47.5644 11.3588C44.8197 11.3588 42.5948 13.5837 42.5948 16.3284V29.8174\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M42.5958 29.8198V10.6513C42.5958 7.90661 40.3708 5.68163 37.6262 5.68163C34.8815 5.68163 32.6565 7.90661 32.6565 10.6513V28.4\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M32.6576 28.3975V16.3284C32.6576 13.5837 30.4326 11.3588 27.6879 11.3588C24.9433 11.3588 22.7183 13.5837 22.7183 16.3284V39.7567\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
let SHIELD_ALERT_SVG: const u8[:] = "<path d=\"M33.2482 22.1795V33.27\" stroke=\"currentColor\" stroke-width=\"4.6\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M58.202 31.0087V22.9595C58.202 18.4124 58.202 16.1389 57.0816 14.6555C55.9612 13.1722 53.4278 12.452 48.3612 11.0118C44.8995 10.0278 41.848 8.84228 39.41 7.76002C36.0859 6.28445 34.4237 5.54666 33.2484 5.54666C32.0728 5.54666 30.4109 6.28445 27.0868 7.76002C24.6487 8.84228 21.5973 10.0278 18.1357 11.0118C13.069 12.452 10.5356 13.1722 9.4152 14.6555C8.29475 16.1389 8.29475 18.4124 8.29475 22.9595V31.0087C8.29475 46.605 22.3319 55.9626 29.3498 59.6666C31.0331 60.5549 31.8748 60.9991 33.2484 60.9991C34.622 60.9991 35.4635 60.5549 37.1467 59.6666C44.1648 55.9626 58.202 46.605 58.202 31.0087Z\" stroke=\"currentColor\" stroke-width=\"4.6\" stroke-linecap=\"round\"></path>";
let CHAT_DOTS_SVG: const u8[:] = "<path d=\"M21.5 12C21.5 17.2467 17.2467 21.5 12 21.5C10.3719 21.5 8.8394 21.0904 7.5 20.3687C5.63177 19.362 4.37462 20.2979 3.26592 20.4658C3.09774 20.4913 2.93024 20.4302 2.80997 20.31C2.62741 20.1274 2.59266 19.8451 2.6935 19.6074C3.12865 18.5818 3.5282 16.6382 2.98341 15C2.6698 14.057 2.5 13.0483 2.5 12C2.5 6.75329 6.75329 2.5 12 2.5C17.2467 2.5 21.5 6.75329 21.5 12Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><circle cx=\"8\" cy=\"12\" r=\"1\" fill=\"currentColor\"></circle><circle cx=\"12\" cy=\"12\" r=\"1\" fill=\"currentColor\"></circle><circle cx=\"16\" cy=\"12\" r=\"1\" fill=\"currentColor\"></circle>";
let USAGE_TREND_SVG: const u8[:] = "<path d=\"M4.31802 19.682C3 18.364 3 16.2426 3 12C3 7.75736 3 5.63604 4.31802 4.31802C5.63604 3 7.75736 3 12 3C16.2426 3 18.364 3 19.682 4.31802C21 5.63604 21 7.75736 21 12C21 16.2426 21 18.364 19.682 19.682C18.364 21 16.2426 21 12 21C7.75736 21 5.63604 21 4.31802 19.682Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M7 14L9.79289 11.2071C10.1834 10.8166 10.8166 10.8166 11.2071 11.2071L12.7929 12.7929C13.1834 13.1834 13.8166 13.1834 14.2071 12.7929L17 10\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let FILES_HEAD_SVG: const u8[:] = "<path d=\"M8 7L16 7\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M8 11L12 11\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M13 21.5V21C13 18.1716 13 16.7574 13.8787 15.8787C14.7574 15 16.1716 15 19 15H19.5M20 13.3431V10C20 6.22876 20 4.34315 18.8284 3.17157C17.6569 2 15.7712 2 12 2C8.22877 2 6.34315 2 5.17157 3.17157C4 4.34314 4 6.22876 4 10L4 14.5442C4 17.7892 4 19.4117 4.88607 20.5107C5.06508 20.7327 5.26731 20.9349 5.48933 21.1139C6.58831 22 8.21082 22 11.4558 22C12.1614 22 12.5141 22 12.8372 21.886C13.3436 21.6564 13.593 21.407 14.0919 20.9081L18.8284 16.1716C19.4065 15.5935 19.6955 15.3045 19.8478 14.9369C20 14.5694 20 14.1606 20 13.3431Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let FILE_DOC_GLYPH_SVG: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.45\"></path><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"></path><path d=\"M4 6.6h4M4 8.6h2.6\" stroke=\"currentColor\" stroke-width=\"1.1\" stroke-linecap=\"round\"></path>";
let FILE_SHEET_GLYPH_SVG: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.45\"></path><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"></path><rect x=\"3.4\" y=\"5.6\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"6.3\" y=\"5.6\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"3.4\" y=\"7.8\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"6.3\" y=\"7.8\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect>";
let TRAY_FOLDER_SVG: const u8[:] = "<path d=\"M11.17 15.35v15.36h44.67v-6.98c0-3.86-3.13-6.98-6.98-6.98H33.5l-3.93-5.89a5.58 5.58 0 0 0-4.64-2.49h-6.78c-3.86 0-6.98 3.13-6.98 6.98Z\" fill=\"#00A1FF\"></path><path d=\"M6.59 42.38c-1.05-5.26-1.57-7.89-.08-9.67l.31-.34c1.66-1.66 4.59-1.66 10.45-1.66h32.46c5.86 0 8.79 0 10.45 1.66l.31.34c1.49 1.78.97 4.41-.08 9.67-1.51 7.56-2.26 11.34-5.1 13.66l-.6.46c-3.01 2.13-7.23 2.13-15.66 2.13h-11.1c-8.43 0-12.64 0-15.66-2.13l-.6-.46c-2.84-2.32-3.6-6.1-5.1-13.66Z\" fill=\"#3CC7FF\"></path>";
let CLICKUP_MARK_SVG: const u8[:] = "<path d=\"M0 45.9002L9.1618 38.8247C14.0602 45.1745 19.2307 48.1679 24.9455 48.1679C30.6603 48.1679 35.7401 45.2652 40.3663 38.9154L49.7096 45.8094C42.997 54.8805 34.6516 59.6882 24.9455 59.6882C15.3301 59.6882 6.89403 54.8805 0 45.9002Z\" fill=\"#8930FD\"></path><path d=\"M24.9535 15.3301L8.62558 29.3903L1.09657 20.5914L25.0442 0L48.8105 20.5914L41.1908 29.2996L24.9535 15.3301Z\" fill=\"#FF02F0\"></path>";

// Exact 40-week x 7-day activity intensity matrix (0..=4) from upstream assistant_overview.rs.
let DEFAULT_HEATMAP_LEVELS: u8[280] = [
    0, 2, 0, 1, 1, 0, 0,
    0, 1, 1, 0, 0, 0, 0,
    0, 1, 2, 1, 1, 0, 0,
    1, 2, 1, 2, 2, 0, 0,
    2, 1, 2, 2, 1, 0, 0,
    1, 2, 2, 1, 1, 0, 0,
    1, 2, 1, 2, 1, 0, 0,
    1, 1, 1, 1, 1, 0, 0,
    2, 2, 2, 2, 1, 0, 0,
    1, 1, 1, 2, 2, 0, 0,
    2, 2, 2, 3, 2, 0, 0,
    2, 1, 1, 2, 2, 1, 0,
    3, 2, 2, 2, 2, 0, 1,
    1, 2, 2, 2, 2, 1, 1,
    3, 2, 2, 1, 3, 1, 0,
    3, 2, 2, 2, 3, 0, 0,
    3, 3, 2, 2, 2, 0, 0,
    3, 2, 3, 3, 1, 0, 1,
    2, 3, 1, 3, 2, 0, 0,
    3, 2, 3, 1, 3, 1, 0,
    2, 2, 2, 2, 3, 0, 0,
    1, 2, 2, 3, 1, 0, 1,
    2, 3, 1, 2, 3, 1, 0,
    2, 3, 2, 2, 2, 1, 1,
    3, 3, 2, 2, 2, 0, 1,
    2, 3, 3, 2, 2, 2, 1,
    3, 3, 2, 2, 2, 0, 1,
    3, 2, 3, 3, 2, 2, 1,
    2, 3, 2, 3, 3, 2, 1,
    3, 2, 3, 3, 2, 2, 1,
    2, 2, 4, 3, 3, 1, 0,
    4, 2, 3, 3, 3, 2, 2,
    3, 3, 2, 3, 4, 1, 2,
    3, 3, 3, 3, 3, 2, 1,
    3, 3, 3, 4, 3, 1, 1,
    3, 3, 2, 3, 3, 1, 2,
    3, 2, 4, 4, 4, 1, 1,
    3, 3, 4, 3, 2, 1, 2,
    4, 4, 4, 4, 3, 1, 2,
    3, 3, 3, 4, 3, 2, 2,
];

enum OverviewApprovalMode {
    RequestApproval,
    AutoApproveSafe,
    FullAccess,
}

enum OverviewFileKind {
    Document,
    Spreadsheet,
    Code,
}

struct OverviewModelOption {
    id: const u8[:],
    name: const u8[:],
    provider: const u8[:],
    summary: const u8[:],
}

struct OverviewChatItem {
    id: const u8[:],
    title: const u8[:],
    updated_label: const u8[:],
}

struct OverviewFileItem {
    id: const u8[:],
    stem: const u8[:],
    ext: const u8[:],
    updated_label: const u8[:],
    kind: OverviewFileKind,
}

struct OverviewUsageStats {
    used_credits: i64 = 1284,
    limit_credits: i64 = 2000,
    resets_label: const u8[:] = "Resets Dec 1",
}

struct OverviewMonthlyStats {
    chats_count: i64 = 36,
    chats_delta: i64 = 12,
    files_count: i64 = 14,
    files_delta: i64 = -3,
}

struct State {
    id_str: const u8[:],
    brand_title: const u8[:] = "KUI",
    approval_mode: i64 = 0,
    selected_model: i64 = 0,
    open_menu: i64 = 0,          // 0=None, 1=Add, 2=Approval, 3=Model, 4=Folder, 5=Apps
    active_folder: i64 = -1,
    apps_mask: i64 = 7,
    attach_mask: i64 = 0,
    web_search_enabled: bool = true,
    recording: bool = false,
    active_day: i64 = -1,        // -1=none, 0..279
    has_conversation: bool = false,
    selected_file: i64 = -1,
    active_nav: i64 = 0,
    sidebar_open: bool = true,
}

fn new(id: const u8[:] = "assistant-overview") -> State {
    State {
        id_str: id,
        brand_title: "KUI",
        approval_mode: 0,
        selected_model: 0,
        open_menu: 0,
        active_folder: -1,
        apps_mask: 7,
        attach_mask: 0,
        web_search_enabled: true,
        recording: false,
        active_day: -1,
        has_conversation: false,
        selected_file: -1,
        active_nav: 0,
        sidebar_open: true,
    }
}

fn approval_label(ui: kui_ui::Ui&, mode: i64) -> const u8[:] {
    match mode {
        1 => kui::tr(ui, "Auto-approve safe", "只读自动批准"),
        2 => kui::tr(ui, "Full access", "完全自动执行"),
        _ => kui::tr(ui, "Request approval", "请求审批"),
    }
}

fn approval_desc(ui: kui_ui::Ui&, mode: i64) -> const u8[:] {
    match mode {
        1 => kui::tr(ui, "Read workspace docs without pausing", "安全读取文档无需暂停"),
        2 => kui::tr(ui, "Execute actions without confirmation", "无需确认直接执行"),
        _ => kui::tr(ui, "Ask before writes or external actions", "写入或外部操作前询问"),
    }
}

fn model_option(idx: i64) -> OverviewModelOption {
    match idx {
        1 => OverviewModelOption { id: "claude-sonnet-4-5", name: "Claude Sonnet 4.5", provider: "Claude", summary: "Everyday writing & code" },
        2 => OverviewModelOption { id: "claude-opus-4-1", name: "Claude Opus 4.1", provider: "Claude", summary: "Deep reasoning & synthesis" },
        3 => OverviewModelOption { id: "gpt-5", name: "GPT-5", provider: "OpenAI", summary: "Fast multimodal reasoning" },
        4 => OverviewModelOption { id: "o3", name: "o3", provider: "OpenAI", summary: "Step-by-step analysis" },
        5 => OverviewModelOption { id: "gemini-2-5-pro", name: "Gemini 2.5 Pro", provider: "Gemini", summary: "Long context & workspace docs" },
        6 => OverviewModelOption { id: "deepseek-r1", name: "DeepSeek R1", provider: "DeepSeek", summary: "Structured verification" },
        _ => OverviewModelOption { id: "auto", name: "Auto", provider: "", summary: "Best model for each task" },
    }
}

fn folder_name(idx: i64) -> const u8[:] {
    match idx {
        0 => "Q3 Campaign",
        1 => "Brand assets",
        2 => "Hiring",
        _ => "Research",
    }
}

fn app_name(idx: i64) -> const u8[:] {
    match idx {
        0 => "Gmail",
        1 => "Slack",
        2 => "ClickUp",
        3 => "Linear",
        _ => "Notion",
    }
}

fn attach_name(idx: i64) -> const u8[:] {
    match idx {
        0 => "q3-launch-plan.md",
        1 => "Artifacts canvas",
        _ => "Workspace pages",
    }
}

fn day_date_and_chats(target_idx: i64) -> u8[>..], i64 {
    let m_names: const u8[:][10] = ["Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov"];
    let m_lens: i64[10] = [28, 31, 30, 31, 30, 31, 31, 30, 31, 30];
    var mi: i64 = 0;
    var dom: i64 = 9;
    var bonus: i64 = 20;
    for idx in 0..280 {
        let lvl = DEFAULT_HEATMAP_LEVELS[idx] as i64;
        var chats: i64 = match lvl {
            0 => 0,
            1 => 1,
            2 => 3,
            3 => 6,
            _ => 9,
        };
        if lvl >= 3 && bonus > 0 {
            chats += 1;
            bonus -= 1;
        }
        if idx == target_idx {
            return str(m_names[mi], " ", dom), chats;
        }
        dom += 1;
        if dom > m_lens[mi] && mi + 1 < 10 {
            mi += 1;
            dom = 1;
        }
    }
    return str("Nov 15"), 0;
}

fn total_activity_chats() -> i64 {
    var total: i64 = 0;
    var bonus: i64 = 20;
    for idx in 0..280 {
        let lvl = DEFAULT_HEATMAP_LEVELS[idx] as i64;
        var chats: i64 = match lvl {
            0 => 0,
            1 => 1,
            2 => 3,
            3 => 6,
            _ => 9,
        };
        if lvl >= 3 && bonus > 0 {
            chats += 1;
            bonus -= 1;
        }
        total += chats;
    }
    total
}

fn format_thousands(n: i64) -> u8[>..] {
    if n < 1000 { return str(n); }
    let hi = n / 1000;
    let lo = n % 1000;
    if lo < 10 { return str(hi, ",00", lo); }
    if lo < 100 { return str(hi, ",0", lo); }
    str(hi, ",", lo)
}

fn render_popover_menu(st: State&, ui: kui_ui::Ui&, base: u64) -> kui_ui::El {
    let p = kui::pro_palette();
    let card_surface = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };

    if st.open_menu == 1 {
        let add_file_id = kui_ui::eid_child(base, "ov-add-file");
        let add_web_id = kui_ui::eid_child(base, "ov-add-web");
        let pl0_id = kui_ui::eid_child(base, "ov-plugin-0");
        let pl1_id = kui_ui::eid_child(base, "ov-plugin-1");
        if ui.was_clicked(add_file_id) { st.attach_mask = st.attach_mask | 1; st.open_menu = 0; }
        if ui.was_clicked(add_web_id) { st.web_search_enabled = !st.web_search_enabled; }
        if ui.was_clicked(pl0_id) { st.attach_mask = st.attach_mask | 2; st.open_menu = 0; }
        if ui.was_clicked(pl1_id) { st.attach_mask = st.attach_mask | 4; st.open_menu = 0; }

        var web_row = kui_ui::div(ui).id_u64(add_web_id).role(kgpui::Role.CheckBox).tab_index(0)
            .h(32.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
            .flex_row().items_center().gap(10.0)
            .child(kui::pro_icon(ui, kui::ProIcon.Globe, 15.0, p.muted))
            .child(kui_ui::div(ui).flex_1().child(kui_ui::text_el(ui, kui::tr(ui, "Web search", "联网搜索")).text_size(13.0).text_color(p.ink)));
        if st.web_search_enabled {
            web_row = web_row.child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.ink));
        }
        return kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "ov-menu-add"))
            .w(252.0).p(4.0).rounded(12.0).bg(card_surface).border_1().border_color(p.line_strong).shadow_md()
            .flex_col().gap(1.0)
            .child(kui_ui::div(ui).px_pad(8.0).pt(5.0).pb(2.0).child(kui_ui::text_el(ui, kui::tr(ui, "Add", "添加")).text_size(12.0).text_color(p.muted)))
            .child(
                kui_ui::div(ui).id_u64(add_file_id).role(kgpui::Role.Button).tab_index(0)
                    .h(32.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(10.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Paperclip, 15.0, p.muted))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Attach files or photos", "上传文件或图片")).text_size(13.0).text_color(p.ink))
            )
            .child(web_row)
            .child(kui_ui::div(ui).mt(3.0).mb(3.0).ml(6.0).mr(6.0).h(1.0).bg(p.line))
            .child(kui_ui::div(ui).px_pad(8.0).pt(3.0).pb(2.0).child(kui_ui::text_el(ui, kui::tr(ui, "Plugins", "插件")).text_size(12.0).text_color(p.muted)))
            .child(
                kui_ui::div(ui).id_u64(pl0_id).role(kgpui::Role.Button).tab_index(0)
                    .h(32.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(10.0)
                    .child(kui::pro_app_tile(ui, "Claude", 16.0))
                    .child(kui_ui::text_el(ui, "Artifacts canvas").text_size(13.0).text_color(p.ink))
            )
            .child(
                kui_ui::div(ui).id_u64(pl1_id).role(kgpui::Role.Button).tab_index(0)
                    .h(32.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(10.0)
                    .child(kui::pro_app_tile(ui, "Notion", 16.0))
                    .child(kui_ui::text_el(ui, "Workspace pages").text_size(13.0).text_color(p.ink))
            );
    }

    if st.open_menu == 2 {
        var panel = kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "ov-menu-approval"))
            .w(264.0).p(4.0).rounded(10.0).bg(card_surface).border_1().border_color(p.line_strong).shadow_md()
            .flex_col().gap(1.0)
            .child(
                kui_ui::div(ui).px_pad(8.0).pt(5.0).pb(4.0).flex_row().items_center().justify_between().gap(8.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "How should actions be approved?", "如何审批外部操作？")).text_size(12.0).text_color(p.faint))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Learn more", "了解更多")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
            );
        for ai in 0..3 {
            let oid = kui_ui::eid_index(kui_ui::eid_child(base, "ov-appr"), ai);
            if ui.was_clicked(oid) { st.approval_mode = ai; st.open_menu = 0; }
            let sel = st.approval_mode == ai;
            let is_alert = ai == 2;
            let fg = if is_alert { p.red_ink } else { p.ink };
            let ic = if is_alert { kui_ui::svg_el(ui, SHIELD_ALERT_SVG, 15.0, 66.543, p.red_ink) }
                     else if ai == 0 { kui_ui::svg_el(ui, HAND_APPROVAL_SVG, 15.0, 68.155, p.muted) }
                     else { kui::pro_icon(ui, kui::ProIcon.Check, 15.0, p.muted) };
            var row = kui_ui::div(ui).id_u64(oid).role(kgpui::Role.Button).tab_index(0)
                .px_pad(8.0).py_pad(6.0).rounded(6.0).cursor_pointer()
                .bg(if sel { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover)
                .flex_row().items_start().gap(10.0)
                .child(kui_ui::div(ui).mt(2.0).flex_none().child(ic))
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, approval_label(ui, ai)).text_size(13.0).font_medium().text_color(fg))
                        .child(kui_ui::text_el(ui, approval_desc(ui, ai)).text_size(12.0).text_color(p.muted))
                );
            if sel { row = row.child(kui_ui::div(ui).mt(2.0).flex_none().child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.ink))); }
            panel = panel.child(row);
        }
        return panel;
    }

    if st.open_menu == 3 {
        var panel = kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "ov-menu-model"))
            .w(260.0).p(4.0).rounded(10.0).bg(card_surface).border_1().border_color(p.line_strong).shadow_md()
            .flex_col().gap(1.0);
        for mi in 0..7 {
            let oid = kui_ui::eid_index(kui_ui::eid_child(base, "ov-mdl"), mi);
            if ui.was_clicked(oid) { st.selected_model = mi; st.open_menu = 0; }
            let mdl = model_option(mi);
            let sel = st.selected_model == mi;
            let lead = if mdl.provider.len > 0 {
                let bm, ok = kui::infer_app_brand(mdl.provider);
                if ok { kui::brand_mark_el(ui, bm, 15.0, p.ink) } else { kui::pro_icon(ui, kui::ProIcon.Sparkles, 15.0, p.muted) }
            } else { kui::pro_icon(ui, kui::ProIcon.Sparkles, 15.0, p.muted) };
            var row = kui_ui::div(ui).id_u64(oid).role(kgpui::Role.Button).tab_index(0)
                .px_pad(8.0).py_pad(6.0).rounded(6.0).cursor_pointer()
                .bg(if sel { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover)
                .flex_row().items_start().gap(10.0)
                .child(kui_ui::div(ui).mt(2.0).flex_none().child(lead))
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, mdl.name).text_size(13.0).font_medium().text_color(if sel { p.strong } else { p.ink }).truncate())
                        .child(kui_ui::text_el(ui, mdl.summary).text_size(12.0).text_color(p.muted).truncate())
                );
            if sel { row = row.child(kui_ui::div(ui).mt(2.0).flex_none().child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.ink))); }
            panel = panel.child(row);
        }
        return panel;
    }

    if st.open_menu == 4 {
        var panel = kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "ov-menu-folder"))
            .w(224.0).p(4.0).rounded(10.0).bg(card_surface).border_1().border_color(p.line_strong).shadow_md()
            .flex_col().gap(1.0)
            .child(kui_ui::div(ui).px_pad(8.0).pt(5.0).pb(3.0).child(kui_ui::text_el(ui, kui::tr(ui, "Project folders", "项目文件夹")).text_size(12.0).text_color(p.muted)));
        for fi in 0..4 {
            let oid = kui_ui::eid_index(kui_ui::eid_child(base, "ov-fld"), fi);
            if ui.was_clicked(oid) { st.active_folder = if st.active_folder == fi { -1 } else { fi }; st.open_menu = 0; }
            let chosen = st.active_folder == fi;
            var row = kui_ui::div(ui).id_u64(oid).role(kgpui::Role.Button).tab_index(0)
                .h(32.0).px_pad(8.0).rounded(6.0).cursor_pointer()
                .bg(if chosen { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover)
                .flex_row().items_center().gap(8.0)
                .child(kui_ui::svg_el(ui, TRAY_FOLDER_SVG, 15.0, 67.0, p.blue))
                .child(kui_ui::div(ui).flex_1().min_w_0().child(kui_ui::text_el(ui, folder_name(fi)).text_size(13.0).text_color(p.ink).truncate()));
            if chosen { row = row.child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.ink)); }
            panel = panel.child(row);
        }
        return panel;
    }

    var panel = kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "ov-menu-apps"))
        .w(244.0).p(5.0).rounded(10.0).bg(card_surface).border_1().border_color(p.line_strong).shadow_md()
        .flex_col().gap(2.0)
        .child(kui_ui::div(ui).px_pad(8.0).pt(4.0).pb(3.0).child(kui_ui::text_el(ui, kui::tr(ui, "Connected apps", "已连接应用")).text_size(12.0).text_color(p.muted)));
    for ai in 0..5 {
        let aname = app_name(ai);
        var enabled = ((st.apps_mask >> ai) & 1) == 1;
        let sw_el, toggled = kui::pro_switch(ui, str(st.id_str, "-ov-sw-", ai), enabled, aname);
        if toggled { st.apps_mask = st.apps_mask ^ (1 << ai); }
        let lead = if ai == 2 {
            kui_ui::div(ui).size(18.0).flex_none().rounded(5.0)
                .bg(if p.dark { kui_ui::rgb(0x222226) } else { kui_ui::rgb(0xffffff) })
                .border_1().border_color(p.line).flex_row().items_center().justify_center()
                .child(kui_ui::svg_el(ui, CLICKUP_MARK_SVG, 12.0, 59.6884, p.purple))
        } else { kui::pro_app_tile(ui, aname, 18.0) };
        panel = panel.child(
            kui_ui::div(ui).h(34.0).px_pad(8.0).rounded(6.0).flex_row().items_center().justify_between().gap(8.0)
                .child(kui_ui::div(ui).flex_row().items_center().gap(8.0).child(lead).child(kui_ui::text_el(ui, aname).text_size(13.0).text_color(p.ink)))
                .child(sw_el)
        );
    }
    let mng_id = kui_ui::eid_child(base, "ov-apps-manage");
    if ui.was_clicked(mng_id) { st.open_menu = 0; st.active_nav = 2; }
    panel
        .child(kui_ui::div(ui).mt(3.0).mb(3.0).ml(6.0).mr(6.0).h(1.0).bg(p.line))
        .child(
            kui_ui::div(ui).id_u64(mng_id).role(kgpui::Role.Button).tab_index(0)
                .h(30.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Manage integrations", "管理全部集成")).text_size(12.5).text_color(p.muted))
                .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 13.0, p.faint))
        )
}

fn render_composer(st: State&, ui: kui_ui::Ui&, base: u64, draft_id: u64, last_prompt_id: u64, compact: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let tray_bg = if p.dark { kui_ui::rgb(0x161618) } else { kui_ui::rgb(0xf5f5f5) };
    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };

    let ph = kui::tr(ui, "Help me brainstorm ideas for…", "帮我构思关于…的想法");
    let draft_buf = ui.read_text_state(draft_id, "");
    var ed = kui::editor_new(str(st.id_str, "-ov-ed"), kui::InputMode.InlineSingle, ph);
    ed.set_text(draft_buf);
    let ev = ed.handle_input(ui);
    if ev == kui::EditEvent.Changed {
        ui.write_text_state(draft_id, ed.text_value());
    } else if ev == kui::EditEvent.Submitted {
        let txt = ed.text_value();
        if txt.len > 0 || st.attach_mask != 0 {
            ui.write_text_state(last_prompt_id, if txt.len > 0 { txt } else { "Summarize attached workspace files." });
            ui.write_text_state(draft_id, "");
            st.has_conversation = true;
            st.open_menu = 0;
            ed.set_text("");
        }
    }

    let cur_draft = ed.text_value();
    let can_send = cur_draft.len > 0 || st.attach_mask != 0;
    let is_alert = st.approval_mode == 2;
    let appr_fg = if is_alert { p.red_ink } else { p.muted };
    let cur_mdl = model_option(st.selected_model);

    let add_id = kui_ui::eid_child(base, "ov-add");
    let appr_id = kui_ui::eid_child(base, "ov-appr-btn");
    let mdl_id = kui_ui::eid_child(base, "ov-mdl-btn");
    let mic_id = kui_ui::eid_child(base, "ov-mic");
    let send_id = kui_ui::eid_child(base, "ov-send");
    let rec_cancel_id = kui_ui::eid_child(base, "ov-rec-cancel");
    let rec_commit_id = kui_ui::eid_child(base, "ov-rec-commit");
    let tray_folder_id = kui_ui::eid_child(base, "ov-tray-folder");
    let tray_apps_id = kui_ui::eid_child(base, "ov-tray-apps");

    if ui.was_clicked(add_id) { st.open_menu = if st.open_menu == 1 { 0 } else { 1 }; }
    if ui.was_clicked(appr_id) { st.open_menu = if st.open_menu == 2 { 0 } else { 2 }; }
    if ui.was_clicked(mdl_id) { st.open_menu = if st.open_menu == 3 { 0 } else { 3 }; }
    if ui.was_clicked(tray_folder_id) { st.open_menu = if st.open_menu == 4 { 0 } else { 4 }; }
    if ui.was_clicked(tray_apps_id) { st.open_menu = if st.open_menu == 5 { 0 } else { 5 }; }
    if ui.was_clicked(mic_id) { st.recording = true; st.open_menu = 0; }
    if ui.was_clicked(rec_cancel_id) { st.recording = false; }
    if ui.was_clicked(rec_commit_id) {
        st.recording = false;
        ui.write_text_state(draft_id, "Compare this month's Q3 campaign spend against budget");
    }
    if ui.was_clicked(send_id) && can_send {
        ui.write_text_state(last_prompt_id, if cur_draft.len > 0 { cur_draft } else { "Summarize attached workspace files." });
        ui.write_text_state(draft_id, "");
        st.has_conversation = true;
        st.open_menu = 0;
    }

    for ai in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(kui_ui::eid_child(base, "ov-rm-att"), ai)) {
            st.attach_mask = st.attach_mask & ~(1 << ai);
        }
    }

    var right_bar = kui_ui::div(ui).flex_row().items_center().gap(4.0).flex_none();
    if st.recording {
        var bars = kui_ui::div(ui).h(20.0).mr(4.0).flex_row().items_center().gap(3.0);
        let t_ms = (kui_ui::now_secs() * 1000.0) as f32;
        let rm = kui::disabled_motion();
        if !rm { ui.request_animation_frame(); }
        for bi in 0..9 {
            let bh: f32 = if rm { 8.0 } else { 4.0 + 12.0 * abs(sin(t_ms / 170.0 + bi * 0.65)) };
            bars = bars.child(kui_ui::div(ui).w(2.0).h(bh).rounded(1.0).bg(p.blue));
        }
        right_bar = right_bar
            .child(bars)
            .child(
                kui_ui::div(ui).id_u64(rec_cancel_id).role(kgpui::Role.Button).tab_index(0)
                    .size(28.0).rounded(8.0).bg(card_bg).border_1().border_color(p.line_strong).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Close, 14.0, p.ink))
            )
            .child(
                kui_ui::div(ui).id_u64(rec_commit_id).role(kgpui::Role.Button).tab_index(0)
                    .size(28.0).rounded(8.0).bg(p.primary).cursor_pointer()
                    .flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 15.0, p.on_primary))
            );
    } else {
        var mdl_btn = kui_ui::div(ui).id_u64(mdl_id).role(kgpui::Role.Button).tab_index(0)
            .h(28.0).pl(8.0).pr(6.0).rounded(8.0)
            .bg(if st.open_menu == 3 { p.hover } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer()
            .flex_row().items_center().gap(5.0);
        if cur_mdl.provider.len > 0 {
            let bm, ok = kui::infer_app_brand(cur_mdl.provider);
            if ok { mdl_btn = mdl_btn.child(kui::brand_mark_el(ui, bm, 14.0, p.ink)); }
        }
        mdl_btn = mdl_btn
            .child(kui_ui::text_el(ui, cur_mdl.name).text_size(13.0).text_color(p.ink).whitespace_nowrap())
            .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 13.0, p.muted));

        let send_bg = if can_send { p.primary } else if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.06) };
        right_bar = right_bar
            .child(mdl_btn)
            .child(
                kui_ui::div(ui).id_u64(mic_id).role(kgpui::Role.Button).tab_index(0)
                    .size(28.0).rounded(7.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Mic, 14.5, p.muted))
            )
            .child(
                kui_ui::div(ui).id_u64(send_id).role(kgpui::Role.Button).tab_index(0)
                    .size(28.0).ml(2.0).rounded(8.0).bg(send_bg)
                    .when(can_send) { it.cursor_pointer() }
                    .flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 15.0, if can_send { p.on_primary } else { p.faint }))
            );
    }

    let focused = ui.is_focused(ed.id);
    var write_card = kui_ui::div(ui).w_full().pt(12.0).px_pad(10.0).pb(10.0).rounded(15.0).bg(card_bg)
        .border_1().border_color(if focused { p.line_strong } else { p.line }).flex_col();

    if st.attach_mask != 0 {
        var att_strip = kui_ui::div(ui).px_pad(4.0).pb(8.0).flex_row().flex_wrap().gap(6.0);
        for ai in 0..3 {
            if ((st.attach_mask >> ai) & 1) == 1 {
                let rm_id = kui_ui::eid_index(kui_ui::eid_child(base, "ov-rm-att"), ai);
                att_strip = att_strip.child(
                    kui_ui::div(ui).h(26.0).pl(9.0).pr(4.0).rounded(8.0).bg(p.chip).flex_row().items_center().gap(6.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Paperclip, 12.5, p.muted))
                        .child(kui_ui::text_el(ui, attach_name(ai)).text_size(12.0).text_color(p.ink).whitespace_nowrap())
                        .child(
                            kui_ui::div(ui).id_u64(rm_id).role(kgpui::Role.Button).tab_index(0)
                                .size(20.0).rounded(5.0).hover_bg(p.hover).cursor_pointer()
                                .flex_row().items_center().justify_center()
                                .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.muted))
                        )
                );
            }
        }
        write_card = write_card.child(att_strip);
    }

    if st.recording {
        write_card = write_card.child(
            kui_ui::div(ui).px_pad(4.0).h(36.0).flex_row().items_start()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Listening… Compare this month's Q3 campaign spend against budget…", "正在聆听… 对比本月 Q3 活动支出与预算…")).text_size(13.0).text_color(p.muted))
        );
    } else {
        let display_txt = if cur_draft.len > 0 { cur_draft } else { ph };
        var ed_box = kui_ui::div(ui).id_u64(ed.id).role(kgpui::Role.TextInput).aria_label(ph).tab_index(0)
            .w_full().min_h(34.0).px_pad(4.0).py_pad(2.0).cursor_text().flex_row().items_center()
            .child(kui_ui::text_el(ui, display_txt).text_size(13.0).text_color(if cur_draft.len > 0 { p.ink } else { p.faint }));
        if focused { ed_box = ed_box.child(kui_ui::div(ui).w(1.5).h(15.0).ml(1.0).bg(p.primary)); }
        write_card = write_card.child(ed_box);
    }

    var appr_btn = kui_ui::div(ui).id_u64(appr_id).role(kgpui::Role.Button).tab_index(0)
        .h(28.0).px_pad(if compact { 6.0 } else { 8.0 }).rounded(8.0)
        .bg(if st.open_menu == 2 { if is_alert { p.red_soft } else { p.hover } } else { kgpui::transparent_black() })
        .hover_bg(if is_alert { p.red_soft } else { p.hover }).cursor_pointer()
        .flex_row().items_center().gap(6.0)
        .child(kui_ui::svg_el(ui, HAND_APPROVAL_SVG, 15.0, 68.155, appr_fg));
    if !compact {
        appr_btn = appr_btn.child(kui_ui::text_el(ui, approval_label(ui, st.approval_mode)).text_size(13.0).text_color(appr_fg).whitespace_nowrap());
    }

    write_card = write_card.child(
        kui_ui::div(ui).mt(10.0).h(28.0).w_full().flex_row().items_center().justify_between().gap(8.0)
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(4.0)
                    .child(
                        kui_ui::div(ui).id_u64(add_id).role(kgpui::Role.Button).tab_index(0)
                            .size(28.0).rounded(7.0).bg(if st.open_menu == 1 { p.select } else { kgpui::transparent_black() })
                            .hover_bg(p.hover).cursor_pointer().flex_row().items_center().justify_center()
                            .child(kui::pro_icon(ui, kui::ProIcon.Plus, 15.0, if st.open_menu == 1 { p.ink } else { p.muted }))
                    )
                    .child(appr_btn)
            )
            .child(right_bar)
    );

    let has_folder = st.active_folder >= 0 && st.active_folder < 4;
    let folder_lbl = if has_folder { folder_name(st.active_folder) } else { kui::tr(ui, "Work in a folder", "在文件夹中协作") };
    let tray_row = kui_ui::div(ui).h(36.0).px_pad(6.0).w_full().flex_row().items_center().justify_between().gap(8.0)
        .child(
            kui_ui::div(ui).id_u64(tray_folder_id).role(kgpui::Role.Button).tab_index(0)
                .h(26.0).pl(7.0).pr(9.0).rounded_full()
                .bg(if st.open_menu == 4 { p.hover } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().gap(7.0)
                .child(kui_ui::svg_el(ui, TRAY_FOLDER_SVG, 16.0, 67.0, p.blue))
                .child(kui_ui::text_el(ui, folder_lbl).text_size(12.0).text_color(if has_folder { p.ink } else { p.muted }).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).id_u64(tray_apps_id).role(kgpui::Role.Button).tab_index(0)
                .h(26.0).pl(9.0).pr(7.0).rounded_full()
                .bg(if st.open_menu == 5 { p.hover } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Connect apps", "连接应用")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.0)
                        .child(kui::brand_mark_el(ui, kui::BrandMark.Gmail, 13.0, p.red))
                        .child(kui::brand_mark_el(ui, kui::BrandMark.Slack, 13.0, p.ink))
                        .child(kui_ui::svg_el(ui, CLICKUP_MARK_SVG, 13.0, 59.6884, p.purple))
                )
        );

    let align_end = st.open_menu == 3 || st.open_menu == 5;
    var wrap = kui_ui::div(ui).relative().w_full().flex_col().gap(6.0);
    if st.has_conversation && st.open_menu != 0 {
        let pop = render_popover_menu(st, ui, base);
        var pop_row = kui_ui::div(ui).w_full().flex_row();
        if align_end { pop_row = pop_row.justify_end(); }
        wrap = wrap.child(pop_row.child(pop));
    }
    wrap = wrap.child(
        kui_ui::div(ui).w_full().rounded(16.0).bg(tray_bg).border_1().border_color(p.line).flex_col()
            .child(write_card)
            .child(tray_row)
    );
    if !st.has_conversation && st.open_menu != 0 {
        let pop = render_popover_menu(st, ui, base);
        var pop_row = kui_ui::div(ui).w_full().flex_row();
        if align_end { pop_row = pop_row.justify_end(); }
        wrap = wrap.child(pop_row.child(pop));
    }
    wrap
}

fn render_activity_card(st: State&, ui: kui_ui::Ui&, base: u64, cell_side: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let ov_blue = kui_ui::rgb(0x0190fe);
    let l1 = kui_ui::mix_color(p.panel, ov_blue, 0.22);
    let l2 = kui_ui::mix_color(p.panel, ov_blue, 0.45);
    let l3 = kui_ui::mix_color(p.panel, ov_blue, 0.70);
    let l4 = ov_blue;

    // Handle heatmap cell clicks (280 cells: 40 weeks x 7 days)
    let hbase = kui_ui::eid_child(base, "hcell");
    for flat_idx in 0..280 {
        if ui.was_clicked(kui_ui::eid_index(hbase, flat_idx)) {
            st.active_day = flat_idx;
        }
    }

    var hdr = kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(6.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Calendar, 14.0, p.muted))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Activity", "活跃度")).text_size(12.0).font_medium().text_color(p.ink))
        );
    if st.active_day >= 0 && st.active_day < 280 {
        let dlbl, dchats = day_date_and_chats(st.active_day);
        let tip: u8[>..] = if dchats == 0 {
            str(dlbl, " · ", kui::tr(ui, "No chats", "无对话"))
        } else if dchats == 1 {
            str(dlbl, " · 1 ", kui::tr(ui, "chat", "次对话"))
        } else {
            str(dlbl, " · ", dchats, " ", kui::tr(ui, "chats", "次对话"))
        };
        hdr = hdr.child(
            kui_ui::div(ui).px_pad(7.0).py_pad(2.0).rounded(6.0).bg(p.ink)
                .child(kui_ui::text_el(ui, tip).text_size(11.0).font_medium().text_color(p.panel).whitespace_nowrap())
        );
    }

    // 40-week x 7-day interactive heatmap grid
    var heat_grid = kui_ui::div(ui).w_full().flex_row().items_center().gap(1.5);
    for wi in 0..40 {
        var col = kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(1.5);
        for di in 0..7 {
            let flat_idx = wi * 7 + di;
            let lvl = DEFAULT_HEATMAP_LEVELS[flat_idx] as i64;
            let fill = match lvl {
                0 => p.chip,
                1 => l1,
                2 => l2,
                3 => l3,
                _ => l4,
            };
            let is_on = st.active_day == flat_idx;
            var cell = kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(hbase, flat_idx))
                .w_full().h(cell_side).rounded(1.5).bg(fill).cursor_pointer();
            if is_on {
                cell = cell.border_1().border_color(p.ink);
            }
            col = col.child(cell);
        }
        heat_grid = heat_grid.child(col);
    }

    let tot = total_activity_chats();
    let summary_left = str(
        format_thousands(tot), " ", kui::tr(ui, "chats", "次对话"),
        " · 214 ", kui::tr(ui, "files", "个文件"),
        " · 38 ", kui::tr(ui, "automations", "项自动化"),
    );

    kui_ui::div(ui)
        .w_full().h_full().min_w_0().px_pad(12.0).py_pad(10.0).rounded(12.0)
        .bg(p.panel).border_1().border_color(p.line)
        .flex_col().gap(8.0)
        .child(hdr)
        .child(heat_grid)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                .child(kui_ui::text_el(ui, summary_left).text_size(11.5).text_color(p.text).truncate())
                .child(kui_ui::text_el(ui, "Feb – Nov").text_size(11.5).text_color(p.muted).whitespace_nowrap())
        )
}

fn render_recent_chats_card(st: State&, ui: kui_ui::Ui&, base: u64, last_prompt_id: u64) -> kui_ui::El {
    let p = kui::pro_palette();
    let chats: OverviewChatItem[3] = [
        OverviewChatItem { id: "q3-launch", title: "Q3 launch messaging", updated_label: "2 hours ago" },
        OverviewChatItem { id: "linen-hooks", title: "Ad hooks for the linen overshirt", updated_label: "Yesterday" },
        OverviewChatItem { id: "partner-logos", title: "Logo usage on partner sites", updated_label: "3 days ago" },
    ];
    let more_id = kui_ui::eid_child(base, "recent-more");
    if ui.was_clicked(more_id) { st.active_nav = 5; }

    var list = kui_ui::div(ui).w_full().flex_col().gap(2.0);
    for ci in 0..3 {
        let rid = kui_ui::eid_index(kui_ui::eid_child(base, "rchat"), ci);
        if ui.was_clicked(rid) {
            ui.write_text_state(last_prompt_id, chats[ci].title);
            st.has_conversation = true;
        }
        list = list.child(
            kui_ui::div(ui).id_u64(rid).role(kgpui::Role.Button).tab_index(0)
                .w_full().px_pad(6.0).py_pad(4.0).rounded(8.0).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().gap(8.0)
                .child(
                    kui_ui::div(ui).size(18.0).flex_none().rounded(6.0).bg(p.chip)
                        .flex_row().items_center().justify_center()
                        .child(kui_ui::svg_el(ui, CHAT_DOTS_SVG, 12.0, 24.0, p.muted))
                )
                .child(kui_ui::div(ui).flex_1().min_w_0().child(kui_ui::text_el(ui, chats[ci].title).text_size(12.5).text_color(p.ink).truncate()))
                .child(kui_ui::text_el(ui, chats[ci].updated_label).text_size(11.0).text_color(p.muted).whitespace_nowrap())
        );
    }

    kui_ui::div(ui)
        .w_full().h_full().min_w_0().px_pad(12.0).py_pad(10.0).rounded(12.0)
        .bg(p.panel).border_1().border_color(p.line)
        .flex_col().gap(8.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Clock, 14.0, p.muted))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Recent chats", "最近对话")).text_size(12.0).font_medium().text_color(p.ink))
                )
                .child(
                    kui_ui::div(ui).id_u64(more_id).role(kgpui::Role.Button).tab_index(0)
                        .px_pad(6.0).py_pad(2.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                        .child(kui_ui::text_el(ui, str("6 ", kui::tr(ui, "more", "更多"))).text_size(11.5).text_color(p.text).whitespace_nowrap())
                )
        )
        .child(list)
}

fn render_usage_card(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let usage = OverviewUsageStats {};
    let share: f32 = (usage.used_credits as f32) / usage.limit_credits;
    kui_ui::div(ui)
        .w_full().h_full().min_w_0().px_pad(12.0).py_pad(10.0).rounded(12.0)
        .bg(p.panel).border_1().border_color(p.line)
        .flex_col().justify_between().gap(8.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(6.0)
                .child(kui_ui::svg_el(ui, USAGE_TREND_SVG, 14.0, 24.0, p.muted))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Usage", "额度用量")).text_size(12.0).font_medium().text_color(p.ink))
        )
        .child(
            kui_ui::div(ui).w_full().flex_col().gap(7.0)
                .child(
                    kui_ui::div(ui).flex_row().items_end().flex_wrap().gap(4.0)
                        .child(kui_ui::text_el(ui, "1,284").text_size(18.0).font_medium().text_color(p.ink))
                        .child(kui_ui::text_el(ui, str("/ 2,000 ", kui::tr(ui, "credits", "积分"))).text_size(11.5).text_color(p.muted))
                )
                .child(kui::pro_spring_bar(ui, share, kui_ui::rgb(0x0190fe), 4.0))
                .child(kui_ui::text_el(ui, usage.resets_label).text_size(11.5).text_color(p.muted))
        )
}

fn render_files_card(st: State&, ui: kui_ui::Ui&, base: u64) -> kui_ui::El {
    let p = kui::pro_palette();
    let files: OverviewFileItem[3] = [
        OverviewFileItem { id: "plan-md", stem: "q3-launch-plan", ext: ".md", updated_label: "1 hour ago", kind: OverviewFileKind.Document },
        OverviewFileItem { id: "budget-csv", stem: "budget-by-channel", ext: ".csv", updated_label: "Yesterday", kind: OverviewFileKind.Spreadsheet },
        OverviewFileItem { id: "pricing-csv", stem: "competitor-pricing", ext: ".csv", updated_label: "Tue", kind: OverviewFileKind.Spreadsheet },
    ];
    let more_id = kui_ui::eid_child(base, "files-more");
    if ui.was_clicked(more_id) { st.active_nav = 1; }

    var list = kui_ui::div(ui).w_full().flex_col().gap(2.0);
    for fi in 0..3 {
        let fid = kui_ui::eid_index(kui_ui::eid_child(base, "rfile"), fi);
        if ui.was_clicked(fid) {
            st.selected_file = if st.selected_file == fi { -1 } else { fi };
        }
        let is_sheet = files[fi].kind == OverviewFileKind.Spreadsheet;
        let sel = st.selected_file == fi;
        list = list.child(
            kui_ui::div(ui).id_u64(fid).role(kgpui::Role.Button).tab_index(0)
                .w_full().px_pad(6.0).py_pad(4.0).rounded(8.0)
                .bg(if sel { p.select } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().gap(8.0)
                .child(
                    kui_ui::div(ui).size(18.0).flex_none().rounded(6.0).bg(p.chip)
                        .flex_row().items_center().justify_center()
                        .child(kui_ui::svg_el(ui, if is_sheet { FILE_SHEET_GLYPH_SVG } else { FILE_DOC_GLYPH_SVG }, 12.0, 12.0, if is_sheet { p.green } else { p.blue }))
                )
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center()
                        .child(kui_ui::text_el(ui, files[fi].stem).text_size(12.5).text_color(p.ink).truncate())
                        .child(kui_ui::text_el(ui, files[fi].ext).text_size(12.5).text_color(p.ink).whitespace_nowrap())
                )
                .child(kui_ui::text_el(ui, files[fi].updated_label).text_size(11.0).text_color(p.muted).whitespace_nowrap())
        );
    }

    kui_ui::div(ui)
        .w_full().h_full().min_w_0().px_pad(12.0).py_pad(10.0).rounded(12.0)
        .bg(p.panel).border_1().border_color(p.line)
        .flex_col().gap(8.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.0)
                        .child(kui_ui::svg_el(ui, FILES_HEAD_SVG, 14.0, 24.0, p.muted))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Files made for you", "为你生成的文件")).text_size(12.0).font_medium().text_color(p.ink))
                )
                .child(
                    kui_ui::div(ui).id_u64(more_id).role(kgpui::Role.Button).tab_index(0)
                        .px_pad(6.0).py_pad(2.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                        .child(kui_ui::text_el(ui, str("11 ", kui::tr(ui, "more", "更多"))).text_size(11.5).text_color(p.text).whitespace_nowrap())
                )
        )
        .child(list)
}

fn render_this_month_card(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let m = OverviewMonthlyStats {};
    kui_ui::div(ui)
        .w_full().h_full().min_w_0().px_pad(12.0).py_pad(10.0).rounded(12.0)
        .bg(p.panel).border_1().border_color(p.line)
        .flex_col().justify_between().gap(8.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(6.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Calendar, 14.0, p.muted))
                .child(kui_ui::text_el(ui, kui::tr(ui, "This month", "本月统计")).text_size(12.0).font_medium().text_color(p.ink))
        )
        .child(
            kui_ui::div(ui).w_full().flex_row().items_start().gap(8.0)
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Chats", "对话")).text_size(11.5).text_color(p.muted).truncate())
                        .child(
                            kui_ui::div(ui).flex_row().items_end().gap(5.0)
                                .child(kui_ui::text_el(ui, str(m.chats_count)).text_size(18.0).font_medium().text_color(p.ink))
                                .child(kui_ui::text_el(ui, "+12").text_size(11.0).text_color(p.green_ink))
                        )
                )
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Files made", "生成文件")).text_size(11.5).text_color(p.muted).truncate())
                        .child(
                            kui_ui::div(ui).flex_row().items_end().gap(5.0)
                                .child(kui_ui::text_el(ui, str(m.files_count)).text_size(18.0).font_medium().text_color(p.ink))
                                .child(kui_ui::text_el(ui, "−3").text_size(11.0).text_color(p.red_ink))
                        )
                )
        )
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(st.id_str);
    let draft_id = kui_ui::eid_child(base, "ov-draft");
    let last_prompt_id = kui_ui::eid_child(base, "ov-last-prompt");

    let wide_board = ui.viewport_w >= 920.0;
    let compact_composer = ui.viewport_w < 680.0;

    var page = kui_ui::div(ui).size_full().bg(p.panel).flex_col().overflow_hidden();

    if !st.has_conversation {
        let brand_row = kui_ui::div(ui).flex_row().items_center().gap(9.0)
            .child(kui::brand_mark_el(ui, kui::BrandMark.Kense, 22.0, p.ink))
            .child(kui_ui::text_el(ui, st.brand_title).text_size(22.0).font_semibold().text_color(p.ink));

        let composer = render_composer(st, ui, base, draft_id, last_prompt_id, compact_composer);
        let cell_side: f32 = if wide_board { 6.5 } else { 7.5 };
        let act_card = render_activity_card(st, ui, base, cell_side);
        let chats_card = render_recent_chats_card(st, ui, base, last_prompt_id);
        let usage_card = render_usage_card(ui);
        let files_card = render_files_card(st, ui, base);
        let month_card = render_this_month_card(ui);

        var board = kui_ui::div(ui).w_full().flex_col().gap(8.0);
        if wide_board {
            board = board
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_stretch().gap(8.0)
                        .child(kui_ui::div(ui).flex_1().min_w_0().child(act_card))
                        .child(kui_ui::div(ui).flex_1().min_w_0().child(chats_card))
                )
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_stretch().gap(8.0)
                        .child(kui_ui::div(ui).flex_1().min_w_0().child(usage_card))
                        .child(kui_ui::div(ui).flex_grow(2.0).min_w_0().child(files_card))
                        .child(kui_ui::div(ui).flex_1().min_w_0().child(month_card))
                );
        } else {
            board = board
                .child(act_card)
                .child(chats_card)
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_stretch().gap(8.0)
                        .child(kui_ui::div(ui).flex_1().min_w_0().child(usage_card))
                        .child(kui_ui::div(ui).flex_1().min_w_0().child(month_card))
                )
                .child(files_card);
        }

        page = page.child(
            kui_ui::div(ui).flex_1().min_h_0().w_full().overflow_y_scroll()
                .flex_col().items_center().px_pad(if wide_board { 24.0 } else { 14.0 }).py_pad(if wide_board { 26.0 } else { 16.0 })
                .child(
                    kui_ui::div(ui).w_full().max_w(880.0).flex_col().items_center()
                        .child(brand_row)
                        .child(kui_ui::div(ui).mt(18.0).w_full().max_w(672.0).child(composer))
                        .child(kui_ui::div(ui).mt(20.0).w_full().child(board))
                )
        );
    } else {
        let back_btn, back_hit = kui::pro_btn_icon(ui, str(st.id_str, "-ov-back"), kui::ProIcon.ChevronLeft, kui::tr(ui, "Overview", "返回概览"), kui::ProBtnStyle.Ghost, 28.0);
        if back_hit { st.has_conversation = false; st.open_menu = 0; }
        let prompt_txt = ui.read_text_state(last_prompt_id, "Q3 launch messaging");
        let is_sheet = kui::contains_ci(prompt_txt, "budget") || kui::contains_ci(prompt_txt, "csv");
        let art_name = if is_sheet { "budget-by-channel.csv" } else { "q3-launch-plan.md" };
        let composer = render_composer(st, ui, base, draft_id, last_prompt_id, compact_composer);

        page = page
            .child(
                kui_ui::div(ui).h(42.0).px_pad(16.0).flex_none().flex_row().items_center().justify_between().border_b_1().border_color(p.line_soft)
                    .child(back_btn)
                    .child(kui::pro_badge(ui, model_option(st.selected_model).name, kui::ProTone.Neutral, false))
            )
            .child(
                kui_ui::div(ui).flex_1().min_h_0().overflow_y_scroll().px_pad(24.0).py_pad(16.0).flex_col().items_center()
                    .child(
                        kui_ui::div(ui).w_full().max_w(672.0).flex_col().gap(18.0)
                            .child(
                                kui_ui::div(ui).w_full().flex_col().items_end()
                                    .child(
                                        kui_ui::div(ui).max_w(480.0).px_pad(14.0).py_pad(9.0).rounded(16.0).bg(p.chip)
                                            .child(kui_ui::text_el(ui, prompt_txt).text_size(13.5).line_height(21.0).text_color(p.ink))
                                    )
                            )
                            .child(
                                kui_ui::div(ui).w_full().flex_row().items_start().gap(12.0)
                                    .child(kui::pro_agent_avatar(ui, "kui-overview", 24.0))
                                    .child(
                                        kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(8.0)
                                            .child(kui_ui::text_el(ui, "Pulled the latest numbers across Q3 Campaign and updated your workspace summary with current channel allocations and launch owners.").text_size(13.5).line_height(21.0).text_color(p.ink))
                                            .child(
                                                kui_ui::div(ui).flex_row()
                                                    .child(
                                                        kui_ui::div(ui).h(28.0).pl(8.0).pr(10.0).rounded(7.0).bg(p.chip)
                                                            .flex_row().items_center().gap(6.0)
                                                            .child(kui_ui::svg_el(ui, if is_sheet { FILE_SHEET_GLYPH_SVG } else { FILE_DOC_GLYPH_SVG }, 12.0, 12.0, if is_sheet { p.green } else { p.blue }))
                                                            .child(kui_ui::text_el(ui, art_name).text_size(12.0).text_color(p.ink))
                                                    )
                                            )
                                    )
                            )
                    )
            )
            .child(
                kui_ui::div(ui).w_full().flex_none().px_pad(20.0).pb(14.0).flex_row().justify_center()
                    .child(kui_ui::div(ui).w_full().max_w(672.0).child(composer))
            );
    }

    let navs: kui::ShellNavItem[10] = [
        kui::ShellNavItem { id: "new-chat", label: kui::tr(ui, "New chat", "新建对话"), icon: kui::ProIcon.NewChat, badge: "" },
        kui::ShellNavItem { id: "folders", label: kui::tr(ui, "Folders", "文件夹"), icon: kui::ProIcon.Folder, badge: "" },
        kui::ShellNavItem { id: "integrations", label: kui::tr(ui, "Integrations", "集成"), icon: kui::ProIcon.Grid, badge: "" },
        kui::ShellNavItem { id: "pinned-q3", label: "Q3 launch messaging", icon: kui::ProIcon.Pin, badge: "" },
        kui::ShellNavItem { id: "q3", label: "Q3 Campaign", icon: kui::ProIcon.ProjectFolder, badge: "" },
        kui::ShellNavItem { id: "q3-hooks", label: "Ad hooks for the linen overshirt", icon: kui::ProIcon.Thread, badge: "1" },
        kui::ShellNavItem { id: "q3-budget", label: "Q3 budget split by channel", icon: kui::ProIcon.Thread, badge: "" },
        kui::ShellNavItem { id: "brand", label: "Brand assets", icon: kui::ProIcon.Folder, badge: "" },
        kui::ShellNavItem { id: "chat-onboarding", label: "Onboarding email draft", icon: kui::ProIcon.Thread, badge: "" },
        kui::ShellNavItem { id: "chat-calendar", label: "August content calendar", icon: kui::ProIcon.Thread, badge: "" },
    ];
    let shell, clicked_nav = kui::render_app_shell(ui, str(st.id_str, "-shell"), "Acme", navs, st.active_nav, st.sidebar_open, page, false);
    if clicked_nav == 0 { st.has_conversation = false; st.open_menu = 0; }
    shell
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid1 = kui_ui::eid_hash("demo:assistant-overview:s1");
    let sid2 = kui_ui::eid_hash("demo:assistant-overview:s2");
    var st = new("assistant-overview");
    {
        let r1 .= ui.state_of(sid1);
        if r1.initialized {
            let v1 = r1.int_val;
            st.approval_mode = v1 & 3;
            st.selected_model = (v1 >> 2) & 7;
            st.open_menu = (v1 >> 5) & 7;
            st.active_folder = ((v1 >> 8) & 7) - 1;
            st.apps_mask = (v1 >> 11) & 31;
            st.attach_mask = (v1 >> 16) & 7;
            st.selected_file = ((v1 >> 19) & 7) - 1;
            st.sidebar_open = !r1.bool_val;
        }
    }
    {
        let r2 .= ui.state_of(sid2);
        if r2.initialized {
            let v2 = r2.int_val;
            st.active_day = (v2 & 511) - 1;
            st.web_search_enabled = ((v2 >> 9) & 1) == 1;
            st.recording = ((v2 >> 10) & 1) == 1;
            st.has_conversation = ((v2 >> 11) & 1) == 1;
            st.active_nav = (v2 >> 12) & 15;
        }
    }
    let el = st.render(ui);
    {
        let w1 .= ui.state_of(sid1);
        w1.initialized = true;
        w1.int_val = (st.approval_mode & 3)
            | ((st.selected_model & 7) << 2)
            | ((st.open_menu & 7) << 5)
            | (((st.active_folder + 1) & 7) << 8)
            | ((st.apps_mask & 31) << 11)
            | ((st.attach_mask & 7) << 16)
            | (((st.selected_file + 1) & 7) << 19);
        w1.bool_val = !st.sidebar_open;
    }
    {
        let w2 .= ui.state_of(sid2);
        w2.initialized = true;
        w2.int_val = ((st.active_day + 1) & 511)
            | ((if st.web_search_enabled { 1 } else { 0 }) << 9)
            | ((if st.recording { 1 } else { 0 }) << 10)
            | ((if st.has_conversation { 1 } else { 0 }) << 11)
            | ((st.active_nav & 15) << 12);
    }
    el
}
