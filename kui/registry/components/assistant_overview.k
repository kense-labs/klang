// AssistantOverview — AI workspace overview with Kense KUI brand header, tool-enabled prompt composer,
// 40-week interactive activity heatmap with keyboard navigation, recent chats, credit usage meter,
// generated files with extension-preserving truncation, and month-over-month deltas.
// Faithful 1:1 pure-K source-to-source port of KUI registry/src/components/assistant_overview.rs.

namespace kui_assistant_overview;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.text;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.clipboard;
import primitives.editor;
import primitives.pro_icons;
import primitives.brand_mark;
import primitives.kense_mark;
import components.pro_chrome;
import components.app_shell;

// --- Authoritative Inline SVG Artwork (verbatim from assistant_overview.rs) ---

const HAND_APPROVAL_SVG: const u8[:] = "<path d=\"M52.5305 32.6557V24.8463C52.5305 22.1016 54.7555 19.8766 57.5001 19.8766C60.2448 19.8766 62.4698 22.1016 62.4698 24.8463V42.027C62.4698 53.3194 53.3154 62.4735 42.0233 62.4735H34.2388M22.7127 39.7552L15.94 31.8537C14.8314 30.5602 13.2129 29.8159 11.5094 29.8159H11.1235C8.11379 29.8159 5.67395 32.2558 5.67395 35.2655C5.67395 36.3412 5.99241 37.393 6.58919 38.2881L16.4118 53.0221C20.3482 58.9269 26.9753 62.4735 34.0719 62.4735\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M52.534 24.1378V16.3284C52.534 13.5837 50.3091 11.3588 47.5644 11.3588C44.8197 11.3588 42.5948 13.5837 42.5948 16.3284V29.8174\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M42.5958 29.8198V10.6513C42.5958 7.90661 40.3708 5.68163 37.6262 5.68163C34.8815 5.68163 32.6565 7.90661 32.6565 10.6513V28.4\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M32.6576 28.3975V16.3284C32.6576 13.5837 30.4326 11.3588 27.6879 11.3588C24.9433 11.3588 22.7183 13.5837 22.7183 16.3284V39.7567\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";

const SHIELD_ALERT_SVG: const u8[:] = "<path d=\"M33.2482 22.1795V33.27\" stroke=\"currentColor\" stroke-width=\"4.6\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M33.5966 43.67H33.2501M33.9432 43.67C33.9432 44.0529 33.633 44.3631 33.2501 44.3631C32.8672 44.3631 32.5569 44.0529 32.5569 43.67C32.5569 43.2871 32.8672 42.9768 33.2501 42.9768C33.633 42.9768 33.9432 43.2871 33.9432 43.67Z\" stroke=\"currentColor\" stroke-width=\"4.6\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M58.202 31.0087V22.9595C58.202 18.4124 58.202 16.1389 57.0816 14.6555C55.9612 13.1722 53.4278 12.452 48.3612 11.0118C44.8995 10.0278 41.848 8.84228 39.41 7.76002C36.0859 6.28445 34.4237 5.54666 33.2484 5.54666C32.0728 5.54666 30.4109 6.28445 27.0868 7.76002C24.6487 8.84228 21.5973 10.0278 18.1357 11.0118C13.069 12.452 10.5356 13.1722 9.4152 14.6555C8.29475 16.1389 8.29475 18.4124 8.29475 22.9595V31.0087C8.29475 46.605 22.3319 55.9626 29.3498 59.6666C31.0331 60.5549 31.8748 60.9991 33.2484 60.9991C34.622 60.9991 35.4635 60.5549 37.1467 59.6666C44.1648 55.9626 58.202 46.605 58.202 31.0087Z\" stroke=\"currentColor\" stroke-width=\"4.6\" stroke-linecap=\"round\"></path>";

const CHAT_DOTS_SVG: const u8[:] = "<path d=\"M21.5 12C21.5 17.2467 17.2467 21.5 12 21.5C10.3719 21.5 8.8394 21.0904 7.5 20.3687C5.63177 19.362 4.37462 20.2979 3.26592 20.4658C3.09774 20.4913 2.93024 20.4302 2.80997 20.31C2.62741 20.1274 2.59266 19.8451 2.6935 19.6074C3.12865 18.5818 3.5282 16.6382 2.98341 15C2.6698 14.057 2.5 13.0483 2.5 12C2.5 6.75329 6.75329 2.5 12 2.5C17.2467 2.5 21.5 6.75329 21.5 12Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M12.1257 12H12.0007M8.125 12H8M16.125 12H16M12.2507 12C12.2507 12.1381 12.1388 12.25 12.0007 12.25C11.8627 12.25 11.7507 12.1381 11.7507 12C11.7507 11.8619 11.8627 11.75 12.0007 11.75C12.1388 11.75 12.2507 11.8619 12.2507 12ZM8.25 12C8.25 12.1381 8.13807 12.25 8 12.25C7.86193 12.25 7.75 12.1381 7.75 12C7.75 11.8619 7.86193 11.75 8 11.75C8.13807 11.75 8.25 11.8619 8.25 12ZM16.25 12C16.25 12.1381 16.1381 12.25 16 12.25C15.8619 12.25 15.75 12.1381 15.75 12C15.75 11.8619 15.8619 11.75 16 11.75C16.1381 11.75 16.25 11.8619 16.25 12Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

const USAGE_TREND_SVG: const u8[:] = "<path d=\"M4.31802 19.682C3 18.364 3 16.2426 3 12C3 7.75736 3 5.63604 4.31802 4.31802C5.63604 3 7.75736 3 12 3C16.2426 3 18.364 3 19.682 4.31802C21 5.63604 21 7.75736 21 12C21 16.2426 21 18.364 19.682 19.682C18.364 21 16.2426 21 12 21C7.75736 21 5.63604 21 4.31802 19.682Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M7 14L9.79289 11.2071C10.1834 10.8166 10.8166 10.8166 11.2071 11.2071L12.7929 12.7929C13.1834 13.1834 13.8166 13.1834 14.2071 12.7929L17 10\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

const FILES_HEAD_SVG: const u8[:] = "<path d=\"M8 7L16 7\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M8 11L12 11\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M13 21.5V21C13 18.1716 13 16.7574 13.8787 15.8787C14.7574 15 16.1716 15 19 15H19.5M20 13.3431V10C20 6.22876 20 4.34315 18.8284 3.17157C17.6569 2 15.7712 2 12 2C8.22877 2 6.34315 2 5.17157 3.17157C4 4.34314 4 6.22876 4 10L4 14.5442C4 17.7892 4 19.4117 4.88607 20.5107C5.06508 20.7327 5.26731 20.9349 5.48933 21.1139C6.58831 22 8.21082 22 11.4558 22C12.1614 22 12.5141 22 12.8372 21.886C12.9044 21.8623 12.9702 21.835 13.0345 21.8043C13.3436 21.6564 13.593 21.407 14.0919 20.9081L18.8284 16.1716C19.4065 15.5935 19.6955 15.3045 19.8478 14.9369C20 14.5694 20 14.1606 20 13.3431Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

const FILE_DOC_GLYPH_SVG: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.45\"></path><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"></path><path d=\"M4 6.6h4M4 8.6h2.6\" stroke=\"currentColor\" stroke-width=\"1.1\" stroke-linecap=\"round\"></path>";

const FILE_SHEET_GLYPH_SVG: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.45\"></path><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"></path><rect x=\"3.4\" y=\"5.6\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"6.3\" y=\"5.6\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"3.4\" y=\"7.8\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"6.3\" y=\"7.8\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect>";

const TRAY_FOLDER_MARKUP: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 67 67\" width=\"48\" height=\"48\" fill=\"none\"><path d=\"M11.17 15.35v15.36h44.67v-6.98c0-3.86-3.13-6.98-6.98-6.98H33.5l-3.93-5.89a5.58 5.58 0 0 0-4.64-2.49h-6.78c-3.86 0-6.98 3.13-6.98 6.98Z\" fill=\"#00A1FF\"></path><path d=\"M33.5 16.75l-3.93-5.89a5.58 5.58 0 0 0-4.64-2.49h-6.78c-3.86 0-6.98 3.13-6.98 6.98v15.36h44.67v-6.98c0-3.86-3.13-6.98-6.98-6.98H33.5Zm0 0h-9.77\" stroke=\"#00A1FF\" stroke-width=\"4.19\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M6.59 42.38c-1.05-5.26-1.57-7.89-.08-9.67l.31-.34c1.66-1.66 4.59-1.66 10.45-1.66h32.46c5.86 0 8.79 0 10.45 1.66l.31.34c1.49 1.78.97 4.41-.08 9.67-1.51 7.56-2.26 11.34-5.1 13.66l-.6.46c-3.01 2.13-7.23 2.13-15.66 2.13h-11.1c-8.43 0-12.64 0-15.66-2.13l-.6-.46c-2.84-2.32-3.6-6.1-5.1-13.66Z\" fill=\"#3CC7FF\" stroke=\"#3CC7FF\" stroke-width=\"4.19\"></path></svg>";

// Exact ClickUp geometry & centered 49.7096 x 59.6884 viewBox (uses solid midpoint stops since KGPUI SVG skips url(#) gradients).
const CLICKUP_MARK_MARKUP: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 49.7096 59.6884\" width=\"48\" height=\"48\" fill=\"none\"><path fill-rule=\"evenodd\" clip-rule=\"evenodd\" d=\"M0 45.9002L9.1618 38.8247C14.0602 45.1745 19.2307 48.1679 24.9455 48.1679C30.6603 48.1679 35.7401 45.2652 40.3663 38.9154L49.7096 45.8094C42.997 54.8805 34.6516 59.6882 24.9455 59.6882C15.3301 59.6882 6.89403 54.8805 0 45.9002Z\" fill=\"#7B68EE\"></path><path fill-rule=\"evenodd\" clip-rule=\"evenodd\" d=\"M24.9535 15.3301L8.62558 29.3903L1.09657 20.5914L25.0442 0L48.8105 20.5914L41.1908 29.2996L24.9535 15.3301Z\" fill=\"#FF3B9A\"></path></svg>";

// Exact 40-week x 7-day activity intensity matrix (0..=4) from upstream assistant_overview.rs.
const DEFAULT_HEATMAP_LEVELS: u8[280] = [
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

const DEFAULT_ASSISTANT_REPLY: const u8[:] = "Pulled the latest numbers across Q3 Campaign and updated your workspace summary with current channel allocations and launch owners.";

// --- Public Domain Types (1:1 parity with Rust assistant_overview.rs) ---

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
    id: const u8[:] = "auto",
    name: const u8[:] = "Auto",
    provider: const u8[:] = "",
    summary: const u8[:] = "",
}

struct OverviewActivityDay {
    index: i64 = 0,
    date_label: u8[..16] = [],
    level: u8 = 0,
    chats: i64 = 0,
}

struct OverviewChatItem {
    id: const u8[:] = "",
    title: const u8[:] = "",
    updated_label: const u8[:] = "",
}

struct OverviewFileItem {
    id: const u8[:] = "",
    filename: const u8[:] = "",
    updated_label: const u8[:] = "",
    kind: OverviewFileKind = OverviewFileKind.Document,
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

struct ConnectedApp {
    name: const u8[:] = "",
    enabled: bool = false,
}

enum AssistantOverviewEvent {
    Navigate { label: u8[..64] },
    SubmitPrompt {
        prompt: u8[..256],
        model_id: u8[..48],
        approval: OverviewApprovalMode,
        has_folder: bool,
        folder: u8[..64],
    },
    OpenChat { id: u8[..64] },
    OpenFile { filename: u8[..64] },
    InspectDay {
        date_label: u8[..16],
        chats: i64,
    },
    SelectModel { model_id: u8[..48] },
    SelectFolder {
        has_folder: bool,
        folder: u8[..64],
    },
    ToggleIntegration {
        app: u8[..48],
        enabled: bool,
    },
}

enum OpenMenu {
    None,
    Add,
    Approval,
    Model,
    Folder,
    Apps,
}

enum ActiveTurn {
    User {
        text: u8[..256],
        has_folder: bool,
        folder: u8[..64],
    },
    Assistant {
        text: u8[..256],
        artifact: u8[..64],
        is_sheet: bool,
        streaming: bool,
    },
}

struct AssistantOverviewScreen {
    id_str: const u8[:] = "assistant-overview",
    shell: kui::AppShell = kui::AppShell { id_str: "assistant-overview-shell", .. },
    standalone: bool = false,
    workspace: const u8[:] = "Acme",
    user_name: const u8[:] = "Alex Morgan",
    user_email: const u8[:] = "alex@acme.ai",
    brand_title: const u8[:] = "KUI",
    loading: bool = false,
    empty: bool = false,
    composer_editor: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.InlineMulti, .. },
    editor_focused: bool = false,
    open_menu: OpenMenu = OpenMenu.None,
    last_menu: OpenMenu = OpenMenu.Model,
    approval_mode: OverviewApprovalMode = OverviewApprovalMode.RequestApproval,
    models: OverviewModelOption[..12] = [],
    selected_model: i64 = 0,
    folders: (const u8[:])[..8] = [],
    active_folder: i64 = -1,
    connected_apps: ConnectedApp[..8] = [],
    web_search_enabled: bool = true,
    attachments: u8[..64][..8] = [],
    activity_days: OverviewActivityDay[..280] = [],
    active_day: i64 = -1,
    last_active_day: i64 = 0,
    total_files_count: i64 = 214,
    total_automations_count: i64 = 38,
    date_range_label: const u8[:] = "Feb – Nov",
    recent_chats: OverviewChatItem[..12] = [],
    more_chats_count: i64 = 6,
    usage: OverviewUsageStats = OverviewUsageStats {},
    files: OverviewFileItem[..12] = [],
    more_files_count: i64 = 11,
    monthly: OverviewMonthlyStats = OverviewMonthlyStats {},
    turns: ActiveTurn[..16] = [],
    recording: bool = false,
    streaming: bool = false,
    stream_full: u8[..256] = [],
    stream_started_at: f64 = -1.0,
    boot_at: f64 = -1.0,
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    toast_message: u8[..96] = [],
    events: AssistantOverviewEvent[..16] = [],
}

// --- Pure Helpers & Constructors ---

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn buf16(s: const u8[:]) -> u8[..16] {
    var b: u8[..16] = [];
    var n = min(s.len, 16);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { b.append(s[0..n]); }
    b
}

fn buf48(s: const u8[:]) -> u8[..48] {
    var b: u8[..48] = [];
    var n = min(s.len, 48);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { b.append(s[0..n]); }
    b
}

