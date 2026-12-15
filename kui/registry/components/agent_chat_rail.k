// AgentChatRail — Double-sidebar AI search chat with 52px icon rail, drag-resizable
// project chat list, web-grounded conversation thread with collapsible tool traces &
// multi-line composer, and interactive spreadsheet / sources artifact panel.
// Direct 1:1 pure-K source-to-source port of upstream KUI `registry/src/components/agent_chat_rail.rs`.

namespace kui_agent_chat_rail;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.clipboard;
import primitives.editor;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

// Exact SVG paths from upstream `registry/src/components/agent_chat_rail.rs`.
const SVG_RAIL_CHATS: const u8[:] = "<path d=\"M21.5 12C21.5 17.2467 17.2467 21.5 12 21.5C10.3719 21.5 8.8394 21.0904 7.5 20.3687C5.63177 19.362 4.37462 20.2979 3.26592 20.4658C3.09774 20.4913 2.93024 20.4302 2.80997 20.31C2.62741 20.1274 2.59266 19.8451 2.6935 19.6074C3.12865 18.5818 3.5282 16.6382 2.98341 15C2.6698 14.057 2.5 13.0483 2.5 12C2.5 6.75329 6.75329 2.5 12 2.5C17.2467 2.5 21.5 6.75329 21.5 12Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><circle cx=\"8\" cy=\"12\" r=\"1\" fill=\"currentColor\"></circle><circle cx=\"12\" cy=\"12\" r=\"1\" fill=\"currentColor\"></circle><circle cx=\"16\" cy=\"12\" r=\"1\" fill=\"currentColor\"></circle>";
const SVG_RAIL_RUNS: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"10\" stroke=\"currentColor\" stroke-width=\"1.9\"></circle><path d=\"M15.9453 12.3948C15.7686 13.0215 14.9333 13.4644 13.2629 14.3502C11.648 15.2064 10.8406 15.6346 10.1899 15.4625C9.9209 15.3913 9.6758 15.2562 9.47812 15.0701C9 14.6198 9 13.7465 9 12C9 10.2535 9 9.38018 9.47812 8.92995C9.6758 8.74381 9.9209 8.60868 10.1899 8.53753C10.8406 8.36544 11.648 8.79357 13.2629 9.64983C14.9333 10.5356 15.7686 10.9785 15.9453 11.6052C16.0182 11.8639 16.0182 12.1361 15.9453 12.3948Z\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SVG_RAIL_PLUG: const u8[:] = "<path d=\"M15.5 2V6M8.5 6V2\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M6.00446 7.61331C5.93719 6.74273 6.63957 6 7.53014 6H16.4699C17.3604 6 18.0628 6.74273 17.9955 7.61331L17.8117 9.99197C17.6796 11.7019 17.1011 13.3498 16.132 14.7773L15.5312 15.6622C14.9638 16.4979 14.0077 17 12.9838 17H11.0162C9.99228 17 9.03617 16.4979 8.46881 15.6622L7.86803 14.7773C6.89885 13.3498 6.32041 11.7019 6.18827 9.99197L6.00446 7.61331Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M12 17V22\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M11 9H13\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SVG_HAND_APPROVAL: const u8[:] = "<path d=\"M52.5305 32.6557V24.8463C52.5305 22.1016 54.7555 19.8766 57.5001 19.8766C60.2448 19.8766 62.4698 22.1016 62.4698 24.8463V42.027C62.4698 53.3194 53.3154 62.4735 42.0233 62.4735H34.2388M22.7127 39.7552L15.94 31.8537C14.8314 30.5602 13.2129 29.8159 11.5094 29.8159H11.1235C8.11379 29.8159 5.67395 35.2655 5.67395 35.2655C5.67395 36.3412 5.99241 37.393 6.58919 38.2881L16.4118 53.0221C20.3482 58.9269 26.9753 62.4735 34.0719 62.4735\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M52.534 24.1378V16.3284C52.534 13.5837 50.3091 11.3588 47.5644 11.3588C44.8197 11.3588 42.5948 13.5837 42.5948 16.3284V29.8174\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M42.5958 29.8198V10.6513C42.5958 7.90661 40.3708 5.68163 37.6262 5.68163C34.8815 5.68163 32.6565 7.90661 32.6565 10.6513V28.4\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M32.6576 28.3975V16.3284C32.6576 13.5837 30.4326 11.3588 27.6879 11.3588C24.9433 11.3588 22.7183 13.5837 22.7183 16.3284V39.7567\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
const SVG_FILE_DOC: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.45\"></path><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"></path><path d=\"M4 6.6h4M4 8.6h2.6\" stroke=\"currentColor\" stroke-width=\"1.1\" stroke-linecap=\"round\"></path>";
const SVG_FILE_SHEET: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.45\"></path><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"></path><rect x=\"3.4\" y=\"5.6\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"6.3\" y=\"5.6\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"3.4\" y=\"7.8\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"6.3\" y=\"7.8\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect>";
const SVG_REDO: const u8[:] = "<path d=\"M13 6H8.5C6.01472 6 4 8.01472 4 10.5C4 12.9853 6.01472 15 8.5 15H20\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M17 12C17 12 20 14.2095 20 15C20 15.7906 17 18 17 18\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SVG_THUMB_UP: const u8[:] = "<path d=\"M7 11V19C7 19.5523 6.55228 20 6 20H4C3.44772 20 3 19.5523 3 19V12C3 11.4477 3.44772 11 4 11H7ZM7 11L10.6 4.7C11.1 3.8 12.3 3.6 13.1 4.2C13.7 4.7 13.9 5.5 13.7 6.3L12.8 10H18.4C19.8 10 20.8 11.3 20.4 12.7L18.9 18.2C18.6 19.3 17.6 20 16.5 20H9C7.9 20 7 19.1 7 18\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
const SVG_THUMB_DOWN: const u8[:] = "<path d=\"M7 13V5C7 4.44772 6.55228 4 6 4H4C3.44772 4 3 4.44772 3 5V12C3 12.5523 3.44772 13 4 13H7ZM7 13L10.6 19.3C11.1 20.2 12.3 20.4 13.1 19.8C13.7 19.3 13.9 18.5 13.7 17.7L12.8 14H18.4C19.8 14 20.8 12.7 20.4 11.3L18.9 5.8C18.6 4.7 17.6 4 16.5 4H9C7.9 4 7 4.9 7 6\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
const SVG_INSERT_ROW: const u8[:] = "<rect x=\"3\" y=\"4\" width=\"18\" height=\"16\" rx=\"2.5\" stroke=\"currentColor\" stroke-width=\"1.8\"></rect><path d=\"M3 10H21M12 13V17M10 15H14\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\"></path>";
const SVG_INSERT_COL: const u8[:] = "<rect x=\"3\" y=\"4\" width=\"18\" height=\"16\" rx=\"2.5\" stroke=\"currentColor\" stroke-width=\"1.8\"></rect><path d=\"M9 4V20M15 10V14M13 12H17\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\"></path>";

// --- Public Domain Types (1:1 parity with Rust `agent_chat_rail.rs`) ---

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

enum AgentChatRailRole {
    User,
    Assistant,
}

enum AgentChatRailFeedback {
    None,
    Up,
    Down,
}

enum RailApprovalMode {
    RequestApproval,
    ApproveEdits,
    AutoRun,
}

enum RailArtifactKind {
    Sheet,
    Doc,
}

struct RailToolStep {
    id: u8[..24] = [],
    icon: kui::ProIcon = kui::ProIcon.Globe,
    label: u8[..96] = [],
    duration: u8[..16] = [],
    done: bool = true,
}

struct RailArtifactChip {
    id: u8[..40] = [],
    name: u8[..40] = [],
    kind: RailArtifactKind = RailArtifactKind.Sheet,
}

struct RailChatMessage {
    id: u8[..32] = [],
    role: AgentChatRailRole = AgentChatRailRole.User,
    has_timestamp: bool = false,
    timestamp: u8[..24] = [],
    has_tool_summary: bool = false,
    tool_summary: u8[..48] = [],
    tools_open: bool = false,
    tools: RailToolStep[..4] = [],
    paragraphs: u8[..320][..3] = [],
    artifacts: RailArtifactChip[..3] = [],
    feedback: AgentChatRailFeedback = AgentChatRailFeedback.None,
}

struct RailThreadEntry {
    id: u8[..32] = [],
    title: u8[..64] = [],
    has_project: bool = false,
    project: ProjectFilter = ProjectFilter.All,
    pinned: bool = false,
}

enum AgentChatRailEvent {
    Navigate { label: u8[..64] },
    SelectProject { filter: ProjectFilter },
    SelectThread { thread_id: u8[..32] },
    SendMessage {
        text: u8[..256],
        model: u8[..32],
        attachments: u8[..40][..4],
    },
    StopGeneration,
    SelectModel { model: u8[..32] },
    SelectApproval { mode: RailApprovalMode },
    OpenArtifact { id: u8[..40] },
    CopyMessage { message_id: u8[..32] },
    Regenerate { message_id: u8[..32] },
    Feedback {
        message_id: u8[..32],
        feedback: AgentChatRailFeedback,
    },
}

enum DragColumn {
    None,
    ChatSidebar,
    ArtifactPanel,
}

enum ComposerPopover {
    None,
    Add,
    Approval,
    Model,
}

enum ArtifactSlot {
    FabricCsv,
    SourcesMd,
    NewTab,
}

struct SheetRow {
    cells: u8[..48][4] = [[], [], [], []],
}

struct SheetSnapshot {
    rows: SheetRow[..16] = [],
    bold_bits: u64 = 15,
}

struct AgentChatRailScreen {
    id_str: const u8[:] = "agent-chat-rail",
    standalone: bool = false,
    workspace: u8[..32] = [],
    user_name: u8[..48] = [],
    loading: bool = false,
    empty: bool = false,
    rail_section: RailSection = RailSection.Chats,
    unread_notifications: bool = true,
    ws_menu_open: bool = false,
    ws_cursor: i64 = 0,
    notif_open: bool = false,
    account_menu_open: bool = false,
    project_filter: ProjectFilter = ProjectFilter.All,
    project_menu_open: bool = false,
    project_cursor: i64 = 0,
    expanded_projects: bool[4] = [true, false, false, false],
    threads: RailThreadEntry[..12] = [],
    active_thread_id: u8[..32] = [],
    messages: RailChatMessage[..12] = [],
    copied_msg_id: u8[..32] = [],
    composer_editor: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.InlineMulti, .. },
    composer_popover: ComposerPopover = ComposerPopover.None,
    last_composer_popover: ComposerPopover = ComposerPopover.Model,
    active_model: u8[..32] = [],
    approval_mode: RailApprovalMode = RailApprovalMode.RequestApproval,
    attachments: u8[..40][..4] = [],
    streaming: bool = false,
    dictating: bool = false,
    search_open: bool = false,
    search_cursor: i64 = 0,
    search_editor: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Single, .. },
    chat_col_width: f32 = 226.0,
    chat_col_collapsed: bool = false,
    panel_open: bool = true,
    panel_width: f32 = 318.0,
    artifact_tabs: ArtifactSlot[..6] = [],
    active_artifact_tab: i64 = 0,
    sheet_rows: SheetRow[..16] = [],
    sheet_bold_bits: u64 = 15,
    sheet_undo_stack: SheetSnapshot[..8] = [],
    sheet_redo_stack: SheetSnapshot[..8] = [],
    selected_row: i64 = 1,
    selected_col: i64 = 0,
    formula_editor: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Single, .. },
    formula_dirty: bool = false,
    formula_before: u8[..48] = [],
    source_checks: bool[3] = [true, true, false],
    drag_col: DragColumn = DragColumn.None,
    drag_start_x: f32 = 0.0,
    drag_start_w: f32 = 0.0,
    mobile_drawer_open: bool = false,
    mobile_artifacts_open: bool = false,
    started_at: f64 = -1.0,
    editors_init: bool = false,
    toast_timer: kui::ProToastTimer = kui::ProToastTimer { .. },
    toast_msg: u8[..64] = [],
    events: AgentChatRailEvent[..16] = [],
}

// --- Fixed-capacity UTF-8 buffer & string helpers ---

fn copy_utf8_len(s: const u8[:], cap: i64) -> i64 {
    var n = min(s.len, cap);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    n
}

fn set16(dst: u8[..16]&, s: const u8[:]) { dst.clear(); let n = copy_utf8_len(s, 16); if n > 0 { dst.append(s[0..n]); } }
fn set24(dst: u8[..24]&, s: const u8[:]) { dst.clear(); let n = copy_utf8_len(s, 24); if n > 0 { dst.append(s[0..n]); } }
fn set32(dst: u8[..32]&, s: const u8[:]) { dst.clear(); let n = copy_utf8_len(s, 32); if n > 0 { dst.append(s[0..n]); } }
fn set40(dst: u8[..40]&, s: const u8[:]) { dst.clear(); let n = copy_utf8_len(s, 40); if n > 0 { dst.append(s[0..n]); } }
fn set48(dst: u8[..48]&, s: const u8[:]) { dst.clear(); let n = copy_utf8_len(s, 48); if n > 0 { dst.append(s[0..n]); } }
fn set64(dst: u8[..64]&, s: const u8[:]) { dst.clear(); let n = copy_utf8_len(s, 64); if n > 0 { dst.append(s[0..n]); } }
fn set96(dst: u8[..96]&, s: const u8[:]) { dst.clear(); let n = copy_utf8_len(s, 96); if n > 0 { dst.append(s[0..n]); } }
fn set256(dst: u8[..256]&, s: const u8[:]) { dst.clear(); let n = copy_utf8_len(s, 256); if n > 0 { dst.append(s[0..n]); } }
fn set320(dst: u8[..320]&, s: const u8[:]) { dst.clear(); let n = copy_utf8_len(s, 320); if n > 0 { dst.append(s[0..n]); } }

fn buf16(s: const u8[:]) -> u8[..16] { var b: u8[..16] = []; set16(b, s); b }
fn buf24(s: const u8[:]) -> u8[..24] { var b: u8[..24] = []; set24(b, s); b }
fn buf32(s: const u8[:]) -> u8[..32] { var b: u8[..32] = []; set32(b, s); b }
fn buf40(s: const u8[:]) -> u8[..40] { var b: u8[..40] = []; set40(b, s); b }
fn buf48(s: const u8[:]) -> u8[..48] { var b: u8[..48] = []; set48(b, s); b }
fn buf64(s: const u8[:]) -> u8[..64] { var b: u8[..64] = []; set64(b, s); b }
fn buf96(s: const u8[:]) -> u8[..96] { var b: u8[..96] = []; set96(b, s); b }
fn buf256(s: const u8[:]) -> u8[..256] { var b: u8[..256] = []; set256(b, s); b }
fn buf320(s: const u8[:]) -> u8[..320] { var b: u8[..320] = []; set320(b, s); b }

fn trim_ws(s: const u8[:]) -> const u8[:] {
    var a: i64 = 0;
    var b: i64 = s.len;
    while a < b && (s[a] == ' ' || s[a] == '\t' || s[a] == '\r' || s[a] == '\n') { a += 1; }
    while b > a && (s[b - 1] == ' ' || s[b - 1] == '\t' || s[b - 1] == '\r' || s[b - 1] == '\n') { b -= 1; }
    s[a..b]
}

fn cmp_bytes(a: const u8[:], b: const u8[:]) -> i64 {
    let n = min(a.len, b.len);
    for i in 0..n {
        if a[i] < b[i] { return -1; }
        if a[i] > b[i] { return 1; }
    }
    if a.len < b.len { return -1; }
    if a.len > b.len { return 1; }
    0
}

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn emit_event(s: AgentChatRailScreen&, ev: AgentChatRailEvent) {
    if s.events.len >= 16 {
        for i in 1..s.events.len {
            s.events[i - 1] = s.events[i];
        }
        s.events[15] = ev;
    } else {
        s.events.push(ev);
    }
}

fn take_events(s: AgentChatRailScreen&) -> AgentChatRailEvent[..16] {
    let out = s.events;
    s.events.clear();
    out
}

fn trigger_toast(s: AgentChatRailScreen&, ui: kui_ui::Ui&, msg: const u8[:]) {
    set64(s.toast_msg, msg);
    s.toast_timer.started = kui_ui::now_secs();
    s.toast_timer.paused = 0.0;
    s.toast_timer.hover_start = -1.0;
    ui.request_animation_frame();
}

// --- Enum Labels & Metadata ---

fn rail_section_label(sec: RailSection, ui: const kui_ui::Ui&) -> const u8[:] {
    match sec {
        Chats => kui::tr(ui, "Chats", "对话"),
        Tasks => kui::tr(ui, "Tasks", "任务"),
        Runs => kui::tr(ui, "Runs", "运行"),
        Folders => kui::tr(ui, "Folders", "文件夹"),
        Integrations => kui::tr(ui, "Integrations", "集成"),
    }
}

fn rail_section_all() -> RailSection[5] {
    [
        RailSection.Chats,
        RailSection.Tasks,
        RailSection.Runs,
        RailSection.Folders,
        RailSection.Integrations,
    ]
}

fn rail_section_index(sec: RailSection) -> i64 {
    match sec {
        Chats => 0,
        Tasks => 1,
        Runs => 2,
        Folders => 3,
        Integrations => 4,
    }
}

fn project_filter_label(pf: ProjectFilter, ui: const kui_ui::Ui&) -> const u8[:] {
    match pf {
        All => kui::tr(ui, "All projects", "全部项目"),
        SummerCollection => "Summer collection",
        Brand => "Brand",
        Hiring => "Hiring",
        Research => "Research",
    }
}

fn project_filter_label_en(pf: ProjectFilter) -> const u8[:] {
    match pf {
        All => "All projects",
        SummerCollection => "Summer collection",
        Brand => "Brand",
        Hiring => "Hiring",
        Research => "Research",
    }
}

fn project_filter_all() -> ProjectFilter[5] {
    [
        ProjectFilter.All,
        ProjectFilter.SummerCollection,
        ProjectFilter.Brand,
        ProjectFilter.Hiring,
        ProjectFilter.Research,
    ]
}

fn project_filter_index(pf: ProjectFilter) -> i64 {
    match pf {
        All => 0,
        SummerCollection => 1,
        Brand => 2,
        Hiring => 3,
        Research => 4,
    }
}

fn approval_mode_label(mode: RailApprovalMode, ui: const kui_ui::Ui&) -> const u8[:] {
    match mode {
        RequestApproval => kui::tr(ui, "Request approval", "请求审批"),
        ApproveEdits => kui::tr(ui, "Approve safe edits", "批准安全编辑"),
        AutoRun => kui::tr(ui, "Auto-run searches", "自动执行检索"),
    }
}

fn approval_mode_index(mode: RailApprovalMode) -> i64 {
    match mode {
        RequestApproval => 0,
        ApproveEdits => 1,
        AutoRun => 2,
    }
}

fn artifact_slot_id(slot: ArtifactSlot) -> const u8[:] {
    match slot {
        FabricCsv => "fabric-comparison.csv",
        SourcesMd => "sources.md",
        NewTab => "new-tab",
    }
}

fn artifact_slot_title(slot: ArtifactSlot, ui: const kui_ui::Ui&) -> const u8[:] {
    match slot {
        FabricCsv => "fabric-comparison.csv",
        SourcesMd => "sources.md",
        NewTab => kui::tr(ui, "New tab", "新标签页"),
    }
}

fn artifact_slot_icon(slot: ArtifactSlot) -> kui::ProIcon {
    match slot {
        FabricCsv => kui::ProIcon.ClipboardDoc,
        SourcesMd => kui::ProIcon.PageDoc,
        NewTab => kui::ProIcon.Globe,
    }
}

fn artifact_slot_index(slot: ArtifactSlot) -> i64 {
    match slot {
        FabricCsv => 0,
        SourcesMd => 1,
        NewTab => 2,
    }
}

fn composer_popover_index(pop: ComposerPopover) -> i64 {
    match pop {
        None => 0,
        Add => 1,
        Approval => 2,
        Model => 3,
    }
}

// --- Constructors for Domain Records ---

fn tool_step_new(
    id: const u8[:],
    icon: kui::ProIcon,
    label: const u8[:],
    duration: const u8[:],
    done: bool,
) -> RailToolStep {
    RailToolStep {
        id: buf24(id),
        icon: icon,
        label: buf96(label),
        duration: buf16(duration),
        done: done,
    }
}

fn artifact_chip_new(id: const u8[:], name: const u8[:], kind: RailArtifactKind) -> RailArtifactChip {
    RailArtifactChip {
        id: buf40(id),
        name: buf40(name),
        kind: kind,
    }
}

fn message_user(id: const u8[:], text: const u8[:]) -> RailChatMessage {
    var m = RailChatMessage {
        id: buf32(id),
        role: AgentChatRailRole.User,
        ..
    };
    m.paragraphs.push(buf320(text));
    m
}

fn message_assistant(
    id: const u8[:],
    timestamp: const u8[:],
    p0: const u8[:],
    p1: const u8[:] = "",
) -> RailChatMessage {
    var m = RailChatMessage {
        id: buf32(id),
        role: AgentChatRailRole.Assistant,
        has_timestamp: timestamp.len > 0,
        timestamp: buf24(timestamp),
        ..
    };
    if p0.len > 0 { m.paragraphs.push(buf320(p0)); }
    if p1.len > 0 { m.paragraphs.push(buf320(p1)); }
    m
}

fn make_sheet_row(c0: const u8[:], c1: const u8[:], c2: const u8[:], c3: const u8[:]) -> SheetRow {
    SheetRow {
        cells: [buf48(c0), buf48(c1), buf48(c2), buf48(c3)],
    }
}

fn default_threads() -> RailThreadEntry[..12] {
    var out: RailThreadEntry[..12] = [];
    out.push(RailThreadEntry { id: buf32("tone-of-voice"), title: buf64("Tone of voice, in five rules"), has_project: false, project: ProjectFilter.All, pinned: true });
    out.push(RailThreadEntry { id: buf32("best-fabric"), title: buf64("Best fabric for a summer overshirt"), has_project: true, project: ProjectFilter.SummerCollection, pinned: false });
    out.push(RailThreadEntry { id: buf32("colour-names"), title: buf64("Colour names for the linen line"), has_project: true, project: ProjectFilter.SummerCollection, pinned: false });
    out.push(RailThreadEntry { id: buf32("size-chart"), title: buf64("Size chart for relaxed fits"), has_project: true, project: ProjectFilter.SummerCollection, pinned: false });
    out.push(RailThreadEntry { id: buf32("brand-typography"), title: buf64("Tone & typography guide"), has_project: true, project: ProjectFilter.Brand, pinned: false });
    out.push(RailThreadEntry { id: buf32("textile-sourcer"), title: buf64("Senior textile sourcer"), has_project: true, project: ProjectFilter.Hiring, pinned: false });
    out.push(RailThreadEntry { id: buf32("mill-lead-times"), title: buf64("Portuguese mill lead times"), has_project: true, project: ProjectFilter.Research, pinned: false });
    out.push(RailThreadEntry { id: buf32("packing-lisbon"), title: buf64("Packing list for Lisbon"), has_project: false, project: ProjectFilter.All, pinned: false });
    out.push(RailThreadEntry { id: buf32("reply-agency"), title: buf64("Reply to the agency"), has_project: false, project: ProjectFilter.All, pinned: false });
    out
}

fn default_fabric_messages() -> RailChatMessage[..12] {
    var a1 = message_assistant(
        "rail-a-1",
        "9:04 AM",
        "Linen breathes best – it pulls moisture off the skin and dries fast, which is why it feels cool on a hot day. The trade-off is creasing: a pure linen overshirt looks lived-in after an hour.",
        "For an overshirt I'd take a linen-cotton blend around 55/45 at 160–180 gsm: it keeps most of the coolness, creases far less and is soft from the first wear. Pure linen if the relaxed look is the point; seersucker if it has to look sharp all day.",
    );
    a1.has_tool_summary = true;
    a1.tool_summary = buf48("Ran 3 tools · 3.1s");
    a1.tools.push(tool_step_new("tool-1", kui::ProIcon.Globe, "Searched web: linen vs cotton blend gsm summer overshirt", "1.1s", true));
    a1.tools.push(tool_step_new("tool-2", kui::ProIcon.PageDoc, "Read 4 textile mill specification sheets", "1.2s", true));
    a1.tools.push(tool_step_new("tool-3", kui::ProIcon.ClipboardDoc, "Wrote fabric-comparison.csv and sources.md", "0.8s", true));
    a1.artifacts.push(artifact_chip_new("fabric-comparison.csv", "fabric-comparison.csv", RailArtifactKind.Sheet));
    a1.artifacts.push(artifact_chip_new("sources.md", "sources.md", RailArtifactKind.Doc));

    var a2 = message_assistant(
        "rail-a-2",
        "9:08 AM",
        "Go a little heavier than a shirt: 180–200 gsm. It hangs straight when it's open, doesn't cling to the T-shirt underneath and still breathes – under 160 gsm it starts to look like a shirt you forgot to button.",
    );
    a2.has_tool_summary = true;
    a2.tool_summary = buf48("Ran 1 tool · 1.2s");
    a2.tools.push(tool_step_new("tool-4", kui::ProIcon.Globe, "Searched web: overshirt gsm open drape over t-shirt", "1.2s", true));

    var out: RailChatMessage[..12] = [];
    out.push(message_user("rail-u-1", "What's the best fabric for a summer overshirt – linen, cotton or a blend?"));
    out.push(a1);
    out.push(message_user("rail-u-2", "Which weight for a shirt you can wear open over a T-shirt?"));
    out.push(a2);
    out
}

fn default_sheet_rows() -> SheetRow[..16] {
    var rows: SheetRow[..16] = [];
    rows.push(make_sheet_row("Fabric", "Weight (gsm)", "Breathes", "Creases"));
    rows.push(make_sheet_row("Linen", "150–190", "Best", "A lot"));
    rows.push(make_sheet_row("Linen-cotton 55/45", "160–180", "Very well", "Some"));
    rows.push(make_sheet_row("Cotton poplin", "110–130", "Well", "Little"));
    rows.push(make_sheet_row("Cotton seersucker", "140–160", "Very well", "Hardly"));
    rows.push(make_sheet_row("", "", "", ""));
    rows.push(make_sheet_row("", "", "", ""));
    rows.push(make_sheet_row("", "", "", ""));
    rows.push(make_sheet_row("", "", "", ""));
    rows
}

fn sync_formula_editor(s: AgentChatRailScreen&) {
    let r = s.selected_row;
    let c = s.selected_col;
    if r >= 0 && r < s.sheet_rows.len && c >= 0 && c < 4 {
        s.formula_editor.set_text(s.sheet_rows[r].cells[c]);
    } else {
        s.formula_editor.set_text("");
    }
    s.formula_dirty = false;
}

// --- Public Screen Constructor & Builders ---

fn new(id: const u8[:] = "agent-chat-rail") -> AgentChatRailScreen {
    let base = kui_ui::eid_hash(id);
    var tabs: ArtifactSlot[..6] = [];
    tabs.push(ArtifactSlot.FabricCsv);
    tabs.push(ArtifactSlot.SourcesMd);

    var s = AgentChatRailScreen {
        id_str: id,
        standalone: false,
        workspace: buf32("Fieldwork"),
        user_name: buf48("Alex Morgan"),
        loading: false,
        empty: false,
        rail_section: RailSection.Chats,
        unread_notifications: true,
        ws_menu_open: false,
        ws_cursor: 0,
        notif_open: false,
        account_menu_open: false,
        project_filter: ProjectFilter.All,
        project_menu_open: false,
        project_cursor: 0,
        expanded_projects: [true, false, false, false],
        threads: default_threads(),
        active_thread_id: buf32("best-fabric"),
        messages: default_fabric_messages(),
        copied_msg_id: [],
        composer_editor: kui::Editor {
            id: key(base, "rcmp-editor"),
            mode: kui::InputMode.InlineMulti,
            placeholder: "Ask anything – it searches the web",
            ..
        },
        composer_popover: ComposerPopover.None,
        last_composer_popover: ComposerPopover.Model,
        active_model: buf32("Auto"),
        approval_mode: RailApprovalMode.RequestApproval,
        attachments: [],
        streaming: false,
        dictating: false,
        search_open: false,
        search_cursor: 0,
        search_editor: kui::Editor {
            id: key(base, "cmd-search-editor"),
            mode: kui::InputMode.Single,
            placeholder: "Search chats and projects...",
            ..
        },
        chat_col_width: 226.0,
        chat_col_collapsed: false,
        panel_open: true,
        panel_width: 318.0,
        artifact_tabs: tabs,
        active_artifact_tab: 0,
        sheet_rows: default_sheet_rows(),
        sheet_bold_bits: 15,
        sheet_undo_stack: [],
        sheet_redo_stack: [],
        selected_row: 1,
        selected_col: 0,
        formula_editor: kui::Editor {
            id: key(base, "sh-formula-input"),
            mode: kui::InputMode.Single,
            placeholder: "",
            ..
        },
        formula_dirty: false,
        formula_before: [],
        source_checks: [true, true, false],
        drag_col: DragColumn.None,
        drag_start_x: 0.0,
        drag_start_w: 0.0,
        mobile_drawer_open: false,
        mobile_artifacts_open: false,
        started_at: -1.0,
        editors_init: true,
        toast_timer: kui::ProToastTimer { .. },
        toast_msg: [],
        events: [],
    };
    s.sync_formula_editor();
    s
}

fn with_standalone(s_in: AgentChatRailScreen, standalone: bool) -> AgentChatRailScreen {
    var s = s_in;
    s.standalone = standalone;
    s
}

fn with_workspace(s_in: AgentChatRailScreen, workspace: const u8[:]) -> AgentChatRailScreen {
    var s = s_in;
    set32(s.workspace, workspace);
    s
}

fn with_user(s_in: AgentChatRailScreen, name: const u8[:]) -> AgentChatRailScreen {
    var s = s_in;
    set48(s.user_name, name);
    s
}

fn with_loading(s_in: AgentChatRailScreen, loading: bool) -> AgentChatRailScreen {
    var s = s_in;
    s.loading = loading;
    s
}

fn with_empty(s_in: AgentChatRailScreen, empty: bool) -> AgentChatRailScreen {
    var s = s_in;
    s.empty = empty;
    s
}

fn with_messages(s_in: AgentChatRailScreen, msgs: const RailChatMessage[:]) -> AgentChatRailScreen {
    var s = s_in;
    s.messages.clear();
    let n = min(msgs.len, 12);
    for i in 0..n {
        s.messages.push(msgs[i]);
    }
    s
}

fn with_model(s_in: AgentChatRailScreen, model: const u8[:]) -> AgentChatRailScreen {
    var s = s_in;
    set32(s.active_model, model);
    s
}

// --- Public Getters ---

fn is_loading(s: const AgentChatRailScreen&) -> bool {
    s.loading
}

fn is_empty(s: const AgentChatRailScreen&) -> bool {
    s.empty && !s.loading
}

fn project_filter(s: const AgentChatRailScreen&) -> ProjectFilter {
    s.project_filter
}

fn active_thread_id(s: const AgentChatRailScreen&) -> const u8[:] {
    s.active_thread_id
}

fn messages(s: const AgentChatRailScreen&) -> const RailChatMessage[:] {
    s.messages
}

fn visible_threads(s: const AgentChatRailScreen&) -> RailThreadEntry[..12] {
    var out: RailThreadEntry[..12] = [];
    if s.empty && !s.loading {
        return out;
    }
    if s.project_filter == ProjectFilter.All {
        for i in 0..s.threads.len {
            out.push(s.threads[i]);
        }
        return out;
    }
    for i in 0..s.threads.len {
        let t = s.threads[i];
        if t.has_project && t.project == s.project_filter {
            out.push(t);
        }
    }
    out
}

fn selected_sheet_cell(s: const AgentChatRailScreen&) -> u8[..8], u8[..48] {
    let r = max(0, s.selected_row);
    let c = min(3, max(0, s.selected_col));
    let letters: (const u8[:])[4] = ["A", "B", "C", "D"];
    var ref_buf: u8[..8] = [];
    let ref_s = str(letters[c], r + 1);
    let rn = copy_utf8_len(ref_s, 8);
    if rn > 0 { ref_buf.append(ref_s[0..rn]); }

    var val_buf: u8[..48] = [];
    if r < s.sheet_rows.len {
        set48(val_buf, s.sheet_rows[r].cells[c]);
    }
    return ref_buf, val_buf;
}

// --- Public Mutators ---

fn set_loading(s: AgentChatRailScreen&, loading: bool) {
    s.loading = loading;
}

fn set_empty(s: AgentChatRailScreen&, empty: bool) {
    s.empty = empty;
}

fn select_project(s: AgentChatRailScreen&, filter: ProjectFilter) {
    s.project_filter = filter;
    s.project_menu_open = false;
    s.emit_event(AgentChatRailEvent.SelectProject { filter: filter });
    s.emit_event(AgentChatRailEvent.Navigate { label: buf64(project_filter_label_en(filter)) });
}

fn select_thread(s: AgentChatRailScreen&, thread_id: const u8[:]) {
    var found_idx: i64 = -1;
    for i in 0..s.threads.len {
        if s.threads[i].id == thread_id {
            found_idx = i;
            break;
        }
    }
    if found_idx < 0 { return; }
    let entry = s.threads[found_idx];
    s.empty = false;
    set32(s.active_thread_id, entry.id);
    if entry.id == "best-fabric" {
        s.messages = default_fabric_messages();
    } else {
        s.messages.clear();
        s.messages.push(message_user(str("msg-u-", entry.id), entry.title));
        var reply = message_assistant(
            str("msg-a-", entry.id),
            "9:14 AM",
            str("Pulled the latest project notes and web references for \"", entry.title, "\"."),
        );
        reply.has_tool_summary = true;
        reply.tool_summary = buf48("Ran 2 tools · 1.8s");
        reply.tools.push(tool_step_new("switch-t1", kui::ProIcon.Globe, str("Searched web context for ", entry.title), "1.1s", true));
        reply.tools.push(tool_step_new("switch-t2", kui::ProIcon.PageDoc, "Synced sources.md in workspace", "0.7s", true));
        reply.artifacts.push(artifact_chip_new("sources.md", "sources.md", RailArtifactKind.Doc));
        s.messages.push(reply);
    }
    s.mobile_drawer_open = false;
    s.emit_event(AgentChatRailEvent.SelectThread { thread_id: entry.id });
    s.emit_event(AgentChatRailEvent.Navigate { label: entry.title });
}

fn open_artifact(s: AgentChatRailScreen&, art_key: const u8[:]) {
    let slot = if art_key == "fabric-comparison.csv" {
        ArtifactSlot.FabricCsv
    } else if art_key == "sources.md" {
        ArtifactSlot.SourcesMd
    } else {
        ArtifactSlot.NewTab
    };

    var existing: i64 = -1;
    for i in 0..s.artifact_tabs.len {
        if s.artifact_tabs[i] == slot {
            existing = i;
            break;
        }
    }
    if existing >= 0 {
        s.active_artifact_tab = existing;
    } else if s.active_artifact_tab >= 0 && s.active_artifact_tab < s.artifact_tabs.len
        && s.artifact_tabs[s.active_artifact_tab] == ArtifactSlot.NewTab
        && slot != ArtifactSlot.NewTab
    {
        s.artifact_tabs[s.active_artifact_tab] = slot;
    } else if s.artifact_tabs.len < 6 {
        s.artifact_tabs.push(slot);
        s.active_artifact_tab = s.artifact_tabs.len - 1;
    } else {
        s.artifact_tabs[s.artifact_tabs.len - 1] = slot;
        s.active_artifact_tab = s.artifact_tabs.len - 1;
    }
    s.panel_open = true;
    s.emit_event(AgentChatRailEvent.OpenArtifact { id: buf40(artifact_slot_id(slot)) });
}

fn close_artifact_tab(s: AgentChatRailScreen&, index: i64) {
    if index < 0 || index >= s.artifact_tabs.len { return; }
    for i in (index + 1)..s.artifact_tabs.len {
        s.artifact_tabs[i - 1] = s.artifact_tabs[i];
    }
    s.artifact_tabs.resize(s.artifact_tabs.len - 1);
    if s.artifact_tabs.len == 0 {
        s.artifact_tabs.push(ArtifactSlot.FabricCsv);
        s.active_artifact_tab = 0;
        s.panel_open = false;
        s.mobile_artifacts_open = false;
    } else if s.active_artifact_tab >= s.artifact_tabs.len {
        s.active_artifact_tab = s.artifact_tabs.len - 1;
    }
}

fn push_sheet_undo(s: AgentChatRailScreen&) {
    let snap = SheetSnapshot {
        rows: s.sheet_rows,
        bold_bits: s.sheet_bold_bits,
    };
    if s.sheet_undo_stack.len >= 8 {
        for i in 1..s.sheet_undo_stack.len {
            s.sheet_undo_stack[i - 1] = s.sheet_undo_stack[i];
        }
        s.sheet_undo_stack[7] = snap;
    } else {
        s.sheet_undo_stack.push(snap);
    }
    s.sheet_redo_stack.clear();
}

fn sheet_row_is_blank(row: const SheetRow&) -> bool {
    row.cells[0].len == 0 && row.cells[1].len == 0 && row.cells[2].len == 0 && row.cells[3].len == 0
}

fn sort_sheet(s: AgentChatRailScreen&, ascending: bool) {
    if s.sheet_rows.len <= 2 { return; }
    s.push_sheet_undo();
    let col = min(3, max(0, s.selected_col));
    let header = s.sheet_rows[0];
    var non_empty: SheetRow[..16] = [];
    var blanks: SheetRow[..16] = [];
    for i in 1..s.sheet_rows.len {
        if sheet_row_is_blank(s.sheet_rows[i]) {
            blanks.push(s.sheet_rows[i]);
        } else {
            non_empty.push(s.sheet_rows[i]);
        }
    }
    // Stable insertion sort on non-empty data rows by `col`.
    for i in 1..non_empty.len {
        let cur = non_empty[i];
        var j = i;
        while j > 0 {
            let ord = cmp_bytes(non_empty[j - 1].cells[col], cur.cells[col]);
            let swap_needed = if ascending { ord > 0 } else { ord < 0 };
            if !swap_needed { break; }
            non_empty[j] = non_empty[j - 1];
            j -= 1;
        }
        non_empty[j] = cur;
    }
    s.sheet_rows.clear();
    s.sheet_rows.push(header);
    for i in 0..non_empty.len { s.sheet_rows.push(non_empty[i]); }
    for i in 0..blanks.len { s.sheet_rows.push(blanks[i]); }
    s.sync_formula_editor();
}

fn cell_is_bold(s: const AgentChatRailScreen&, r: i64, c: i64) -> bool {
    if r < 0 || r >= 16 || c < 0 || c >= 4 { return false; }
    let shift = (r * 4 + c) as u64;
    ((s.sheet_bold_bits >> shift) & 1) == 1
}

fn toggle_cell_bold(s: AgentChatRailScreen&) {
    let r = s.selected_row;
    let c = s.selected_col;
    if r < 0 || r >= 16 || c < 0 || c >= 4 { return; }
    s.push_sheet_undo();
    let shift = (r * 4 + c) as u64;
    s.sheet_bold_bits = s.sheet_bold_bits ^ ((1 as u64) << shift);
}

fn sheet_undo(s: AgentChatRailScreen&) -> bool {
    if s.sheet_undo_stack.len == 0 { return false; }
    let prev = s.sheet_undo_stack[s.sheet_undo_stack.len - 1];
    s.sheet_undo_stack.resize(s.sheet_undo_stack.len - 1);
    let cur = SheetSnapshot {
        rows: s.sheet_rows,
        bold_bits: s.sheet_bold_bits,
    };
    if s.sheet_redo_stack.len >= 8 {
        for i in 1..s.sheet_redo_stack.len {
            s.sheet_redo_stack[i - 1] = s.sheet_redo_stack[i];
        }
        s.sheet_redo_stack[7] = cur;
    } else {
        s.sheet_redo_stack.push(cur);
    }
    s.sheet_rows = prev.rows;
    s.sheet_bold_bits = prev.bold_bits;
    if s.selected_row >= s.sheet_rows.len {
        s.selected_row = max(0, s.sheet_rows.len - 1);
    }
    s.sync_formula_editor();
    true
}