fn buf64(s: const u8[:]) -> u8[..64] {
    var b: u8[..64] = [];
    var n = min(s.len, 64);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { b.append(s[0..n]); }
    b
}

fn buf96(s: const u8[:]) -> u8[..96] {
    var b: u8[..96] = [];
    var n = min(s.len, 96);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { b.append(s[0..n]); }
    b
}

fn buf256(s: const u8[:]) -> u8[..256] {
    var b: u8[..256] = [];
    var n = min(s.len, 256);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { b.append(s[0..n]); }
    b
}

fn trim_ws(s: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    var hi: i64 = s.len;
    while lo < hi && (s[lo] == ' ' || s[lo] == '\t' || s[lo] == '\r' || s[lo] == '\n') { lo += 1; }
    while hi > lo && (s[hi - 1] == ' ' || s[hi - 1] == '\t' || s[hi - 1] == '\r' || s[hi - 1] == '\n') { hi -= 1; }
    s[lo..hi]
}

fn ascii_eq_ci(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len {
        var ca = a[i];
        var cb = b[i];
        if ca >= 'A' && ca <= 'Z' { ca += 32; }
        if cb >= 'A' && cb <= 'Z' { cb += 32; }
        if ca != cb { return false; }
    }
    true
}

fn items_baseline(e: kui_ui::El) -> kui_ui::El {
    e.ui.nodes[e.idx].style.align_items = kui_ui::Align.Baseline;
    e
}

fn flex_basis_pct(e: kui_ui::El, frac: f32) -> kui_ui::El {
    e.ui.nodes[e.idx].style.flex_basis = kui_ui::SizeSpec.Percent { frac: frac };
    e
}

fn tray_folder_icon(ui: kui_ui::Ui&, side: f32) -> kui_ui::El {
    kui_ui::svg_el(ui, TRAY_FOLDER_MARKUP, side, 67.0, kui_ui::rgb(0x00a1ff))
}

fn clickup_mark(ui: kui_ui::Ui&, side: f32) -> kui_ui::El {
    kui_ui::svg_el(ui, CLICKUP_MARK_MARKUP, side, 59.6884, kui_ui::rgb(0x7b68ee))
}

// Arbitrary-magnitude thousands formatter matching Rust assistant_overview::format_thousands.
fn format_thousands(n_in: i64) -> u8[>..] {
    let neg = n_in < 0;
    var v: i64 = if neg { -n_in } else { n_in };
    let digits = str(v);
    var out: u8[>..] = [];
    if neg { out.push('-'); }
    let len = digits.len;
    for i in 0..len {
        let rem = len - i;
        if i > 0 && (rem % 3) == 0 {
            out.push(',');
        }
        out.push(digits[i]);
    }
    out
}

// Split a filename into (stem, extension_with_dot) so long stems truncate without hiding .md or .csv.
fn split_filename_extension(filename: const u8[:]) -> const u8[:], const u8[:] {
    var dot_idx: i64 = -1;
    var i: i64 = filename.len - 1;
    while i >= 0 {
        if filename[i] == '.' {
            dot_idx = i;
            break;
        }
        i -= 1;
    }
    if dot_idx > 0 && dot_idx + 1 < filename.len {
        return filename[0..dot_idx], filename[dot_idx..filename.len];
    }
    return filename, "";
}

// Normalized usage fill ratio in 0.0..=1.0 (matches OverviewUsageStats::share).
fn share(u: const OverviewUsageStats&) -> f32 {
    if u.limit_credits <= 0 { return 0.0; }
    kui_ui::clamp01((u.used_credits as f32) / u.limit_credits)
}

// Return true when used_credits exceeds limit_credits (matches OverviewUsageStats::is_over_limit).
fn is_over_limit(u: const OverviewUsageStats&) -> bool {
    u.limit_credits > 0 && u.used_credits > u.limit_credits
}

// Keyboard navigation across the 40-week x 7-day heatmap (matches step_heatmap_index).
fn step_heatmap_index(current: i64, total: i64, key_name: const u8[:]) -> i64, bool {
    if total <= 0 { return 0, false; }
    let last = total - 1;
    if ascii_eq_ci(key_name, "left") || ascii_eq_ci(key_name, "arrowleft") {
        return max(0, current - 7), true;
    }
    if ascii_eq_ci(key_name, "right") || ascii_eq_ci(key_name, "arrowright") {
        return min(last, current + 7), true;
    }
    if ascii_eq_ci(key_name, "up") || ascii_eq_ci(key_name, "arrowup") {
        return max(0, current - 1), true;
    }
    if ascii_eq_ci(key_name, "down") || ascii_eq_ci(key_name, "arrowdown") {
        return min(last, current + 1), true;
    }
    if ascii_eq_ci(key_name, "home") {
        return 0, true;
    }
    if ascii_eq_ci(key_name, "end") {
        return last, true;
    }
    return 0, false;
}

fn default_activity_days() -> OverviewActivityDay[..280] {
    let m_names: (const u8[:])[10] = ["Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov"];
    let m_lens: i64[10] = [28, 31, 30, 31, 30, 31, 31, 30, 31, 30];
    var month_idx: i64 = 0;
    var day_of_month: i64 = 9;
    var bonus_remaining: i64 = 20;
    var days: OverviewActivityDay[..280] = [];

    for idx in 0..280 {
        let lvl = DEFAULT_HEATMAP_LEVELS[idx];
        let mi = min(month_idx, 9);
        let dlbl = str(m_names[mi], " ", day_of_month);

        day_of_month += 1;
        if day_of_month > m_lens[mi] && month_idx + 1 < 10 {
            month_idx += 1;
            day_of_month = 1;
        }

        var chats: i64 = match lvl as i64 {
            0 => 0,
            1 => 1,
            2 => 3,
            3 => 6,
            _ => 9,
        };
        if (lvl as i64) >= 3 && bonus_remaining > 0 {
            chats += 1;
            bonus_remaining -= 1;
        }
        days.push(OverviewActivityDay {
            index: idx,
            date_label: buf16(dlbl),
            level: lvl,
            chats: chats,
        });
    }
    days
}

fn default_models() -> OverviewModelOption[..12] {
    var out: OverviewModelOption[..12] = [];
    out.push(OverviewModelOption { id: "auto", name: "Auto", provider: "", summary: "Best model for each task" });
    out.push(OverviewModelOption { id: "claude-sonnet-4-5", name: "Claude Sonnet 4.5", provider: "Claude", summary: "Everyday writing & code" });
    out.push(OverviewModelOption { id: "claude-opus-4-1", name: "Claude Opus 4.1", provider: "Claude", summary: "Deep reasoning & synthesis" });
    out.push(OverviewModelOption { id: "gpt-5", name: "GPT-5", provider: "OpenAI", summary: "Fast multimodal reasoning" });
    out.push(OverviewModelOption { id: "o3", name: "o3", provider: "OpenAI", summary: "Step-by-step analysis" });
    out.push(OverviewModelOption { id: "gemini-2-5-pro", name: "Gemini 2.5 Pro", provider: "Gemini", summary: "Long context & workspace docs" });
    out.push(OverviewModelOption { id: "deepseek-r1", name: "DeepSeek R1", provider: "DeepSeek", summary: "Structured verification" });
    out
}

fn approval_mode_label(ui: const kui_ui::Ui&, mode: OverviewApprovalMode) -> const u8[:] {
    match mode {
        RequestApproval => kui::tr(ui, "Request approval", "请求审批"),
        AutoApproveSafe => kui::tr(ui, "Auto-approve safe", "只读自动批准"),
        FullAccess => kui::tr(ui, "Full access", "完全自动执行"),
    }
}

fn approval_mode_desc(ui: const kui_ui::Ui&, mode: OverviewApprovalMode) -> const u8[:] {
    match mode {
        RequestApproval => kui::tr(ui, "Ask before writes or external actions", "写入或外部操作前询问"),
        AutoApproveSafe => kui::tr(ui, "Read workspace docs without pausing", "安全读取文档无需暂停"),
        FullAccess => kui::tr(ui, "Execute actions without confirmation", "无需确认直接执行"),
    }
}

fn approval_mode_index(mode: OverviewApprovalMode) -> i64 {
    match mode {
        RequestApproval => 0,
        AutoApproveSafe => 1,
        FullAccess => 2,
    }
}

fn menu_key_id(menu: OpenMenu) -> i64 {
    match menu {
        None => 0,
        Add => 1,
        Approval => 2,
        Model => 3,
        Folder => 4,
        Apps => 5,
    }
}

// --- Screen Constructor, Builders & Runtime API (1:1 parity with Rust) ---

fn new(id: const u8[:] = "assistant-overview") -> AssistantOverviewScreen {
    let base = kui_ui::eid_hash(id);
    var sh = kui::app_shell_new(id, kui::AppShellLayout.Inset)
        .app_shell_with_preset(kui::AppShellPreset.Chat)
        .app_shell_with_workspace("Acme")
        .app_shell_with_active(0)
        .app_shell_with_work_area(true, false);

    var folders: (const u8[:])[..8] = [];
    folders.push("Q3 Campaign");
    folders.push("Brand assets");
    folders.push("Hiring");
    folders.push("Research");

    var apps: ConnectedApp[..8] = [];
    apps.push(ConnectedApp { name: "Gmail", enabled: true });
    apps.push(ConnectedApp { name: "Slack", enabled: true });
    apps.push(ConnectedApp { name: "ClickUp", enabled: true });
    apps.push(ConnectedApp { name: "Linear", enabled: false });
    apps.push(ConnectedApp { name: "Notion", enabled: false });

    var chats: OverviewChatItem[..12] = [];
    chats.push(OverviewChatItem { id: "q3-launch", title: "Q3 launch messaging", updated_label: "2 hours ago" });
    chats.push(OverviewChatItem { id: "linen-hooks", title: "Ad hooks for the linen overshirt", updated_label: "Yesterday" });
    chats.push(OverviewChatItem { id: "partner-logos", title: "Logo usage on partner sites", updated_label: "3 days ago" });

    var files: OverviewFileItem[..12] = [];
    files.push(OverviewFileItem { id: "plan-md", filename: "q3-launch-plan.md", updated_label: "1 hour ago", kind: OverviewFileKind.Document });
    files.push(OverviewFileItem { id: "budget-csv", filename: "budget-by-channel.csv", updated_label: "Yesterday", kind: OverviewFileKind.Spreadsheet });
    files.push(OverviewFileItem { id: "pricing-csv", filename: "competitor-pricing.csv", updated_label: "Tue", kind: OverviewFileKind.Spreadsheet });

    AssistantOverviewScreen {
        id_str: id,
        shell: sh,
        standalone: false,
        workspace: "Acme",
        user_name: "Alex Morgan",
        user_email: "alex@acme.ai",
        brand_title: "KUI",
        loading: false,
        empty: false,
        composer_editor: kui::Editor {
            id: key(base, "ov-composer-editor"),
            mode: kui::InputMode.InlineMulti,
            placeholder: "Help me brainstorm ideas for…",
            ..
        },
        editor_focused: false,
        open_menu: OpenMenu.None,
        last_menu: OpenMenu.Model,
        approval_mode: OverviewApprovalMode.RequestApproval,
        models: default_models(),
        selected_model: 0,
        folders: folders,
        active_folder: -1,
        connected_apps: apps,
        web_search_enabled: true,
        attachments: [],
        activity_days: default_activity_days(),
        active_day: -1,
        last_active_day: 0,
        total_files_count: 214,
        total_automations_count: 38,
        date_range_label: "Feb – Nov",
        recent_chats: chats,
        more_chats_count: 6,
        usage: OverviewUsageStats {},
        files: files,
        more_files_count: 11,
        monthly: OverviewMonthlyStats {},
        turns: [],
        recording: false,
        streaming: false,
        stream_full: [],
        stream_started_at: -1.0,
        boot_at: -1.0,
        toast_timer: kui::ProToastTimer {},
        toast_message: [],
        events: [],
    }
}

fn with_standalone(s: AssistantOverviewScreen, standalone: bool) -> AssistantOverviewScreen {
    var out = s;
    out.standalone = standalone;
    out
}

fn with_workspace(s: AssistantOverviewScreen, workspace: const u8[:]) -> AssistantOverviewScreen {
    var out = s;
    out.workspace = workspace;
    out.shell = out.shell.app_shell_with_workspace(workspace);
    out
}

fn with_user(s: AssistantOverviewScreen, name: const u8[:], email: const u8[:]) -> AssistantOverviewScreen {
    var out = s;
    out.user_name = name;
    out.user_email = email;
    out
}

fn with_brand_title(s: AssistantOverviewScreen, title: const u8[:]) -> AssistantOverviewScreen {
    var out = s;
    out.brand_title = title;
    out
}

fn with_recent_chats(s: AssistantOverviewScreen, chats: const OverviewChatItem[:], more_count: i64) -> AssistantOverviewScreen {
    var out = s;
    out.recent_chats.resize(0);
    let n = min(chats.len, 12);
    for i in 0..n { out.recent_chats.push(chats[i]); }
    out.more_chats_count = max(0, more_count);
    out
}

fn with_usage(s: AssistantOverviewScreen, usage: OverviewUsageStats) -> AssistantOverviewScreen {
    var out = s;
    out.usage = usage;
    out
}

fn with_files(s: AssistantOverviewScreen, files: const OverviewFileItem[:], more_count: i64) -> AssistantOverviewScreen {
    var out = s;
    out.files.resize(0);
    let n = min(files.len, 12);
    for i in 0..n { out.files.push(files[i]); }
    out.more_files_count = max(0, more_count);
    out
}

fn with_monthly_stats(s: AssistantOverviewScreen, stats: OverviewMonthlyStats) -> AssistantOverviewScreen {
    var out = s;
    out.monthly = stats;
    out
}

fn with_loading(s: AssistantOverviewScreen, loading: bool) -> AssistantOverviewScreen {
    var out = s;
    out.loading = loading;
    out
}

fn with_empty(s: AssistantOverviewScreen, empty: bool) -> AssistantOverviewScreen {
    var out = s;
    out.empty = empty;
    out
}

fn set_loading(s: AssistantOverviewScreen&, loading: bool) {
    s.loading = loading;
}

fn set_empty(s: AssistantOverviewScreen&, empty: bool) {
    s.empty = empty;
}

fn emit_event(s: AssistantOverviewScreen&, ev: AssistantOverviewEvent) {
    if s.events.len >= 16 {
        for i in 0..15 {
            s.events[i] = s.events[i + 1];
        }
        s.events[15] = ev;
    } else {
        s.events.push(ev);
    }
}