fn sheet_redo(s: AgentChatRailScreen&) -> bool {
    if s.sheet_redo_stack.len == 0 { return false; }
    let next = s.sheet_redo_stack[s.sheet_redo_stack.len - 1];
    s.sheet_redo_stack.resize(s.sheet_redo_stack.len - 1);
    let cur = SheetSnapshot {
        rows: s.sheet_rows,
        bold_bits: s.sheet_bold_bits,
    };
    if s.sheet_undo_stack.len >= 8 {
        for i in 1..s.sheet_undo_stack.len {
            s.sheet_undo_stack[i - 1] = s.sheet_undo_stack[i];
        }
        s.sheet_undo_stack[7] = cur;
    } else {
        s.sheet_undo_stack.push(cur);
    }
    s.sheet_rows = next.rows;
    s.sheet_bold_bits = next.bold_bits;
    if s.selected_row >= s.sheet_rows.len {
        s.selected_row = max(0, s.sheet_rows.len - 1);
    }
    s.sync_formula_editor();
    true
}

fn sheet_insert_row(s: AgentChatRailScreen&) {
    if s.sheet_rows.len >= 16 { return; }
    s.push_sheet_undo();
    let insert_at = min(s.sheet_rows.len, max(1, s.selected_row));
    s.sheet_rows.push(make_sheet_row("", "", "", ""));
    var i = s.sheet_rows.len - 1;
    while i > insert_at {
        s.sheet_rows[i] = s.sheet_rows[i - 1];
        i -= 1;
    }
    s.sheet_rows[insert_at] = make_sheet_row("", "", "", "");
    s.sync_formula_editor();
}

fn sheet_clear_cell(s: AgentChatRailScreen&) {
    let r = s.selected_row;
    let c = s.selected_col;
    if r > 0 && r < s.sheet_rows.len && c >= 0 && c < 4 && s.sheet_rows[r].cells[c].len > 0 {
        s.push_sheet_undo();
        s.sheet_rows[r].cells[c].clear();
        s.sync_formula_editor();
    }
}

fn sheet_set_cell(s: AgentChatRailScreen&, r: i64, c: i64, text: const u8[:]) {
    if r < 0 || r >= s.sheet_rows.len || c < 0 || c >= 4 { return; }
    if s.sheet_rows[r].cells[c] == text { return; }
    s.push_sheet_undo();
    set48(s.sheet_rows[r].cells[c], text);
    if r == s.selected_row && c == s.selected_col {
        s.sync_formula_editor();
    }
}

fn submit_prompt(s: AgentChatRailScreen&, raw: const u8[:]) -> bool {
    let trimmed = trim_ws(raw);
    if s.loading || s.empty || (trimmed.len == 0 && s.attachments.len == 0) {
        return false;
    }
    var prompt_buf: u8[..256] = [];
    if trimmed.len == 0 {
        set256(prompt_buf, str("Attached ", s.attachments.len, " file(s)"));
    } else {
        set256(prompt_buf, trimmed);
    }

    // Keep bounded message list by sliding oldest turn pair if full.
    while s.messages.len + 2 > 12 {
        for i in 2..s.messages.len {
            s.messages[i - 2] = s.messages[i];
        }
        s.messages.resize(s.messages.len - 2);
    }

    let idx = s.messages.len + 1;
    s.messages.push(message_user(str("rail-u-", idx), prompt_buf));

    var reply = message_assistant(
        str("rail-a-", idx),
        "9:12 AM",
        str("Checked current textile specs using ", s.active_model, ": ", prompt_buf, " holds shape cleanly at 175 gsm with enzyme-washed pre-shrink."),
    );
    reply.has_tool_summary = true;
    reply.tool_summary = buf48("Ran 2 tools · 1.6s");
    reply.tools.push(tool_step_new(str("t-web-", idx), kui::ProIcon.Globe, str("Searched web: ", prompt_buf), "1.0s", true));
    reply.tools.push(tool_step_new(str("t-sheet-", idx), kui::ProIcon.ClipboardDoc, "Updated fabric-comparison.csv", "0.6s", true));
    reply.artifacts.push(artifact_chip_new("fabric-comparison.csv", "fabric-comparison.csv", RailArtifactKind.Sheet));
    s.messages.push(reply);

    let sent_att = s.attachments;
    s.attachments.clear();
    s.streaming = false;
    s.emit_event(AgentChatRailEvent.SendMessage {
        text: prompt_buf,
        model: s.active_model,
        attachments: sent_att,
    });
    true
}

fn toggle_feedback(s: AgentChatRailScreen&, message_id: const u8[:], vote: AgentChatRailFeedback) {
    for i in 0..s.messages.len {
        if s.messages[i].id == message_id {
            let next_fb = if s.messages[i].feedback == vote {
                AgentChatRailFeedback.None
            } else {
                vote
            };
            s.messages[i].feedback = next_fb;
            s.emit_event(AgentChatRailEvent.Feedback {
                message_id: s.messages[i].id,
                feedback: next_fb,
            });
            return;
        }
    }
}

// --- Visual Micro-Helpers ---

fn workspace_initial(ws: const u8[:]) -> u8[..4] {
    var out: u8[..4] = [];
    for i in 0..ws.len {
        let b = ws[i];
        if b != ' ' && b != '\t' && b != '\n' {
            if b >= 'a' && b <= 'z' {
                out.push(b - 32);
            } else if b < 0x80 {
                out.push(b);
            } else {
                let _, end = kui_ui::utf8_next(ws, i);
                let n = min(4, end - i);
                for k in 0..n { out.push(ws[i + k]); }
            }
            return out;
        }
    }
    out.push('F');
    out
}

fn rail_icon_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    icon: kui::ProIcon,
    label: const u8[:],
    size_px: f32,
    active: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(0)
        .size(size_px)
        .flex_none()
        .rounded(7.0)
        .bg(if active { p.select } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .child(kui::pro_icon(ui, icon, max(13.0, size_px * 0.52), if active { p.ink } else { p.muted }))
}

fn render_purple_pixel_avatar(ui: kui_ui::Ui&, p: kui::ProPalette) -> kui_ui::El {
    let cells: bool[9] = [true, false, true, false, true, false, true, false, true];
    var col = kui_ui::div(ui).size(14.0).flex_none().flex_col().justify_center().gap(1.5);
    for r in 0..3 {
        var row = kui_ui::div(ui).flex_row().items_center().justify_center().gap(1.5);
        for c in 0..3 {
            let on = cells[r * 3 + c];
            row = row.child(
                kui_ui::div(ui)
                    .size(2.8)
                    .rounded(0.8)
                    .bg(if on { p.purple } else { kgpui::transparent_black() })
            );
        }
        col = col.child(row);
    }
    col
}

fn render_artifact_glyph(ui: kui_ui::Ui&, kind: RailArtifactKind, size_px: f32, p: kui::ProPalette) -> kui_ui::El {
    match kind {
        Sheet => kui_ui::svg_el(ui, SVG_FILE_SHEET, size_px, 12.0, p.green),
        Doc => kui_ui::svg_el(ui, SVG_FILE_DOC, size_px, 12.0, p.blue),
    }
}

fn render_rail_icon(ui: kui_ui::Ui&, section: RailSection, color: kgpui::Hsla) -> kui_ui::El {
    match section {
        Chats => kui_ui::svg_el(ui, SVG_RAIL_CHATS, 18.0, 24.0, color),
        Tasks => kui::pro_icon(ui, kui::ProIcon.Tasks, 18.0, color),
        Runs => kui_ui::svg_el(ui, SVG_RAIL_RUNS, 18.0, 24.0, color),
        Folders => kui::pro_icon(ui, kui::ProIcon.Folder, 18.0, color),
        Integrations => kui_ui::svg_el(ui, SVG_RAIL_PLUG, 18.0, 24.0, color),
    }
}

fn render_model_lead(ui: kui_ui::Ui&, model: const u8[:], size_px: f32, p: kui::ProPalette) -> kui_ui::El, bool {
    if model == "Claude Sonnet 4.5" {
        return kui::brand_mark_el(ui, kui::BrandMark.Claude, size_px, p.ink), true;
    }
    if model == "GPT-5" {
        return kui::brand_mark_el(ui, kui::BrandMark.OpenAi, size_px, p.ink), true;
    }
    if model == "Gemini 2.5 Pro" {
        return kui::brand_mark_el(ui, kui::BrandMark.Gemini, size_px, p.ink), true;
    }
    return kui_ui::div(ui), false;
}

fn render_empty_block(ui: kui_ui::Ui&, icon: kui::ProIcon, title: const u8[:], desc: const u8[:], p: kui::ProPalette) -> kui_ui::El {
    kui_ui::div(ui)
        .w_full()
        .p(28.0)
        .flex_col()
        .items_center()
        .justify_center()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .size(40.0)
                .rounded(10.0)
                .bg(p.subtle)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, icon, 20.0, p.muted))
        )
        .child(kui_ui::text_el(ui, title).text_size(14.0).font_medium().text_color(p.ink))
        .child(kui_ui::text_el(ui, desc).max_w(300.0).text_size(13.0).text_color(p.muted).text_center())
}

fn in_handle_bounds(b: kui_ui::Bounds, x: f32, y: f32) -> bool {
    b.size.width > 0.0 && b.size.height > 0.0
        && x >= b.origin.x - 4.0 && x <= b.origin.x + b.size.width + 4.0
        && y >= b.origin.y && y <= b.origin.y + b.size.height
}

fn calc_composer_lines(text: const u8[:]) -> i64 {
    var nl_lines: i64 = 1;
    var chars: i64 = 0;
    var pos: i64 = 0;
    while pos < text.len {
        let cp, nxt = kui_ui::utf8_next(text, pos);
        pos = nxt;
        if cp == 10 { nl_lines += 1; }
        chars += 1;
    }
    let wrap_lines = (chars / 60) + 1;
    let raw = max(nl_lines, wrap_lines);
    min(7, max(2, raw))
}

fn search_matches(s: const AgentChatRailScreen&) -> i64[..7] {
    var out: i64[..7] = [];
    let q = s.search_editor.value;
    for i in 0..s.threads.len {
        if out.len >= 7 { break; }
        if q.len == 0 || kui::contains_ci(s.threads[i].title, q) {
            out.push(i);
        }
    }
    out
}

// --- Pre-Render Interaction & Input Update ---

fn ensure_editors(s: AgentChatRailScreen&, base: u64) {
    let cmp_id = key(base, "rcmp-editor");
    if s.composer_editor.id != cmp_id {
        s.composer_editor.id = cmp_id;
        s.composer_editor.mode = kui::InputMode.InlineMulti;
    }
    let srch_id = key(base, "cmd-search-editor");
    if s.search_editor.id != srch_id {
        s.search_editor.id = srch_id;
        s.search_editor.mode = kui::InputMode.Single;
    }
    let form_id = key(base, "sh-formula-input");
    if s.formula_editor.id != form_id {
        s.formula_editor.id = form_id;
        s.formula_editor.mode = kui::InputMode.Single;
        s.sync_formula_editor();
    }
    if !s.editors_init {
        s.editors_init = true;
        s.sync_formula_editor();
    }
}

fn update_interactions(s: AgentChatRailScreen&, ui: kui_ui::Ui&, base: u64, compact: bool, total_w: f32) -> bool, bool {
    let show_inline_panel = s.panel_open && total_w >= 960.0;
    if !compact { s.mobile_drawer_open = false; }
    if total_w >= 960.0 { s.mobile_artifacts_open = false; }

    // 1. Handle column drag-to-resize and double-click reset (chat sidebar & artifacts panel).
    let chat_handle = key(base, "resizer-chat-col");
    let art_handle = key(base, "resizer-artifacts");
    let chat_hb = ui.bounds_of(chat_handle);
    let art_hb = ui.bounds_of(art_handle);
    var dragging_chat = s.drag_col == DragColumn.ChatSidebar;
    var dragging_panel = s.drag_col == DragColumn.ArtifactPanel;

    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.MouseDown && ev.button == 1 {
            if !compact && !s.chat_col_collapsed && (ui.is_pressed(chat_handle) || ui.was_clicked(chat_handle) || in_handle_bounds(chat_hb, ev.x, ev.y)) {
                if ev.clicks >= 2 {
                    s.chat_col_width = 226.0;
                    s.drag_col = DragColumn.None;
                    dragging_chat = true;
                } else {
                    s.drag_col = DragColumn.ChatSidebar;
                    s.drag_start_x = ev.x;
                    s.drag_start_w = s.chat_col_width;
                    dragging_chat = true;
                }
            } else if show_inline_panel && (ui.is_pressed(art_handle) || ui.was_clicked(art_handle) || in_handle_bounds(art_hb, ev.x, ev.y)) {
                if ev.clicks >= 2 {
                    s.panel_width = 318.0;
                    s.drag_col = DragColumn.None;
                    dragging_panel = true;
                } else {
                    s.drag_col = DragColumn.ArtifactPanel;
                    s.drag_start_x = ev.x;
                    s.drag_start_w = s.panel_width;
                    dragging_panel = true;
                }
            }
        } else if s.drag_col != DragColumn.None && (ev.kind == kui_ui::UiEventKind.MouseMove || ev.kind == kui_ui::UiEventKind.MouseUp) {
            let dx = ev.x - s.drag_start_x;
            match s.drag_col {
                ChatSidebar => {
                    s.chat_col_width = if ev.cancelled { s.drag_start_w } else { min(330.0, max(184.0, s.drag_start_w + dx)) };
                    dragging_chat = true;
                },
                ArtifactPanel => {
                    s.panel_width = if ev.cancelled { s.drag_start_w } else { min(460.0, max(252.0, s.drag_start_w - dx)) };
                    dragging_panel = true;
                },
                None => {},
            }
            if ev.kind == kui_ui::UiEventKind.MouseUp || ev.cancelled {
                s.drag_col = DragColumn.None;
            }
        }
    }
    if ui.double_clicked_eid == chat_handle {
        s.chat_col_width = 226.0;
        s.drag_col = DragColumn.None;
        dragging_chat = true;
    }
    if ui.double_clicked_eid == art_handle {
        s.panel_width = 318.0;
        s.drag_col = DragColumn.None;
        dragging_panel = true;
    }
    if !ui.mouse_down_left { s.drag_col = DragColumn.None; }

    // 2. Global keyboard shortcuts (Cmd/Ctrl+K, Escape, popover cursors, search dialog nav, '/', sheet arrows, tab keys).
    let cmp_focused = ui.is_focused(s.composer_editor.id);
    let srch_focused = ui.is_focused(s.search_editor.id);
    let form_focused = ui.is_focused(s.formula_editor.id);
    var consume_escape = false;
    var consume_enter = false;

    for ev in ui.events {
        if ev.kind != kui_ui::UiEventKind.KeyDown { continue; }
        let k = ui.event_key_name(ev);

        if (ev.meta || ev.ctrl) && (k == "k" || k == "K") {
            s.search_open = !s.search_open;
            s.project_menu_open = false;
            s.ws_menu_open = false;
            s.notif_open = false;
            s.account_menu_open = false;
            s.composer_popover = ComposerPopover.None;
            if s.search_open {
                s.search_cursor = 0;
                s.search_editor.set_text("");
                ui.set_focus(s.search_editor.id, false);
            } else if srch_focused {
                ui.clear_focus();
            }
            continue;
        }

        if k == "Escape" {
            if form_focused {
                if s.formula_dirty {
                    if s.selected_row >= 0 && s.selected_row < s.sheet_rows.len {
                        set48(s.sheet_rows[s.selected_row].cells[s.selected_col], s.formula_before);
                    }
                    s.sync_formula_editor();
                }
                ui.clear_focus();
                consume_escape = true;
                continue;
            }
            if s.search_open || s.project_menu_open || s.ws_menu_open || s.notif_open
                || s.account_menu_open || s.composer_popover != ComposerPopover.None
                || s.mobile_drawer_open || s.mobile_artifacts_open
            {
                s.search_open = false;
                s.project_menu_open = false;
                s.ws_menu_open = false;
                s.notif_open = false;
                s.account_menu_open = false;
                s.composer_popover = ComposerPopover.None;
                s.mobile_drawer_open = false;
                s.mobile_artifacts_open = false;
                if srch_focused { ui.clear_focus(); }
                consume_escape = true;
                continue;
            }
            if cmp_focused {
                if s.streaming {
                    s.streaming = false;
                    s.emit_event(AgentChatRailEvent.StopGeneration);
                    consume_escape = true;
                } else if s.dictating {
                    s.dictating = false;
                    consume_escape = true;
                }
                continue;
            }
        }

        if s.search_open {
            let matches = search_matches(s);
            if matches.len > 0 {
                if k == "Down" || k == "ArrowDown" {
                    s.search_cursor = (s.search_cursor + 1) % matches.len;
                    continue;
                } else if k == "Up" || k == "ArrowUp" {
                    s.search_cursor = if s.search_cursor <= 0 { matches.len - 1 } else { s.search_cursor - 1 };
                    continue;
                } else if k == "Return" || k == "Enter" {
                    let chosen_i = matches[min(matches.len - 1, max(0, s.search_cursor))];
                    let tid = s.threads[chosen_i].id;
                    s.search_open = false;
                    ui.clear_focus();
                    s.select_thread(tid);
                    consume_enter = true;
                    continue;
                }
            }
        }

        if s.project_menu_open {
            let all_p = project_filter_all();
            if k == "Down" || k == "ArrowDown" {
                s.project_cursor = (s.project_cursor + 1) % 5;
                continue;
            } else if k == "Up" || k == "ArrowUp" {
                s.project_cursor = if s.project_cursor <= 0 { 4 } else { s.project_cursor - 1 };
                continue;
            } else if k == "Return" || k == "Enter" {
                s.select_project(all_p[min(4, max(0, s.project_cursor))]);
                consume_enter = true;
                continue;
            }
        }

        if s.ws_menu_open {
            let ws_opts: (const u8[:])[3] = ["Fieldwork", "Acme", "Northwind"];
            if k == "Down" || k == "ArrowDown" {
                s.ws_cursor = (s.ws_cursor + 1) % 3;
                continue;
            } else if k == "Up" || k == "ArrowUp" {
                s.ws_cursor = if s.ws_cursor <= 0 { 2 } else { s.ws_cursor - 1 };
                continue;
            } else if k == "Return" || k == "Enter" {
                let chosen = ws_opts[min(2, max(0, s.ws_cursor))];
                set32(s.workspace, chosen);
                s.ws_menu_open = false;
                consume_enter = true;
                s.emit_event(AgentChatRailEvent.Navigate { label: buf64(chosen) });
                continue;
            }
        }

        if k == "/" && !ev.meta && !ev.ctrl && !s.search_open && !cmp_focused && !srch_focused && !form_focused {
            ui.set_focus(s.composer_editor.id, false);
            continue;
        }

        // Spreadsheet cell keyboard navigation when a sheet cell is focused.
        if !form_focused && !cmp_focused && !srch_focused {
            let cbase = key(base, "sh-cell");
            var cell_focused = ui.is_focused(key(base, "sh-grid-scroll"));
            if !cell_focused {
                for ri in 0..s.sheet_rows.len {
                    for ci in 0..4 {
                        if ui.is_focused(kui_ui::eid_index(cbase, ri * 4 + ci)) {
                            cell_focused = true;
                            break;
                        }
                    }
                    if cell_focused { break; }
                }
            }
            if cell_focused {
                let max_r = max(0, s.sheet_rows.len - 1);
                var moved = false;
                if k == "Up" || k == "ArrowUp" { s.selected_row = max(0, s.selected_row - 1); moved = true; }
                else if k == "Down" || k == "ArrowDown" { s.selected_row = min(max_r, s.selected_row + 1); moved = true; }
                else if k == "Left" || k == "ArrowLeft" { s.selected_col = max(0, s.selected_col - 1); moved = true; }
                else if k == "Right" || k == "ArrowRight" { s.selected_col = min(3, s.selected_col + 1); moved = true; }
                if moved {
                    s.sync_formula_editor();
                    ui.set_focus(kui_ui::eid_index(cbase, s.selected_row * 4 + s.selected_col), true);
                    continue;
                }
            }

            // Artifact tab strip keyboard navigation & closing.
            let tbase = key(base, "art-tab");
            for ti in 0..s.artifact_tabs.len {
                if ui.is_focused(kui_ui::eid_index(tbase, ti)) {
                    let cnt = s.artifact_tabs.len;
                    if (k == "Left" || k == "ArrowLeft") && cnt > 1 {
                        s.active_artifact_tab = if ti == 0 { cnt - 1 } else { ti - 1 };
                        ui.set_focus(kui_ui::eid_index(tbase, s.active_artifact_tab), true);
                    } else if (k == "Right" || k == "ArrowRight") && cnt > 1 {
                        s.active_artifact_tab = (ti + 1) % cnt;
                        ui.set_focus(kui_ui::eid_index(tbase, s.active_artifact_tab), true);
                    } else if k == "Delete" || k == "Backspace" {
                        s.close_artifact_tab(ti);
                    }
                    break;
                }
            }
        }
    }

    // 3. Process live text editors (composer, command search, spreadsheet formula bar).
    if cmp_focused && !consume_escape {
        let cev = kui::edit_input(s.composer_editor, ui, false, true);
        if cev == kui::EditEvent.Submitted {
            let val = s.composer_editor.value;
            if s.submit_prompt(val) {
                s.composer_editor.set_text("");
            }
        }
    }
    if s.search_open && srch_focused && !consume_escape {
        let sev = kui::edit_input(s.search_editor, ui, false, false);
        if sev == kui::EditEvent.Changed {
            s.search_cursor = 0;
        }
    }
    if form_focused && !consume_escape {
        let fev = kui::edit_input(s.formula_editor, ui, false, false);
        if fev == kui::EditEvent.Changed {
            let r = s.selected_row;
            let c = s.selected_col;
            if r >= 0 && r < s.sheet_rows.len && c >= 0 && c < 4 {
                if !s.formula_dirty {
                    set48(s.formula_before, s.sheet_rows[r].cells[c]);
                    s.push_sheet_undo();
                    s.formula_dirty = true;
                }
                set48(s.sheet_rows[r].cells[c], s.formula_editor.value);
            }
        } else if fev == kui::EditEvent.Submitted {
            s.formula_dirty = false;
            ui.clear_focus();
        }
    } else if s.formula_dirty {
        s.formula_dirty = false;
    }

    // 4. Scrim clicks to dismiss modal overlays.
    if ui.was_clicked(key(base, "mobile-drawer-scrim")) { s.mobile_drawer_open = false; }
    if ui.was_clicked(key(base, "mobile-artifacts-scrim")) { s.mobile_artifacts_open = false; }
    if ui.was_clicked(key(base, "cmd-search-scrim")) {
        s.search_open = false;
        if ui.is_focused(s.search_editor.id) { ui.clear_focus(); }
    }

    // 5. Icon rail clicks (both desktop and mobile drawer IDs).
    let rail_prefixes: (const u8[:])[2] = ["", "m-"];
    for pfx in rail_prefixes {
        if !consume_enter && ui.was_clicked(key(base, str(pfx, "rail-ws-btn"))) {
            s.ws_menu_open = !s.ws_menu_open;
            s.project_menu_open = false;
            s.notif_open = false;
            s.account_menu_open = false;
            s.composer_popover = ComposerPopover.None;
        }
        let secs = rail_section_all();
        for ri in 0..5 {
            if ui.was_clicked(kui_ui::eid_index(key(base, str(pfx, "rail-sec")), ri)) {
                let sec = secs[ri];
                if s.rail_section == sec {
                    s.chat_col_collapsed = !s.chat_col_collapsed;
                } else {
                    s.rail_section = sec;
                    s.chat_col_collapsed = false;
                }
                s.emit_event(AgentChatRailEvent.Navigate { label: buf64(rail_section_label(sec, ui)) });
            }
        }
        if ui.was_clicked(key(base, str(pfx, "rail-notif"))) {
            s.notif_open = !s.notif_open;
            s.unread_notifications = false;
            s.ws_menu_open = false;
            s.account_menu_open = false;
            s.project_menu_open = false;
            s.composer_popover = ComposerPopover.None;
        }
        if ui.was_clicked(key(base, str(pfx, "rail-settings"))) {
            s.emit_event(AgentChatRailEvent.Navigate { label: buf64("Settings") });
        }
        if ui.was_clicked(key(base, str(pfx, "rail-account"))) {
            s.account_menu_open = !s.account_menu_open;
            s.ws_menu_open = false;
            s.notif_open = false;
            s.project_menu_open = false;
            s.composer_popover = ComposerPopover.None;
        }

        // Chat column header & controls.
        if !consume_enter && ui.was_clicked(key(base, str(pfx, "proj-switcher"))) {
            s.project_menu_open = !s.project_menu_open;
            s.ws_menu_open = false;
            s.notif_open = false;
            s.account_menu_open = false;
            s.composer_popover = ComposerPopover.None;
        }
        if !consume_enter && ui.was_clicked(key(base, str(pfx, "side-search-btn"))) {
            s.search_open = true;
            s.search_cursor = 0;
            s.project_menu_open = false;
            s.mobile_drawer_open = false;
            s.search_editor.set_text("");
            ui.set_focus(s.search_editor.id, false);
        }
        if ui.was_clicked(key(base, str(pfx, "side-new-chat"))) {
            s.empty = false;
            set32(s.active_thread_id, "new-chat");
            s.messages.clear();
            s.mobile_drawer_open = false;
            ui.set_focus(s.composer_editor.id, false);
            s.emit_event(AgentChatRailEvent.Navigate { label: buf64("New chat") });
        }
        let proj_folders: ProjectFilter[4] = [
            ProjectFilter.SummerCollection,
            ProjectFilter.Brand,
            ProjectFilter.Hiring,
            ProjectFilter.Research,
        ];
        for pi in 0..4 {
            if ui.was_clicked(kui_ui::eid_index(key(base, str(pfx, "proj-folder")), pi)) {
                s.expanded_projects[pi] = !s.expanded_projects[pi];
                s.emit_event(AgentChatRailEvent.Navigate { label: buf64(project_filter_label(proj_folders[pi], ui)) });
            }
        }
        let tbase = key(base, str(pfx, "rthread"));
        for ti in 0..s.threads.len {
            if ui.was_clicked(kui_ui::eid_index(tbase, ti)) {
                let tid = s.threads[ti].id;
                s.select_thread(tid);
                break;
            }
        }
    }

    // 6. Top chrome buttons.
    if ui.was_clicked(key(base, "open-drawer-btn")) {
        s.mobile_drawer_open = !s.mobile_drawer_open;
        if s.mobile_drawer_open { s.mobile_artifacts_open = false; }
    }
    if ui.was_clicked(key(base, "toggle-chat-rail-btn")) {
        s.chat_col_collapsed = !s.chat_col_collapsed;
    }
    if ui.was_clicked(key(base, "open-artifacts-btn")) {
        if total_w < 960.0 {
            s.mobile_artifacts_open = !s.mobile_artifacts_open;
            if s.mobile_artifacts_open { s.mobile_drawer_open = false; }
        } else {
            s.panel_open = true;
        }
    }
    if ui.was_clicked(key(base, "close-artifacts-btn")) {
        if total_w < 960.0 {
            s.mobile_artifacts_open = false;
        } else {
            s.panel_open = false;
        }
    }

    // 7. Message interactions (tool folds, artifact chips, copy, regenerate, thumbs up/down).
    for mi in 0..s.messages.len {
        if ui.was_clicked(kui_ui::eid_index(key(base, "tools-head"), mi)) {
            s.messages[mi].tools_open = !s.messages[mi].tools_open;
        }
        for ai in 0..s.messages[mi].artifacts.len {
            if ui.was_clicked(kui_ui::eid_index(key(base, "msg-chip"), mi * 8 + ai)) {
                let art_id = s.messages[mi].artifacts[ai].id;
                s.open_artifact(art_id);
                if total_w < 960.0 { s.mobile_artifacts_open = true; }
            }
        }
        if ui.was_clicked(kui_ui::eid_index(key(base, "r-copy"), mi)) {
            var body: u8[>..] = [];
            for pi in 0..s.messages[mi].paragraphs.len {
                if pi > 0 { body.append("\n\n"); }
                body.append(s.messages[mi].paragraphs[pi]);
            }
            let _ = kui::clipboard_write(ui, body);
            set32(s.copied_msg_id, s.messages[mi].id);
            s.emit_event(AgentChatRailEvent.CopyMessage { message_id: s.messages[mi].id });
            s.trigger_toast(ui, kui::tr(ui, "Copied response", "已复制回复"));
        }
        if ui.was_clicked(kui_ui::eid_index(key(base, "r-regen"), mi)) {
            s.messages[mi].tools_open = false;
            s.emit_event(AgentChatRailEvent.Regenerate { message_id: s.messages[mi].id });
            s.trigger_toast(ui, kui::tr(ui, "Regenerated response", "已重新生成"));
        }
        if ui.was_clicked(kui_ui::eid_index(key(base, "r-up"), mi)) {
            let mid = s.messages[mi].id;
            s.toggle_feedback(mid, AgentChatRailFeedback.Up);
        }
        if ui.was_clicked(kui_ui::eid_index(key(base, "r-down"), mi)) {
            let mid = s.messages[mi].id;
            s.toggle_feedback(mid, AgentChatRailFeedback.Down);
        }
    }

    // 8. Composer controls, attachments & popovers.
    for ai in 0..s.attachments.len {
        if ui.was_clicked(kui_ui::eid_index(key(base, "rail-rm-att"), ai)) {
            for j in (ai + 1)..s.attachments.len {
                s.attachments[j - 1] = s.attachments[j];
            }
            s.attachments.resize(s.attachments.len - 1);
            break;
        }
    }
    if ui.was_clicked(key(base, "rcmp-plus")) {
        s.composer_popover = if s.composer_popover == ComposerPopover.Add { ComposerPopover.None } else { ComposerPopover.Add };
        s.ws_menu_open = false;
        s.project_menu_open = false;
        s.notif_open = false;
        s.account_menu_open = false;
    }
    if ui.was_clicked(key(base, "rcmp-approval")) {
        s.composer_popover = if s.composer_popover == ComposerPopover.Approval { ComposerPopover.None } else { ComposerPopover.Approval };
        s.ws_menu_open = false;
        s.project_menu_open = false;
        s.notif_open = false;
        s.account_menu_open = false;
    }
    if ui.was_clicked(key(base, "rcmp-model")) {
        s.composer_popover = if s.composer_popover == ComposerPopover.Model { ComposerPopover.None } else { ComposerPopover.Model };
        s.ws_menu_open = false;
        s.project_menu_open = false;
        s.notif_open = false;
        s.account_menu_open = false;
    }
    if ui.was_clicked(key(base, "rcmp-mic")) {
        s.dictating = true;
        s.composer_popover = ComposerPopover.None;
    }
    if ui.was_clicked(key(base, "rvoice-cancel")) {
        s.dictating = false;
    }
    if ui.was_clicked(key(base, "rvoice-commit")) {
        s.dictating = false;
        s.composer_editor.set_text("Compare enzyme-washed linen against Japanese seersucker");
    }
    if ui.was_clicked(key(base, "rcmp-stop")) {
        s.streaming = false;
        s.emit_event(AgentChatRailEvent.StopGeneration);
    }
    if ui.was_clicked(key(base, "rcmp-send")) {
        let val = s.composer_editor.value;
        if s.submit_prompt(val) {
            s.composer_editor.set_text("");
        }
    }

    // Composer popover option clicks + click-outside dismissal.
    var pop_handled = ui.was_clicked(key(base, "rcmp-plus"))
        || ui.was_clicked(key(base, "rcmp-approval"))
        || ui.was_clicked(key(base, "rcmp-model"))
        || ui.was_clicked(key(base, "rcmp-pop-card"));
    let add_files: (const u8[:])[3] = ["fabric-comparison.csv", "sources.md", "mill-swatch.jpg"];
    for idx in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(key(base, "r-add"), idx)) {
            let fname = add_files[idx];
            var exists = false;
            for j in 0..s.attachments.len {
                if s.attachments[j] == fname { exists = true; break; }
            }
            if !exists && s.attachments.len < 4 {
                s.attachments.push(buf40(fname));
            }
            s.composer_popover = ComposerPopover.None;
            pop_handled = true;
        }
    }
    let appr_modes: RailApprovalMode[3] = [
        RailApprovalMode.RequestApproval,
        RailApprovalMode.ApproveEdits,
        RailApprovalMode.AutoRun,
    ];
    for idx in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(key(base, "r-appr"), idx)) {
            s.approval_mode = appr_modes[idx];
            s.composer_popover = ComposerPopover.None;
            s.emit_event(AgentChatRailEvent.SelectApproval { mode: appr_modes[idx] });
            pop_handled = true;
        }
    }
    let mdl_names: (const u8[:])[4] = ["Auto", "Claude Sonnet 4.5", "GPT-5", "Gemini 2.5 Pro"];
    for idx in 0..4 {
        if ui.was_clicked(kui_ui::eid_index(key(base, "r-mdl"), idx)) {
            set32(s.active_model, mdl_names[idx]);
            s.composer_popover = ComposerPopover.None;
            s.emit_event(AgentChatRailEvent.SelectModel { model: buf32(mdl_names[idx]) });
            pop_handled = true;
        }
    }
    if s.composer_popover != ComposerPopover.None && ui.clicked_eid != 0 && !pop_handled {
        s.composer_popover = ComposerPopover.None;
    }

    // 9. Popover clicks (workspace, project switcher, account, command search) + click-outside dismissal.
    var ws_handled = ui.was_clicked(key(base, "rail-ws-btn"))
        || ui.was_clicked(key(base, "m-rail-ws-btn"))
        || ui.was_clicked(key(base, "ws-menu-pop"));
    let ws_opts: (const u8[:])[3] = ["Fieldwork", "Acme", "Northwind"];
    for wi in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(key(base, "ws-opt"), wi)) {
            set32(s.workspace, ws_opts[wi]);
            s.ws_cursor = wi;
            s.ws_menu_open = false;
            ws_handled = true;
            s.emit_event(AgentChatRailEvent.Navigate { label: buf64(ws_opts[wi]) });
        }
    }
    if s.ws_menu_open && ui.clicked_eid != 0 && !ws_handled { s.ws_menu_open = false; }

    var pf_handled = ui.was_clicked(key(base, "proj-switcher"))
        || ui.was_clicked(key(base, "m-proj-switcher"))
        || ui.was_clicked(key(base, "project-menu-pop"));
    let pf_opts = project_filter_all();
    for pi in 0..5 {
        if ui.was_clicked(kui_ui::eid_index(key(base, "pf-opt"), pi)) {
            s.project_cursor = pi;
            s.select_project(pf_opts[pi]);
            pf_handled = true;
        }
    }
    if s.project_menu_open && ui.clicked_eid != 0 && !pf_handled { s.project_menu_open = false; }

    let notif_handled = ui.was_clicked(key(base, "rail-notif"))
        || ui.was_clicked(key(base, "m-rail-notif"))
        || ui.was_clicked(key(base, "notif-pop"));
    if s.notif_open && ui.clicked_eid != 0 && !notif_handled { s.notif_open = false; }

    var acct_handled = ui.was_clicked(key(base, "rail-account"))
        || ui.was_clicked(key(base, "m-rail-account"))
        || ui.was_clicked(key(base, "acct-pop"));
    let acct_labels: (const u8[:])[3] = [
        kui::tr(ui, "Profile", "个人资料"),
        kui::tr(ui, "Keyboard shortcuts", "快捷键"),
        kui::tr(ui, "Sign out", "退出登录"),
    ];
    for ai in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(key(base, "acct-opt"), ai)) {
            s.account_menu_open = false;
            acct_handled = true;
            s.emit_event(AgentChatRailEvent.Navigate { label: buf64(acct_labels[ai]) });
        }
    }
    if s.account_menu_open && ui.clicked_eid != 0 && !acct_handled { s.account_menu_open = false; }
    if s.search_open {
        let matches = search_matches(s);
        for mi in 0..matches.len {
            if ui.was_clicked(kui_ui::eid_index(key(base, "sres"), mi)) {
                let tid = s.threads[matches[mi]].id;
                s.search_open = false;
                ui.clear_focus();
                s.select_thread(tid);
                break;
            }
        }
    }

    // 10. Artifacts panel clicks (tabs, close, new tab, sheet toolbar, cells, sources checks, new-tab options).
    for ti in 0..s.artifact_tabs.len {
        if ui.was_clicked(kui_ui::eid_index(key(base, "art-tab-x"), ti)) {
            s.close_artifact_tab(ti);
            break;
        }
        if ui.was_clicked(kui_ui::eid_index(key(base, "art-tab"), ti)) {
            s.active_artifact_tab = ti;
        }
    }
    if ui.was_clicked(key(base, "art-tab-new")) {
        s.open_artifact("new-tab");
    }
    if ui.was_clicked(key(base, "sh-undo")) { let _ = s.sheet_undo(); }
    if ui.was_clicked(key(base, "sh-redo")) { let _ = s.sheet_redo(); }
    if ui.was_clicked(key(base, "sh-bold")) { s.toggle_cell_bold(); }
    if ui.was_clicked(key(base, "sh-sort-asc")) { s.sort_sheet(true); }
    if ui.was_clicked(key(base, "sh-sort-desc")) { s.sort_sheet(false); }
    if ui.was_clicked(key(base, "sh-ins-row")) { s.sheet_insert_row(); }
    if ui.was_clicked(key(base, "sh-del-row")) { s.sheet_clear_cell(); }

    let cbase = key(base, "sh-cell");
    for ri in 0..s.sheet_rows.len {
        for ci in 0..4 {
            if ui.was_clicked(kui_ui::eid_index(cbase, ri * 4 + ci)) {
                s.selected_row = ri;
                s.selected_col = ci;
                s.sync_formula_editor();
            }
        }
    }
    for ci in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(key(base, "src-chk"), ci)) {
            s.source_checks[ci] = !s.source_checks[ci];
        }
    }
    let nt_keys: (const u8[:])[2] = ["fabric-comparison.csv", "sources.md"];
    for si in 0..2 {
        if ui.was_clicked(kui_ui::eid_index(key(base, "newtab-opt"), si)) {
            s.open_artifact(nt_keys[si]);
        }
    }

    return dragging_chat, dragging_panel;
}

// --- Sub-Renderers ---