fn clear_events(s: AssistantOverviewScreen&) {
    s.events.resize(0);
}

fn show_toast(s: AssistantOverviewScreen&, message: const u8[:]) {
    s.toast_message = buf96(message);
    s.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

fn total_activity_chats(s: const AssistantOverviewScreen&) -> i64 {
    var total: i64 = 0;
    for d in s.activity_days {
        total += d.chats;
    }
    total
}

fn reset_conversation(s: AssistantOverviewScreen&) {
    s.turns.resize(0);
    s.streaming = false;
    s.stream_full.resize(0);
    s.stream_started_at = -1.0;
    s.open_menu = OpenMenu.None;
}

fn is_streaming(s: const AssistantOverviewScreen&) -> bool {
    s.streaming
}

fn stop_streaming(s: AssistantOverviewScreen&) {
    if !s.streaming { return; }
    s.streaming = false;
    s.stream_full.resize(0);
    s.stream_started_at = -1.0;
    if s.turns.len > 0 {
        let last_i = s.turns.len - 1;
        match s.turns[last_i] {
            Assistant a => {
                s.turns[last_i] = ActiveTurn.Assistant {
                    text: a.text,
                    artifact: a.artifact,
                    is_sheet: a.is_sheet,
                    streaming: false,
                };
            },
            _ => {},
        }
    }
}

fn utf8_prefix_chars(s: const u8[:], max_chars: i64) -> u8[..256] {
    var pos: i64 = 0;
    var count: i64 = 0;
    while pos < s.len && count < max_chars {
        let _, nxt = kui_ui::utf8_next(s, pos);
        pos = nxt;
        count += 1;
    }
    buf256(s[0..pos])
}

fn utf8_char_count(s: const u8[:]) -> i64 {
    var pos: i64 = 0;
    var count: i64 = 0;
    while pos < s.len {
        let _, nxt = kui_ui::utf8_next(s, pos);
        pos = nxt;
        count += 1;
    }
    count
}

fn submit_prompt(s: AssistantOverviewScreen&, raw: const u8[:], reduced: bool = false) -> bool {
    if s.loading { return false; }
    let trimmed = trim_ws(raw);
    if trimmed.len == 0 && s.attachments.len == 0 {
        return false;
    }
    let prompt_slice: const u8[:] = if trimmed.len == 0 {
        "Summarize attached workspace files."
    } else {
        trimmed
    };
    let prompt_buf = buf256(prompt_slice);
    s.attachments.resize(0);

    let model_id_slice: const u8[:] = if s.selected_model >= 0 && s.selected_model < s.models.len {
        s.models[s.selected_model].id
    } else {
        "auto"
    };
    let has_fld = s.active_folder >= 0 && s.active_folder < s.folders.len;
    let fld_buf = if has_fld { buf64(s.folders[s.active_folder]) } else { buf64("") };

    let is_sheet = kui::contains_ci(prompt_buf, "budget") || kui::contains_ci(prompt_buf, "csv");
    let artifact_slice: const u8[:] = if is_sheet { "budget-by-channel.csv" } else { "q3-launch-plan.md" };
    let initial_text = if reduced {
        buf256(DEFAULT_ASSISTANT_REPLY)
    } else {
        utf8_prefix_chars(DEFAULT_ASSISTANT_REPLY, 14)
    };

    // Keep bounded multi-turn capacity (shift oldest pair if full)
    if s.turns.len >= 15 {
        for i in 0..(s.turns.len - 2) {
            s.turns[i] = s.turns[i + 2];
        }
        s.turns.resize(s.turns.len - 2);
    }

    s.turns.push(ActiveTurn.User {
        text: prompt_buf,
        has_folder: has_fld,
        folder: fld_buf,
    });
    s.turns.push(ActiveTurn.Assistant {
        text: initial_text,
        artifact: buf64(artifact_slice),
        is_sheet: is_sheet,
        streaming: !reduced,
    });
    s.empty = false;
    s.open_menu = OpenMenu.None;
    if !reduced {
        s.streaming = true;
        s.stream_full = buf256(DEFAULT_ASSISTANT_REPLY);
        s.stream_started_at = kui_ui::now_secs();
    } else {
        s.streaming = false;
        s.stream_full.resize(0);
        s.stream_started_at = -1.0;
    }

    s.emit_event(AssistantOverviewEvent.SubmitPrompt {
        prompt: prompt_buf,
        model_id: buf48(model_id_slice),
        approval: s.approval_mode,
        has_folder: has_fld,
        folder: fld_buf,
    });
    true
}

fn advance_stream(s: AssistantOverviewScreen&, ui: kui_ui::Ui&, reduced: bool) {
    if !s.streaming { return; }
    let elapsed_ms: f32 = if s.stream_started_at >= 0.0 {
        max(0.0, ((kui_ui::now_secs() - s.stream_started_at) * 1000.0) as f32)
    } else {
        0.0
    };
    let ratio: f32 = if reduced {
        1.0
    } else {
        min(1.0, max(0.08, elapsed_ms / 660.0))
    };
    let total_chars = utf8_char_count(s.stream_full);
    let take_n = min(total_chars, ceil(total_chars * ratio) as i64);
    let prefix = utf8_prefix_chars(s.stream_full, take_n);
    let done_now = ratio >= 0.999;

    if s.turns.len > 0 {
        let last_i = s.turns.len - 1;
        match s.turns[last_i] {
            Assistant a => {
                s.turns[last_i] = ActiveTurn.Assistant {
                    text: prefix,
                    artifact: a.artifact,
                    is_sheet: a.is_sheet,
                    streaming: !done_now,
                };
            },
            _ => {},
        }
    }
    if done_now {
        s.streaming = false;
        s.stream_full.resize(0);
        s.stream_started_at = -1.0;
    } else {
        ui.request_animation_frame();
    }
}

fn format_day_tip(ui: const kui_ui::Ui&, day: const OverviewActivityDay&) -> u8[>..] {
    if day.chats == 0 {
        return str(day.date_label, " · ", kui::tr(ui, "No chats", "无对话"));
    }
    if day.chats == 1 {
        return str(day.date_label, " · 1 ", kui::tr(ui, "chat", "次对话"));
    }
    str(day.date_label, " · ", day.chats, " ", kui::tr(ui, "chats", "次对话"))
}

// --- Input, Keyboard & Click Event Processing ---

fn ensure_editor(s: AssistantOverviewScreen&, ui: const kui_ui::Ui&, base: u64) {
    let ed_id = key(base, "ov-composer-editor");
    if s.composer_editor.id != ed_id {
        s.composer_editor.id = ed_id;
        s.composer_editor.mode = kui::InputMode.InlineMulti;
    }
    s.composer_editor.placeholder = kui::tr(ui, "Help me brainstorm ideas for…", "帮我构思关于…的想法");
}

fn process_composer_editor_input(s: AssistantOverviewScreen&, ui: kui_ui::Ui&, reduced: bool) {
    if !ui.is_focused(s.composer_editor.id) { return; }

    var has_return = false;
    var has_escape = false;
    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.KeyDown {
            let k = ui.event_key_name(ev);
            if k == "Return" || k == "Enter" { has_return = true; }
            if k == "Escape" { has_escape = true; }
        }
    }

    if !has_return && !has_escape {
        let _ = kui::edit_input(s.composer_editor, ui);
        return;
    }

    // Chronological handling so TextInput + Enter / Shift+Enter / Escape work seamlessly even in one frame.
    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.TextInput {
            if ev.codepoint >= 32 {
                var cp: u8[..256] = [];
                kui::append_utf8(cp, ev.codepoint);
                kui::insert_text(s.composer_editor, cp);
            } else {
                let raw = ui.event_key_name(ev);
                var off: i64 = 0;
                while off < raw.len {
                    let cp_v, nxt = kui_ui::utf8_next(raw, off);
                    off = nxt;
                    if cp_v >= 32 {
                        var cp: u8[..256] = [];
                        kui::append_utf8(cp, cp_v);
                        kui::insert_text(s.composer_editor, cp);
                    }
                }
            }
        } else if ev.kind == kui_ui::UiEventKind.KeyDown {
            let k = ui.event_key_name(ev);
            if k == "Return" || k == "Enter" {
                if ev.shift {
                    if s.composer_editor.value.len < 256 {
                        kui::insert_text(s.composer_editor, "\n");
                    }
                } else if !ev.ctrl && !ev.meta {
                    let val = buf256(s.composer_editor.value);
                    if s.submit_prompt(val, reduced) {
                        kui::set_text(s.composer_editor, "");
                    }
                }
            } else if k == "Escape" {
                if s.recording {
                    s.recording = false;
                } else if s.open_menu != OpenMenu.None {
                    s.open_menu = OpenMenu.None;
                } else if s.is_streaming() {
                    s.stop_streaming();
                }
            } else if k == "Backspace" {
                if s.composer_editor.select_all {
                    kui::editor_replace(s.composer_editor, 0, s.composer_editor.value.len, "");
                } else if s.composer_editor.cursor > 0 {
                    let prev = kui::previous_char(s.composer_editor.value, s.composer_editor.cursor);
                    kui::editor_replace(s.composer_editor, prev, s.composer_editor.cursor, "");
                }
            } else if k == "Delete" {
                if s.composer_editor.select_all {
                    kui::editor_replace(s.composer_editor, 0, s.composer_editor.value.len, "");
                } else if s.composer_editor.cursor < s.composer_editor.value.len {
                    let nxt = kui::following_char(s.composer_editor.value, s.composer_editor.cursor);
                    kui::editor_replace(s.composer_editor, s.composer_editor.cursor, nxt, "");
                }
            } else if k == "Left" {
                s.composer_editor.cursor = if s.composer_editor.select_all { 0 } else { kui::previous_char(s.composer_editor.value, s.composer_editor.cursor) };
                s.composer_editor.select_all = false;
            } else if k == "Right" {
                s.composer_editor.cursor = if s.composer_editor.select_all { s.composer_editor.value.len } else { kui::following_char(s.composer_editor.value, s.composer_editor.cursor) };
                s.composer_editor.select_all = false;
            } else if k == "Home" {
                s.composer_editor.cursor = 0;
                s.composer_editor.select_all = false;
            } else if k == "End" {
                s.composer_editor.cursor = s.composer_editor.value.len;
                s.composer_editor.select_all = false;
            } else if (ev.ctrl || ev.meta) && (k == "a" || k == "A") {
                s.composer_editor.select_all = true;
            } else if (ev.ctrl || ev.meta) && (k == "c" || k == "C") {
                kui::clipboard_write(ui, s.composer_editor.value);
            } else if (ev.ctrl || ev.meta) && (k == "x" || k == "X") {
                if s.composer_editor.value.len > 0 {
                    kui::clipboard_write(ui, s.composer_editor.value);
                    kui::editor_replace(s.composer_editor, 0, s.composer_editor.value.len, "");
                }
            } else if (ev.ctrl || ev.meta) && (k == "v" || k == "V") {
                let clip = kui::clipboard_read(ui);
                if clip.len > 0 {
                    kui::insert_text(s.composer_editor, clip);
                }
            }
        }
    }
}

fn handle_global_keys(s: AssistantOverviewScreen&, ui: kui_ui::Ui&) {
    if s.editor_focused { return; }
    if s.shell.cmd_open || s.shell.mobile_side_open || s.shell.ws_menu_open || s.shell.user_menu_open {
        return;
    }

    for ev in ui.events {
        if ev.kind != kui_ui::UiEventKind.KeyDown { continue; }
        let k = ui.event_key_name(ev);

        // Cmd/Ctrl+C copies the currently inspected activity day summary to clipboard.
        if (ev.meta || ev.ctrl) && (k == "c" || k == "C") {
            if s.active_day >= 0 && s.active_day < s.activity_days.len {
                let tip = format_day_tip(ui, s.activity_days[s.active_day]);
                kui::clipboard_write(ui, tip);
                s.show_toast(kui::tr(ui, "Copied activity summary", "已复制活跃度摘要"));
            }
            continue;
        }
        if ev.meta || ev.ctrl { continue; }

        if k == "/" {
            ui.set_focus(s.composer_editor.id, false);
            s.editor_focused = true;
            s.open_menu = OpenMenu.None;
            return;
        }
        if k == "Escape" {
            if s.open_menu != OpenMenu.None || s.active_day >= 0 {
                s.open_menu = OpenMenu.None;
                s.active_day = -1;
            } else if s.recording {
                s.recording = false;
            } else if s.is_streaming() {
                s.stop_streaming();
            }
            return;
        }
        if s.turns.len == 0 && !s.loading && !s.empty && s.activity_days.len > 0 {
            let base_idx = if s.active_day >= 0 { s.active_day } else { s.activity_days.len - 1 };
            let next_idx, ok = step_heatmap_index(base_idx, s.activity_days.len, k);
            if ok {
                s.active_day = next_idx;
                s.last_active_day = next_idx;
                let day = s.activity_days[next_idx];
                s.emit_event(AssistantOverviewEvent.InspectDay {
                    date_label: day.date_label,
                    chats: day.chats,
                });
            }
        }
    }
}