fn render_icon_rail(
    s: const AgentChatRailScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    pfx: const u8[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    let ws_init = workspace_initial(s.workspace);
    let sec_strip_id = key(base, str(pfx, "rail-sec-strip"));
    let sec_base = key(base, str(pfx, "rail-sec"));
    let active_sec_idx = rail_section_index(s.rail_section);
    let active_sec_eid = kui_ui::eid_index(sec_base, active_sec_idx);
    let pill_ready = ui.bounds_of(sec_strip_id).size.width >= 1.0
        && ui.bounds_of(active_sec_eid).size.height >= 1.0;

    var sec_strip = kui_ui::div(ui)
        .id_u64(sec_strip_id)
        .relative()
        .flex_col()
        .items_center()
        .gap(4.0)
        .child(kui::pro_pill_indicator(
            ui,
            sec_strip_id,
            active_sec_eid,
            9.0,
            p.select,
            kgpui::transparent_black(),
            false,
        ));

    let secs = rail_section_all();
    for ri in 0..5 {
        let sec = secs[ri];
        let active = s.rail_section == sec;
        let lbl = rail_section_label(sec, ui);
        var btn = kui_ui::div(ui)
            .id_u64(kui_ui::eid_index(sec_base, ri))
            .role(kgpui::Role.Button)
            .aria_label(lbl)
            .tab_index(0)
            .selected(active)
            .relative()
            .size(34.0)
            .rounded(9.0)
            .bg(if active && !pill_ready { p.select } else { kgpui::transparent_black() })
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .justify_center()
            .cursor_pointer()
            .child(render_rail_icon(ui, sec, if active { p.ink } else { p.muted }));
        if !active { btn = btn.hover_bg(p.hover); }
        sec_strip = sec_strip.child(btn);
    }

    let top = kui_ui::div(ui)
        .flex_col()
        .items_center()
        .gap(4.0)
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, str(pfx, "rail-ws-btn")))
                .role(kgpui::Role.Button)
                .aria_label(s.workspace)
                .expanded(s.ws_menu_open)
                .tab_index(0)
                .size(30.0)
                .rounded(9.0)
                .bg(p.panel)
                .border_1()
                .border_color(p.line_strong)
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui_ui::text_el(ui, ws_init).text_size(12.0).font_semibold().text_color(p.ink))
        )
        .child(kui_ui::div(ui).w(18.0).h(1.0).mt(4.0).mb(4.0).bg(p.line))
        .child(sec_strip);

    var notif_btn = kui_ui::div(ui)
        .id_u64(key(base, str(pfx, "rail-notif")))
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Notifications", "通知"))
        .tab_index(0)
        .relative()
        .size(34.0)
        .rounded(9.0)
        .bg(if s.notif_open { p.select } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .child(kui::pro_icon(ui, kui::ProIcon.Bell, 18.0, if s.notif_open { p.ink } else { p.muted }));
    if s.unread_notifications {
        notif_btn = notif_btn.child(
            kui_ui::div(ui)
                .absolute()
                .top(7.0)
                .right(7.0)
                .size(6.0)
                .rounded_full()
                .bg(p.blue)
                .border_1()
                .border_color(p.page)
        );
    }

    let bottom = kui_ui::div(ui)
        .flex_col()
        .items_center()
        .gap(4.0)
        .child(notif_btn)
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, str(pfx, "rail-settings")))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Settings", "设置"))
                .tab_index(0)
                .size(34.0)
                .rounded(9.0)
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui::pro_icon(ui, kui::ProIcon.Settings, 18.0, p.muted))
        )
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, str(pfx, "rail-account")))
                .role(kgpui::Role.Button)
                .aria_label(s.user_name)
                .tab_index(0)
                .size(34.0)
                .rounded_full()
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui::pro_person_avatar(ui, s.user_name, 24.0, false, kui::ProPresence.Hidden))
        );

    kui_ui::div(ui)
        .id_u64(key(base, str(pfx, "icon-rail")))
        .w(52.0)
        .h_full()
        .py_pad(10.0)
        .flex_none()
        .flex_col()
        .items_center()
        .justify_between()
        .child(top)
        .child(bottom)
}

fn render_thread_row(
    s: const AgentChatRailScreen&,
    ui: kui_ui::Ui&,
    tbase: u64,
    ti: i64,
    indented: bool,
    pill_ready: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let entry = s.threads[ti];
    let active = !s.is_empty() && s.active_thread_id == entry.id;
    var row = kui_ui::div(ui)
        .id_u64(kui_ui::eid_index(tbase, ti))
        .role(kgpui::Role.Button)
        .aria_label(entry.title)
        .tab_index(0)
        .selected(active)
        .relative()
        .w_full()
        .h(29.0)
        .pl(if indented { 24.0 } else { 8.0 })
        .pr(8.0)
        .rounded(7.0)
        .bg(if active && !pill_ready { p.select } else { kgpui::transparent_black() })
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .cursor_pointer()
        .child(
            kui_ui::text_el(ui, entry.title)
                .flex_1()
                .min_w_0()
                .truncate()
                .text_size(12.5)
                .font_weight(if active { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                .text_color(if active { p.ink } else { p.text })
        );
    if !active { row = row.hover_bg(p.hover); }
    row
}

fn render_chat_column(
    s: const AgentChatRailScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    pfx: const u8[:],
    width: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let switcher_label = project_filter_label(s.project_filter, ui);
    let head = kui_ui::div(ui)
        .h(30.0)
        .px_pad(2.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(6.0)
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, str(pfx, "proj-switcher")))
                .role(kgpui::Role.Button)
                .aria_label(switcher_label)
                .expanded(s.project_menu_open)
                .tab_index(0)
                .h(28.0)
                .px_pad(6.0)
                .rounded(7.0)
                .bg(if s.project_menu_open { p.hover } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .gap(5.0)
                .cursor_pointer()
                .child(kui_ui::text_el(ui, switcher_label).max_w(150.0).truncate().text_size(13.0).font_medium().text_color(p.ink))
                .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 12.0, p.muted))
        )
        .child(rail_icon_btn(
            ui,
            key(base, str(pfx, "side-search-btn")),
            kui::ProIcon.Search,
            kui::tr(ui, "Search chats", "搜索对话"),
            26.0,
            s.search_open,
            p,
        ));

    let new_chat_btn = kui_ui::div(ui)
        .id_u64(key(base, str(pfx, "side-new-chat")))
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "New chat", "新建对话"))
        .tab_index(0)
        .h(30.0)
        .px_pad(8.0)
        .rounded(7.0)
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(8.0)
        .cursor_pointer()
        .child(kui::pro_icon(ui, kui::ProIcon.NewChat, 15.0, p.muted))
        .child(kui_ui::text_el(ui, kui::tr(ui, "New chat", "新建对话")).text_size(13.0).text_color(p.ink));

    let thread_surface_id = key(base, str(pfx, "rail-thread-surface"));
    let tbase = key(base, str(pfx, "rthread"));

    // Determine whether active thread row is currently visible for sliding pill.
    var active_ti: i64 = -1;
    if !s.is_empty() {
        for ti in 0..s.threads.len {
            if s.threads[ti].id == s.active_thread_id {
                let t = s.threads[ti];
                if s.project_filter == ProjectFilter.All {
                    if !t.has_project || t.pinned {
                        active_ti = ti;
                    } else {
                        let pslot = project_filter_index(t.project) - 1;
                        if pslot >= 0 && pslot < 4 && s.expanded_projects[pslot] {
                            active_ti = ti;
                        }
                    }
                } else if t.has_project && t.project == s.project_filter {
                    active_ti = ti;
                }
                break;
            }
        }
    }
    let active_t_eid: u64 = if active_ti >= 0 { kui_ui::eid_index(tbase, active_ti) } else { 0 };
    let pill_ready = active_t_eid != 0
        && ui.bounds_of(thread_surface_id).size.width >= 1.0
        && ui.bounds_of(active_t_eid).size.height >= 1.0;

    var inner_groups = kui_ui::div(ui)
        .id_u64(thread_surface_id)
        .relative()
        .w_full()
        .flex_col()
        .gap(12.0);
    if active_t_eid != 0 {
        inner_groups = inner_groups.child(kui::pro_pill_indicator(
            ui,
            thread_surface_id,
            active_t_eid,
            7.0,
            p.select,
            kgpui::transparent_black(),
            false,
        ));
    }

    if s.is_empty() {
        inner_groups = inner_groups.child(
            kui_ui::div(ui)
                .px_pad(8.0)
                .py_pad(6.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "No chats yet", "暂无对话")).text_size(12.5).text_color(p.faint))
        );
    } else if s.project_filter == ProjectFilter.All {
        // Pinned group
        var pin_count: i64 = 0;
        for ti in 0..s.threads.len { if s.threads[ti].pinned { pin_count += 1; } }
        if pin_count > 0 {
            var pin_sec = kui_ui::div(ui).w_full().flex_col().gap(2.0).child(
                kui_ui::div(ui).px_pad(8.0).pb(2.0).child(
                    kui_ui::text_el(ui, kui::tr(ui, "Pinned", "已置顶")).text_size(11.5).font_medium().text_color(p.faint)
                )
            );
            for ti in 0..s.threads.len {
                if s.threads[ti].pinned {
                    pin_sec = pin_sec.child(render_thread_row(s, ui, tbase, ti, false, pill_ready, p));
                }
            }
            inner_groups = inner_groups.child(pin_sec);
        }

        // Projects group with animated pro_fold per project folder
        let projects: ProjectFilter[4] = [
            ProjectFilter.SummerCollection,
            ProjectFilter.Brand,
            ProjectFilter.Hiring,
            ProjectFilter.Research,
        ];
        let folder_icons: kui::ProIcon[4] = [
            kui::ProIcon.ProjectFolder,
            kui::ProIcon.Folder,
            kui::ProIcon.Folder,
            kui::ProIcon.Folder,
        ];
        var proj_sec = kui_ui::div(ui).w_full().flex_col().gap(2.0).child(
            kui_ui::div(ui).px_pad(8.0).pb(2.0).child(
                kui_ui::text_el(ui, kui::tr(ui, "Projects", "项目")).text_size(11.5).font_medium().text_color(p.faint)
            )
        );
        for slot_idx in 0..4 {
            let proj = projects[slot_idx];
            let open = s.expanded_projects[slot_idx];
            let plabel = project_filter_label(proj, ui);
            proj_sec = proj_sec.child(
                kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(key(base, str(pfx, "proj-folder")), slot_idx))
                    .role(kgpui::Role.Button)
                    .aria_label(plabel)
                    .expanded(open)
                    .tab_index(0)
                    .w_full()
                    .h(29.0)
                    .px_pad(8.0)
                    .rounded(7.0)
                    .hover_bg(p.hover)
                    .focus_ring(p.focus)
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .cursor_pointer()
                    .child(kui::pro_icon(ui, folder_icons[slot_idx], 15.0, if open { p.ink } else { p.muted }))
                    .child(kui_ui::text_el(ui, plabel).flex_1().min_w_0().truncate().text_size(12.5).text_color(if open { p.ink } else { p.text }))
            );

            var child_count: i64 = 0;
            for ti in 0..s.threads.len {
                if s.threads[ti].has_project && s.threads[ti].project == proj { child_count += 1; }
            }
            let fold_amt = kui::pro_phase(
                ui,
                kui_ui::eid_index(key(base, str(pfx, "proj-fold-phase")), slot_idx),
                open && child_count > 0,
                0.22,
                0.16,
            );
            if fold_amt > 0.001 && child_count > 0 {
                var child_col = kui_ui::div(ui).w_full().flex_col().gap(2.0);
                for ti in 0..s.threads.len {
                    if s.threads[ti].has_project && s.threads[ti].project == proj {
                        child_col = child_col.child(render_thread_row(s, ui, tbase, ti, true, pill_ready, p));
                    }
                }
                let est_h = (child_count as f32) * 31.0;
                proj_sec = proj_sec.child(kui::pro_fold(
                    ui,
                    kui_ui::eid_index(key(base, str(pfx, "proj-fold")), slot_idx),
                    fold_amt,
                    est_h,
                    child_col,
                ));
            }
        }
        inner_groups = inner_groups.child(proj_sec);

        // Loose Chats group
        var loose_count: i64 = 0;
        for ti in 0..s.threads.len { if !s.threads[ti].pinned && !s.threads[ti].has_project { loose_count += 1; } }
        if loose_count > 0 {
            var loose_sec = kui_ui::div(ui).w_full().flex_col().gap(2.0).child(
                kui_ui::div(ui).px_pad(8.0).pb(2.0).child(
                    kui_ui::text_el(ui, kui::tr(ui, "Chats", "对话")).text_size(11.5).font_medium().text_color(p.faint)
                )
            );
            for ti in 0..s.threads.len {
                if !s.threads[ti].pinned && !s.threads[ti].has_project {
                    loose_sec = loose_sec.child(render_thread_row(s, ui, tbase, ti, false, pill_ready, p));
                }
            }
            inner_groups = inner_groups.child(loose_sec);
        }
    } else {
        var scoped_sec = kui_ui::div(ui).w_full().flex_col().gap(2.0).child(
            kui_ui::div(ui).px_pad(8.0).pb(2.0).child(
                kui_ui::text_el(ui, project_filter_label(s.project_filter, ui)).text_size(11.5).font_medium().text_color(p.faint)
            )
        );
        for ti in 0..s.threads.len {
            if s.threads[ti].has_project && s.threads[ti].project == s.project_filter {
                scoped_sec = scoped_sec.child(render_thread_row(s, ui, tbase, ti, false, pill_ready, p));
            }
        }
        inner_groups = inner_groups.child(scoped_sec);
    }

    let filter_vtx_key = project_filter_index(s.project_filter) * 2 + (if s.is_empty() { 1 } else { 0 });
    let list = kui_ui::div(ui)
        .id_u64(key(base, str(pfx, "chat-col-scroll")))
        .flex_1()
        .min_h_0()
        .w_full()
        .overflow_y_scroll()
        .flex_col()
        .child(kui::pro_view_transition(
            ui,
            key(base, str(pfx, "chat-col-filter-vtx")),
            filter_vtx_key,
            inner_groups,
        ));

    kui_ui::div(ui)
        .id_u64(key(base, str(pfx, "chat-col")))
        .w(width)
        .h_full()
        .py_pad(10.0)
        .px_pad(8.0)
        .flex_none()
        .bg(p.side_tint)
        .border_r_1()
        .border_color(p.line)
        .flex_col()
        .gap(8.0)
        .child(head)
        .child(new_chat_btn)
        .child(list)
}

fn render_thread_loading(ui: kui_ui::Ui&, phase: f32, p: kui::ProPalette) -> kui_ui::El {
    kui_ui::div(ui)
        .w_full()
        .max_w(680.0)
        .flex_col()
        .gap(24.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().justify_end().child(
                kui_ui::div(ui).px_pad(14.0).py_pad(9.0).rounded(16.0).bg(p.chip)
                    .child(kui::pro_skeleton_bar_shimmer(ui, 270.0, 14.0, 5.0, phase))
            )
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .items_start()
                .gap(12.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(8.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, 14.0, 14.0, 4.0, phase))
                        .child(kui::pro_skeleton_bar_shimmer(ui, 92.0, 12.0, 4.0, phase))
                )
                .child(kui::pro_skeleton_bar_shimmer(ui, 116.0, 12.0, 4.0, phase))
                .child(
                    kui_ui::div(ui).w_full().flex_col().gap(7.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, 380.0, 13.0, 5.0, phase))
                        .child(kui::pro_skeleton_bar_shimmer(ui, 340.0, 13.0, 5.0, phase))
                )
                .child(
                    kui_ui::div(ui).w_full().flex_col().gap(7.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, 395.0, 13.0, 5.0, phase))
                        .child(kui::pro_skeleton_bar_shimmer(ui, 280.0, 13.0, 5.0, phase))
                )
                .child(
                    kui_ui::div(ui).flex_row().gap(6.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, 140.0, 24.0, 6.0, phase))
                        .child(kui::pro_skeleton_bar_shimmer(ui, 96.0, 24.0, 6.0, phase))
                )
        )
        .child(
            kui_ui::div(ui).w_full().flex_row().justify_end().child(
                kui_ui::div(ui).px_pad(14.0).py_pad(9.0).rounded(16.0).bg(p.chip)
                    .child(kui::pro_skeleton_bar_shimmer(ui, 230.0, 14.0, 5.0, phase))
            )
        )
}

fn render_message(
    s: const AgentChatRailScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    mi: i64,
    thread_w: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let msg = s.messages[mi];
    if msg.role == AgentChatRailRole.User {
        var body: u8[>..] = [];
        for pi in 0..msg.paragraphs.len {
            if pi > 0 { body.append("\n"); }
            body.append(msg.paragraphs[pi]);
        }
        let max_bubble_w = min(558.0, max(200.0, thread_w * 0.82));
        return kui_ui::div(ui)
            .w_full()
            .flex_row()
            .justify_end()
            .child(
                kui_ui::div(ui)
                    .max_w(max_bubble_w)
                    .px_pad(14.0)
                    .py_pad(8.0)
                    .rounded(16.0)
                    .bg(p.chip)
                    .child(
                        kui_ui::text_el(ui, body)
                            .text_size(13.5)
                            .line_height(20.5)
                            .text_color(p.ink)
                    )
            );
    }

    var col = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_start()
        .gap(11.0);

    // Who line: [purple 3x3 pixel avatar] Assistant 9:04 AM
    var who = kui_ui::div(ui)
        .h(20.0)
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(render_purple_pixel_avatar(ui, p))
        .child(kui_ui::text_el(ui, "Assistant").text_size(13.0).font_medium().text_color(p.ink));
    if msg.has_timestamp && msg.timestamp.len > 0 {
        who = who.child(kui_ui::text_el(ui, msg.timestamp).text_size(12.0).text_color(p.faint));
    }
    col = col.child(who);

    // Collapsible tool trace group with animated pro_fold
    if msg.has_tool_summary && msg.tool_summary.len > 0 {
        var head_btn = kui_ui::div(ui)
            .id_u64(kui_ui::eid_index(key(base, "tools-head"), mi))
            .role(kgpui::Role.Button)
            .aria_label(msg.tool_summary)
            .expanded(msg.tools_open)
            .tab_index(0)
            .h(26.0)
            .ml(-6.0)
            .px_pad(6.0)
            .rounded(6.0)
            .hover_bg(p.hover)
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .gap(7.0)
            .cursor_pointer()
            .child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.green))
            .child(kui_ui::text_el(ui, msg.tool_summary).text_size(12.5).text_color(p.muted));
        if msg.tools.len > 0 {
            head_btn = head_btn.child(kui::pro_icon(
                ui,
                if msg.tools_open { kui::ProIcon.ChevronDown } else { kui::ProIcon.ChevronRight },
                11.0,
                p.faint,
            ));
        }
        var trace_box = kui_ui::div(ui)
            .w_full()
            .mt(-2.0)
            .mb(-2.0)
            .flex_col()
            .items_start()
            .gap(4.0)
            .child(head_btn);

        let fold_amt = kui::pro_phase(
            ui,
            kui_ui::eid_index(key(base, "rail-tools-phase"), mi),
            msg.tools_open && msg.tools.len > 0,
            0.22,
            0.16,
        );
        if fold_amt > 0.001 && msg.tools.len > 0 {
            var list = kui_ui::div(ui)
                .w_full()
                .ml(6.0)
                .pl(12.0)
                .border_l_1()
                .border_color(p.line)
                .flex_col()
                .gap(3.0);
            for si in 0..msg.tools.len {
                let step = msg.tools[si];
                list = list.child(
                    kui_ui::div(ui)
                        .w_full()
                        .h(26.0)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(kui::pro_icon(
                            ui,
                            if step.done { kui::ProIcon.Check } else { kui::ProIcon.Clock },
                            12.0,
                            if step.done { p.green } else { p.amber },
                        ))
                        .child(kui::pro_icon(ui, step.icon, 13.0, p.faint))
                        .child(kui_ui::text_el(ui, step.label).flex_1().min_w_0().truncate().text_size(12.5).text_color(p.text))
                        .child(kui_ui::text_el(ui, step.duration).flex_none().text_size(11.5).text_color(p.faint).whitespace_nowrap())
                );
            }
            let est_h = (msg.tools.len as f32) * 29.0;
            trace_box = trace_box.child(kui::pro_fold(
                ui,
                kui_ui::eid_index(key(base, "rail-tools-fold"), mi),
                fold_amt,
                est_h,
                list,
            ));
        }
        col = col.child(trace_box);
    }

    // Response paragraphs
    for pi in 0..msg.paragraphs.len {
        col = col.child(
            kui_ui::text_el(ui, msg.paragraphs[pi])
                .w_full()
                .text_size(13.5)
                .line_height(21.6)
                .text_color(p.ink)
        );
    }

    // Artifact chips
    if msg.artifacts.len > 0 {
        var chips = kui_ui::div(ui).flex_row().flex_wrap().gap(6.0);
        for ai in 0..msg.artifacts.len {
            let chip = msg.artifacts[ai];
            chips = chips.child(
                kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(key(base, "msg-chip"), mi * 8 + ai))
                    .role(kgpui::Role.Button)
                    .aria_label(chip.name)
                    .tab_index(0)
                    .h(25.0)
                    .pl(7.0)
                    .pr(9.0)
                    .rounded(6.0)
                    .bg(p.chip)
                    .hover_bg(p.chip_hover)
                    .focus_ring(p.focus)
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .cursor_pointer()
                    .child(render_artifact_glyph(ui, chip.kind, 12.0, p))
                    .child(kui_ui::text_el(ui, chip.name).text_size(12.0).text_color(p.ink).truncate())
            );
        }
        col = col.child(chips);
    }

    // Action row: Copy / Regenerate / Thumbs Up / Thumbs Down
    let is_copied = s.copied_msg_id.len > 0 && s.copied_msg_id == msg.id;
    let is_up = msg.feedback == AgentChatRailFeedback.Up;
    let is_down = msg.feedback == AgentChatRailFeedback.Down;

    let actions = kui_ui::div(ui)
        .mt(-3.0)
        .ml(-4.0)
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(rail_icon_btn(
            ui,
            kui_ui::eid_index(key(base, "r-copy"), mi),
            if is_copied { kui::ProIcon.Check } else { kui::ProIcon.Copy },
            kui::tr(ui, "Copy response", "复制回复"),
            24.0,
            is_copied,
            p,
        ))
        .child(rail_icon_btn(
            ui,
            kui_ui::eid_index(key(base, "r-regen"), mi),
            kui::ProIcon.Refresh,
            kui::tr(ui, "Regenerate response", "重新生成"),
            24.0,
            false,
            p,
        ))
        .child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(key(base, "r-up"), mi))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Helpful response", "有帮助"))
                .tab_index(0)
                .size(24.0)
                .rounded(6.0)
                .bg(if is_up { p.chip } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui_ui::svg_el(ui, SVG_THUMB_UP, 13.0, 24.0, if is_up { p.green_ink } else { p.muted }))
        )
        .child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(key(base, "r-down"), mi))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Unhelpful response", "无帮助"))
                .tab_index(0)
                .size(24.0)
                .rounded(6.0)
                .bg(if is_down { p.chip } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui_ui::svg_el(ui, SVG_THUMB_DOWN, 13.0, 24.0, if is_down { p.red_ink } else { p.muted }))
        );

    col.child(actions)
}

fn render_composer(
    s: AgentChatRailScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    compact: bool,
    phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let draft = s.composer_editor.value;
    let lines = calc_composer_lines(draft);
    let field_h = (lines as f32) * 20.0;
    let trimmed = trim_ws(draft);
    let can_send = !s.loading && !s.empty && (trimmed.len > 0 || s.attachments.len > 0);
    let pad_x: f32 = if compact { 12.0 } else { 24.0 };
    let pad_b: f32 = if compact { 10.0 } else { 18.0 };

    if s.composer_popover != ComposerPopover.None {
        s.last_composer_popover = s.composer_popover;
    }

    var foot = kui_ui::div(ui)
        .relative()
        .w_full()
        .max_w(728.0)
        .flex_none()
        .pt(6.0)
        .pb(pad_b)
        .px_pad(pad_x)
        .flex_col()
        .gap(8.0);

    // Attachment chips with animated pro_fold
    let att_amt = kui::pro_phase(ui, key(base, "rcmp-att-phase"), s.attachments.len > 0, 0.20, 0.14);
    if att_amt > 0.001 && s.attachments.len > 0 {
        var att_row = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(6.0);
        for ai in 0..s.attachments.len {
            let name = s.attachments[ai];
            att_row = att_row.child(
                kui_ui::div(ui)
                    .h(25.0)
                    .pl(8.0)
                    .pr(5.0)
                    .rounded(7.0)
                    .bg(p.chip)
                    .border_1()
                    .border_color(p.line)
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Paperclip, 12.0, p.muted))
                    .child(kui_ui::text_el(ui, name).text_size(12.0).text_color(p.ink))
                    .child(
                        kui_ui::div(ui)
                            .id_u64(kui_ui::eid_index(key(base, "rail-rm-att"), ai))
                            .role(kgpui::Role.Button)
                            .aria_label(kui::tr(ui, "Remove attachment", "移除附件"))
                            .tab_index(0)
                            .size(18.0)
                            .rounded(4.0)
                            .hover_bg(p.hover)
                            .focus_ring(p.focus)
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .cursor_pointer()
                            .child(kui::pro_icon(ui, kui::ProIcon.Close, 10.0, p.muted))
                    )
            );
        }
        foot = foot.child(kui::pro_fold(ui, key(base, "rcmp-att-fold"), att_amt, 31.0, att_row));
    }

    // Floating composer popover (Add / Approval / Model) with pro_phase + pro_view_transition
    let pop_open = s.composer_popover != ComposerPopover.None;
    let pop_amt = kui::pro_phase(ui, key(base, "rcmp-pop-pres"), pop_open, 0.18, 0.12);
    if pop_open || pop_amt > 0.001 {
        let pop = if pop_open { s.composer_popover } else { s.last_composer_popover };
        let align_end = pop == ComposerPopover.Model;
        let menu: kui_ui::El = match pop {
            Add => {
                let add_names: (const u8[:])[3] = [
                    "Attach fabric-comparison.csv",
                    "Attach sources.md",
                    "Upload fabric photo",
                ];
                let add_icons: kui::ProIcon[3] = [
                    kui::ProIcon.ClipboardDoc,
                    kui::ProIcon.PageDoc,
                    kui::ProIcon.Upload,
                ];
                var m = kui_ui::div(ui)
                    .w(238.0)
                    .p(5.0)
                    .rounded(12.0)
                    .bg(p.card)
                    .border_1()
                    .border_color(p.line_strong)
                    .shadow_md()
                    .flex_col()
                    .gap(2.0)
                    .child(
                        kui_ui::div(ui).px_pad(8.0).py_pad(4.0).child(
                            kui_ui::text_el(ui, kui::tr(ui, "Add to the chat", "添加到对话")).text_size(11.5).text_color(p.faint)
                        )
                    );
                for idx in 0..3 {
                    m = m.child(
                        kui_ui::div(ui)
                            .id_u64(kui_ui::eid_index(key(base, "r-add"), idx))
                            .role(kgpui::Role.MenuItem)
                            .tab_index(0)
                            .w_full()
                            .h(30.0)
                            .px_pad(8.0)
                            .rounded(7.0)
                            .hover_bg(p.hover)
                            .focus_ring(p.focus)
                            .flex_row()
                            .items_center()
                            .gap(8.0)
                            .cursor_pointer()
                            .child(kui::pro_icon(ui, add_icons[idx], 14.0, p.muted))
                            .child(kui_ui::text_el(ui, add_names[idx]).text_size(12.5).text_color(p.ink))
                    );
                }
                m
            },
            Approval => {
                let appr_surface = key(base, "rcmp-appr-surface");
                let appr_base = key(base, "r-appr");
                let act_eid = kui_ui::eid_index(appr_base, approval_mode_index(s.approval_mode));
                let pill_ready = ui.bounds_of(appr_surface).size.width >= 1.0
                    && ui.bounds_of(act_eid).size.height >= 1.0;
                var list = kui_ui::div(ui)
                    .id_u64(appr_surface)
                    .relative()
                    .w_full()
                    .flex_col()
                    .gap(2.0)
                    .child(kui::pro_pill_indicator(
                        ui,
                        appr_surface,
                        act_eid,
                        7.0,
                        p.chip,
                        kgpui::transparent_black(),
                        false,
                    ));
                let modes: RailApprovalMode[3] = [
                    RailApprovalMode.RequestApproval,
                    RailApprovalMode.ApproveEdits,
                    RailApprovalMode.AutoRun,
                ];
                for idx in 0..3 {
                    let selected = s.approval_mode == modes[idx];
                    var row = kui_ui::div(ui)
                        .id_u64(kui_ui::eid_index(appr_base, idx))
                        .role(kgpui::Role.ListBoxOption)
                        .selected(selected)
                        .tab_index(0)
                        .relative()
                        .w_full()
                        .h(30.0)
                        .px_pad(8.0)
                        .rounded(7.0)
                        .bg(if selected && !pill_ready { p.chip } else { kgpui::transparent_black() })
                        .focus_ring(p.focus)
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .cursor_pointer()
                        .child(kui_ui::text_el(ui, approval_mode_label(modes[idx], ui)).text_size(12.5).text_color(p.ink));
                    if !selected { row = row.hover_bg(p.hover); }
                    if selected { row = row.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)); }
                    list = list.child(row);
                }
                kui_ui::div(ui)
                    .w(246.0)
                    .p(5.0)
                    .rounded(12.0)
                    .bg(p.card)
                    .border_1()
                    .border_color(p.line_strong)
                    .shadow_md()
                    .flex_col()
                    .gap(2.0)
                    .child(
                        kui_ui::div(ui).px_pad(8.0).py_pad(4.0).child(
                            kui_ui::text_el(ui, kui::tr(ui, "How should actions be approved?", "操作审批策略")).text_size(11.5).text_color(p.faint)
                        )
                    )
                    .child(list)
            },
            _ => {
                let mdl_names: (const u8[:])[4] = ["Auto", "Claude Sonnet 4.5", "GPT-5", "Gemini 2.5 Pro"];
                let mdl_descs: (const u8[:])[4] = [
                    "Fast web synthesis",
                    "Clear editorial prose",
                    "Deep multi-hop search",
                    "Large spec comparison",
                ];
                let mdl_surface = key(base, "rcmp-mdl-surface");
                let mdl_base = key(base, "r-mdl");
                var act_idx: i64 = 0;
                for i in 0..4 { if s.active_model == mdl_names[i] { act_idx = i; break; } }
                let act_eid = kui_ui::eid_index(mdl_base, act_idx);
                let pill_ready = ui.bounds_of(mdl_surface).size.width >= 1.0
                    && ui.bounds_of(act_eid).size.height >= 1.0;

                var list = kui_ui::div(ui)
                    .id_u64(mdl_surface)
                    .relative()
                    .w_full()
                    .flex_col()
                    .gap(2.0)
                    .child(kui::pro_pill_indicator(
                        ui,
                        mdl_surface,
                        act_eid,
                        7.0,
                        p.chip,
                        kgpui::transparent_black(),
                        false,
                    ));
                for idx in 0..4 {
                    let selected = s.active_model == mdl_names[idx];
                    let lead = if idx == 0 {
                        kui::pro_icon(ui, kui::ProIcon.Sparkles, 14.0, p.muted)
                    } else {
                        let ic, _ = render_model_lead(ui, mdl_names[idx], 14.0, p);
                        ic
                    };
                    var row = kui_ui::div(ui)
                        .id_u64(kui_ui::eid_index(mdl_base, idx))
                        .role(kgpui::Role.ListBoxOption)
                        .selected(selected)
                        .tab_index(0)
                        .relative()
                        .w_full()
                        .py_pad(6.0)
                        .px_pad(8.0)
                        .rounded(7.0)
                        .bg(if selected && !pill_ready { p.chip } else { kgpui::transparent_black() })
                        .focus_ring(p.focus)
                        .flex_row()
                        .items_center()
                        .gap(9.0)
                        .cursor_pointer()
                        .child(lead)
                        .child(
                            kui_ui::div(ui).flex_1().min_w_0().flex_col()
                                .child(
                                    kui_ui::text_el(ui, mdl_names[idx])
                                        .text_size(12.5)
                                        .font_weight(if selected { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                                        .text_color(p.ink)
                                )
                                .child(kui_ui::text_el(ui, mdl_descs[idx]).text_size(11.5).text_color(p.muted))
                        );
                    if !selected { row = row.hover_bg(p.hover); }
                    if selected { row = row.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)); }
                    list = list.child(row);
                }
                kui_ui::div(ui)
                    .w(252.0)
                    .p(5.0)
                    .rounded(12.0)
                    .bg(p.card)
                    .border_1()
                    .border_color(p.line_strong)
                    .shadow_md()
                    .flex_col()
                    .gap(2.0)
                    .child(
                        kui_ui::div(ui).px_pad(8.0).py_pad(4.0).child(
                            kui_ui::text_el(ui, kui::tr(ui, "Select a model", "选择模型")).text_size(11.5).text_color(p.faint)
                        )
                    )
                    .child(list)
            },
        };
        var pop_box = kui_ui::div(ui)
            .absolute()
            .overlay()
            .z_index(20)
            .bottom(8.0 - 5.0 * (1.0 - pop_amt))
            .opacity(pop_amt)
            .child(kui::pro_view_transition(
                ui,
                key(base, "rcmp-pop-vtx"),
                composer_popover_index(pop),
                menu,
            ));
        if align_end {
            pop_box = pop_box.right(0.0);
        } else {
            pop_box = pop_box.left(0.0);
        }
        if pop_open {
            pop_box = pop_box.id_u64(key(base, "rcmp-pop-card"));
            ui.nodes[pop_box.idx].style.stop_propagation = true;
        }
        foot = foot.child(kui_ui::div(ui).relative().w_full().h(0.0).child(pop_box));
    }

    // Left composer tools: [+] [Hand / Request approval]
    var appr_btn = kui_ui::div(ui)
        .id_u64(key(base, "rcmp-approval"))
        .role(kgpui::Role.Button)
        .aria_label(approval_mode_label(s.approval_mode, ui))
        .expanded(s.composer_popover == ComposerPopover.Approval)
        .tab_index(0)
        .h(28.0)
        .pl(8.0)
        .pr(if compact { 8.0 } else { 10.0 })
        .rounded(8.0)
        .bg(if s.composer_popover == ComposerPopover.Approval { p.hover } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(6.0)
        .cursor_pointer()
        .child(kui_ui::svg_el(ui, SVG_HAND_APPROVAL, 15.0, 68.155, p.muted));
    if !compact {
        appr_btn = appr_btn.child(
            kui_ui::text_el(ui, approval_mode_label(s.approval_mode, ui))
                .text_size(13.0)
                .text_color(p.muted)
                .whitespace_nowrap()
        );
    }

    let left_tools = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(4.0)
        .child(rail_icon_btn(
            ui,
            key(base, "rcmp-plus"),
            kui::ProIcon.Plus,
            kui::tr(ui, "Add to the chat", "添加到对话"),
            28.0,
            s.composer_popover == ComposerPopover.Add,
            p,
        ))
        .child(appr_btn);

    // Right composer tools: Dictation waveform OR [Model v] [Mic] [Send/Stop]
    let right_tools: kui_ui::El = if s.dictating {
        var wave = kui_ui::div(ui)
            .id_u64(key(base, "rvoice-wave"))
            .mr(4.0)
            .h(20.0)
            .flex_row()
            .items_center()
            .gap(3.0);
        for i in 0..7 {
            let angle = (phase as f64) * TAU + i * 0.7;
            let bh = (5.0 + 11.0 * abs(sin(angle))) as f32;
            wave = wave.child(kui_ui::div(ui).w(2.0).h(bh).rounded(1.0).bg(p.blue));
        }
        kui_ui::div(ui)
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(wave)
            .child(rail_icon_btn(
                ui,
                key(base, "rvoice-cancel"),
                kui::ProIcon.Close,
                kui::tr(ui, "Cancel dictation", "取消语音输入"),
                28.0,
                false,
                p,
            ))
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "rvoice-commit"))
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Finish dictation", "完成语音输入"))
                    .tab_index(0)
                    .size(28.0)
                    .rounded(8.0)
                    .bg(p.primary)
                    .focus_ring(p.focus)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 15.0, p.on_primary))
            )
    } else {
        let model_lead_el, has_lead = render_model_lead(ui, s.active_model, 13.0, p);
        var model_btn = kui_ui::div(ui)
            .id_u64(key(base, "rcmp-model"))
            .role(kgpui::Role.Button)
            .aria_label(s.active_model)
            .expanded(s.composer_popover == ComposerPopover.Model)
            .tab_index(0)
            .h(28.0)
            .pl(8.0)
            .pr(6.0)
            .rounded(8.0)
            .bg(if s.composer_popover == ComposerPopover.Model { p.hover } else { kgpui::transparent_black() })
            .hover_bg(p.hover)
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .gap(5.0)
            .cursor_pointer();
        if has_lead { model_btn = model_btn.child(model_lead_el); }
        model_btn = model_btn
            .child(kui_ui::text_el(ui, s.active_model).max_w(132.0).truncate().text_size(13.0).text_color(p.ink).whitespace_nowrap())
            .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 13.0, p.muted));

        let submit_btn: kui_ui::El = if s.streaming {
            kui_ui::div(ui)
                .id_u64(key(base, "rcmp-stop"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Stop response", "停止生成"))
                .tab_index(0)
                .size(28.0)
                .ml(2.0)
                .rounded(8.0)
                .bg(p.chip_hover)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui_ui::div(ui).size(9.0).rounded(2.0).bg(p.ink))
        } else {
            var sb = kui_ui::div(ui)
                .id_u64(key(base, "rcmp-send"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Send message", "发送消息"))
                .tab_index(0)
                .size(28.0)
                .ml(2.0)
                .rounded(8.0)
                .bg(if can_send { p.primary } else { p.chip })
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 16.0, if can_send { p.on_primary } else { p.faint }));
            if can_send { sb = sb.cursor_pointer(); }
            sb
        };

        kui_ui::div(ui)
            .flex_row()
            .items_center()
            .gap(4.0)
            .child(model_btn)
            .child(rail_icon_btn(
                ui,
                key(base, "rcmp-mic"),
                kui::ProIcon.Mic,
                kui::tr(ui, "Dictate message", "语音输入"),
                28.0,
                false,
                p,
            ))
            .child(submit_btn)
    };

    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { p.card };
    let ph = kui::tr(ui, "Ask anything – it searches the web", "提问任意内容——自动联网检索");

    foot.child(
        kui_ui::div(ui)
            .w_full()
            .rounded(16.0)
            .bg(card_bg)
            .border_1()
            .border_color(p.line)
            .pt(12.0)
            .px_pad(10.0)
            .pb(10.0)
            .flex_col()
            .gap(12.0)
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .h(field_h)
                    .px_pad(4.0)
                    .child(kui::input_multi(
                        ui,
                        s.composer_editor,
                        ph,
                        13.0,
                        20.0,
                        field_h,
                        140.0,
                        p.ink,
                        p.muted,
                        p.accent_soft,
                    ))
            )
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .gap(8.0)
                    .child(left_tools)
                    .child(right_tools)
            )
    )
}