fn update_interactions(s: AssistantOverviewScreen&, ui: kui_ui::Ui&, base: u64, shell_base: u64, reduced: bool) {
    s.ensure_editor(ui, base);

    // Editor focus transition dismisses open popovers (matches rs:888-896).
    let now_focused = ui.is_focused(s.composer_editor.id);
    if !s.editor_focused && now_focused {
        s.open_menu = OpenMenu.None;
    }
    s.editor_focused = now_focused;

    // Immediate reset when sidebar "New chat" nav row (index 0) is clicked.
    if !s.standalone && ui.was_clicked(kui_ui::eid_index(shell_base, 100)) {
        s.reset_conversation();
    }

    // Back to Overview button in chat mode
    if ui.was_clicked(kui_ui::eid_hash(str(s.id_str, "-ov-back"))) {
        s.reset_conversation();
    }

    // Empty state CTA ("Start a chat")
    if ui.was_clicked(kui_ui::eid_hash(str(s.id_str, "-ov-empty-start"))) {
        s.empty = false;
        ui.set_focus(s.composer_editor.id, false);
        s.editor_focused = true;
    }

    // Composer toolbar triggers
    if ui.was_clicked(key(base, "ov-composer-add")) {
        s.open_menu = if s.open_menu == OpenMenu.Add { OpenMenu.None } else { OpenMenu.Add };
    }
    if ui.was_clicked(key(base, "ov-composer-approval")) {
        s.open_menu = if s.open_menu == OpenMenu.Approval { OpenMenu.None } else { OpenMenu.Approval };
    }
    if ui.was_clicked(key(base, "ov-composer-model")) {
        s.open_menu = if s.open_menu == OpenMenu.Model { OpenMenu.None } else { OpenMenu.Model };
    }
    if ui.was_clicked(key(base, "ov-tray-folder")) {
        s.open_menu = if s.open_menu == OpenMenu.Folder { OpenMenu.None } else { OpenMenu.Folder };
    }
    if ui.was_clicked(key(base, "ov-tray-apps")) {
        s.open_menu = if s.open_menu == OpenMenu.Apps { OpenMenu.None } else { OpenMenu.Apps };
    }

    // Voice dictation controls
    if ui.was_clicked(key(base, "ov-composer-mic")) {
        s.recording = true;
        s.open_menu = OpenMenu.None;
    }
    if ui.was_clicked(key(base, "ov-rec-cancel")) {
        s.recording = false;
    }
    if ui.was_clicked(key(base, "ov-rec-commit")) {
        s.recording = false;
        kui::set_text(s.composer_editor, "Compare this month's Q3 campaign spend against budget");
    }

    // Stop generation or Send button
    if ui.was_clicked(key(base, "ov-composer-stop")) {
        s.stop_streaming();
    }
    if ui.was_clicked(key(base, "ov-composer-send")) {
        let val = buf256(s.composer_editor.value);
        if s.submit_prompt(val, reduced) {
            kui::set_text(s.composer_editor, "");
        }
    }

    // Remove attachment chip buttons
    let rm_base = key(base, "ov-rm-att");
    var rm_idx: i64 = -1;
    for ai in 0..s.attachments.len {
        if ui.was_clicked(kui_ui::eid_index(rm_base, ai)) {
            rm_idx = ai;
            break;
        }
    }
    if rm_idx >= 0 {
        for j in rm_idx..(s.attachments.len - 1) {
            s.attachments[j] = s.attachments[j + 1];
        }
        s.attachments.resize(s.attachments.len - 1);
    }

    // Popover menu item clicks
    // 1. Add menu
    if ui.was_clicked(key(base, "ov-add-file")) {
        if s.attachments.len < 8 { s.attachments.push(buf64("q3-launch-plan.md")); }
        s.open_menu = OpenMenu.None;
    }
    if ui.was_clicked(key(base, "ov-add-web")) {
        s.web_search_enabled = !s.web_search_enabled;
    }
    if ui.was_clicked(key(base, "ov-plugin-0")) {
        if s.attachments.len < 8 { s.attachments.push(buf64("Artifacts canvas")); }
        s.open_menu = OpenMenu.None;
    }
    if ui.was_clicked(key(base, "ov-plugin-1")) {
        if s.attachments.len < 8 { s.attachments.push(buf64("Workspace pages")); }
        s.open_menu = OpenMenu.None;
    }

    // 2. Approval menu
    let appr_base = key(base, "ov-appr");
    let appr_modes: OverviewApprovalMode[3] = [
        OverviewApprovalMode.RequestApproval,
        OverviewApprovalMode.AutoApproveSafe,
        OverviewApprovalMode.FullAccess,
    ];
    for ai in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(appr_base, ai)) {
            s.approval_mode = appr_modes[ai];
            s.open_menu = OpenMenu.None;
        }
    }
    if ui.was_clicked(key(base, "ov-appr-learn")) {
        s.show_toast(kui::tr(ui, "Approval policies control external tool writes", "审批策略用于控制外部工具写入权限"));
    }

    // 3. Model menu
    let mdl_base = key(base, "ov-mdl");
    for mi in 0..s.models.len {
        if ui.was_clicked(kui_ui::eid_index(mdl_base, mi)) {
            s.selected_model = mi;
            s.open_menu = OpenMenu.None;
            s.emit_event(AssistantOverviewEvent.SelectModel { model_id: buf48(s.models[mi].id) });
        }
    }

    // 4. Folder menu
    let fld_base = key(base, "ov-fld");
    for fi in 0..s.folders.len {
        if ui.was_clicked(kui_ui::eid_index(fld_base, fi)) {
            if s.active_folder == fi {
                s.active_folder = -1;
                s.emit_event(AssistantOverviewEvent.SelectFolder { has_folder: false, folder: buf64("") });
            } else {
                s.active_folder = fi;
                s.emit_event(AssistantOverviewEvent.SelectFolder { has_folder: true, folder: buf64(s.folders[fi]) });
            }
            s.open_menu = OpenMenu.None;
        }
    }

    // 5. Connected apps menu ("Manage integrations")
    if ui.was_clicked(key(base, "ov-apps-manage")) {
        s.open_menu = OpenMenu.None;
        s.shell.app_shell_set_active(2);
        s.emit_event(AssistantOverviewEvent.Navigate { label: buf64("Integrations") });
        s.show_toast(kui::tr(ui, "Navigated to Integrations", "已切换至集成管理"));
    }

    // Bento cards interactions (when in overview mode)
    // Heatmap cell clicks
    let hbase = key(base, "hcell");
    for flat_idx in 0..s.activity_days.len {
        if ui.was_clicked(kui_ui::eid_index(hbase, flat_idx)) {
            s.active_day = flat_idx;
            s.last_active_day = flat_idx;
            let day = s.activity_days[flat_idx];
            s.emit_event(AssistantOverviewEvent.InspectDay {
                date_label: day.date_label,
                chats: day.chats,
            });
            break;
        }
    }

    // Recent chats card
    if ui.was_clicked(key(base, "recent-more")) {
        s.emit_event(AssistantOverviewEvent.Navigate { label: buf64("Chat") });
        s.show_toast(kui::tr(ui, "Showing all recent chats", "查看全部最近对话"));
    }
    let rchat_base = key(base, "rchat");
    for ci in 0..s.recent_chats.len {
        if ui.was_clicked(kui_ui::eid_index(rchat_base, ci)) {
            let chat = s.recent_chats[ci];
            s.emit_event(AssistantOverviewEvent.OpenChat { id: buf64(chat.id) });
            s.emit_event(AssistantOverviewEvent.Navigate { label: buf64("Chat") });
            s.show_toast(str(kui::tr(ui, "Opened ", "已打开 "), chat.title));
            break;
        }
    }

    // Files made for you card
    if ui.was_clicked(key(base, "files-more")) {
        s.shell.app_shell_set_active(1);
        s.emit_event(AssistantOverviewEvent.Navigate { label: buf64("Folders") });
        s.show_toast(kui::tr(ui, "Navigated to Folders", "已切换至文件夹"));
    }
    let rfile_base = key(base, "rfile");
    for fi in 0..s.files.len {
        if ui.was_clicked(kui_ui::eid_index(rfile_base, fi)) {
            let f = s.files[fi];
            s.shell.app_shell_set_panel_open(true);
            s.emit_event(AssistantOverviewEvent.OpenFile { filename: buf64(f.filename) });
            s.emit_event(AssistantOverviewEvent.Navigate { label: buf64("Folders") });
            s.show_toast(str(kui::tr(ui, "Opened ", "已打开 "), f.filename));
            break;
        }
    }

    // Chat mode generated artifact chips
    let art_base = key(base, "ov-art");
    for ti in 0..s.turns.len {
        if ui.was_clicked(kui_ui::eid_index(art_base, ti)) {
            match s.turns[ti] {
                Assistant a => {
                    s.shell.app_shell_set_panel_open(true);
                    s.emit_event(AssistantOverviewEvent.OpenFile { filename: a.artifact });
                    s.show_toast(str(kui::tr(ui, "Opened ", "已打开 "), a.artifact));
                },
                _ => {},
            }
            break;
        }
    }

    // Keyboard input: composer editor when focused, global shortcuts otherwise
    s.process_composer_editor_input(ui, reduced);
    s.handle_global_keys(ui);

    // Advance progressive streaming
    s.advance_stream(ui, reduced);
}

// --- Composer Popover Menus (exact Rust structure, roles, pills, no shadow_md) ---

fn render_provider_mark(ui: kui_ui::Ui&, provider: const u8[:], size_px: f32, fallback_color: kgpui::Hsla) -> kui_ui::El, bool {
    if provider.len == 0 {
        return kui_ui::div(ui), false;
    }
    let artwork = kui::pro_app_artwork(provider);
    if artwork.len > 0 {
        return kui_ui::svg_el(ui, artwork, size_px, 24.0, fallback_color), true;
    }
    let bm, ok = kui::infer_app_brand(provider);
    if ok {
        return kui::brand_mark_el(ui, bm, size_px, fallback_color), true;
    }
    return kui_ui::div(ui), false;
}

fn render_popover_menu(s: AssistantOverviewScreen&, ui: kui_ui::Ui&, base: u64, menu: OpenMenu, p: kui::ProPalette) -> kui_ui::El {
    let card_surface = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };

    match menu {
        Add => {
            var web_row = kui_ui::div(ui)
                .id_u64(key(base, "ov-add-web"))
                .role(kgpui::Role.CheckBox)
                .aria_label(kui::tr(ui, "Web search", "联网搜索"))
                .checked(s.web_search_enabled)
                .tab_index(0)
                .h(32.0)
                .px_pad(8.0)
                .rounded(6.0)
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Globe, 15.0, p.muted))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Web search", "联网搜索")).text_size(13.0).text_color(p.ink))
                );
            if s.web_search_enabled {
                web_row = web_row.child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.ink));
            }
            return kui_ui::div(ui)
                .id_u64(key(base, "ov-menu-add"))
                .role(kgpui::Role.Menu)
                .w(252.0)
                .p(4.0)
                .rounded(12.0)
                .bg(card_surface)
                .border_1()
                .border_color(p.line_strong)
                .flex_col()
                .gap(1.0)
                .child(
                    kui_ui::div(ui)
                        .px_pad(8.0)
                        .pt(5.0)
                        .pb(2.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Add", "添加")).text_size(12.0).text_color(p.muted))
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "ov-add-file"))
                        .role(kgpui::Role.MenuItem)
                        .aria_label(kui::tr(ui, "Attach files or photos", "上传文件或图片"))
                        .tab_index(0)
                        .h(32.0)
                        .px_pad(8.0)
                        .rounded(6.0)
                        .hover_bg(p.hover)
                        .focus_ring(p.focus)
                        .cursor_pointer()
                        .flex_row()
                        .items_center()
                        .gap(10.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Paperclip, 15.0, p.muted))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Attach files or photos", "上传文件或图片")).text_size(13.0).text_color(p.ink))
                )
                .child(web_row)
                .child(kui_ui::div(ui).mt(3.0).mb(3.0).ml(6.0).mr(6.0).h(1.0).bg(p.line))
                .child(
                    kui_ui::div(ui)
                        .px_pad(8.0)
                        .pt(3.0)
                        .pb(2.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Plugins", "插件")).text_size(12.0).text_color(p.muted))
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "ov-plugin-0"))
                        .role(kgpui::Role.MenuItem)
                        .aria_label("Artifacts canvas")
                        .tab_index(0)
                        .h(32.0)
                        .px_pad(8.0)
                        .rounded(6.0)
                        .hover_bg(p.hover)
                        .focus_ring(p.focus)
                        .cursor_pointer()
                        .flex_row()
                        .items_center()
                        .gap(10.0)
                        .child(kui::pro_app_tile(ui, "Claude", 16.0))
                        .child(kui_ui::text_el(ui, "Artifacts canvas").text_size(13.0).text_color(p.ink))
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "ov-plugin-1"))
                        .role(kgpui::Role.MenuItem)
                        .aria_label("Workspace pages")
                        .tab_index(0)
                        .h(32.0)
                        .px_pad(8.0)
                        .rounded(6.0)
                        .hover_bg(p.hover)
                        .focus_ring(p.focus)
                        .cursor_pointer()
                        .flex_row()
                        .items_center()
                        .gap(10.0)
                        .child(kui::pro_app_tile(ui, "Notion", 16.0))
                        .child(kui_ui::text_el(ui, "Workspace pages").text_size(13.0).text_color(p.ink))
                );
        },
        Approval => {
            let appr_surface = key(base, "ov-appr-pill");
            let appr_base = key(base, "ov-appr");
            let sel_ai = approval_mode_index(s.approval_mode);
            let sel_eid = kui_ui::eid_index(appr_base, sel_ai);
            let pill_ready = ui.bounds_of(appr_surface).size.width >= 1.0 && ui.bounds_of(sel_eid).size.height >= 1.0;

            let modes: OverviewApprovalMode[3] = [
                OverviewApprovalMode.RequestApproval,
                OverviewApprovalMode.AutoApproveSafe,
                OverviewApprovalMode.FullAccess,
            ];
            var list = kui_ui::div(ui)
                .id_u64(appr_surface)
                .relative()
                .flex_col()
                .gap(1.0)
                .child(kui::pro_pill_indicator(ui, appr_surface, sel_eid, 6.0, p.chip, kgpui::transparent_black(), false));

            for ai in 0..3 {
                let mode = modes[ai];
                let selected = s.approval_mode == mode;
                let is_alert = mode == OverviewApprovalMode.FullAccess;
                let item_fg = if is_alert { p.red_ink } else { p.ink };
                let icon_el = if is_alert {
                    kui_ui::svg_el(ui, SHIELD_ALERT_SVG, 15.0, 66.543, p.red_ink)
                } else if mode == OverviewApprovalMode.RequestApproval {
                    kui_ui::svg_el(ui, HAND_APPROVAL_SVG, 15.0, 68.155, p.muted)
                } else {
                    kui::pro_icon(ui, kui::ProIcon.Check, 15.0, p.muted)
                };
                var row = kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(appr_base, ai))
                    .role(kgpui::Role.ListBoxOption)
                    .aria_label(approval_mode_label(ui, mode))
                    .selected(selected)
                    .tab_index(0)
                    .relative()
                    .px_pad(8.0)
                    .py_pad(6.0)
                    .rounded(6.0)
                    .bg(if selected && !pill_ready { p.chip } else { kgpui::transparent_black() })
                    .focus_ring(p.focus)
                    .cursor_pointer()
                    .flex_row()
                    .items_start()
                    .gap(10.0)
                    .child(kui_ui::div(ui).mt(2.0).flex_none().child(icon_el))
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w_0()
                            .flex_col()
                            .gap(1.0)
                            .child(
                                kui_ui::text_el(ui, approval_mode_label(ui, mode))
                                    .text_size(13.0)
                                    .font_weight(if selected { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                                    .text_color(item_fg)
                            )
                            .child(
                                kui_ui::text_el(ui, approval_mode_desc(ui, mode))
                                    .text_size(12.0)
                                    .text_color(p.muted)
                            )
                    );
                if !selected { row = row.hover_bg(p.hover); }
                if selected {
                    row = row.child(kui_ui::div(ui).mt(2.0).flex_none().child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.ink)));
                }
                list = list.child(row);
            }

            return kui_ui::div(ui)
                .id_u64(key(base, "ov-menu-approval"))
                .role(kgpui::Role.ListBox)
                .w(264.0)
                .p(4.0)
                .rounded(10.0)
                .bg(card_surface)
                .border_1()
                .border_color(p.line_strong)
                .flex_col()
                .gap(1.0)
                .child(
                    kui_ui::div(ui)
                        .px_pad(8.0)
                        .pt(5.0)
                        .pb(4.0)
                        .flex_row()
                        .items_baseline()
                        .justify_between()
                        .gap(8.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "How should actions be approved?", "如何审批外部操作？")).text_size(12.0).text_color(p.faint))
                        .child(
                            kui_ui::div(ui)
                                .id_u64(key(base, "ov-appr-learn"))
                                .role(kgpui::Role.Button)
                                .tab_index(0)
                                .cursor_pointer()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Learn more", "了解更多")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                        )
                )
                .child(list);
        },
        Model => {
            let mdl_surface = key(base, "ov-mdl-pill");
            let mdl_base = key(base, "ov-mdl");
            let sel_idx = if s.selected_model >= 0 && s.selected_model < s.models.len { s.selected_model } else { 0 };
            let sel_eid = kui_ui::eid_index(mdl_base, sel_idx);
            let pill_ready = s.models.len > 0 && ui.bounds_of(mdl_surface).size.width >= 1.0 && ui.bounds_of(sel_eid).size.height >= 1.0;

            var panel = kui_ui::div(ui)
                .id_u64(mdl_surface)
                .role(kgpui::Role.ListBox)
                .relative()
                .w(260.0)
                .p(4.0)
                .rounded(10.0)
                .bg(card_surface)
                .border_1()
                .border_color(p.line_strong)
                .flex_col()
                .gap(1.0);
            if s.models.len > 0 {
                panel = panel.child(kui::pro_pill_indicator(ui, mdl_surface, sel_eid, 6.0, p.chip, kgpui::transparent_black(), false));
            }
            for mi in 0..s.models.len {
                let mdl = s.models[mi];
                let selected = mi == sel_idx;
                let mark_el, has_mark = render_provider_mark(ui, mdl.provider, 15.0, p.ink);
                let lead = if has_mark { mark_el } else { kui::pro_icon(ui, kui::ProIcon.Sparkles, 15.0, p.muted) };

                var row = kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(mdl_base, mi))
                    .role(kgpui::Role.ListBoxOption)
                    .aria_label(mdl.name)
                    .selected(selected)
                    .tab_index(0)
                    .relative()
                    .px_pad(8.0)
                    .py_pad(6.0)
                    .rounded(6.0)
                    .bg(if selected && !pill_ready { p.chip } else { kgpui::transparent_black() })
                    .focus_ring(p.focus)
                    .cursor_pointer()
                    .flex_row()
                    .items_start()
                    .gap(10.0)
                    .child(kui_ui::div(ui).mt(2.0).flex_none().child(lead))
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w_0()
                            .flex_col()
                            .gap(1.0)
                            .child(
                                kui_ui::text_el(ui, mdl.name)
                                    .text_size(13.0)
                                    .font_weight(if selected { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                                    .text_color(if selected { p.strong } else { p.ink })
                                    .truncate()
                            )
                            .child(
                                kui_ui::text_el(ui, mdl.summary)
                                    .text_size(12.0)
                                    .text_color(p.muted)
                                    .truncate()
                            )
                    );
                if !selected { row = row.hover_bg(p.hover); }
                if selected {
                    row = row.child(kui_ui::div(ui).mt(2.0).flex_none().child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.ink)));
                }
                panel = panel.child(row);
            }
            return panel;
        },
        Folder => {
            let fld_surface = key(base, "ov-fld-pill");
            let fld_base = key(base, "ov-fld");
            let has_sel = s.active_folder >= 0 && s.active_folder < s.folders.len;
            let sel_eid = if has_sel { kui_ui::eid_index(fld_base, s.active_folder) } else { 0 };
            let pill_ready = has_sel && ui.bounds_of(fld_surface).size.width >= 1.0 && ui.bounds_of(sel_eid).size.height >= 1.0;

            var rows = kui_ui::div(ui)
                .id_u64(fld_surface)
                .relative()
                .flex_col()
                .gap(1.0);
            if has_sel {
                rows = rows.child(kui::pro_pill_indicator(ui, fld_surface, sel_eid, 6.0, p.chip, kgpui::transparent_black(), false));
            }
            for fi in 0..s.folders.len {
                let fname = s.folders[fi];
                let chosen = s.active_folder == fi;
                var row = kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(fld_base, fi))
                    .role(kgpui::Role.MenuItem)
                    .aria_label(fname)
                    .selected(chosen)
                    .tab_index(0)
                    .relative()
                    .h(32.0)
                    .px_pad(8.0)
                    .rounded(6.0)
                    .bg(if chosen && !pill_ready { p.chip } else { kgpui::transparent_black() })
                    .focus_ring(p.focus)
                    .cursor_pointer()
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .child(tray_folder_icon(ui, 15.0))
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w_0()
                            .child(kui_ui::text_el(ui, fname).text_size(13.0).text_color(p.ink).truncate())
                    );
                if !chosen { row = row.hover_bg(p.hover); }
                if chosen {
                    row = row.child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.ink));
                }
                rows = rows.child(row);
            }
            return kui_ui::div(ui)
                .id_u64(key(base, "ov-menu-folder"))
                .role(kgpui::Role.Menu)
                .w(224.0)
                .p(4.0)
                .rounded(10.0)
                .bg(card_surface)
                .border_1()
                .border_color(p.line_strong)
                .flex_col()
                .gap(1.0)
                .child(
                    kui_ui::div(ui)
                        .px_pad(8.0)
                        .pt(5.0)
                        .pb(3.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Project folders", "项目文件夹")).text_size(12.0).text_color(p.muted))
                )
                .child(rows);
        },
        _ => {
            // OpenMenu.Apps
            var panel = kui_ui::div(ui)
                .id_u64(key(base, "ov-menu-apps"))
                .role(kgpui::Role.Menu)
                .w(244.0)
                .p(5.0)
                .rounded(10.0)
                .bg(card_surface)
                .border_1()
                .border_color(p.line_strong)
                .flex_col()
                .gap(2.0)
                .child(
                    kui_ui::div(ui)
                        .px_pad(8.0)
                        .pt(4.0)
                        .pb(3.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Connected apps", "已连接应用")).text_size(12.0).text_color(p.muted))
                );
            for ai in 0..s.connected_apps.len {
                let aname = s.connected_apps[ai].name;
                let cur_on = s.connected_apps[ai].enabled;
                let sw_el, next_on = kui::pro_switch_aria(ui, str(s.id_str, "-ov-app-sw-", ai), cur_on, aname);
                if next_on != cur_on {
                    s.connected_apps[ai].enabled = next_on;
                    s.emit_event(AssistantOverviewEvent.ToggleIntegration {
                        app: buf48(aname),
                        enabled: next_on,
                    });
                }
                let lead = if aname == "ClickUp" {
                    kui_ui::div(ui)
                        .size(18.0)
                        .flex_none()
                        .rounded(5.0)
                        .bg(if p.dark { kui_ui::rgb(0x222226) } else { kui_ui::rgb(0xffffff) })
                        .border_1()
                        .border_color(p.line)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(clickup_mark(ui, 12.0))
                } else {
                    kui::pro_app_tile(ui, aname, 18.0)
                };
                panel = panel.child(
                    kui_ui::div(ui)
                        .h(34.0)
                        .px_pad(8.0)
                        .rounded(6.0)
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(8.0)
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .items_center()
                                .gap(8.0)
                                .child(lead)
                                .child(kui_ui::text_el(ui, aname).text_size(13.0).text_color(p.ink))
                        )
                        .child(sw_el)
                );
            }
            return panel
                .child(kui_ui::div(ui).mt(3.0).mb(3.0).ml(6.0).mr(6.0).h(1.0).bg(p.line))
                .child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "ov-apps-manage"))
                        .role(kgpui::Role.MenuItem)
                        .aria_label(kui::tr(ui, "Manage integrations", "管理全部集成"))
                        .tab_index(0)
                        .h(30.0)
                        .px_pad(8.0)
                        .rounded(6.0)
                        .hover_bg(p.hover)
                        .focus_ring(p.focus)
                        .cursor_pointer()
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Manage integrations", "管理全部集成")).text_size(12.5).text_color(p.muted))
                        .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 13.0, p.faint))
                );
        },
    }
}

// --- Composer Surface (exact Rust proportions, InlineMulti editor, fold, transitions, popovers) ---