fn render_main_column(
    s: AgentChatRailScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    compact: bool,
    show_inline_panel: bool,
    total_w: f32,
    thread_w: f32,
    phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let left_btn: kui_ui::El = if !s.standalone {
        if compact {
            rail_icon_btn(
                ui,
                key(base, "open-drawer-btn"),
                kui::ProIcon.SidebarLeft,
                kui::tr(ui, "Open sidebar", "打开侧边栏"),
                28.0,
                s.mobile_drawer_open,
                p,
            )
        } else {
            rail_icon_btn(
                ui,
                key(base, "toggle-chat-rail-btn"),
                kui::ProIcon.SidebarLeft,
                kui::tr(ui, "Toggle chat rail", "切换会话栏"),
                28.0,
                !s.chat_col_collapsed,
                p,
            )
        }
    } else {
        kui_ui::div(ui)
    };

    let right_btn: kui_ui::El = if !show_inline_panel && !s.standalone {
        rail_icon_btn(
            ui,
            key(base, "open-artifacts-btn"),
            kui::ProIcon.SidebarRight,
            kui::tr(ui, "Open artifacts", "打开产物面板"),
            28.0,
            total_w < 960.0 && s.mobile_artifacts_open,
            p,
        )
    } else {
        kui_ui::div(ui)
    };

    let top_chrome = kui_ui::div(ui)
        .h(36.0)
        .px_pad(12.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_between()
        .child(left_btn)
        .child(right_btn);

    let body: kui_ui::El = if s.loading {
        render_thread_loading(ui, phase, p)
    } else if s.empty || s.messages.len == 0 {
        var wrap = kui_ui::div(ui).w_full().min_h(280.0).flex_row().items_center().justify_center();
        if !s.empty {
            wrap = wrap.child(render_empty_block(
                ui,
                kui::ProIcon.Thread,
                kui::tr(ui, "Start a new search chat", "开始新检索对话"),
                kui::tr(
                    ui,
                    "Ask a question below — web searches fold into one line and tables open on the right.",
                    "在下方输入问题——联网检索会自动折叠为单行摘要，对比表格在右侧打开。",
                ),
                p,
            ));
        }
        wrap
    } else {
        var col = kui_ui::div(ui).w_full().max_w(680.0).flex_col().gap(24.0);
        for mi in 0..s.messages.len {
            col = col.child(render_message(s, ui, base, mi, thread_w, p));
        }
        col
    };

    let thread_vtx_key = (kui_ui::eid_hash(s.active_thread_id) as i64)
        ^ (if s.loading { 1 } else { 0 })
        ^ (if s.empty { 2 } else { 0 });

    let thread_scroll = kui_ui::div(ui)
        .id_u64(key(base, "rail-thread-scroll"))
        .flex_1()
        .min_h_0()
        .w_full()
        .overflow_y_scroll()
        .pt(8.0)
        .px_pad(if compact { 14.0 } else { 24.0 })
        .pb(24.0)
        .flex_col()
        .items_center()
        .child(
            kui::pro_view_transition(ui, key(base, "rail-thread-vtx"), thread_vtx_key, body)
                .items_center()
        );

    let composer_row = kui_ui::div(ui)
        .w_full()
        .flex_none()
        .flex_row()
        .justify_center()
        .child(render_composer(s, ui, base, compact, phase, p));

    kui_ui::div(ui)
        .id_u64(key(base, "main-col"))
        .flex_1()
        .min_w_0()
        .h_full()
        .bg(p.panel)
        .flex_col()
        .child(top_chrome)
        .child(thread_scroll)
        .child(composer_row)
}

fn render_sheet_view(s: const AgentChatRailScreen&, ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El {
    let cell_ref, _ = s.selected_sheet_cell();
    let sel_r = s.selected_row;
    let sel_c = s.selected_col;
    let is_bold = s.cell_is_bold(sel_r, sel_c);
    let can_undo = s.sheet_undo_stack.len > 0;
    let can_redo = s.sheet_redo_stack.len > 0;

    // Header: [green sheet icon] fabric-comparison.csv / Just now
    let head = kui_ui::div(ui)
        .px_pad(14.0)
        .pt(14.0)
        .pb(10.0)
        .flex_row()
        .items_center()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .size(26.0)
                .flex_none()
                .rounded(7.0)
                .bg(p.chip)
                .flex_row()
                .items_center()
                .justify_center()
                .child(render_artifact_glyph(ui, RailArtifactKind.Sheet, 12.0, p))
        )
        .child(
            kui_ui::div(ui).flex_col()
                .child(kui_ui::text_el(ui, "fabric-comparison.csv").text_size(12.5).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Just now", "刚刚")).text_size(11.0).text_color(p.muted))
        );

    // Toolbar: Undo, Redo | B, Aa v | A↓, Z↓ | +Row, +Col, Trash
    var undo_btn = kui_ui::div(ui)
        .id_u64(key(base, "sh-undo"))
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Undo", "撤销"))
        .tab_index(0)
        .size(25.0)
        .rounded(6.0)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui::pro_icon(ui, kui::ProIcon.Undo, 13.0, p.muted));
    if can_undo { undo_btn = undo_btn.hover_bg(p.hover).cursor_pointer(); }
    else { undo_btn = undo_btn.opacity(0.4); }

    var redo_btn = kui_ui::div(ui)
        .id_u64(key(base, "sh-redo"))
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Redo", "重做"))
        .tab_index(0)
        .size(25.0)
        .rounded(6.0)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui_ui::svg_el(ui, SVG_REDO, 13.0, 24.0, p.muted));
    if can_redo { redo_btn = redo_btn.hover_bg(p.hover).cursor_pointer(); }
    else { redo_btn = redo_btn.opacity(0.4); }

    let toolbar = kui_ui::div(ui)
        .px_pad(10.0)
        .pb(8.0)
        .border_b_1()
        .border_color(p.line)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(4.0)
        .child(undo_btn)
        .child(redo_btn)
        .child(kui_ui::div(ui).w(1.0).h(14.0).ml(2.0).mr(2.0).bg(p.line))
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "sh-bold"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Bold", "加粗"))
                .tab_index(0)
                .size(25.0)
                .rounded(6.0)
                .bg(if is_bold { p.chip } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui_ui::text_el(ui, "B").text_size(12.5).font_bold().text_color(if is_bold { p.ink } else { p.muted }))
        )
        .child(
            kui_ui::div(ui)
                .h(25.0)
                .px_pad(5.0)
                .rounded(6.0)
                .flex_row()
                .items_center()
                .gap(2.0)
                .child(kui_ui::text_el(ui, "Aa").text_size(12.0).text_color(p.muted))
                .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 10.0, p.faint))
        )
        .child(kui_ui::div(ui).w(1.0).h(14.0).ml(2.0).mr(2.0).bg(p.line))
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "sh-sort-asc"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Sort A to Z", "升序排列"))
                .tab_index(0)
                .h(25.0)
                .px_pad(5.0)
                .rounded(6.0)
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .cursor_pointer()
                .child(kui_ui::text_el(ui, "A↓").text_size(11.0).font_medium().text_color(p.muted))
        )
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "sh-sort-desc"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Sort Z to A", "降序排列"))
                .tab_index(0)
                .h(25.0)
                .px_pad(5.0)
                .rounded(6.0)
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .cursor_pointer()
                .child(kui_ui::text_el(ui, "Z↓").text_size(11.0).font_medium().text_color(p.muted))
        )
        .child(kui_ui::div(ui).w(1.0).h(14.0).ml(2.0).mr(2.0).bg(p.line))
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "sh-ins-row"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Insert row above", "在上方插入行"))
                .tab_index(0)
                .size(25.0)
                .rounded(6.0)
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui_ui::svg_el(ui, SVG_INSERT_ROW, 13.0, 24.0, p.muted))
        )
        .child(
            kui_ui::div(ui)
                .size(25.0)
                .rounded(6.0)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::svg_el(ui, SVG_INSERT_COL, 13.0, 24.0, p.muted))
        )
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "sh-del-row"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Clear selected cell", "清空选中单元格"))
                .tab_index(0)
                .size(25.0)
                .rounded(6.0)
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui::pro_icon(ui, kui::ProIcon.Trash, 13.0, p.muted))
        );

    // Formula bar: [A2] | fx | [live editable cell input]
    let formula_bar = kui_ui::div(ui)
        .ml(14.0)
        .mr(14.0)
        .mt(10.0)
        .mb(10.0)
        .h(28.0)
        .rounded(6.0)
        .border_1()
        .border_color(if ui.is_focused(s.formula_editor.id) { p.focus } else { p.line_strong })
        .flex_row()
        .items_center()
        .child(
            kui_ui::div(ui)
                .w(44.0)
                .h_full()
                .flex_none()
                .border_r_1()
                .border_color(p.line_strong)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::text_el(ui, cell_ref).text_size(12.0).text_color(p.ink))
        )
        .child(
            kui_ui::div(ui)
                .w(24.0)
                .flex_none()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::text_el(ui, "fx").text_size(12.0).text_color(p.faint))
        )
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .px_pad(6.0)
                .flex_row()
                .items_center()
                .child(kui::input_line(
                    ui,
                    s.formula_editor,
                    "",
                    12.0,
                    26.0,
                    p.ink,
                    p.faint,
                    p.accent_soft,
                ))
        );

    // Spreadsheet grid (A..D x 9+ rows)
    let col_widths: f32[4] = [110.0, 82.0, 68.0, 64.0];
    let col_letters: (const u8[:])[4] = ["A", "B", "C", "D"];
    let rim_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.025) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.02) };
    let active_rim_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.055) };

    var col_head = kui_ui::div(ui)
        .h(22.0)
        .bg(rim_bg)
        .border_t_1()
        .border_b_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .child(kui_ui::div(ui).w(24.0).h_full().flex_none().border_r_1().border_color(p.line));
    for ci in 0..4 {
        let active_col = ci == sel_c;
        col_head = col_head.child(
            kui_ui::div(ui)
                .w(col_widths[ci])
                .h_full()
                .flex_none()
                .bg(if active_col { active_rim_bg } else { kgpui::transparent_black() })
                .border_r_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .justify_center()
                .child(
                    kui_ui::text_el(ui, col_letters[ci])
                        .text_size(11.0)
                        .font_weight(if active_col { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                        .text_color(if active_col { p.ink } else { p.faint })
                )
        );
    }

    let cbase = key(base, "sh-cell");
    var grid_rows = kui_ui::div(ui).flex_col();
    for ri in 0..s.sheet_rows.len {
        let active_row = ri == sel_r;
        var row_el = kui_ui::div(ui)
            .h(26.0)
            .border_b_1()
            .border_color(p.line_soft)
            .flex_row()
            .items_center()
            .child(
                kui_ui::div(ui)
                    .w(24.0)
                    .h_full()
                    .flex_none()
                    .bg(if active_row { active_rim_bg } else { rim_bg })
                    .border_r_1()
                    .border_color(p.line)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui_ui::text_el(ui, str(ri + 1)).text_size(11.0).text_color(if active_row { p.ink } else { p.faint }))
            );

        for ci in 0..4 {
            let selected = ri == sel_r && ci == sel_c;
            let cell_bold = s.cell_is_bold(ri, ci);
            var cell_el = kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(cbase, ri * 4 + ci))
                .role(kgpui::Role.Cell)
                .selected(selected)
                .tab_index(0)
                .relative()
                .w(col_widths[ci])
                .h_full()
                .flex_none()
                .px_pad(7.0)
                .border_r_1()
                .border_color(p.line_soft)
                .bg(if selected { p.chip } else { kgpui::transparent_black() })
                .flex_row()
                .items_center()
                .cursor_pointer()
                .child(
                    kui_ui::text_el(ui, s.sheet_rows[ri].cells[ci])
                        .flex_1()
                        .min_w_0()
                        .truncate()
                        .text_size(11.5)
                        .font_weight(if cell_bold { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                        .text_color(p.ink)
                );
            if selected {
                // Exact 1.5px inset focus outline + 5px bottom-right fill handle (matches Rust `BoxShadow { inset: true }` + handle).
                cell_el = cell_el
                    .child(
                        kui_ui::div(ui)
                            .id_u64(key(base, "sh-sel-outline"))
                            .absolute()
                            .inset_0()
                            .border(1.5)
                            .border_color(p.muted)
                    )
                    .child(
                        kui_ui::div(ui)
                            .id_u64(key(base, "sh-sel-handle"))
                            .absolute()
                            .right(0.0)
                            .bottom(0.0)
                            .size(5.0)
                            .bg(p.muted)
                    );
            } else {
                cell_el = cell_el.hover_bg(p.hover);
            }
            row_el = row_el.child(cell_el);
        }
        grid_rows = grid_rows.child(row_el);
    }

    var row_count: i64 = 0;
    for ri in 1..s.sheet_rows.len {
        if !sheet_row_is_blank(s.sheet_rows[ri]) { row_count += 1; }
    }

    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .child(head)
        .child(toolbar)
        .child(formula_bar)
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "sh-grid-scroll"))
                .w_full()
                .overflow_x_scroll()
                .flex_col()
                .child(kui_ui::div(ui).flex_none().flex_col().child(col_head).child(grid_rows))
        )
        .child(
            kui_ui::div(ui)
                .h(28.0)
                .px_pad(14.0)
                .flex_row()
                .items_center()
                .justify_end()
                .gap(12.0)
                .child(kui_ui::text_el(ui, str(row_count, " ", kui::tr(ui, "fabrics compared", "种面料对比"))).text_size(11.5).text_color(p.muted))
        )
}

fn render_sources_doc(s: const AgentChatRailScreen&, ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El {
    let srcs: (const u8[:])[3] = [
        "Masters of Linen",
        "Albini 1876 Mill Spec",
        "Portuguese Atelier Guide",
    ];
    let notes: (const u8[:])[3] = [
        "Flax hollow fibres wick 20% moisture before feeling damp; 150–190 gsm is standard shirting-to-overshirt territory.",
        "55% linen / 45% long-staple cotton cuts crease recovery angles in half while retaining 84% of pure linen airflow.",
        "Unlined open-front overshirts hang cleanly at 180–200 gsm without clinging to 160 gsm combed cotton T-shirts.",
    ];
    let checks: (const u8[:])[3] = [
        "Prefer 55/45 linen-cotton at 160–180 gsm for all-day drape",
        "Step up to 180–200 gsm when worn open over a jersey tee",
        "Specify enzyme wash to soften first-wear handfeel",
    ];

    var checklist = kui_ui::div(ui).w_full().flex_col().gap(6.0);
    for ci in 0..3 {
        let done = s.source_checks[ci];
        var box = kui_ui::div(ui)
            .size(14.0)
            .flex_none()
            .rounded(4.0)
            .border_1()
            .border_color(if done { p.ink } else { p.line_strong })
            .bg(if done { p.ink } else { p.card })
            .flex_row()
            .items_center()
            .justify_center();
        if done { box = box.child(kui::pro_icon(ui, kui::ProIcon.Check, 10.0, p.card)); }

        var lbl_wrap = kui_ui::div(ui)
            .relative()
            .flex_1()
            .min_w_0()
            .child(
                kui_ui::text_el(ui, checks[ci])
                    .w_full()
                    .text_size(12.5)
                    .text_color(if done { p.muted } else { p.ink })
            );
        if done {
            lbl_wrap = lbl_wrap.child(
                kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(key(base, "src-strike"), ci))
                    .absolute()
                    .left(0.0)
                    .right(0.0)
                    .top(8.5)
                    .h(1.0)
                    .bg(p.muted)
            );
        }

        checklist = checklist.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(key(base, "src-chk"), ci))
                .role(kgpui::Role.CheckBox)
                .checked(done)
                .tab_index(0)
                .w_full()
                .py_pad(3.0)
                .rounded(5.0)
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .gap(8.0)
                .cursor_pointer()
                .child(box)
                .child(lbl_wrap)
        );
    }

    var body = kui_ui::div(ui)
        .w_full()
        .pt(10.0)
        .border_t_1()
        .border_color(p.line_soft)
        .flex_col()
        .gap(10.0)
        .child(kui_ui::text_el(ui, "Summer Overshirt Fabric Notes").text_size(14.5).font_medium().text_color(p.ink));

    for i in 0..3 {
        body = body.child(
            kui_ui::div(ui)
                .pl(10.0)
                .border_l_1()
                .border_color(p.line_strong)
                .flex_col()
                .gap(2.0)
                .child(kui_ui::text_el(ui, srcs[i]).text_size(12.0).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, notes[i]).text_size(12.0).line_height(18.5).text_color(p.text))
        );
    }
    body = body.child(checklist);

    kui_ui::div(ui)
        .w_full()
        .p(14.0)
        .flex_col()
        .gap(14.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .size(26.0)
                        .flex_none()
                        .rounded(7.0)
                        .bg(p.chip)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(render_artifact_glyph(ui, RailArtifactKind.Doc, 12.0, p))
                )
                .child(
                    kui_ui::div(ui).flex_col()
                        .child(kui_ui::text_el(ui, "sources.md").text_size(12.5).font_medium().text_color(p.ink))
                        .child(kui_ui::text_el(ui, "Just now · 4 web sources").text_size(11.0).text_color(p.muted))
                )
        )
        .child(body)
}

fn render_artifacts_panel(
    s: const AgentChatRailScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    panel_w: f32,
    phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let active_slot = if s.active_artifact_tab >= 0 && s.active_artifact_tab < s.artifact_tabs.len {
        s.artifact_tabs[s.active_artifact_tab]
    } else {
        ArtifactSlot.FabricCsv
    };

    let tab_surface = key(base, "art-tab-surface");
    let wrap_base = key(base, "art-tab-wrap");
    let active_wrap_eid = kui_ui::eid_index(wrap_base, s.active_artifact_tab);
    let pill_ready = !s.is_empty() && s.artifact_tabs.len > 0
        && ui.bounds_of(tab_surface).size.width >= 1.0
        && ui.bounds_of(active_wrap_eid).size.height >= 1.0;

    var tab_list = kui_ui::div(ui)
        .id_u64(tab_surface)
        .relative()
        .flex_1()
        .min_w_0()
        .flex_row()
        .items_center()
        .gap(3.0)
        .overflow_hidden();

    if !s.is_empty() {
        if s.artifact_tabs.len > 0 {
            tab_list = tab_list.child(kui::pro_pill_indicator(
                ui,
                tab_surface,
                active_wrap_eid,
                6.0,
                p.chip,
                kgpui::transparent_black(),
                false,
            ));
        }
        for ti in 0..s.artifact_tabs.len {
            let slot = s.artifact_tabs[ti];
            let selected = ti == s.active_artifact_tab;
            let t_title = artifact_slot_title(slot, ui);
            let t_icon = artifact_slot_icon(slot);
            var wrap = kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(wrap_base, ti))
                .relative()
                .h(27.0)
                .max_w(148.0)
                .pl(7.0)
                .pr(4.0)
                .rounded(6.0)
                .bg(if selected && !pill_ready { p.chip } else { kgpui::transparent_black() })
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(kui_ui::eid_index(key(base, "art-tab"), ti))
                        .role(kgpui::Role.Tab)
                        .selected(selected)
                        .tab_index(0)
                        .min_w_0()
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .focus_ring(p.focus)
                        .cursor_pointer()
                        .child(kui::pro_icon(ui, t_icon, 13.0, if selected { p.ink } else { p.muted }))
                        .child(
                            kui_ui::text_el(ui, t_title)
                                .max_w(94.0)
                                .truncate()
                                .text_size(12.0)
                                .font_weight(if selected { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                                .text_color(if selected { p.ink } else { p.muted })
                                .whitespace_nowrap()
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(kui_ui::eid_index(key(base, "art-tab-x"), ti))
                        .role(kgpui::Role.Button)
                        .aria_label(str("Close ", t_title))
                        .tab_index(0)
                        .size(16.0)
                        .flex_none()
                        .rounded(4.0)
                        .hover_bg(p.hover)
                        .focus_ring(p.focus)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .cursor_pointer()
                        .child(kui::pro_icon(ui, kui::ProIcon.Close, 10.0, p.faint))
                );
            if !selected { wrap = wrap.hover_bg(p.hover); }
            tab_list = tab_list.child(wrap);
        }
        tab_list = tab_list.child(rail_icon_btn(
            ui,
            key(base, "art-tab-new"),
            kui::ProIcon.Plus,
            kui::tr(ui, "New tab", "新标签页"),
            24.0,
            false,
            p,
        ));
    } else {
        tab_list = tab_list.child(
            kui_ui::div(ui).px_pad(6.0).child(
                kui_ui::text_el(ui, kui::tr(ui, "Artifacts", "产物")).text_size(12.0).font_medium().text_color(p.muted)
            )
        );
    }

    let panel_head = kui_ui::div(ui)
        .h(38.0)
        .px_pad(8.0)
        .flex_none()
        .border_b_1()
        .border_color(p.line_soft)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(6.0)
        .child(tab_list)
        .child(rail_icon_btn(
            ui,
            key(base, "close-artifacts-btn"),
            kui::ProIcon.SidebarRight,
            kui::tr(ui, "Close artifacts", "收起产物面板"),
            26.0,
            false,
            p,
        ));

    let panel_body: kui_ui::El = if s.loading {
        kui_ui::div(ui)
            .w_full()
            .p(14.0)
            .flex_col()
            .gap(14.0)
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(10.0)
                    .child(kui::pro_skeleton_bar_shimmer(ui, 26.0, 26.0, 7.0, phase))
                    .child(
                        kui_ui::div(ui).flex_col().gap(5.0)
                            .child(kui::pro_skeleton_bar_shimmer(ui, 130.0, 12.0, 4.0, phase))
                            .child(kui::pro_skeleton_bar_shimmer(ui, 62.0, 10.0, 4.0, phase))
                    )
            )
            .child(kui::pro_skeleton_bar_shimmer(ui, 250.0, 24.0, 6.0, phase))
            .child(kui::pro_skeleton_bar_shimmer(ui, 268.0, 28.0, 6.0, phase))
            .child(kui::pro_skeleton_bar_shimmer(ui, 268.0, 154.0, 8.0, phase))
    } else if s.empty {
        render_empty_block(
            ui,
            kui::ProIcon.ClipboardDoc,
            kui::tr(ui, "No files yet", "暂无文件"),
            kui::tr(
                ui,
                "Comparison tables and cited sources created in a chat appear here.",
                "对话中生成的对比表格与引用来源会在此处打开。",
            ),
            p,
        )
    } else {
        match active_slot {
            FabricCsv => render_sheet_view(s, ui, base, p),
            SourcesMd => render_sources_doc(s, ui, base, p),
            NewTab => {
                let titles: (const u8[:])[2] = ["fabric-comparison.csv", "sources.md"];
                let subs: (const u8[:])[2] = [
                    "4 fabrics · gsm & crease table",
                    "4 cited textile mill sources",
                ];
                var nt = kui_ui::div(ui)
                    .w_full()
                    .p(14.0)
                    .flex_col()
                    .gap(10.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Open an artifact", "打开产物")).text_size(12.0).font_medium().text_color(p.faint));
                for si in 0..2 {
                    nt = nt.child(
                        kui_ui::div(ui)
                            .id_u64(kui_ui::eid_index(key(base, "newtab-opt"), si))
                            .role(kgpui::Role.Button)
                            .tab_index(0)
                            .w_full()
                            .py_pad(8.0)
                            .px_pad(10.0)
                            .rounded(8.0)
                            .bg(p.card)
                            .border_1()
                            .border_color(p.line)
                            .hover_bg(p.hover)
                            .focus_ring(p.focus)
                            .flex_col()
                            .gap(2.0)
                            .cursor_pointer()
                            .child(kui_ui::text_el(ui, titles[si]).text_size(12.5).font_medium().text_color(p.ink))
                            .child(kui_ui::text_el(ui, subs[si]).text_size(11.5).text_color(p.muted))
                    );
                }
                nt
            },
        }
    };

    let vtx_key = artifact_slot_index(active_slot) * 4 + (if s.loading { 1 } else { 0 }) + (if s.empty { 2 } else { 0 });

    kui_ui::div(ui)
        .id_u64(key(base, "art-panel-card"))
        .w(panel_w)
        .h_full()
        .flex_none()
        .rounded(12.0)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .overflow_hidden()
        .flex_col()
        .child(panel_head)
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "art-panel-scroll"))
                .flex_1()
                .min_h_0()
                .w_full()
                .overflow_y_scroll()
                .flex_col()
                .child(kui::pro_view_transition(ui, key(base, "art-panel-vtx"), vtx_key, panel_body))
        )
}