fn render_composer(
    s: AssistantOverviewScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    compact_composer: bool,
    elapsed_ms: f32,
    skel_phase: f32,
    reduced: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let tray_bg = if p.dark { kui_ui::rgb(0x161618) } else { kui_ui::rgb(0xf5f5f5) };
    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };

    let trimmed = trim_ws(s.composer_editor.value);
    let can_send = !s.loading && (trimmed.len > 0 || s.attachments.len > 0);
    let streaming = s.is_streaming();
    let is_alert = s.approval_mode == OverviewApprovalMode.FullAccess;
    let appr_fg = if is_alert { p.red_ink } else { p.muted };

    let cur_model = if s.selected_model >= 0 && s.selected_model < s.models.len {
        s.models[s.selected_model]
    } else {
        OverviewModelOption {}
    };

    // Right toolbar controls (Dictation waveform vs Model + Mic + Stop/Send)
    var right_bar = kui_ui::div(ui).flex_row().items_center().gap(if s.recording { 6.0 } else { 4.0 }).flex_none();
    if s.recording {
        var bars = kui_ui::div(ui).h(20.0).mr(4.0).flex_row().items_center().gap(3.0);
        for bi in 0..9 {
            let bh: f32 = if reduced {
                8.0
            } else {
                4.0 + 12.0 * abs(sin(elapsed_ms / 170.0 + bi * 0.65))
            };
            bars = bars.child(kui_ui::div(ui).w(2.0).h(bh).rounded(1.0).bg(p.blue));
        }
        right_bar = right_bar
            .child(bars)
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "ov-rec-cancel"))
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Cancel dictation", "取消语音输入"))
                    .tab_index(0)
                    .size(28.0)
                    .rounded(8.0)
                    .bg(card_bg)
                    .border_1()
                    .border_color(p.line_strong)
                    .hover_bg(p.hover)
                    .focus_ring(p.focus)
                    .cursor_pointer()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Close, 14.0, p.ink))
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "ov-rec-commit"))
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Use dictation", "使用语音文本"))
                    .tab_index(0)
                    .size(28.0)
                    .rounded(8.0)
                    .bg(p.primary)
                    .focus_ring(p.focus)
                    .cursor_pointer()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 15.0, p.on_primary))
            );
    } else {
        var mdl_btn = kui_ui::div(ui)
            .id_u64(key(base, "ov-composer-model"))
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Select a model", "选择模型"))
            .tab_index(0)
            .h(28.0)
            .pl(8.0)
            .pr(6.0)
            .rounded(8.0)
            .bg(if s.open_menu == OpenMenu.Model { p.hover } else { kgpui::transparent_black() })
            .hover_bg(p.hover)
            .focus_ring(p.focus)
            .cursor_pointer()
            .flex_row()
            .items_center()
            .gap(5.0);
        let pmark, has_pmark = render_provider_mark(ui, cur_model.provider, 14.0, p.ink);
        if has_pmark {
            mdl_btn = mdl_btn.child(pmark);
        }
        mdl_btn = mdl_btn
            .child(
                kui_ui::div(ui)
                    .max_w(150.0)
                    .min_w_0()
                    .child(kui_ui::text_el(ui, cur_model.name).text_size(13.0).text_color(p.ink).truncate())
            )
            .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 13.0, p.muted));

        let mic_btn = kui_ui::div(ui)
            .id_u64(key(base, "ov-composer-mic"))
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Voice dictation", "语音输入"))
            .tab_index(0)
            .size(28.0)
            .flex_none()
            .rounded(7.0)
            .hover_bg(p.hover)
            .focus_ring(p.focus)
            .cursor_pointer()
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.Mic, 14.5, p.muted));

        let action_btn = if streaming {
            kui_ui::div(ui)
                .id_u64(key(base, "ov-composer-stop"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Stop generation", "停止生成"))
                .tab_index(0)
                .size(28.0)
                .ml(2.0)
                .rounded(8.0)
                .bg(p.chip_hover)
                .hover_bg(p.line_strong)
                .focus_ring(p.focus)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::div(ui).size(9.0).rounded(2.0).bg(p.ink))
        } else {
            let send_bg = if can_send {
                p.primary
            } else if p.dark {
                kgpui::hsla(0.0, 0.0, 1.0, 0.08)
            } else {
                kgpui::hsla(0.0, 0.0, 0.0, 0.06)
            };
            var send_el = kui_ui::div(ui)
                .id_u64(key(base, "ov-composer-send"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Send message", "发送消息"))
                .tab_index(0)
                .disabled(!can_send)
                .size(28.0)
                .ml(2.0)
                .rounded(8.0)
                .bg(send_bg)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 15.0, if can_send { p.on_primary } else { p.faint }));
            if can_send { send_el = send_el.cursor_pointer(); }
            send_el
        };

        right_bar = right_bar.child(mdl_btn).child(mic_btn).child(action_btn);
    }

    // Staged attachment chips wrapped in smooth pro_fold
    let att_amt = kui::pro_phase(ui, key(base, "ov-composer-att-phase"), s.attachments.len > 0, 0.20, 0.16);
    var write_card = kui_ui::div(ui)
        .w_full()
        .pt(14.0)
        .px_pad(10.0)
        .pb(10.0)
        .rounded(15.0)
        .bg(card_bg)
        .border_1()
        .border_color(if s.editor_focused { p.line_strong } else { p.line })
        .flex_col();

    if att_amt > 0.001 && s.attachments.len > 0 {
        let rm_base = key(base, "ov-rm-att");
        var att_strip = kui_ui::div(ui).w_full().px_pad(4.0).pb(8.0).flex_row().flex_wrap().gap(6.0);
        for ai in 0..s.attachments.len {
            let rm_id = kui_ui::eid_index(rm_base, ai);
            att_strip = att_strip.child(
                kui_ui::div(ui)
                    .h(28.0)
                    .pl(9.0)
                    .pr(4.0)
                    .rounded(8.0)
                    .bg(p.chip)
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Paperclip, 13.0, p.muted))
                    .child(kui_ui::text_el(ui, s.attachments[ai]).text_size(12.5).text_color(p.ink).whitespace_nowrap())
                    .child(
                        kui_ui::div(ui)
                            .id_u64(rm_id)
                            .role(kgpui::Role.Button)
                            .aria_label(kui::tr(ui, "Remove attachment", "移除附件"))
                            .tab_index(0)
                            .size(20.0)
                            .flex_none()
                            .rounded(5.0)
                            .hover_bg(p.hover)
                            .focus_ring(p.focus)
                            .cursor_pointer()
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.muted))
                    )
            );
        }
        write_card = write_card.child(kui::pro_fold(ui, key(base, "ov-composer-att-fold"), att_amt, 36.0, att_strip));
    }

    // Input area (Recording transcript vs persistent InlineMulti Editor) wrapped in pro_view_transition
    let ph = kui::tr(ui, "Help me brainstorm ideas for…", "帮我构思关于…的想法");
    let input_content = if s.recording {
        kui_ui::div(ui)
            .w_full()
            .px_pad(4.0)
            .h(40.0)
            .flex_row()
            .items_start()
            .child(
                kui_ui::text_el(
                    ui,
                    kui::tr(
                        ui,
                        "Listening… Compare this month's Q3 campaign spend against budget…",
                        "正在聆听… 对比本月 Q3 活动支出与预算…",
                    ),
                )
                .text_size(13.0)
                .line_height(20.0)
                .text_color(p.muted)
            )
    } else {
        kui_ui::div(ui)
            .w_full()
            .px_pad(4.0)
            .min_h(40.0)
            .flex_col()
            .child(kui::input_multi(ui, s.composer_editor, ph, 13.0, 20.0, 40.0, 120.0, p.ink, p.faint, p.accent_soft))
    };

    write_card = write_card.child(kui::pro_view_transition(
        ui,
        key(base, "ov-composer-input-vtx"),
        if s.recording { 1 } else { 0 },
        input_content,
    ));

    // Left toolbar: Add (+) + Approval policy
    let appr_lbl = approval_mode_label(ui, s.approval_mode);
    var appr_btn = kui_ui::div(ui)
        .id_u64(key(base, "ov-composer-approval"))
        .role(kgpui::Role.Button)
        .aria_label(appr_lbl)
        .tab_index(0)
        .h(28.0)
        .px_pad(if compact_composer { 6.0 } else { 8.0 })
        .rounded(8.0)
        .bg(if s.open_menu == OpenMenu.Approval {
            if is_alert { p.red_soft } else { p.hover }
        } else {
            kgpui::transparent_black()
        })
        .hover_bg(if is_alert { p.red_soft } else { p.hover })
        .focus_ring(p.focus)
        .cursor_pointer()
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(kui_ui::svg_el(ui, HAND_APPROVAL_SVG, 15.0, 68.155, appr_fg));
    if !compact_composer {
        appr_btn = appr_btn.child(kui_ui::text_el(ui, appr_lbl).text_size(13.0).text_color(appr_fg).whitespace_nowrap());
    }

    write_card = write_card.child(
        kui_ui::div(ui)
            .mt(14.0)
            .h(28.0)
            .w_full()
            .flex_row()
            .items_center()
            .justify_between()
            .gap(8.0)
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(4.0)
                    .child(
                        kui_ui::div(ui)
                            .id_u64(key(base, "ov-composer-add"))
                            .role(kgpui::Role.Button)
                            .aria_label(kui::tr(ui, "Add", "添加"))
                            .tab_index(0)
                            .size(28.0)
                            .flex_none()
                            .rounded(7.0)
                            .bg(if s.open_menu == OpenMenu.Add { p.select } else { kgpui::transparent_black() })
                            .hover_bg(p.hover)
                            .focus_ring(p.focus)
                            .cursor_pointer()
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .child(kui::pro_icon(ui, kui::ProIcon.Plus, 15.0, if s.open_menu == OpenMenu.Add { p.ink } else { p.muted }))
                    )
                    .child(appr_btn)
            )
            .child(right_bar)
    );

    // Bottom tray row: Work in a folder + Connect apps (multicolor Gmail, Slack, ClickUp)
    let has_folder = s.active_folder >= 0 && s.active_folder < s.folders.len;
    let folder_lbl = if has_folder { s.folders[s.active_folder] } else { kui::tr(ui, "Work in a folder", "在文件夹中协作") };

    let tray_apps = if s.loading {
        kui_ui::div(ui)
            .h(26.0)
            .px_pad(8.0)
            .flex_row()
            .items_center()
            .gap(8.0)
            .child(kui::pro_skeleton_bar_shimmer(ui, 72.0, 11.0, 5.0, skel_phase))
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(5.0)
                    .child(kui::pro_skeleton_bar_shimmer(ui, 13.0, 13.0, 4.0, skel_phase))
                    .child(kui::pro_skeleton_bar_shimmer(ui, 13.0, 13.0, 4.0, skel_phase))
                    .child(kui::pro_skeleton_bar_shimmer(ui, 13.0, 13.0, 4.0, skel_phase))
            )
    } else {
        let gm_svg = kui::pro_app_artwork("gmail");
        let sl_svg = kui::pro_app_artwork("slack");
        var logos = kui_ui::div(ui).flex_row().items_center().gap(6.0);
        if gm_svg.len > 0 { logos = logos.child(kui_ui::svg_el(ui, gm_svg, 13.0, 24.0, p.ink)); }
        if sl_svg.len > 0 { logos = logos.child(kui_ui::svg_el(ui, sl_svg, 13.0, 24.0, p.ink)); }
        logos = logos.child(clickup_mark(ui, 13.0));

        kui_ui::div(ui)
            .id_u64(key(base, "ov-tray-apps"))
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Connect apps", "连接应用"))
            .tab_index(0)
            .h(26.0)
            .pl(9.0)
            .pr(7.0)
            .rounded_full()
            .bg(if s.open_menu == OpenMenu.Apps { p.hover } else { kgpui::transparent_black() })
            .hover_bg(p.hover)
            .focus_ring(p.focus)
            .cursor_pointer()
            .flex_row()
            .items_center()
            .gap(9.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Connect apps", "连接应用")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
            .child(logos)
    };

    let tray_row = kui_ui::div(ui)
        .h(36.0)
        .px_pad(6.0)
        .w_full()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "ov-tray-folder"))
                .role(kgpui::Role.Button)
                .aria_label(folder_lbl)
                .tab_index(0)
                .h(26.0)
                .pl(7.0)
                .pr(9.0)
                .rounded_full()
                .bg(if s.open_menu == OpenMenu.Folder { p.hover } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .gap(7.0)
                .child(tray_folder_icon(ui, 16.0))
                .child(
                    kui_ui::div(ui)
                        .max_w(160.0)
                        .min_w_0()
                        .child(kui_ui::text_el(ui, folder_lbl).text_size(12.0).text_color(if has_folder { p.ink } else { p.muted }).truncate())
                )
        )
        .child(tray_apps);

    // Floating presence-animated popovers (open above composer in chat mode, below composer in overview)
    if s.open_menu != OpenMenu.None {
        s.last_menu = s.open_menu;
    }
    let menu_kind = if s.open_menu != OpenMenu.None { s.open_menu } else { s.last_menu };
    let align_end = menu_kind == OpenMenu.Model || menu_kind == OpenMenu.Apps;
    let in_chat = s.turns.len > 0;
    let menu_open = s.open_menu != OpenMenu.None;
    let pres_id = key(base, if in_chat { "ov-pop-chat-pres" } else { "ov-pop-start-pres" });
    let pop_amt = kui::pro_phase(ui, pres_id, menu_open, 0.18, 0.12);

    var wrap = kui_ui::div(ui).relative().w_full().flex_col();

    if in_chat && pop_amt > 0.001 {
        let pop_el = render_popover_menu(s, ui, base, menu_kind, p);
        let animated = kui_ui::div(ui)
            .relative()
            .top(5.0 * (1.0 - pop_amt))
            .opacity(pop_amt)
            .child(kui::pro_view_transition(ui, key(base, "ov-pop-chat-vtx"), menu_key_id(menu_kind), pop_el));
        var anchored = kui_ui::div(ui)
            .absolute()
            .overlay()
            .z_index(20)
            .bottom(6.0)
            .child(animated);
        if align_end { anchored = anchored.right(0.0); } else { anchored = anchored.left(0.0); }
        wrap = wrap.child(kui_ui::div(ui).relative().w_full().h(0.0).child(anchored));
    }

    wrap = wrap.child(
        kui_ui::div(ui)
            .w_full()
            .rounded(16.0)
            .bg(tray_bg)
            .border_1()
            .border_color(p.line)
            .flex_col()
            .child(write_card)
            .child(tray_row)
    );

    if !in_chat && pop_amt > 0.001 {
        let pop_el = render_popover_menu(s, ui, base, menu_kind, p);
        let animated = kui_ui::div(ui)
            .relative()
            .top(-5.0 * (1.0 - pop_amt))
            .opacity(pop_amt)
            .child(kui::pro_view_transition(ui, key(base, "ov-pop-start-vtx"), menu_key_id(menu_kind), pop_el));
        var anchored = kui_ui::div(ui)
            .absolute()
            .overlay()
            .z_index(20)
            .top(6.0)
            .child(animated);
        if align_end { anchored = anchored.right(0.0); } else { anchored = anchored.left(0.0); }
        wrap = wrap.child(kui_ui::div(ui).relative().w_full().h(0.0).child(anchored));
    }

    wrap
}

// --- 5 Bento Overview Cards (reading live fields from AssistantOverviewScreen) ---

fn render_activity_card(
    s: AssistantOverviewScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    card_inner_w: f32,
    skel_phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let ov_blue = kui_ui::rgb(0x0190fe);
    let l1 = kui_ui::mix_color(p.panel, ov_blue, 0.22);
    let l2 = kui_ui::mix_color(p.panel, ov_blue, 0.45);
    let l3 = kui_ui::mix_color(p.panel, ov_blue, 0.70);
    let l4 = ov_blue;

    let cell_side = min(8.5, max(3.8, (card_inner_w - 78.0) / 40.0));
    let total_chats = s.total_activity_chats();

    var hdr = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Calendar, 14.0, p.muted))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Activity", "活跃度")).text_size(12.0).font_medium().text_color(p.ink))
        );

    if !s.loading {
        if s.active_day >= 0 && s.active_day < s.activity_days.len {
            s.last_active_day = s.active_day;
        }
        let disp_idx = if s.active_day >= 0 && s.active_day < s.activity_days.len {
            s.active_day
        } else {
            s.last_active_day
        };
        let has_day = s.active_day >= 0 && s.active_day < s.activity_days.len;
        let tip_amt = kui::pro_phase(ui, key(base, "ov-day-tip-pres"), has_day, 0.18, 0.12);
        if tip_amt > 0.001 && disp_idx >= 0 && disp_idx < s.activity_days.len {
            let tip_text = format_day_tip(ui, s.activity_days[disp_idx]);
            let tip_pill = kui_ui::div(ui)
                .id_u64(key(base, "ov-day-tip"))
                .px_pad(7.0)
                .py_pad(2.0)
                .rounded(6.0)
                .bg(p.ink)
                .child(kui_ui::text_el(ui, tip_text).text_size(11.0).font_medium().text_color(p.panel).whitespace_nowrap());
            hdr = hdr.child(
                kui_ui::div(ui)
                    .opacity(tip_amt)
                    .child(kui::pro_view_transition(ui, key(base, "ov-day-tip-vtx"), disp_idx, tip_pill))
            );
        }
    }

    var card = kui_ui::div(ui)
        .id_u64(key(base, "card-activity"))
        .relative()
        .w_full()
        .min_w_0()
        .px_pad(12.0)
        .py_pad(10.0)
        .rounded(12.0)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .justify_between()
        .gap(8.0)
        .child(hdr);

    if s.loading {
        return card
            .child(kui::pro_skeleton_bar_shimmer(ui, max(180.0, card_inner_w), cell_side * 7.0 + 12.0, 6.0, skel_phase).w_full())
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .gap(8.0)
                    .child(kui::pro_skeleton_bar_shimmer(ui, 168.0, 11.0, 4.0, skel_phase))
                    .child(kui::pro_skeleton_bar_shimmer(ui, 48.0, 11.0, 4.0, skel_phase))
            );
    }

    let heat_surface = key(base, "activity-heatmap");
    let hbase = key(base, "hcell");
    let has_sel = s.active_day >= 0 && s.active_day < s.activity_days.len;
    let sel_cell_eid = if has_sel { kui_ui::eid_index(hbase, s.active_day) } else { 0 };
    let pill_ready = has_sel && ui.bounds_of(heat_surface).size.width >= 1.0 && ui.bounds_of(sel_cell_eid).size.height >= 1.0;

    var heat_grid = kui_ui::div(ui)
        .id_u64(heat_surface)
        .role(kgpui::Role.Region)
        .aria_label(str(total_chats, " chats over the last 40 weeks – arrow keys navigate days"))
        .tab_index(0)
        .relative()
        .w_full()
        .rounded(4.0)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(2.0);

    for wi in 0..40 {
        var col = kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0);
        for di in 0..7 {
            let flat_idx = wi * 7 + di;
            let lvl: i64 = if flat_idx < s.activity_days.len { s.activity_days[flat_idx].level } else { 0 };
            let fill = match lvl {
                0 => p.chip,
                1 => l1,
                2 => l2,
                3 => l3,
                _ => l4,
            };
            let is_on = s.active_day == flat_idx;
            var cell = kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(hbase, flat_idx))
                .relative()
                .w_full()
                .h(cell_side)
                .rounded(2.0)
                .bg(fill)
                .cursor_pointer();
            if is_on && !pill_ready {
                cell = cell.border_1().border_color(p.ink);
            }
            col = col.child(cell);
        }
        heat_grid = heat_grid.child(col);
    }

    // Gliding outline painted on top of cells without intercepting pointer clicks (anonymous node)
    if has_sel {
        heat_grid = heat_grid.child(kui::pro_pill_indicator(
            ui,
            heat_surface,
            sel_cell_eid,
            2.0,
            kgpui::transparent_black(),
            p.ink,
            false,
        ));
    }

    let summary_left = str(
        format_thousands(total_chats),
        " ",
        kui::tr(ui, "chats", "次对话"),
        " · ",
        format_thousands(s.total_files_count),
        " ",
        kui::tr(ui, "files", "个文件"),
        " · ",
        s.total_automations_count,
        " ",
        kui::tr(ui, "automations", "项自动化"),
    );

    card
        .child(heat_grid)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(kui_ui::text_el(ui, summary_left).flex_1().min_w_0().text_size(11.5).text_color(p.text).truncate())
                .child(kui_ui::text_el(ui, s.date_range_label).flex_none().text_size(11.5).text_color(p.muted).whitespace_nowrap())
        )
}

fn render_recent_chats_card(
    s: const AssistantOverviewScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    skel_phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let hdr_right = if s.loading {
        kui::pro_skeleton_bar_shimmer(ui, 38.0, 12.0, 5.0, skel_phase)
    } else {
        kui_ui::div(ui)
            .id_u64(key(base, "recent-more"))
            .role(kgpui::Role.Button)
            .aria_label(str(s.more_chats_count, " ", kui::tr(ui, "more", "更多")))
            .tab_index(0)
            .mr(-6.0)
            .px_pad(6.0)
            .py_pad(2.0)
            .rounded(6.0)
            .hover_bg(p.hover)
            .focus_ring(p.focus)
            .cursor_pointer()
            .child(kui_ui::text_el(ui, str(s.more_chats_count, " ", kui::tr(ui, "more", "更多"))).text_size(11.5).text_color(p.text).whitespace_nowrap())
    };

    var card = kui_ui::div(ui)
        .id_u64(key(base, "card-recent"))
        .w_full()
        .min_w_0()
        .px_pad(12.0)
        .py_pad(10.0)
        .rounded(12.0)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Clock, 14.0, p.muted))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Recent chats", "最近对话")).text_size(12.0).font_medium().text_color(p.ink))
                )
                .child(hdr_right)
        );

    if s.loading {
        let widths: f32[3] = [148.0, 176.0, 136.0];
        var skel = kui_ui::div(ui).w_full().flex_col().gap(6.0);
        for wi in 0..3 {
            skel = skel.child(
                kui_ui::div(ui)
                    .w_full()
                    .h(22.0)
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .gap(8.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .gap(8.0)
                            .child(kui::pro_skeleton_bar_shimmer(ui, 18.0, 18.0, 6.0, skel_phase))
                            .child(kui::pro_skeleton_bar_shimmer(ui, widths[wi], 11.0, 4.0, skel_phase))
                    )
                    .child(kui::pro_skeleton_bar_shimmer(ui, 48.0, 10.0, 4.0, skel_phase))
            );
        }
        return card.child(skel);
    }

    let rchat_base = key(base, "rchat");
    var list = kui_ui::div(ui).ml(-6.0).mr(-6.0).flex_col().gap(2.0);
    for ci in 0..s.recent_chats.len {
        let chat = s.recent_chats[ci];
        list = list.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(rchat_base, ci))
                .role(kgpui::Role.Button)
                .aria_label(chat.title)
                .tab_index(0)
                .w_full()
                .px_pad(6.0)
                .py_pad(3.0)
                .rounded(8.0)
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .size(18.0)
                        .flex_none()
                        .rounded(6.0)
                        .bg(p.chip)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui_ui::svg_el(ui, CHAT_DOTS_SVG, 12.0, 24.0, p.muted))
                )
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .child(kui_ui::text_el(ui, chat.title).text_size(12.5).text_color(p.ink).truncate())
                )
                .child(
                    kui_ui::text_el(ui, chat.updated_label)
                        .flex_none()
                        .text_size(11.0)
                        .text_color(p.muted)
                        .whitespace_nowrap()
                )
        );
    }
    card.child(list)
}

fn render_usage_card(
    s: const AssistantOverviewScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    skel_phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let over = s.usage.is_over_limit();
    let frac = s.usage.share();
    let bar_color = if over { p.red_ink } else { kui_ui::rgb(0x0190fe) };

    var card = kui_ui::div(ui)
        .id_u64(key(base, "card-usage"))
        .w_full()
        .min_w_0()
        .px_pad(12.0)
        .py_pad(10.0)
        .rounded(12.0)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui_ui::svg_el(ui, USAGE_TREND_SVG, 14.0, 24.0, p.muted))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Usage", "额度用量")).text_size(12.0).font_medium().text_color(p.ink))
        );

    if s.loading {
        return card.child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(8.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 112.0, 18.0, 5.0, skel_phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, 124.0, 4.0, 2.0, skel_phase).w_full())
                .child(kui::pro_skeleton_bar_shimmer(ui, 72.0, 11.0, 4.0, skel_phase))
        );
    }

    let foot_text: u8[>..] = if over {
        str(kui::tr(ui, "Over limit", "已超出额度"), " · ", s.usage.resets_label)
    } else {
        str(s.usage.resets_label)
    };

    card.child(
        kui_ui::div(ui)
            .w_full()
            .flex_col()
            .gap(8.0)
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_baseline()
                    .flex_wrap()
                    .gap(4.0)
                    .child(
                        kui_ui::text_el(ui, format_thousands(s.usage.used_credits))
                            .text_size(18.0)
                            .line_height(24.0)
                            .font_medium()
                            .text_color(p.ink)
                    )
                    .child(
                        kui_ui::text_el(ui, str("/ ", format_thousands(s.usage.limit_credits), " ", kui::tr(ui, "credits", "积分")))
                            .text_size(12.0)
                            .text_color(p.muted)
                    )
            )
            .child(kui::pro_spring_bar_keyed(
                ui,
                key(base, "ov-usage-bar"),
                frac,
                bar_color,
                p.chip,
                4.0,
                2.0,
            ))
            .child(
                kui_ui::text_el(ui, foot_text)
                    .text_size(11.5)
                    .text_color(if over { p.red_ink } else { p.muted })
            )
    )
}

fn render_files_card(
    s: const AssistantOverviewScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    skel_phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let hdr_right = if s.loading {
        kui::pro_skeleton_bar_shimmer(ui, 42.0, 12.0, 5.0, skel_phase)
    } else {
        kui_ui::div(ui)
            .id_u64(key(base, "files-more"))
            .role(kgpui::Role.Button)
            .aria_label(str(s.more_files_count, " ", kui::tr(ui, "more", "更多")))
            .tab_index(0)
            .mr(-6.0)
            .px_pad(6.0)
            .py_pad(2.0)
            .rounded(6.0)
            .hover_bg(p.hover)
            .focus_ring(p.focus)
            .cursor_pointer()
            .child(kui_ui::text_el(ui, str(s.more_files_count, " ", kui::tr(ui, "more", "更多"))).text_size(11.5).text_color(p.text).whitespace_nowrap())
    };

    var card = kui_ui::div(ui)
        .id_u64(key(base, "card-files"))
        .w_full()
        .min_w_0()
        .px_pad(12.0)
        .py_pad(10.0)
        .rounded(12.0)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(kui_ui::svg_el(ui, FILES_HEAD_SVG, 14.0, 24.0, p.muted))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Files made for you", "为你生成的文件")).text_size(12.0).font_medium().text_color(p.ink))
                )
                .child(hdr_right)
        );

    if s.loading {
        let widths: f32[3] = [128.0, 144.0, 136.0];
        var skel = kui_ui::div(ui).w_full().flex_col().gap(6.0);
        for wi in 0..3 {
            skel = skel.child(
                kui_ui::div(ui)
                    .w_full()
                    .h(22.0)
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .gap(8.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .gap(8.0)
                            .child(kui::pro_skeleton_bar_shimmer(ui, 18.0, 18.0, 6.0, skel_phase))
                            .child(kui::pro_skeleton_bar_shimmer(ui, widths[wi], 11.0, 4.0, skel_phase))
                    )
                    .child(kui::pro_skeleton_bar_shimmer(ui, 44.0, 10.0, 4.0, skel_phase))
            );
        }
        return card.child(skel);
    }

    let rfile_base = key(base, "rfile");
    var list = kui_ui::div(ui).ml(-6.0).mr(-6.0).flex_col().gap(2.0);
    for fi in 0..s.files.len {
        let file = s.files[fi];
        let stem, ext = split_filename_extension(file.filename);
        let glyph_svg: const u8[:] = match file.kind {
            Spreadsheet => FILE_SHEET_GLYPH_SVG,
            _ => FILE_DOC_GLYPH_SVG,
        };
        let glyph_color = match file.kind {
            Document => p.blue,
            Spreadsheet => p.green,
            Code => p.orange,
        };

        var fname_row = kui_ui::div(ui)
            .flex_1()
            .min_w_0()
            .flex_row()
            .items_center()
            .child(kui_ui::text_el(ui, stem).min_w_0().truncate().text_size(12.5).text_color(p.ink));
        if ext.len > 0 {
            fname_row = fname_row.child(kui_ui::text_el(ui, ext).flex_none().whitespace_nowrap().text_size(12.5).text_color(p.ink));
        }

        list = list.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(rfile_base, fi))
                .role(kgpui::Role.Button)
                .aria_label(file.filename)
                .tab_index(0)
                .w_full()
                .px_pad(6.0)
                .py_pad(3.0)
                .rounded(8.0)
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .size(18.0)
                        .flex_none()
                        .rounded(6.0)
                        .bg(p.chip)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui_ui::svg_el(ui, glyph_svg, 12.0, 12.0, glyph_color))
                )
                .child(fname_row)
                .child(
                    kui_ui::text_el(ui, file.updated_label)
                        .flex_none()
                        .text_size(11.0)
                        .text_color(p.muted)
                        .whitespace_nowrap()
                )
        );
    }
    card.child(list)
}

fn format_delta(delta: i64, p: kui::ProPalette) -> u8[>..], kgpui::Hsla {
    if delta > 0 {
        return str("+", delta), p.green_ink;
    }
    if delta < 0 {
        return str("−", -delta), p.red_ink;
    }
    return str("0"), p.muted;
}

fn render_this_month_card(
    s: const AssistantOverviewScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    skel_phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    var card = kui_ui::div(ui)
        .id_u64(key(base, "card-month"))
        .w_full()
        .min_w_0()
        .px_pad(12.0)
        .py_pad(10.0)
        .rounded(12.0)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Calendar, 14.0, p.muted))
                .child(kui_ui::text_el(ui, kui::tr(ui, "This month", "本月统计")).text_size(12.0).font_medium().text_color(p.ink))
        );

    if s.loading {
        return card.child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_end()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .gap(6.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, 42.0, 10.0, 4.0, skel_phase))
                        .child(kui::pro_skeleton_bar_shimmer(ui, 56.0, 18.0, 5.0, skel_phase))
                )
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .gap(6.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, 54.0, 10.0, 4.0, skel_phase))
                        .child(kui::pro_skeleton_bar_shimmer(ui, 48.0, 18.0, 5.0, skel_phase))
                )
        );
    }

    let chat_d_txt, chat_d_c = format_delta(s.monthly.chats_delta, p);
    let file_d_txt, file_d_c = format_delta(s.monthly.files_delta, p);

    card.child(
        kui_ui::div(ui)
            .w_full()
            .flex_row()
            .items_start()
            .gap(8.0)
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w_0()
                    .flex_col()
                    .gap(2.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Chats", "对话")).text_size(11.5).text_color(p.muted).truncate())
                    .child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_baseline()
                            .flex_wrap()
                            .gap(6.0)
                            .child(
                                kui_ui::text_el(ui, str(s.monthly.chats_count))
                                    .text_size(18.0)
                                    .line_height(24.0)
                                    .font_medium()
                                    .text_color(p.ink)
                            )
                            .child(kui_ui::text_el(ui, chat_d_txt).text_size(11.0).text_color(chat_d_c))
                    )
            )
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w_0()
                    .flex_col()
                    .gap(2.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Files made", "生成文件")).text_size(11.5).text_color(p.muted).truncate())
                    .child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_baseline()
                            .flex_wrap()
                            .gap(6.0)
                            .child(
                                kui_ui::text_el(ui, str(s.monthly.files_count))
                                    .text_size(18.0)
                                    .line_height(24.0)
                                    .font_medium()
                                    .text_color(p.ink)
                            )
                            .child(kui_ui::text_el(ui, file_d_txt).text_size(11.0).text_color(file_d_c))
                    )
            )
    )
}

// --- Responsive 3-Tier Overview Board & Empty State (matches rs:2840-2964) ---

fn render_board(
    s: AssistantOverviewScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    board_w: f32,
    skel_phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    if s.empty {
        let cta_btn, _ = kui::pro_btn(
            ui,
            str(s.id_str, "-ov-empty-start"),
            kui::tr(ui, "Start a chat", "开始对话"),
            kui::ProBtnStyle.Secondary,
            32.0,
        );
        return kui_ui::div(ui)
            .id_u64(key(base, "ov-empty-state"))
            .w_full()
            .py_pad(48.0)
            .px_pad(24.0)
            .flex_col()
            .items_center()
            .justify_center()
            .gap(10.0)
            .child(
                kui_ui::div(ui)
                    .size(40.0)
                    .rounded(10.0)
                    .bg(p.chip)
                    .border_1()
                    .border_color(p.line)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.UsageChart, 18.0, p.muted))
            )
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Nothing here yet", "暂无工作区数据"))
                    .text_size(14.0)
                    .font_medium()
                    .text_color(p.ink)
            )
            .child(
                kui_ui::text_el(
                    ui,
                    kui::tr(
                        ui,
                        "Your daily activity, recent chats, credit usage, and generated files will appear here once you start working.",
                        "开始对话后，你的每日活跃度、最近会话、额度用量与生成文件都会显示在这里。",
                    ),
                )
                .max_w(320.0)
                .text_size(13.0)
                .line_height(19.0)
                .text_color(p.muted)
                .text_center()
            )
            .child(kui_ui::div(ui).mt(4.0).child(cta_btn));
    }

    // Tier 1: < 420px single-column mobile stack
    if board_w < 420.0 {
        let act_inner = max(180.0, board_w - 24.0);
        return kui_ui::div(ui)
            .id_u64(key(base, "ov-board"))
            .w_full()
            .flex_col()
            .gap(8.0)
            .child(render_activity_card(s, ui, base, act_inner, skel_phase, p))
            .child(render_recent_chats_card(s, ui, base, skel_phase, p))
            .child(render_usage_card(s, ui, base, skel_phase, p))
            .child(render_files_card(s, ui, base, skel_phase, p))
            .child(render_this_month_card(s, ui, base, skel_phase, p));
    }

    // Tier 2: 420..640px medium layout
    if board_w < 640.0 {
        let act_inner = max(220.0, board_w - 24.0);
        return kui_ui::div(ui)
            .id_u64(key(base, "ov-board"))
            .w_full()
            .flex_col()
            .gap(8.0)
            .child(render_activity_card(s, ui, base, act_inner, skel_phase, p))
            .child(render_recent_chats_card(s, ui, base, skel_phase, p))
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_stretch()
                    .gap(8.0)
                    .child(kui_ui::div(ui).flex_1().min_w_0().flex_col().child(render_usage_card(s, ui, base, skel_phase, p).flex_1()))
                    .child(kui_ui::div(ui).flex_1().min_w_0().flex_col().child(render_this_month_card(s, ui, base, skel_phase, p).flex_1()))
            )
            .child(render_files_card(s, ui, base, skel_phase, p));
    }

    // Tier 3: >= 640px 4-column desktop bento (2-col top + 1:2:1 bottom via flex_basis 50%)
    let half_w = max(220.0, (board_w - 8.0) * 0.5 - 24.0);
    kui_ui::div(ui)
        .id_u64(key(base, "ov-board"))
        .w_full()
        .flex_col()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_stretch()
                .gap(8.0)
                .child(kui_ui::div(ui).flex_1().min_w_0().flex_col().child(render_activity_card(s, ui, base, half_w, skel_phase, p).flex_1()))
                .child(kui_ui::div(ui).flex_1().min_w_0().flex_col().child(render_recent_chats_card(s, ui, base, skel_phase, p).flex_1()))
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_stretch()
                .gap(8.0)
                .child(kui_ui::div(ui).flex_1().min_w_0().flex_col().child(render_usage_card(s, ui, base, skel_phase, p).flex_1()))
                .child(kui_ui::div(ui).flex_basis_pct(0.5).flex_none().min_w_0().flex_col().child(render_files_card(s, ui, base, skel_phase, p).flex_1()))
                .child(kui_ui::div(ui).flex_1().min_w_0().flex_col().child(render_this_month_card(s, ui, base, skel_phase, p).flex_1()))
        )
}