// --- Top-Level Render ---

fn render(s: AgentChatRailScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(s.id_str);
    s.ensure_editors(base);
    if s.started_at < 0.0 { s.started_at = kui_ui::now_secs(); }

    let total_w = if ui.viewport_w > 10.0 { ui.viewport_w } else { 1120.0 };
    let compact = total_w < 820.0;
    let dragging_chat, dragging_panel = s.update_interactions(ui, base, compact, total_w);

    let reduced = kui::disabled_motion() || ui.reduced_motion;
    if (s.loading || s.dictating || s.streaming) && !reduced {
        ui.request_animation_frame();
    }
    let phase: f32 = if (s.loading || s.dictating || s.streaming) && !reduced {
        let elapsed = max(0.0, (kui_ui::now_secs() - s.started_at) as f32) * 0.9;
        elapsed - floor(elapsed)
    } else {
        0.25
    };

    if s.standalone {
        let solo_w = min(680.0, max(260.0, total_w - 48.0));
        return render_main_column(s, ui, base, false, false, total_w, solo_w, phase, p);
    }

    let show_inline_panel = s.panel_open && total_w >= 960.0;
    let target_chat_w: f32 = if compact || s.chat_col_collapsed { 0.0 } else { s.chat_col_width };
    let anim_chat_w = max(0.0, kui::pro_spring_f32(
        ui,
        key(base, "chat-col-w-spring"),
        target_chat_w,
        0.25,
        dragging_chat,
    ));

    let target_panel_w: f32 = if show_inline_panel { s.panel_width } else { 0.0 };
    let anim_panel_w = max(0.0, kui::pro_spring_f32(
        ui,
        key(base, "art-panel-w-spring"),
        target_panel_w,
        0.26,
        dragging_panel,
    ));

    let chat_resizer = kui_ui::div(ui)
        .id_u64(key(base, "resizer-chat-col"))
        .w(6.0)
        .h_full()
        .ml(-3.0)
        .mr(-3.0)
        .flex_none()
        .cursor_ew_resize()
        .hover_bg(p.line_strong);

    let thread_avail = max(
        260.0,
        total_w
            - (if compact { 0.0 } else { 52.0 })
            - (if compact { 0.0 } else { anim_chat_w })
            - (if total_w >= 960.0 { anim_panel_w } else { 0.0 })
            - (if compact { 44.0 } else { 64.0 }),
    );

    var middle_card = kui_ui::div(ui)
        .id_u64(key(base, "middle-card"))
        .flex_1()
        .min_w_0()
        .h_full()
        .rounded(12.0)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .overflow_hidden()
        .flex_row();

    if !compact && anim_chat_w > 0.5 {
        middle_card = middle_card.child(
            kui_ui::div(ui)
                .id_u64(key(base, "chat-col-wrap"))
                .w(anim_chat_w)
                .h_full()
                .flex_none()
                .overflow_hidden()
                .child(render_chat_column(s, ui, base, "", s.chat_col_width, p))
        );
        if !s.chat_col_collapsed {
            middle_card = middle_card.child(chat_resizer);
        }
    }
    middle_card = middle_card.child(render_main_column(s, ui, base, compact, show_inline_panel, total_w, thread_avail, phase, p));

    let panel_resizer = kui_ui::div(ui)
        .id_u64(key(base, "resizer-artifacts"))
        .w(8.0)
        .h_full()
        .flex_none()
        .cursor_ew_resize()
        .hover_bg(p.line_strong);

    var stage_right = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .h_full()
        .py_pad(8.0)
        .pr(8.0)
        .flex_row()
        .child(middle_card);
    if compact { stage_right = stage_right.pl(8.0); }
    if total_w >= 960.0 && anim_panel_w > 0.5 {
        if show_inline_panel {
            stage_right = stage_right.child(panel_resizer);
        }
        stage_right = stage_right.child(
            kui_ui::div(ui)
                .id_u64(key(base, "art-panel-wrap"))
                .w(anim_panel_w)
                .h_full()
                .flex_none()
                .overflow_hidden()
                .child(render_artifacts_panel(s, ui, base, s.panel_width, phase, p))
        );
    }

    var root = kui_ui::div(ui)
        .id_u64(base)
        .relative()
        .size_full()
        .min_h(560.0)
        .bg(p.page)
        .overflow_hidden()
        .flex_row();
    if !compact {
        root = root.child(render_icon_rail(s, ui, base, "", p));
    }
    root = root.child(stage_right);

    // Mobile left combined drawer (52px icon rail + 236px chat column) with spring slide + scrim fade.
    let drawer_amt = kui::pro_phase(ui, key(base, "mobile-drawer-pres"), compact && s.mobile_drawer_open, 0.24, 0.16);
    if compact && drawer_amt > 0.001 {
        let drawer_w: f32 = min(288.0, total_w - 24.0);
        let chat_w: f32 = max(160.0, drawer_w - 52.0);
        var drawer_body = kui_ui::div(ui)
            .id_u64(key(base, "mobile-drawer-body"))
            .relative()
            .left(-drawer_w * (1.0 - drawer_amt))
            .h_full()
            .bg(p.page)
            .border_r_1()
            .border_color(p.line_strong)
            .flex_row()
            .child(render_icon_rail(s, ui, base, "m-", p))
            .child(render_chat_column(s, ui, base, "m-", chat_w, p));
        ui.nodes[drawer_body.idx].style.stop_propagation = true;

        var scrim = kui_ui::div(ui)
            .absolute()
            .overlay()
            .z_index(18)
            .inset_0()
            .bg(kgpui::hsla(0.0, 0.0, 0.0, 0.45 * drawer_amt))
            .flex_row()
            .child(drawer_body);
        if s.mobile_drawer_open {
            scrim = scrim.id_u64(key(base, "mobile-drawer-scrim"));
        }
        root = root.child(scrim);
    }

    // Mobile / medium (< 960px) right artifacts slide-over drawer with scrim + slide transition.
    let mob_art_amt = kui::pro_phase(ui, key(base, "mobile-artifacts-pres"), total_w < 960.0 && s.mobile_artifacts_open, 0.24, 0.16);
    if total_w < 960.0 && mob_art_amt > 0.001 {
        let sheet_w = min(334.0, total_w - 16.0);
        var art_holder = kui_ui::div(ui)
            .id_u64(key(base, "mobile-artifacts-body"))
            .relative()
            .right(-sheet_w * (1.0 - mob_art_amt))
            .w(sheet_w)
            .h_full()
            .p(8.0)
            .flex_none()
            .flex_row()
            .child(render_artifacts_panel(s, ui, base, sheet_w - 16.0, phase, p));
        ui.nodes[art_holder.idx].style.stop_propagation = true;

        var scrim = kui_ui::div(ui)
            .absolute()
            .overlay()
            .z_index(18)
            .inset_0()
            .bg(kgpui::hsla(0.0, 0.0, 0.0, 0.45 * mob_art_amt))
            .flex_row()
            .justify_end()
            .child(art_holder);
        if s.mobile_artifacts_open {
            scrim = scrim.id_u64(key(base, "mobile-artifacts-scrim"));
        }
        root = root.child(scrim);
    }

    // Workspace switcher popover
    let ws_amt = kui::pro_phase(ui, key(base, "ws-menu-pres"), s.ws_menu_open, 0.18, 0.12);
    if s.ws_menu_open || ws_amt > 0.001 {
        let ws_opts: (const u8[:])[3] = ["Fieldwork", "Acme", "Northwind"];
        var ws_pop = kui_ui::div(ui)
            .id_u64(key(base, "ws-menu-pop"))
            .absolute()
            .overlay()
            .z_index(22)
            .top(44.0 - 5.0 * (1.0 - ws_amt))
            .left(12.0)
            .opacity(ws_amt)
            .w(208.0)
            .p(5.0)
            .rounded(11.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .shadow_md()
            .flex_col()
            .gap(2.0)
            .child(
                kui_ui::div(ui).px_pad(8.0).py_pad(4.0).child(
                    kui_ui::text_el(ui, kui::tr(ui, "Workspaces", "工作区")).text_size(11.5).text_color(p.faint)
                )
            );
        for wi in 0..3 {
            let cur = s.workspace == ws_opts[wi];
            let hi = wi == s.ws_cursor;
            var row = kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(key(base, "ws-opt"), wi))
                .role(kgpui::Role.MenuItem)
                .tab_index(0)
                .w_full()
                .h(30.0)
                .px_pad(8.0)
                .rounded(7.0)
                .bg(if hi { p.hover } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_between()
                .cursor_pointer()
                .child(kui_ui::text_el(ui, ws_opts[wi]).text_size(12.5).text_color(p.ink));
            if cur { row = row.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)); }
            ws_pop = ws_pop.child(row);
        }
        ui.nodes[ws_pop.idx].style.stop_propagation = true;
        root = root.child(ws_pop);
    }

    // Project switcher dropdown menu with pro_pill_indicator
    let pf_amt = kui::pro_phase(ui, key(base, "project-menu-pres"), s.project_menu_open, 0.18, 0.12);
    if s.project_menu_open || pf_amt > 0.001 {
        let left_x: f32 = if compact { 20.0 } else { 60.0 };
        let pf_surface = key(base, "pf-menu-surface");
        let pf_base = key(base, "pf-opt");
        let act_pf_eid = kui_ui::eid_index(pf_base, project_filter_index(s.project_filter));
        let pf_pill_ready = ui.bounds_of(pf_surface).size.width >= 1.0
            && ui.bounds_of(act_pf_eid).size.height >= 1.0;

        var pf_list = kui_ui::div(ui)
            .id_u64(pf_surface)
            .relative()
            .w_full()
            .flex_col()
            .gap(2.0)
            .child(kui::pro_pill_indicator(
                ui,
                pf_surface,
                act_pf_eid,
                7.0,
                p.chip,
                kgpui::transparent_black(),
                false,
            ));

        let pf_opts = project_filter_all();
        for pi in 0..5 {
            let filter = pf_opts[pi];
            let selected = s.project_filter == filter;
            let highlighted = pi == s.project_cursor;
            var row = kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(pf_base, pi))
                .role(kgpui::Role.MenuItem)
                .selected(selected)
                .tab_index(0)
                .relative()
                .w_full()
                .h(30.0)
                .px_pad(8.0)
                .rounded(7.0)
                .bg(if selected && !pf_pill_ready { p.chip } else if !selected && highlighted { p.hover } else { kgpui::transparent_black() })
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_between()
                .cursor_pointer()
                .child(
                    kui_ui::text_el(ui, project_filter_label(filter, ui))
                        .text_size(12.5)
                        .font_weight(if selected { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                        .text_color(p.ink)
                );
            if !selected { row = row.hover_bg(p.hover); }
            if selected { row = row.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)); }
            pf_list = pf_list.child(row);
        }

        var pf_pop = kui_ui::div(ui)
            .id_u64(key(base, "project-menu-pop"))
            .absolute()
            .overlay()
            .z_index(22)
            .top(48.0 - 5.0 * (1.0 - pf_amt))
            .left(left_x)
            .opacity(pf_amt)
            .w(214.0)
            .p(5.0)
            .rounded(11.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .shadow_md()
            .flex_col()
            .child(pf_list);
        ui.nodes[pf_pop.idx].style.stop_propagation = true;
        root = root.child(pf_pop);
    }

    // Notifications popover
    let notif_amt = kui::pro_phase(ui, key(base, "notif-pop-pres"), s.notif_open, 0.18, 0.12);
    if s.notif_open || notif_amt > 0.001 {
        var notif_pop = kui_ui::div(ui)
            .id_u64(key(base, "notif-pop"))
            .absolute()
            .overlay()
            .z_index(22)
            .bottom(84.0 - 5.0 * (1.0 - notif_amt))
            .left(56.0)
            .opacity(notif_amt)
            .w(264.0)
            .p(10.0)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .shadow_md()
            .flex_col()
            .gap(6.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Notifications", "通知")).text_size(12.0).font_medium().text_color(p.ink))
            .child(kui_ui::text_el(ui, "Portuguese mill lead times finished indexing 4 spec sheets.").text_size(12.0).line_height(18.0).text_color(p.text));
        ui.nodes[notif_pop.idx].style.stop_propagation = true;
        root = root.child(notif_pop);
    }

    // Account menu popover
    let acct_amt = kui::pro_phase(ui, key(base, "acct-pop-pres"), s.account_menu_open, 0.18, 0.12);
    if s.account_menu_open || acct_amt > 0.001 {
        let acct_items: (const u8[:])[3] = [
            kui::tr(ui, "Profile", "个人资料"),
            kui::tr(ui, "Keyboard shortcuts", "快捷键"),
            kui::tr(ui, "Sign out", "退出登录"),
        ];
        var acct_pop = kui_ui::div(ui)
            .id_u64(key(base, "acct-pop"))
            .absolute()
            .overlay()
            .z_index(22)
            .bottom(12.0 - 5.0 * (1.0 - acct_amt))
            .left(56.0)
            .opacity(acct_amt)
            .w(208.0)
            .p(5.0)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .shadow_md()
            .flex_col()
            .gap(2.0)
            .child(
                kui_ui::div(ui).px_pad(8.0).py_pad(5.0).child(
                    kui_ui::text_el(ui, s.user_name).text_size(12.0).font_medium().text_color(p.ink)
                )
            );
        for ai in 0..3 {
            acct_pop = acct_pop.child(
                kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(key(base, "acct-opt"), ai))
                    .role(kgpui::Role.MenuItem)
                    .tab_index(0)
                    .w_full()
                    .h(29.0)
                    .px_pad(8.0)
                    .rounded(7.0)
                    .hover_bg(p.hover)
                    .focus_ring(p.focus)
                    .flex_row()
                    .items_center()
                    .cursor_pointer()
                    .child(kui_ui::text_el(ui, acct_items[ai]).text_size(12.5).text_color(p.text))
            );
        }
        ui.nodes[acct_pop.idx].style.stop_propagation = true;
        root = root.child(acct_pop);
    }

    // Command search modal (⌘K) with live filtering, project badges & keyboard navigation
    let srch_amt = kui::pro_phase(ui, key(base, "cmd-search-pres"), s.search_open, 0.22, 0.14);
    if s.search_open || srch_amt > 0.001 {
        let matches = search_matches(s);
        let cur = if matches.len > 0 { min(matches.len - 1, max(0, s.search_cursor)) } else { 0 };
        var match_rows = kui_ui::div(ui).w_full().p(6.0).flex_col().gap(2.0);
        if matches.len == 0 {
            match_rows = match_rows.child(
                kui_ui::div(ui).w_full().h(36.0).px_pad(8.0).flex_row().items_center().child(
                    kui_ui::text_el(ui, kui::tr(ui, "No matching chats", "无匹配对话")).text_size(12.5).text_color(p.faint)
                )
            );
        } else {
            for mi in 0..matches.len {
                let item = s.threads[matches[mi]];
                let proj_tag: const u8[:] = if item.has_project {
                    project_filter_label(item.project, ui)
                } else {
                    kui::tr(ui, "Chats", "对话")
                };
                match_rows = match_rows.child(
                    kui_ui::div(ui)
                        .id_u64(kui_ui::eid_index(key(base, "sres"), mi))
                        .role(kgpui::Role.ListBoxOption)
                        .selected(mi == cur)
                        .tab_index(0)
                        .w_full()
                        .h(32.0)
                        .px_pad(8.0)
                        .rounded(7.0)
                        .bg(if mi == cur { p.hover } else { kgpui::transparent_black() })
                        .hover_bg(p.hover)
                        .focus_ring(p.focus)
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(10.0)
                        .cursor_pointer()
                        .child(kui_ui::text_el(ui, item.title).flex_1().min_w_0().truncate().text_size(13.0).text_color(p.ink))
                        .child(kui_ui::text_el(ui, proj_tag).flex_none().text_size(11.5).text_color(p.faint).whitespace_nowrap())
                );
            }
        }

        let scrim_max: f32 = if p.dark { 0.45 } else { 0.16 };
        var dlg = kui_ui::div(ui)
            .id_u64(key(base, "cmd-search-dialog"))
            .role(kgpui::Role.Dialog)
            .aria_label(kui::tr(ui, "Search chats", "搜索对话"))
            .opacity(srch_amt)
            .w(min(440.0, total_w * 0.92))
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .shadow_lg()
            .overflow_hidden()
            .flex_col()
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .h(42.0)
                    .px_pad(12.0)
                    .border_b_1()
                    .border_color(p.line)
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Search, 15.0, p.muted))
                    .child(kui::input_line(
                        ui,
                        s.search_editor,
                        kui::tr(ui, "Search chats and projects...", "搜索对话与项目…"),
                        13.0,
                        28.0,
                        p.ink,
                        p.muted,
                        p.accent_soft,
                    ))
                    .child(
                        kui_ui::div(ui)
                            .flex_none()
                            .px_pad(5.0)
                            .py_pad(2.0)
                            .rounded(4.0)
                            .bg(p.chip)
                            .child(kui_ui::text_el(ui, "ESC").text_size(11.0).text_color(p.faint))
                    )
            )
            .child(match_rows);
        ui.nodes[dlg.idx].style.stop_propagation = true;

        var scrim = kui_ui::div(ui)
            .absolute()
            .overlay()
            .z_index(30)
            .inset_0()
            .bg(kgpui::hsla(0.0, 0.0, 0.0, scrim_max * srch_amt))
            .pt(76.0 + 8.0 * (1.0 - srch_amt))
            .flex_row()
            .items_start()
            .justify_center()
            .child(dlg);
        if s.search_open { scrim = scrim.id_u64(key(base, "cmd-search-scrim")); }
        root = root.child(scrim);
    }

    // Timed feedback toast (Copy / Regenerate)
    root = root.child(kui::pro_timed_toast(ui, key(base, "rail-toast"), s.toast_timer, s.toast_msg));

    root
}

// Session-isolated demo previews (zero bitpacking loss, safe multi-preview isolation).
var previews: AgentChatRailScreen[16] = [AgentChatRailScreen {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if ui.begin_demo("agent-chat-rail:preview") {
        s = new("agent-chat-rail");
    }
    s.render(ui)
}