// --- Main Page View (Overview Dashboard <-> Multi-Turn Active Chat) ---

fn render_page(
    s: AssistantOverviewScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    page_w: f32,
    page_h: f32,
    elapsed_ms: f32,
    skel_phase: f32,
    reduced: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let narrow = page_w < 600.0;
    let compact_composer = page_w < 430.0;

    let body = if s.turns.len == 0 {
        let pad_x: f32 = if narrow { 12.0 } else { 24.0 };
        let board_w = min(880.0, max(260.0, page_w - pad_x * 2.0));

        let brand_row = kui_ui::div(ui)
            .id_u64(key(base, "ov-brand"))
            .flex_row()
            .items_center()
            .gap(9.0)
            .child(kui::kense_mark(ui, 22.0, p.dark))
            .child(
                kui_ui::text_el(ui, s.brand_title)
                    .text_size(22.0)
                    .line_height(28.0)
                    .font_semibold()
                    .text_color(p.ink)
            );

        let board_mode_key: i64 = if s.loading { 1 } else if s.empty { 2 } else { 3 };
        let inner_col = kui_ui::div(ui)
            .w_full()
            .max_w(880.0 + pad_x * 2.0)
            .px_pad(pad_x)
            .py_pad(if narrow { 40.0 } else { 56.0 })
            .flex_col()
            .items_center()
            .child(brand_row)
            .child(
                kui_ui::div(ui)
                    .mt(if narrow { 22.0 } else { 30.0 })
                    .w_full()
                    .max_w(672.0)
                    .child(render_composer(s, ui, base, compact_composer, elapsed_ms, skel_phase, reduced, p))
            )
            .child(
                kui_ui::div(ui)
                    .mt(28.0)
                    .w_full()
                    .child(kui::pro_view_transition(
                        ui,
                        key(base, "ov-board-vtx"),
                        board_mode_key,
                        render_board(s, ui, base, board_w, skel_phase, p),
                    ))
            );

        // `min_h(page_h) + justify_center` reproduces CSS `my_auto()` cleanly:
        // vertically centered when content fits (desktop), top-aligned & scrollable when taller (mobile).
        kui_ui::div(ui)
            .id_u64(key(base, "ov-scroll"))
            .flex_1()
            .min_h_0()
            .w_full()
            .overflow_y_scroll()
            .flex_col()
            .items_center()
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .min_h(max(0.0, page_h))
                    .flex_none()
                    .flex_col()
                    .items_center()
                    .justify_center()
                    .child(inner_col)
            )
    } else {
        let back_btn, _ = kui::pro_btn_icon(
            ui,
            str(s.id_str, "-ov-back"),
            kui::ProIcon.ChevronLeft,
            kui::tr(ui, "Overview", "返回概览"),
            kui::ProBtnStyle.Ghost,
            28.0,
        );

        let chat_pad_x: f32 = if narrow { 16.0 } else { 32.0 };
        let col_w = min(672.0, max(200.0, page_w - chat_pad_x * 2.0));
        let bubble_max_w = col_w * 0.84;

        let art_base = key(base, "ov-art");
        var turns_col = kui_ui::div(ui).w_full().max_w(672.0).flex_col().gap(22.0);
        for ti in 0..s.turns.len {
            match s.turns[ti] {
                User u => {
                    var uwrap = kui_ui::div(ui).w_full().flex_col().items_end().gap(5.0);
                    if u.has_folder && u.folder.len > 0 {
                        uwrap = uwrap.child(
                            kui_ui::div(ui)
                                .flex_row()
                                .items_center()
                                .gap(5.0)
                                .child(tray_folder_icon(ui, 13.0))
                                .child(kui_ui::text_el(ui, u.folder).text_size(11.5).text_color(p.muted))
                        );
                    }
                    uwrap = uwrap.child(
                        kui_ui::div(ui)
                            .max_w(bubble_max_w)
                            .px_pad(14.0)
                            .py_pad(9.0)
                            .rounded(16.0)
                            .bg(p.chip)
                            .child(kui_ui::text_el(ui, u.text).text_size(13.5).line_height(21.0).text_color(p.ink))
                    );
                    turns_col = turns_col.child(uwrap);
                },
                Assistant a => {
                    let glyph_svg: const u8[:] = if a.is_sheet { FILE_SHEET_GLYPH_SVG } else { FILE_DOC_GLYPH_SVG };
                    let glyph_c = if a.is_sheet { p.green } else { p.blue };
                    turns_col = turns_col.child(
                        kui_ui::div(ui)
                            .w_full()
                            .flex_row()
                            .items_start()
                            .gap(12.0)
                            .child(kui::agent_avatar(ui, "kui-overview", 24.0, p.blue, a.streaming))
                            .child(
                                kui_ui::div(ui)
                                    .flex_1()
                                    .min_w_0()
                                    .flex_col()
                                    .gap(8.0)
                                    .child(kui_ui::text_el(ui, a.text).text_size(13.5).line_height(21.0).text_color(p.ink))
                                    .child(
                                        kui_ui::div(ui)
                                            .flex_row()
                                            .child(
                                                kui_ui::div(ui)
                                                    .id_u64(kui_ui::eid_index(art_base, ti))
                                                    .role(kgpui::Role.Button)
                                                    .aria_label(a.artifact)
                                                    .tab_index(0)
                                                    .h(28.0)
                                                    .pl(8.0)
                                                    .pr(10.0)
                                                    .rounded(7.0)
                                                    .bg(p.chip)
                                                    .hover_bg(p.chip_hover)
                                                    .focus_ring(p.focus)
                                                    .cursor_pointer()
                                                    .flex_row()
                                                    .items_center()
                                                    .gap(6.0)
                                                    .child(kui_ui::svg_el(ui, glyph_svg, 12.0, 12.0, glyph_c))
                                                    .child(kui_ui::text_el(ui, a.artifact).text_size(12.0).text_color(p.ink))
                                            )
                                    )
                            )
                    );
                },
            }
        }

        kui_ui::div(ui)
            .id_u64(key(base, "turns-body"))
            .size_full()
            .flex_col()
            .overflow_hidden()
            .child(
                kui_ui::div(ui)
                    .h(44.0)
                    .px_pad(16.0)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .child(back_btn)
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "ov-chat-scroll"))
                    .flex_1()
                    .min_h_0()
                    .w_full()
                    .overflow_y_scroll()
                    .px_pad(chat_pad_x)
                    .pt(16.0)
                    .pb(24.0)
                    .flex_col()
                    .items_center()
                    .child(turns_col)
            )
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_none()
                    .px_pad(if narrow { 8.0 } else { 32.0 })
                    .pb(if narrow { 10.0 } else { 24.0 })
                    .flex_row()
                    .justify_center()
                    .child(
                        kui_ui::div(ui)
                            .w_full()
                            .max_w(672.0)
                            .child(render_composer(s, ui, base, compact_composer, elapsed_ms, skel_phase, reduced, p))
                    )
            )
    };

    let mode_key: i64 = if s.turns.len == 0 { 0 } else { 1 };
    let mode_vtx = kui::pro_view_transition(ui, key(base, "ov-mode-vtx"), mode_key, body)
        .flex_1()
        .min_h_0()
        .h_full();

    var root = kui_ui::div(ui)
        .id_u64(base)
        .relative()
        .size_full()
        .bg(p.panel)
        .flex_col()
        .overflow_hidden()
        .child(mode_vtx);

    if s.toast_message.len > 0 {
        root = root.child(kui::pro_timed_toast(ui, key(base, "ov-toast"), s.toast_timer, s.toast_message));
    }
    root
}

// --- Top-Level Screen Render (AppShell + Work Area + 12 Chat Sidebar Items in 4 Groups) ---

fn render(s: AssistantOverviewScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(s.id_str);
    let shell_base = key(base, "shell");

    if s.boot_at < 0.0 {
        s.boot_at = kui_ui::now_secs();
    }

    let reduced = kui::disabled_motion() || ui.reduced_motion;
    s.update_interactions(ui, base, shell_base, reduced);

    let elapsed_s: f32 = max(0.0, (kui_ui::now_secs() - s.boot_at) as f32);
    let elapsed_ms: f32 = elapsed_s * 1000.0;
    let skel_phase: f32 = if reduced { 0.0 } else { elapsed_s * 0.75 };
    if (s.loading || s.recording || s.is_streaming()) && !reduced {
        ui.request_animation_frame();
    }

    if s.standalone {
        return s.render_page(ui, base, max(280.0, ui.viewport_w), max(200.0, ui.viewport_h), elapsed_ms, skel_phase, reduced, p);
    }

    // Sample exact AppShell sidebar & work-area widths so responsive breakpoints match measured center card width
    let mobile = ui.viewport_w < 680.0;
    let side_w: f32 = if mobile { 0.0 } else { s.shell.page_sidebar_width(ui, shell_base) };
    let work_w: f32 = if s.shell.has_work_area { s.shell.page_panel_width(ui, shell_base) } else { 0.0 };
    let inset_x: f32 = if mobile { 18.0 } else if work_w > 1.0 && ui.viewport_w >= 860.0 { 6.0 } else { 10.0 };
    let inset_y: f32 = 18.0;
    let page_w = max(260.0, ui.viewport_w - side_w - work_w - inset_x);
    let page_h = max(200.0, ui.viewport_h - inset_y);

    let page = s.render_page(ui, base, page_w, page_h, elapsed_ms, skel_phase, reduced, p);

    // Exact 12 sidebar nav items in 4 groups from default_chat_sidebar_groups (rs:401-444)
    let items: kui::ShellNavItem[12] = [
        kui::ShellNavItem { id: "new-chat", label: kui::tr(ui, "New chat", "新建对话"), icon: kui::ProIcon.NewChat },
        kui::ShellNavItem { id: "folders", label: kui::tr(ui, "Folders", "文件夹"), icon: kui::ProIcon.Folder },
        kui::ShellNavItem { id: "integrations", label: kui::tr(ui, "Integrations", "集成"), icon: kui::ProIcon.Grid },
        kui::ShellNavItem { id: "pinned-q3", label: "Q3 launch messaging", icon: kui::ProIcon.Pin },
        kui::ShellNavItem { id: "q3", label: "Q3 Campaign", icon: kui::ProIcon.ProjectFolder },
        kui::ShellNavItem { id: "q3-hooks", label: "Ad hooks for the linen overshirt", icon: kui::ProIcon.Thread, unread: true },
        kui::ShellNavItem { id: "q3-budget", label: "Q3 budget split by channel", icon: kui::ProIcon.Thread },
        kui::ShellNavItem { id: "brand", label: "Brand assets", icon: kui::ProIcon.Folder },
        kui::ShellNavItem { id: "hiring", label: "Hiring", icon: kui::ProIcon.Folder },
        kui::ShellNavItem { id: "research", label: "Research", icon: kui::ProIcon.Folder },
        kui::ShellNavItem { id: "chat-onboarding", label: "Onboarding email draft", icon: kui::ProIcon.Thread },
        kui::ShellNavItem { id: "chat-calendar", label: "August content calendar", icon: kui::ProIcon.Thread },
    ];
    let groups: kui::ShellNavGroup[4] = [
        kui::ShellNavGroup { heading: "", start_idx: 0, count: 3 },
        kui::ShellNavGroup { heading: kui::tr(ui, "Pinned", "已置顶"), start_idx: 3, count: 1 },
        kui::ShellNavGroup { heading: kui::tr(ui, "Projects", "项目"), start_idx: 4, count: 6 },
        kui::ShellNavGroup { heading: kui::tr(ui, "Chats", "对话"), start_idx: 10, count: 2 },
    ];

    let root = s.shell.app_shell_page(
        ui,
        page,
        true,
        shell_base,
        s.workspace,
        s.user_name,
        s.user_email,
        items,
        groups,
        -1,
        0.0,
    );

    if s.shell.last_event == kui::AppShellEvent.Navigate {
        let lbl = buf64(s.shell.last_event_arg);
        if ascii_eq_ci(lbl, "new chat") || lbl[..] == "新建对话" {
            if s.turns.len > 0 {
                s.reset_conversation();
                ui.request_animation_frame();
            }
        }
        s.emit_event(AssistantOverviewEvent.Navigate { label: lbl });
    }

    root
}

// --- Session-Isolated Demo Entrypoint (previews[16] + begin_demo) ---

var previews: AssistantOverviewScreen[16] = [AssistantOverviewScreen {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if ui.begin_demo("assistant-overview:preview") {
        s = new("assistant-overview");
    }
    s.render(ui)
}
