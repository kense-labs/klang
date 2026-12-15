// AssistantHome — AI assistant start screen with greeting, tool composer, connected apps,
// and seven quick-action starter prompts that transition smoothly into an active streaming
// conversation thread with workspace artifacts.
// Source-accurate pure-K port of KUI registry/src/components/assistant_home.rs.

namespace kui_assistant_home;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.draw;
import engine.path;
import engine.svg;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.editor;
import primitives.clipboard;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;
import components.app_shell;

const HAND_APPROVAL_SVG: const u8[:] = "<path d=\"M52.5305 32.6557V24.8463C52.5305 22.1016 54.7555 19.8766 57.5001 19.8766C60.2448 19.8766 62.4698 22.1016 62.4698 24.8463V42.027C62.4698 53.3194 53.3154 62.4735 42.0233 62.4735H34.2388M22.7127 39.7552L15.94 31.8537C14.8314 30.5602 13.2129 29.8159 11.5094 29.8159H11.1235C8.11379 29.8159 5.67395 32.2558 5.67395 35.2655C5.67395 36.3412 5.99241 37.393 6.58919 38.2881L16.4118 53.0221C20.3482 58.9269 26.9753 62.4735 34.0719 62.4735\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M52.534 24.1378V16.3284C52.534 13.5837 50.3091 11.3588 47.5644 11.3588C44.8197 11.3588 42.5948 13.5837 42.5948 16.3284V29.8174\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M42.5958 29.8198V10.6513C42.5958 7.90661 40.3708 5.68163 37.6262 5.68163C34.8815 5.68163 32.6565 7.90661 32.6565 10.6513V28.4\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M32.6576 28.3975V16.3284C32.6576 13.5837 30.4326 11.3588 27.6879 11.3588C24.9433 11.3588 22.7183 13.5837 22.7183 16.3284V39.7567\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";

const SHIELD_ALERT_SVG: const u8[:] = "<path d=\"M33.2482 22.1795V33.27\" stroke=\"currentColor\" stroke-width=\"4.6\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M33.5966 43.67H33.2501M33.9432 43.67C33.9432 44.0529 33.633 44.3631 33.2501 44.3631C32.8672 44.3631 32.5569 44.0529 32.5569 43.67C32.5569 43.2871 32.8672 42.9768 33.2501 42.9768C33.633 42.9768 33.9432 43.2871 33.9432 43.67Z\" stroke=\"currentColor\" stroke-width=\"4.6\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M58.202 31.0087V22.9595C58.202 18.4124 58.202 16.1389 57.0816 14.6555C55.9612 13.1722 53.4278 12.452 48.3612 11.0118C44.8995 10.0278 41.848 8.84228 39.41 7.76002C36.0859 6.28445 34.4237 5.54666 33.2484 5.54666C32.0728 5.54666 30.4109 6.28445 27.0868 7.76002C24.6487 8.84228 21.5973 10.0278 18.1357 11.0118C13.069 12.452 10.5356 13.1722 9.4152 14.6555C8.29475 16.1389 8.29475 18.4124 8.29475 22.9595V31.0087C8.29475 46.605 22.3319 55.9626 29.3498 59.6666C31.0331 60.5549 31.8748 60.9991 33.2484 60.9991C34.622 60.9991 35.4635 60.5549 37.1467 59.6666C44.1648 55.9626 58.202 46.605 58.202 31.0087Z\" stroke=\"currentColor\" stroke-width=\"4.6\" stroke-linecap=\"round\"></path>";

const CHIP_KNOWLEDGE_SVG: const u8[:] = "<path d=\"M3 12C3 7.75736 3 5.63604 4.31802 4.31802C5.63604 3 7.75736 3 12 3C16.2426 3 18.364 3 19.682 4.31802C21 5.63604 21 7.75736 21 12C21 16.2426 21 18.364 19.682 19.682C18.364 21 16.2426 21 12 21C7.75736 21 5.63604 21 4.31802 19.682C3 18.364 3 16.2426 3 12Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M3 12H21\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M11 7.5L17 7.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M7.125 7.5H7M7.25 7.5C7.25 7.63807 7.13807 7.75 7 7.75C6.86193 7.75 6.75 7.63807 6.75 7.5C6.75 7.36193 6.86193 7.25 7 7.25C7.13807 7.25 7.25 7.36193 7.25 7.5Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M11 16.5L17 16.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M7.125 16.5H7M7.25 16.5C7.25 16.6381 7.13807 16.75 7 16.75C6.86193 16.75 6.75 16.6381 6.75 16.5C6.75 16.3619 6.86193 16.25 7 16.25C7.13807 16.25 7.25 16.3619 7.25 16.5Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

const CHIP_DOCUMENT_SVG: const u8[:] = "<path d=\"M8 7L16 7\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M8 11L12 11\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M13 21.5V21C13 18.1716 13 16.7574 13.8787 15.8787C14.7574 15 16.1716 15 19 15H19.5M20 13.3431V10C20 6.22876 20 4.34315 18.8284 3.17157C17.6569 2 15.7712 2 12 2C8.22877 2 6.34315 2 5.17157 3.17157C4 4.34314 4 6.22876 4 10L4 14.5442C4 17.7892 4 19.4117 4.88607 20.5107C5.06508 20.7327 5.26731 20.9349 5.48933 21.1139C6.58831 22 8.21082 22 11.4558 22C12.1614 22 12.5141 22 12.8372 21.886C12.9044 21.8623 12.9702 21.835 13.0345 21.8043C13.3436 21.6564 13.593 21.407 14.0919 20.9081L18.8284 16.1716C19.4065 15.5935 19.6955 15.3045 19.8478 14.9369C20 14.5694 20 14.1606 20 13.3431Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

const CHIP_PRESENTATION_SVG: const u8[:] = "<path d=\"M12 18V22\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M10 18L5 22\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M14 18L19 22\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M2.5 12C2.5 14.8284 2.5 16.2426 3.37868 17.1213C4.25736 18 5.67157 18 8.5 18H15.5C18.3284 18 19.7426 18 20.6213 17.1213C21.5 16.2426 21.5 14.8284 21.5 12V8C21.5 5.17157 21.5 3.75736 20.6213 2.87868C19.7426 2 18.3284 2 15.5 2H8.5C5.67157 2 4.25736 2 3.37868 2.87868C2.5 3.75736 2.5 5.17157 2.5 8V12Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M8 13V10M12 13V7M16 13V11\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"1.9\"></path>";

const CHIP_TABLE_SVG: const u8[:] = "<path d=\"M20 10C20 10 22.375 11.8222 21.375 14.6667C20.375 17.5111 21.375 19.4074 22 20M20 10H4M20 10V4M4 10C4 10 1.625 11.8222 2.625 14.6667C3.625 17.5111 2.625 19.4074 2 20M4 10V4M22 4H20.75H20M2 4H3.25H4M4 4H20\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M11 7H13\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

const CHIP_IMAGE_SVG: const u8[:] = "<circle cx=\"7.5\" cy=\"7.5\" r=\"1.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></circle><path d=\"M2.5 12C2.5 7.52166 2.5 5.28249 3.89124 3.89124C5.28249 2.5 7.52166 2.5 12 2.5C16.4783 2.5 18.7175 2.5 20.1088 3.89124C21.5 5.28249 21.5 7.52166 21.5 12C21.5 16.4783 21.5 18.7175 20.1088 20.1088C18.7175 21.5 16.4783 21.5 12 21.5C7.52166 21.5 5.28249 21.5 3.89124 20.1088C2.5 18.7175 2.5 16.4783 2.5 12Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M5 21C9.37246 15.775 14.2741 8.88406 21.4975 13.5424\" stroke=\"currentColor\" stroke-width=\"1.9\"></path>";

const CHIP_RESEARCH_SVG: const u8[:] = "<path d=\"M16.1995 2.62118C17.0064 2.153 17.4099 1.91892 17.8053 2.02539C18.2007 2.13186 18.4336 2.53732 18.8995 3.34823L20.3819 5.92852C20.8478 6.73943 21.0807 7.14489 20.9747 7.54225C20.8688 7.93961 20.4653 8.1737 19.6584 8.64188L16.235 10.6282C15.4281 11.0964 15.0247 11.3305 14.6293 11.224C14.2339 11.1175 14.0009 10.7121 13.5351 9.90115L12.0527 7.32085C11.5868 6.50994 11.3539 6.10449 11.4598 5.70713C11.5658 5.30977 11.9692 5.07568 12.7761 4.6075L16.1995 2.62118Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M11.5585 6.46075L14.0292 10.7613L10.6058 12.7476C9.79886 13.2157 9.39541 13.4498 9.00001 13.3434C8.60461 13.2369 8.37167 12.8314 7.9058 12.0205L7.41168 11.1604C6.94581 10.3495 6.71288 9.94406 6.81882 9.5467C6.92477 9.14934 7.32822 8.91525 8.13513 8.44707L11.5585 6.46075Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M6.91755 10.3003L8.39993 12.8806L5.40444 14.6186C5.00566 14.85 4.80627 14.9657 4.61138 14.9915C4.35152 15.0259 4.08871 14.9551 3.88077 14.7948C3.72482 14.6745 3.6097 14.4741 3.37947 14.0734C3.14923 13.6726 3.03412 13.4722 3.00846 13.2764C2.97425 13.0152 3.04467 12.7511 3.20422 12.5421C3.32389 12.3854 3.52328 12.2697 3.92206 12.0384L6.91755 10.3003Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M7.5 22L12 12L16.5 22\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

const CHIP_VISUALIZE_SVG: const u8[:] = "<path d=\"M8 9V17\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M13 5V17\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M18 13V17\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M3 3V13C3 16.7712 3 18.6569 4.17157 19.8284C5.34315 21 7.22876 21 11 21H21\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

const ART_DOC_SVG: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.45\"></path><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"></path><path d=\"M4 6.6h4M4 8.6h2.6\" stroke=\"currentColor\" stroke-width=\"1.1\" stroke-linecap=\"round\"></path>";

const ART_SHEET_SVG: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.45\"></path><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"></path><rect x=\"3.4\" y=\"5.6\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"6.3\" y=\"5.6\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"3.4\" y=\"7.8\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"6.3\" y=\"7.8\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect>";

const TRAY_FOLDER_SVG: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 67 67\" width=\"48\" height=\"48\" fill=\"none\"><path d=\"M11.17 15.35v15.36h44.67v-6.98c0-3.86-3.13-6.98-6.98-6.98H33.5l-3.93-5.89a5.58 5.58 0 0 0-4.64-2.49h-6.78c-3.86 0-6.98 3.13-6.98 6.98Z\" fill=\"#00A1FF\"></path><path d=\"M33.5 16.75l-3.93-5.89a5.58 5.58 0 0 0-4.64-2.49h-6.78c-3.86 0-6.98 3.13-6.98 6.98v15.36h44.67v-6.98c0-3.86-3.13-6.98-6.98-6.98H33.5Zm0 0h-9.77\" stroke=\"#00A1FF\" stroke-width=\"4.19\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M6.59 42.38c-1.05-5.26-1.57-7.89-.08-9.67l.31-.34c1.66-1.66 4.59-1.66 10.45-1.66h32.46c5.86 0 8.79 0 10.45 1.66l.31.34c1.49 1.78.97 4.41-.08 9.67-1.51 7.56-2.26 11.34-5.1 13.66l-.6.46c-3.01 2.13-7.23 2.13-15.66 2.13h-11.1c-8.43 0-12.64 0-15.66-2.13l-.6-.46c-2.84-2.32-3.6-6.1-5.1-13.66Z\" fill=\"#3CC7FF\" stroke=\"#3CC7FF\" stroke-width=\"4.19\"></path></svg>";

const CLICKUP_BOT_D: const u8[:] = "M0 45.9002L9.1618 38.8247C14.0602 45.1745 19.2307 48.1679 24.9455 48.1679C30.6603 48.1679 35.7401 45.2652 40.3663 38.9154L49.7096 45.8094C42.997 54.8805 34.6516 59.6882 24.9455 59.6882C15.3301 59.6882 6.89403 54.8805 0 45.9002Z";
const CLICKUP_TOP_D: const u8[:] = "M24.9535 15.3301L8.62558 29.3903L1.09657 20.5914L25.0442 0L48.8105 20.5914L41.1908 29.2996L24.9535 15.3301Z";

// --- Public Data Types & Events (1:1 Rust Parity) ---

enum AssistantApprovalMode {
    RequestApproval,
    AutoApproveSafe,
    FullAccess,
}

struct AssistantModelOption {
    id: const u8[:] = "",
    name: const u8[:] = "",
    provider: const u8[:] = "",
    summary: const u8[:] = "",
}

struct AssistantAttachment {
    name: u8[..48] = [],
    detail: u8[..24] = [],
}

enum StarterChipKind {
    CompanyKnowledge,
    CreateDocument,
    CreatePresentation,
    CreateTable,
    GenerateImage,
    DeepResearch,
    VisualizeData,
}

struct StarterPromptChip {
    id: const u8[:] = "",
    label: const u8[:] = "",
    prompt: const u8[:] = "",
    kind: StarterChipKind = StarterChipKind.CompanyKnowledge,
}

struct GeneratedArtifactChip {
    name: u8[..48] = [],
    is_sheet: bool = false,
}

enum AssistantTurn {
    User {
        id: u8[..16],
        text: u8[..256],
        has_folder: bool,
        folder: u8[..32],
        attachments: AssistantAttachment[..4],
    },
    Assistant {
        id: u8[..16],
        trace_summary: u8[..64],
        trace_steps: u8[..96][..4],
        text: u8[..256],
        has_artifact: bool,
        artifact: GeneratedArtifactChip,
        streaming: bool,
    },
}

enum AssistantHomeEvent {
    Navigate { label: u8[..48] },
    SubmitPrompt {
        prompt: u8[..256],
        model_id: u8[..48],
        approval: AssistantApprovalMode,
        has_folder: bool,
        folder: u8[..32],
        attachments: AssistantAttachment[..4],
    },
    SelectStarter { id: u8[..32] },
    SelectModel { id: u8[..48] },
    SelectFolder { has_folder: bool, folder: u8[..32] },
    ToggleIntegration { app: u8[..24], enabled: bool },
    OpenArtifact { name: u8[..48] },
}

enum OpenMenu {
    None,
    Add,
    Approval,
    Model,
    Folder,
    Apps,
}

struct ConnectedApp {
    name: u8[..24] = [],
    enabled: bool = false,
}

struct SynthesizedReply {
    trace_summary: u8[..64] = [],
    trace_steps: u8[..96][..4] = [],
    text: u8[..256] = [],
    has_artifact: bool = false,
    artifact: GeneratedArtifactChip = GeneratedArtifactChip {},
}

struct AssistantHomeScreen {
    id_str: const u8[:] = "assistant-home",
    shell: kui::AppShell = kui::AppShell {
        id_str: "assistant-home-shell",
        preset: kui::AppShellPreset.Chat,
        active_nav: 0,
        side_cards: true,
        has_work_area: true,
        panel_open: false,
        ..
    },
    standalone: bool = false,
    workspace: u8[..32] = [],
    user_name: u8[..32] = [],
    user_email: u8[..48] = [],
    has_greeting: bool = false,
    greeting: u8[..96] = [],
    loading: bool = false,
    empty: bool = false,
    composer_editor: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.InlineMulti, .. },
    editor_focused: bool = false,
    open_menu: OpenMenu = OpenMenu.None,
    last_menu: OpenMenu = OpenMenu.Model,
    menu_focus_idx: i64 = -1,
    hovered_chip: u8[..32] = [],
    approval_mode: AssistantApprovalMode = AssistantApprovalMode.RequestApproval,
    models: AssistantModelOption[..8] = [],
    selected_model: i64 = 0,
    folders: u8[..32][..6] = [],
    has_active_folder: bool = false,
    active_folder: u8[..32] = [],
    connected_apps: ConnectedApp[..8] = [],
    web_search_enabled: bool = true,
    extended_thinking: bool = false,
    attachments: AssistantAttachment[..6] = [],
    chips: StarterPromptChip[..8] = [],
    turns: AssistantTurn[..12] = [],
    expanded_traces: u8[..16][..8] = [],
    next_turn_seq: i64 = 1,
    recording: bool = false,
    recording_started: f64 = -1.0,
    stream_active: bool = false,
    stream_msg_id: u8[..16] = [],
    stream_full_text: u8[..256] = [],
    stream_started: f64 = -1.0,
    copied_turn_id: u8[..16] = [],
    copied_at: f64 = -10.0,
    boot_at: f64 = -1.0,
    events: AssistantHomeEvent[..8] = [],
}

// --- Fixed Buffer & Text Helpers ---

fn utf8_clip(s: const u8[:], cap: i64) -> i64 {
    var n = min(s.len, cap);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    n
}

fn buf16(s: const u8[:]) -> u8[..16] {
    var b: u8[..16] = [];
    let n = utf8_clip(s, 16);
    if n > 0 { b.append(s[0..n]); }
    b
}

fn buf24(s: const u8[:]) -> u8[..24] {
    var b: u8[..24] = [];
    let n = utf8_clip(s, 24);
    if n > 0 { b.append(s[0..n]); }
    b
}

fn buf32(s: const u8[:]) -> u8[..32] {
    var b: u8[..32] = [];
    let n = utf8_clip(s, 32);
    if n > 0 { b.append(s[0..n]); }
    b
}

fn buf48(s: const u8[:]) -> u8[..48] {
    var b: u8[..48] = [];
    let n = utf8_clip(s, 48);
    if n > 0 { b.append(s[0..n]); }
    b
}

fn buf64(s: const u8[:]) -> u8[..64] {
    var b: u8[..64] = [];
    let n = utf8_clip(s, 64);
    if n > 0 { b.append(s[0..n]); }
    b
}

fn buf96(s: const u8[:]) -> u8[..96] {
    var b: u8[..96] = [];
    let n = utf8_clip(s, 96);
    if n > 0 { b.append(s[0..n]); }
    b
}

fn buf256(s: const u8[:]) -> u8[..256] {
    var b: u8[..256] = [];
    let n = utf8_clip(s, 256);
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

fn utf8_char_count(s: const u8[:]) -> i64 {
    var count: i64 = 0;
    for b in s {
        if (b & 0xc0) != 0x80 { count += 1; }
    }
    count
}

fn utf8_take_chars(s: const u8[:], take_n: i64) -> u8[..256] {
    var count: i64 = 0;
    var off: i64 = 0;
    while off < s.len && count < take_n {
        let _, nxt = kui_ui::utf8_next(s, off);
        off = nxt;
        count += 1;
    }
    buf256(s[0..off])
}

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn chip_eid(base: u64, chip_id: const u8[:]) -> u64 {
    kui_ui::eid_child(kui_ui::eid_child(base, "chip"), chip_id)
}

fn turn_eid(base: u64, prefix: const u8[:], turn_id: const u8[:]) -> u64 {
    kui_ui::eid_child(kui_ui::eid_child(base, prefix), turn_id)
}

fn in_bounds(b: kui_ui::Bounds, x: f32, y: f32) -> bool {
    b.size.width > 0.0 && b.size.height > 0.0
        && x >= b.origin.x && x <= b.origin.x + b.size.width
        && y >= b.origin.y && y <= b.origin.y + b.size.height
}

// --- Constructors & Catalog Defaults ---

fn model_option_new(
    id: const u8[:],
    name: const u8[:],
    provider: const u8[:] = "",
    summary: const u8[:] = "",
) -> AssistantModelOption {
    AssistantModelOption { id: id, name: name, provider: provider, summary: summary }
}

fn attachment_new(name: const u8[:], detail: const u8[:]) -> AssistantAttachment {
    AssistantAttachment { name: buf48(name), detail: buf24(detail) }
}

fn starter_chip_new(
    id: const u8[:],
    label: const u8[:],
    prompt: const u8[:],
    kind: StarterChipKind,
) -> StarterPromptChip {
    StarterPromptChip { id: id, label: label, prompt: prompt, kind: kind }
}

fn approval_mode_label(ui: const kui_ui::Ui&, mode: AssistantApprovalMode) -> const u8[:] {
    match mode {
        RequestApproval => kui::tr(ui, "Request approval", "请求审批"),
        AutoApproveSafe => kui::tr(ui, "Auto-approve safe", "只读自动批准"),
        FullAccess => kui::tr(ui, "Full access", "完全自动执行"),
    }
}

fn approval_mode_desc(ui: const kui_ui::Ui&, mode: AssistantApprovalMode) -> const u8[:] {
    match mode {
        RequestApproval => kui::tr(ui, "Ask before writes or external actions", "写入或外部操作前询问"),
        AutoApproveSafe => kui::tr(ui, "Read workspace docs without pausing", "安全读取文档无需暂停"),
        FullAccess => kui::tr(ui, "Execute actions without confirmation", "无需确认直接执行"),
    }
}

fn approval_mode_index(mode: AssistantApprovalMode) -> i64 {
    match mode {
        RequestApproval => 0,
        AutoApproveSafe => 1,
        FullAccess => 2,
    }
}

fn approval_mode_from_index(idx: i64) -> AssistantApprovalMode {
    if idx == 1 { return AssistantApprovalMode.AutoApproveSafe; }
    if idx == 2 { return AssistantApprovalMode.FullAccess; }
    AssistantApprovalMode.RequestApproval
}

fn open_menu_key(m: OpenMenu) -> i64 {
    match m {
        None => 0,
        Add => 1,
        Approval => 2,
        Model => 3,
        Folder => 4,
        Apps => 5,
    }
}

fn chip_svg(kind: StarterChipKind) -> const u8[:] {
    match kind {
        CompanyKnowledge => CHIP_KNOWLEDGE_SVG,
        CreateDocument => CHIP_DOCUMENT_SVG,
        CreatePresentation => CHIP_PRESENTATION_SVG,
        CreateTable => CHIP_TABLE_SVG,
        GenerateImage => CHIP_IMAGE_SVG,
        DeepResearch => CHIP_RESEARCH_SVG,
        VisualizeData => CHIP_VISUALIZE_SVG,
    }
}

fn default_models() -> AssistantModelOption[..8] {
    var out: AssistantModelOption[..8] = [];
    out.push(model_option_new("auto", "Auto", "", "Best model for each task"));
    out.push(model_option_new("claude-sonnet-4-5", "Claude Sonnet 4.5", "Claude", "Everyday writing & code"));
    out.push(model_option_new("claude-opus-4-1", "Claude Opus 4.1", "Claude", "Deep reasoning & synthesis"));
    out.push(model_option_new("gpt-5", "GPT-5", "OpenAI", "Fast multimodal reasoning"));
    out.push(model_option_new("o3", "o3", "OpenAI", "Step-by-step analysis"));
    out.push(model_option_new("gemini-2-5-pro", "Gemini 2.5 Pro", "Gemini", "Long context & workspace docs"));
    out.push(model_option_new("deepseek-r1", "DeepSeek R1", "DeepSeek", "Structured verification"));
    out
}

fn default_starter_chips() -> StarterPromptChip[..8] {
    var out: StarterPromptChip[..8] = [];
    out.push(starter_chip_new(
        "company-knowledge",
        "Company knowledge",
        "Summarize our Q3 launch messaging and approved positioning across connected docs.",
        StarterChipKind.CompanyKnowledge,
    ));
    out.push(starter_chip_new(
        "create-document",
        "Create document",
        "Draft a crisp Q3 launch plan with owners, rollout milestones, and success metrics.",
        StarterChipKind.CreateDocument,
    ));
    out.push(starter_chip_new(
        "create-presentation",
        "Create presentation",
        "Outline an 8-slide Q3 campaign kickoff deck for marketing and product leads.",
        StarterChipKind.CreatePresentation,
    ));
    out.push(starter_chip_new(
        "create-table",
        "Create table",
        "Build a channel budget table comparing planned vs. committed Q3 spend.",
        StarterChipKind.CreateTable,
    ));
    out.push(starter_chip_new(
        "generate-image",
        "Generate image",
        "Create three clean hero visual directions for the autumn linen overshirt campaign.",
        StarterChipKind.GenerateImage,
    ));
    out.push(starter_chip_new(
        "deep-research",
        "Deep research",
        "Research competitor pricing tiers and enterprise packaging changes over the past quarter.",
        StarterChipKind.DeepResearch,
    ));
    out.push(starter_chip_new(
        "visualize-data",
        "Visualize data",
        "Chart weekly conversion lift across paid social, search, and partner co-marketing.",
        StarterChipKind.VisualizeData,
    ));
    out
}

fn synthesize_reply(prompt: const u8[:]) -> SynthesizedReply {
    if kui::contains_ci(prompt, "table") || kui::contains_ci(prompt, "budget") || kui::contains_ci(prompt, "spend") {
        var steps: u8[..96][..4] = [];
        steps.push(buf96("Read Q3 budget split by channel in Q3 Campaign"));
        steps.push(buf96("Reconciled committed vendor quotes from Slack #finance"));
        steps.push(buf96("Generated budget-by-channel.csv with formula totals"));
        return SynthesizedReply {
            trace_summary: buf64("Checked 3 workspace sheets · 1.1s"),
            trace_steps: steps,
            text: buf256("Here is the reconciled Q3 channel spend breakdown. Paid social and partner co-marketing stay within target, leaving $1,350 unallocated buffer for launch week."),
            has_artifact: true,
            artifact: GeneratedArtifactChip { name: buf48("budget-by-channel.csv"), is_sheet: true },
        };
    }
    if kui::contains_ci(prompt, "research") || kui::contains_ci(prompt, "competitor") {
        var steps: u8[..96][..4] = [];
        steps.push(buf96("Reviewed Research folder benchmarks"));
        steps.push(buf96("Compared seat-based vs. usage-credit tiers across 5 peers"));
        steps.push(buf96("Compiled competitor-pricing.csv matrix"));
        return SynthesizedReply {
            trace_summary: buf64("Searched 6 sources & workspace notes · 1.8s"),
            trace_steps: steps,
            text: buf256("Across five benchmarked workspaces, hybrid seat + pooled credit plans grew adoption fastest while keeping predictable monthly caps for teams."),
            has_artifact: true,
            artifact: GeneratedArtifactChip { name: buf48("competitor-pricing.csv"), is_sheet: true },
        };
    }
    var steps: u8[..96][..4] = [];
    steps.push(buf96("Read Q3 launch messaging and Brand assets"));
    steps.push(buf96("Pulled timeline owners from Linear launch checklist"));
    steps.push(buf96("Drafted q3-launch-plan.md"));
    SynthesizedReply {
        trace_summary: buf64("Searched 4 workspace docs · 1.2s"),
        trace_steps: steps,
        text: buf256("I put together a structured first draft aligned with your Q3 launch messaging: Thursday 09:00 UTC target window, verified webhook retry gates, and partner co-marketing sign-off."),
        has_artifact: true,
        artifact: GeneratedArtifactChip { name: buf48("q3-launch-plan.md"), is_sheet: false },
    }
}

// --- Screen Constructor, Builders & Runtime API ---

fn new(id: const u8[:] = "assistant-home") -> AssistantHomeScreen {
    let base = kui_ui::eid_hash(id);
    var sh = kui::app_shell_new(id);
    kui::app_shell_apply_preset(sh, kui::AppShellPreset.Chat);
    sh = kui::app_shell_with_work_area(sh, true, false);
    sh = kui::app_shell_with_active(sh, 0);

    var folders: u8[..32][..6] = [];
    folders.push(buf32("Q3 Campaign"));
    folders.push(buf32("Brand assets"));
    folders.push(buf32("Hiring"));
    folders.push(buf32("Research"));

    var apps: ConnectedApp[..8] = [];
    apps.push(ConnectedApp { name: buf24("Gmail"), enabled: true });
    apps.push(ConnectedApp { name: buf24("Slack"), enabled: true });
    apps.push(ConnectedApp { name: buf24("ClickUp"), enabled: true });
    apps.push(ConnectedApp { name: buf24("Linear"), enabled: false });
    apps.push(ConnectedApp { name: buf24("Notion"), enabled: false });

    AssistantHomeScreen {
        id_str: id,
        shell: sh,
        standalone: false,
        workspace: buf32("Acme"),
        user_name: buf32("Alex Morgan"),
        user_email: buf48("alex@acme.ai"),
        has_greeting: false,
        greeting: [],
        loading: false,
        empty: false,
        composer_editor: kui::Editor {
            id: key(base, "composer-editor"),
            mode: kui::InputMode.InlineMulti,
            ..
        },
        editor_focused: false,
        open_menu: OpenMenu.None,
        last_menu: OpenMenu.Model,
        menu_focus_idx: -1,
        hovered_chip: [],
        approval_mode: AssistantApprovalMode.RequestApproval,
        models: default_models(),
        selected_model: 0,
        folders: folders,
        has_active_folder: false,
        active_folder: [],
        connected_apps: apps,
        web_search_enabled: true,
        extended_thinking: false,
        attachments: [],
        chips: default_starter_chips(),
        turns: [],
        expanded_traces: [],
        next_turn_seq: 1,
        recording: false,
        recording_started: -1.0,
        stream_active: false,
        stream_msg_id: [],
        stream_full_text: [],
        stream_started: -1.0,
        copied_turn_id: [],
        copied_at: -10.0,
        boot_at: -1.0,
        events: [],
    }
}

fn with_standalone(s: AssistantHomeScreen, standalone: bool) -> AssistantHomeScreen {
    var out = s;
    out.standalone = standalone;
    out
}

fn with_workspace(s: AssistantHomeScreen, workspace: const u8[:]) -> AssistantHomeScreen {
    var out = s;
    out.workspace = buf32(workspace);
    out.shell = kui::app_shell_with_workspace(out.shell, workspace);
    out
}

fn with_user(s: AssistantHomeScreen, name: const u8[:], email: const u8[:]) -> AssistantHomeScreen {
    var out = s;
    out.user_name = buf32(name);
    out.user_email = buf48(email);
    out
}

fn with_greeting(s: AssistantHomeScreen, greeting: const u8[:]) -> AssistantHomeScreen {
    var out = s;
    out.has_greeting = true;
    out.greeting = buf96(greeting);
    out
}

fn with_chips(s: AssistantHomeScreen, chips: const StarterPromptChip[:]) -> AssistantHomeScreen {
    var out = s;
    out.chips.clear();
    for i in 0..min(chips.len, 8) {
        out.chips.push(chips[i]);
    }
    out
}

fn with_models(s: AssistantHomeScreen, models: const AssistantModelOption[:]) -> AssistantHomeScreen {
    var out = s;
    if models.len > 0 {
        out.models.clear();
        for i in 0..min(models.len, 8) {
            out.models.push(models[i]);
        }
        out.selected_model = 0;
    }
    out
}

fn with_loading(s: AssistantHomeScreen, loading: bool) -> AssistantHomeScreen {
    var out = s;
    out.loading = loading;
    out
}

fn with_empty(s: AssistantHomeScreen, empty: bool) -> AssistantHomeScreen {
    var out = s;
    out.empty = empty;
    out
}

fn set_loading(s: AssistantHomeScreen&, loading: bool) {
    s.loading = loading;
}

fn set_empty(s: AssistantHomeScreen&, empty: bool) {
    s.empty = empty;
}

fn selected_model_id(s: const AssistantHomeScreen&) -> const u8[:] {
    if s.selected_model >= 0 && s.selected_model < s.models.len {
        return s.models[s.selected_model].id;
    }
    "auto"
}

fn turns(s: const AssistantHomeScreen&) -> const AssistantTurn[:] {
    s.turns
}

fn is_streaming(s: const AssistantHomeScreen&) -> bool {
    s.stream_active
}

fn emit(s: AssistantHomeScreen&, ev: AssistantHomeEvent) {
    if s.events.len >= 8 {
        var next: AssistantHomeEvent[..8] = [];
        for i in 1..s.events.len { next.push(s.events[i]); }
        s.events = next;
    }
    s.events.push(ev);
}

fn push_turn(s: AssistantHomeScreen&, turn: AssistantTurn) {
    if s.turns.len >= 12 {
        var next: AssistantTurn[..12] = [];
        for i in 2..s.turns.len { next.push(s.turns[i]); }
        s.turns = next;
    }
    s.turns.push(turn);
}

fn reset_conversation(s: AssistantHomeScreen&) {
    s.turns.clear();
    s.expanded_traces.clear();
    s.stream_active = false;
    s.stream_msg_id.clear();
    s.stream_full_text.clear();
    s.stream_started = -1.0;
    s.open_menu = OpenMenu.None;
    s.menu_focus_idx = -1;
}

fn is_trace_expanded(s: const AssistantHomeScreen&, turn_id: const u8[:]) -> bool {
    for i in 0..s.expanded_traces.len {
        if s.expanded_traces[i] == turn_id { return true; }
    }
    false
}

fn toggle_trace(s: AssistantHomeScreen&, turn_id: const u8[:]) {
    var found: i64 = -1;
    for i in 0..s.expanded_traces.len {
        if s.expanded_traces[i] == turn_id {
            found = i;
            break;
        }
    }
    if found >= 0 {
        var next: u8[..16][..8] = [];
        for i in 0..s.expanded_traces.len {
            if i != found { next.push(s.expanded_traces[i]); }
        }
        s.expanded_traces = next;
    } else if s.expanded_traces.len < 8 {
        s.expanded_traces.push(buf16(turn_id));
    }
}

fn submit_prompt(s: AssistantHomeScreen&, raw: const u8[:], reduced: bool = false) -> bool {
    if s.loading { return false; }
    let trimmed = trim_ws(raw);
    if trimmed.len == 0 && s.attachments.len == 0 {
        return false;
    }
    let prompt_buf: u8[..256] = if trimmed.len == 0 {
        buf256("Review attached workspace files.")
    } else {
        buf256(trimmed)
    };

    var staged: AssistantAttachment[..4] = [];
    for i in 0..min(s.attachments.len, 4) {
        staged.push(s.attachments[i]);
    }
    s.attachments.clear();

    let mdl_id = buf48(s.selected_model_id());
    let has_fld = s.has_active_folder;
    let fld = s.active_folder;

    var user_id: u8[..16] = [];
    format(user_id, "u-", s.next_turn_seq);
    s.next_turn_seq += 1;
    var asst_id: u8[..16] = [];
    format(asst_id, "a-", s.next_turn_seq);
    s.next_turn_seq += 1;

    let synth = synthesize_reply(prompt_buf);
    let init_text = if reduced { synth.text } else { utf8_take_chars(synth.text, 12) };

    // Finalize any prior in-flight streaming turn before appending a new pair
    if s.stream_active {
        s.stop_streaming();
    }

    s.push_turn(AssistantTurn.User {
        id: user_id,
        text: prompt_buf,
        has_folder: has_fld,
        folder: fld,
        attachments: staged,
    });
    s.push_turn(AssistantTurn.Assistant {
        id: asst_id,
        trace_summary: synth.trace_summary,
        trace_steps: synth.trace_steps,
        text: init_text,
        has_artifact: synth.has_artifact,
        artifact: synth.artifact,
        streaming: !reduced,
    });

    s.open_menu = OpenMenu.None;
    s.menu_focus_idx = -1;
    s.empty = false;

    if !reduced {
        s.stream_active = true;
        s.stream_msg_id = asst_id;
        s.stream_full_text = synth.text;
        s.stream_started = kui_ui::now_secs();
    } else {
        s.stream_active = false;
        s.stream_msg_id.clear();
        s.stream_full_text.clear();
        s.stream_started = -1.0;
    }

    s.emit(AssistantHomeEvent.SubmitPrompt {
        prompt: prompt_buf,
        model_id: mdl_id,
        approval: s.approval_mode,
        has_folder: has_fld,
        folder: fld,
        attachments: staged,
    });
    true
}

fn stop_streaming(s: AssistantHomeScreen&) {
    if !s.stream_active { return; }
    let aid = s.stream_msg_id;
    s.stream_active = false;
    s.stream_msg_id.clear();
    s.stream_full_text.clear();
    s.stream_started = -1.0;
    for i in 0..s.turns.len {
        let t = s.turns[i];
        match t {
            Assistant a => {
                if a.id == aid || a.streaming {
                    s.turns[i] = AssistantTurn.Assistant {
                        id: a.id,
                        trace_summary: a.trace_summary,
                        trace_steps: a.trace_steps,
                        text: a.text,
                        has_artifact: a.has_artifact,
                        artifact: a.artifact,
                        streaming: false,
                    };
                }
            },
            _ => {},
        }
    }
}

fn advance_stream(s: AssistantHomeScreen&, ui: kui_ui::Ui&, reduced: bool) {
    if !s.stream_active { return; }
    let elapsed_ms = max(0.0, ((kui_ui::now_secs() - s.stream_started) * 1000.0) as f32);
    let ratio: f32 = if reduced { 1.0 } else { kui_ui::clampf(elapsed_ms / 680.0, 0.08, 1.0) };
    let total_chars = utf8_char_count(s.stream_full_text);
    let take_n = min(total_chars, max(1, ceil((total_chars as f32) * ratio) as i64));
    let prefix = utf8_take_chars(s.stream_full_text, take_n);
    let done_now = ratio >= 0.999;

    for i in 0..s.turns.len {
        let t = s.turns[i];
        match t {
            Assistant a => {
                if a.id == s.stream_msg_id {
                    s.turns[i] = AssistantTurn.Assistant {
                        id: a.id,
                        trace_summary: a.trace_summary,
                        trace_steps: a.trace_steps,
                        text: prefix,
                        has_artifact: a.has_artifact,
                        artifact: a.artifact,
                        streaming: !done_now,
                    };
                }
            },
            _ => {},
        }
    }

    if done_now {
        s.stream_active = false;
        s.stream_msg_id.clear();
        s.stream_full_text.clear();
        s.stream_started = -1.0;
    } else {
        ui.request_animation_frame();
    }
}

// --- Custom Marks & Vector Artwork ---

fn tray_folder_icon(ui: kui_ui::Ui&, side: f32) -> kui_ui::El {
    kui_ui::svg_el(ui, TRAY_FOLDER_SVG, side, 67.0, kui_ui::rgb(0x00a1ff))
}

fn fill_gradient_path(
    dl: kui_ui::DrawList&,
    d: const u8[:],
    ox: f32,
    oy: f32,
    scale: f32,
    gx0: f32,
    gx1: f32,
    c0: kgpui::Hsla,
    c1: kgpui::Hsla,
) {
    var pb = kui_ui::PathBuilder { .. };
    pb.parse_svg_path_d(d, ox, oy, scale, scale);
    let start_v = dl.vertices.len;
    pb.fill_into(dl, c0);
    let q0 = kui_ui::to_rgba(c0);
    let q1 = kui_ui::to_rgba(c1);
    let x0 = ox + gx0 * scale;
    let span = max(0.001, (gx1 - gx0) * scale);
    for i in start_v..dl.vertices.len {
        let t = kui_ui::clamp01((dl.vertices[i].x - x0) / span);
        dl.vertices[i].r = q0.r + (q1.r - q0.r) * t;
        dl.vertices[i].g = q0.g + (q1.g - q0.g) * t;
        dl.vertices[i].b = q0.b + (q1.b - q0.b) * t;
        dl.vertices[i].a = 1.0;
    }
}

fn clickup_mark(ui: kui_ui::Ui&, side: f32) -> kui_ui::El {
    let vb_w: f32 = 49.7096;
    let vb_h: f32 = 59.6884;
    let fit = min(side / vb_w, side / vb_h);
    let ox = (side - vb_w * fit) * 0.5;
    let oy = (side - vb_h * fit) * 0.5;
    var dl = kui_ui::DrawList { .. };
    fill_gradient_path(
        dl, CLICKUP_BOT_D, ox, oy, fit, 0.0, 49.75,
        kui_ui::rgb(0x8930fd), kui_ui::rgb(0x49ccf9),
    );
    fill_gradient_path(
        dl, CLICKUP_TOP_D, ox, oy, fit, 1.09231, 48.7603,
        kui_ui::rgb(0xff02f0), kui_ui::rgb(0xffc800),
    );
    kui_ui::canvas_el(ui, side, side, dl.vertices)
}

fn provider_mark_el(ui: kui_ui::Ui&, provider: const u8[:], side: f32, fallback_color: kgpui::Hsla) -> kui_ui::El, bool {
    if provider.len == 0 {
        return kui_ui::div(ui), false;
    }
    let art = kui::pro_app_artwork(provider);
    if art.len > 0 {
        return kui_ui::svg_el(ui, art, side, 24.0, fallback_color), true;
    }
    let bm, ok = kui::infer_app_brand(provider);
    if ok {
        return kui::brand_mark_el(ui, bm, side, fallback_color), true;
    }
    return kui_ui::div(ui), false;
}

fn home_icon_btn(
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
        .cursor_pointer()
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui::pro_icon(ui, icon, max(11.0, size_px * 0.52), if active { p.ink } else { p.muted }))
}

// --- Popover Keyboard Helper ---

fn menu_item_count(s: const AssistantHomeScreen&, menu: OpenMenu) -> i64 {
    match menu {
        None => 0,
        Add => 6,
        Approval => 3,
        Model => s.models.len,
        Folder => s.folders.len,
        Apps => s.connected_apps.len + 1,
    }
}

fn menu_item_eid(s: const AssistantHomeScreen&, base: u64, menu: OpenMenu, idx: i64) -> u64 {
    match menu {
        None => 0,
        Add => {
            if idx == 0 { return key(base, "add-opt-file"); }
            if idx == 1 { return key(base, "add-opt-folder"); }
            if idx == 2 { return key(base, "add-opt-web"); }
            if idx == 3 { return key(base, "add-opt-think"); }
            if idx == 4 { return key(base, "add-plugin-0"); }
            key(base, "add-plugin-1")
        },
        Approval => kui_ui::eid_index(key(base, "appr-opt"), idx),
        Model => kui_ui::eid_index(key(base, "mdl-opt"), idx),
        Folder => kui_ui::eid_index(key(base, "fld-opt"), idx),
        Apps => {
            if idx < s.connected_apps.len {
                return kui_ui::eid_hash(str(s.id_str, "-app-sw-", idx));
            }
            key(base, "apps-manage")
        },
    }
}

// --- Interaction & Event Update ---

fn toggle_menu(s: AssistantHomeScreen&, target: OpenMenu) {
    if s.open_menu == target {
        s.open_menu = OpenMenu.None;
        s.menu_focus_idx = -1;
    } else {
        s.open_menu = target;
        s.last_menu = target;
        s.menu_focus_idx = -1;
    }
}

fn update(s: AssistantHomeScreen&, ui: kui_ui::Ui&, base: u64, shell_base: u64) {
    if s.boot_at < 0.0 {
        s.boot_at = kui_ui::now_secs();
    }
    let ed_id = key(base, "composer-editor");
    if s.composer_editor.id != ed_id {
        s.composer_editor.id = ed_id;
        s.composer_editor.mode = kui::InputMode.InlineMulti;
    }
    let reduced = kui::disabled_motion() || ui.reduced_motion;

    // 1. Track focus transitions on composer editor (gaining focus closes any open menu)
    let now_focused = ui.is_focused(s.composer_editor.id);
    if !s.editor_focused && now_focused {
        s.open_menu = OpenMenu.None;
        s.menu_focus_idx = -1;
    }
    s.editor_focused = now_focused;

    // 2. Process composer editor keyboard/text events when focused
    if !s.recording && now_focused {
        let ed_ev = kui::edit_input(s.composer_editor, ui);
        if ed_ev == kui::EditEvent.Submitted {
            let val = buf256(s.composer_editor.value);
            if s.submit_prompt(val, reduced) {
                s.composer_editor.set_text("");
            }
        } else if ed_ev == kui::EditEvent.Cancelled {
            if s.recording {
                s.recording = false;
                s.recording_started = -1.0;
            } else if s.open_menu != OpenMenu.None {
                s.open_menu = OpenMenu.None;
                s.menu_focus_idx = -1;
            } else if s.is_streaming() {
                s.stop_streaming();
            }
        }
    }

    // 3. Click-outside scrim for composer popovers (also supports seamless switching across triggers & editor focus)
    let scrim_id = key(base, "pop-scrim");
    if s.open_menu != OpenMenu.None && ui.was_clicked(scrim_id) {
        let mx = ui.mouse_pos.x;
        let my = ui.mouse_pos.y;
        if in_bounds(ui.bounds_of(key(base, "composer-add")), mx, my) {
            toggle_menu(s, OpenMenu.Add);
        } else if in_bounds(ui.bounds_of(key(base, "composer-approval")), mx, my) {
            toggle_menu(s, OpenMenu.Approval);
        } else if in_bounds(ui.bounds_of(key(base, "composer-model")), mx, my) {
            toggle_menu(s, OpenMenu.Model);
        } else if in_bounds(ui.bounds_of(key(base, "tray-folder")), mx, my) {
            toggle_menu(s, OpenMenu.Folder);
        } else if in_bounds(ui.bounds_of(key(base, "tray-apps")), mx, my) {
            toggle_menu(s, OpenMenu.Apps);
        } else if !s.recording && in_bounds(ui.bounds_of(s.composer_editor.id), mx, my) {
            s.open_menu = OpenMenu.None;
            s.menu_focus_idx = -1;
            ui.set_focus(s.composer_editor.id, false);
            s.editor_focused = true;
        } else {
            s.open_menu = OpenMenu.None;
            s.menu_focus_idx = -1;
        }
    }

    // 4. Composer trigger & action clicks
    if ui.was_clicked(key(base, "composer-add")) { toggle_menu(s, OpenMenu.Add); }
    if ui.was_clicked(key(base, "composer-approval")) { toggle_menu(s, OpenMenu.Approval); }
    if ui.was_clicked(key(base, "composer-model")) { toggle_menu(s, OpenMenu.Model); }
    if ui.was_clicked(key(base, "tray-folder")) { toggle_menu(s, OpenMenu.Folder); }
    if ui.was_clicked(key(base, "tray-apps")) { toggle_menu(s, OpenMenu.Apps); }

    if ui.was_clicked(key(base, "composer-mic")) {
        s.recording = true;
        s.recording_started = kui_ui::now_secs();
        s.open_menu = OpenMenu.None;
        s.menu_focus_idx = -1;
    }
    if ui.was_clicked(key(base, "rec-cancel")) {
        s.recording = false;
        s.recording_started = -1.0;
    }
    if ui.was_clicked(key(base, "rec-commit")) {
        s.recording = false;
        s.recording_started = -1.0;
        s.composer_editor.set_text("Draft a Q3 launch checklist with channel owners and dates");
    }
    if ui.was_clicked(key(base, "composer-stop")) {
        s.stop_streaming();
    }
    if ui.was_clicked(key(base, "composer-send")) {
        let val = buf256(s.composer_editor.value);
        if s.submit_prompt(val, reduced) {
            s.composer_editor.set_text("");
        }
    }

    // Remove staged attachments
    for ai in 0..s.attachments.len {
        if ui.was_clicked(kui_ui::eid_index(key(base, "rm-att"), ai)) {
            var next: AssistantAttachment[..6] = [];
            for j in 0..s.attachments.len {
                if j != ai { next.push(s.attachments[j]); }
            }
            s.attachments = next;
            break;
        }
    }

    // 5. Popover item clicks
    if ui.was_clicked(key(base, "add-opt-file")) {
        if s.attachments.len < 6 {
            s.attachments.push(attachment_new("q3-campaign-brief.pdf", "412 KB"));
        }
        s.open_menu = OpenMenu.None;
        s.menu_focus_idx = -1;
    }
    if ui.was_clicked(key(base, "add-opt-folder")) {
        s.has_active_folder = true;
        s.active_folder = buf32("Q3 Campaign");
        s.open_menu = OpenMenu.None;
        s.menu_focus_idx = -1;
        s.emit(AssistantHomeEvent.SelectFolder { has_folder: true, folder: buf32("Q3 Campaign") });
    }
    if ui.was_clicked(key(base, "add-opt-web")) {
        s.web_search_enabled = !s.web_search_enabled;
    }
    if ui.was_clicked(key(base, "add-opt-think")) {
        s.extended_thinking = !s.extended_thinking;
    }
    if ui.was_clicked(key(base, "add-plugin-0")) {
        if s.attachments.len < 6 {
            s.attachments.push(attachment_new("Artifacts canvas", "Plugin"));
        }
        s.open_menu = OpenMenu.None;
        s.menu_focus_idx = -1;
    }
    if ui.was_clicked(key(base, "add-plugin-1")) {
        if s.attachments.len < 6 {
            s.attachments.push(attachment_new("Workspace pages", "Plugin"));
        }
        s.open_menu = OpenMenu.None;
        s.menu_focus_idx = -1;
    }

    for ai in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(key(base, "appr-opt"), ai)) {
            s.approval_mode = approval_mode_from_index(ai);
            s.open_menu = OpenMenu.None;
            s.menu_focus_idx = -1;
        }
    }

    for mi in 0..s.models.len {
        if ui.was_clicked(kui_ui::eid_index(key(base, "mdl-opt"), mi)) {
            s.selected_model = mi;
            s.open_menu = OpenMenu.None;
            s.menu_focus_idx = -1;
            s.emit(AssistantHomeEvent.SelectModel { id: buf48(s.models[mi].id) });
        }
    }

    for fi in 0..s.folders.len {
        if ui.was_clicked(kui_ui::eid_index(key(base, "fld-opt"), fi)) {
            let fname = s.folders[fi];
            if s.has_active_folder && s.active_folder == fname {
                s.has_active_folder = false;
                s.active_folder.clear();
                s.emit(AssistantHomeEvent.SelectFolder { has_folder: false, folder: [] });
            } else {
                s.has_active_folder = true;
                s.active_folder = fname;
                s.emit(AssistantHomeEvent.SelectFolder { has_folder: true, folder: fname });
            }
            s.open_menu = OpenMenu.None;
            s.menu_focus_idx = -1;
        }
    }

    if ui.was_clicked(key(base, "apps-manage")) {
        s.open_menu = OpenMenu.None;
        s.menu_focus_idx = -1;
        kui::app_shell_set_active(s.shell, 2);
        s.emit(AssistantHomeEvent.Navigate { label: buf48("Integrations") });
    }

    // 6. Empty state restore CTA & starter chip clicks
    if ui.was_clicked(key(base, "empty-restore-chips")) {
        s.empty = false;
        if s.chips.len == 0 {
            s.chips = default_starter_chips();
        }
    }

    if s.turns.len == 0 && !s.loading && !s.empty {
        for ci in 0..s.chips.len {
            let chip = s.chips[ci];
            if ui.was_clicked(chip_eid(base, chip.id)) {
                s.emit(AssistantHomeEvent.SelectStarter { id: buf32(chip.id) });
                let _ = s.submit_prompt(chip.prompt, reduced);
                break;
            }
        }
    }

    // 7. Chat mode actions: back to start, sidebar "New chat", trace toggle, artifact open, copy reply
    if ui.was_clicked(key(base, "back-to-start")) {
        s.reset_conversation();
    }
    if !s.standalone && ui.was_clicked(kui_ui::eid_index(shell_base, 100 + 0)) {
        s.reset_conversation();
    }

    for ti in 0..s.turns.len {
        let turn = s.turns[ti];
        match turn {
            Assistant a => {
                if ui.was_clicked(turn_eid(base, "trace", a.id)) {
                    s.toggle_trace(a.id);
                }
                if a.has_artifact && ui.was_clicked(turn_eid(base, "art", a.id)) {
                    kui::app_shell_set_panel_open(s.shell, true);
                    s.emit(AssistantHomeEvent.OpenArtifact { name: a.artifact.name });
                }
                if ui.was_clicked(turn_eid(base, "copy", a.id)) {
                    let _ = kui::clipboard_write(ui, a.text);
                    s.copied_turn_id = a.id;
                    s.copied_at = kui_ui::now_secs();
                }
            },
            _ => {},
        }
    }

    // 8. Global keyboard shortcuts & popover Up/Down navigation when composer editor & command palette are not focused
    if !s.editor_focused && !s.shell.cmd_open {
        for ev in ui.events {
            if ev.kind == kui_ui::UiEventKind.KeyDown && !ev.ctrl && !ev.meta {
                let k = ui.event_key_name(ev);
                if k == "/" {
                    s.open_menu = OpenMenu.None;
                    s.menu_focus_idx = -1;
                    if !s.recording {
                        ui.set_focus(s.composer_editor.id, false);
                        s.editor_focused = true;
                    }
                    break;
                } else if k == "Escape" {
                    if s.open_menu != OpenMenu.None {
                        s.open_menu = OpenMenu.None;
                        s.menu_focus_idx = -1;
                    } else if s.recording {
                        s.recording = false;
                        s.recording_started = -1.0;
                    } else if s.is_streaming() {
                        s.stop_streaming();
                    }
                    break;
                } else if s.open_menu != OpenMenu.None && (k == "Down" || k == "Up") {
                    let n = menu_item_count(s, s.open_menu);
                    if n > 0 {
                        if k == "Down" {
                            s.menu_focus_idx = if s.menu_focus_idx < 0 { 0 } else { (s.menu_focus_idx + 1) % n };
                        } else {
                            s.menu_focus_idx = if s.menu_focus_idx <= 0 { n - 1 } else { s.menu_focus_idx - 1 };
                        }
                        let target_eid = menu_item_eid(s, base, s.open_menu, s.menu_focus_idx);
                        if target_eid != 0 {
                            ui.set_focus(target_eid, true);
                        }
                    }
                    break;
                } else if s.turns.len == 0 && !s.loading && !s.empty && s.open_menu == OpenMenu.None && k.len == 1 && k[0] >= '1' && k[0] <= '9' {
                    let idx = (k[0] - '1') as i64;
                    if idx >= 0 && idx < s.chips.len {
                        let chip = s.chips[idx];
                        s.emit(AssistantHomeEvent.SelectStarter { id: buf32(chip.id) });
                        let _ = s.submit_prompt(chip.prompt, reduced);
                        break;
                    }
                }
            } else if ev.kind == kui_ui::UiEventKind.TextInput && ev.codepoint == '/' {
                s.open_menu = OpenMenu.None;
                s.menu_focus_idx = -1;
                if !s.recording {
                    ui.set_focus(s.composer_editor.id, false);
                    s.editor_focused = true;
                }
                break;
            }
        }
    }

    // 9. Advance active assistant text streaming
    s.advance_stream(ui, reduced);
}

// --- Popover Menus (Zero shadow, exact Rust roles, sliding pro_pill_indicator, pro_switch_aria) ---

fn render_popover_menu(
    s: AssistantHomeScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    menu: OpenMenu,
    interactive: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let card_surface = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };

    match menu {
        Add => {
            var web_row = kui_ui::div(ui)
                .when(interactive) { it.id_u64(key(base, "add-opt-web")) }
                .role(kgpui::Role.CheckBox)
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
                .child(kui_ui::text_el(ui, kui::tr(ui, "Web search", "联网搜索")).flex_1().min_w_0().text_size(13.0).text_color(p.ink));
            if s.web_search_enabled {
                web_row = web_row.child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.ink));
            }

            var think_row = kui_ui::div(ui)
                .when(interactive) { it.id_u64(key(base, "add-opt-think")) }
                .role(kgpui::Role.CheckBox)
                .checked(s.extended_thinking)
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
                .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 15.0, p.muted))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Extended thinking", "深度思考")).flex_1().min_w_0().text_size(13.0).text_color(p.ink));
            if s.extended_thinking {
                think_row = think_row.child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.ink));
            }

            var add_root = kui_ui::div(ui)
                .role(kgpui::Role.Menu)
                .w(256.0)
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
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Add", "添加")).text_size(12.0).text_color(p.muted)),
                )
                .child(
                    kui_ui::div(ui)
                        .when(interactive) { it.id_u64(key(base, "add-opt-file")) }
                        .role(kgpui::Role.MenuItem)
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
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Attach files or photos", "上传文件或图片")).text_size(13.0).text_color(p.ink)),
                )
                .child(
                    kui_ui::div(ui)
                        .when(interactive) { it.id_u64(key(base, "add-opt-folder")) }
                        .role(kgpui::Role.MenuItem)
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
                        .child(kui::pro_icon(ui, kui::ProIcon.Folder, 15.0, p.muted))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Add project folder", "关联项目文件夹")).text_size(13.0).text_color(p.ink)),
                )
                .child(web_row)
                .child(think_row)
                .child(kui_ui::div(ui).mt(3.0).mb(3.0).ml(6.0).mr(6.0).h(1.0).bg(p.line))
                .child(
                    kui_ui::div(ui)
                        .px_pad(8.0)
                        .pt(3.0)
                        .pb(2.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Plugins", "插件")).text_size(12.0).text_color(p.muted)),
                )
                .child(
                    kui_ui::div(ui)
                        .when(interactive) { it.id_u64(key(base, "add-plugin-0")) }
                        .role(kgpui::Role.MenuItem)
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
                        .child(kui_ui::text_el(ui, "Artifacts canvas").text_size(13.0).text_color(p.ink)),
                )
                .child(
                    kui_ui::div(ui)
                        .when(interactive) { it.id_u64(key(base, "add-plugin-1")) }
                        .role(kgpui::Role.MenuItem)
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
                        .child(kui_ui::text_el(ui, "Workspace pages").text_size(13.0).text_color(p.ink)),
                );
            if interactive { add_root = add_root.id_u64(key(base, "menu-add")); }
            add_root
        },
        Approval => {
            let surf_id = key(base, "appr-pill-surf");
            let sel_idx = approval_mode_index(s.approval_mode);
            let sel_eid = kui_ui::eid_index(key(base, "appr-opt"), sel_idx);
            let pill_ready = ui.bounds_of(surf_id).size.width >= 1.0 && ui.bounds_of(sel_eid).size.height >= 1.0;

            var list = kui_ui::div(ui)
                .id_u64(surf_id)
                .relative()
                .w_full()
                .flex_col()
                .gap(1.0)
                .child(kui::pro_pill_indicator(ui, surf_id, sel_eid, 6.0, p.chip, kgpui::transparent_black(), false));

            for ai in 0..3 {
                let mode = approval_mode_from_index(ai);
                let sel = s.approval_mode == mode;
                let is_alert = mode == AssistantApprovalMode.FullAccess;
                let item_fg = if is_alert { p.red_ink } else { p.ink };
                let ic = if is_alert {
                    kui_ui::svg_el(ui, SHIELD_ALERT_SVG, 15.0, 66.543, p.red_ink)
                } else if mode == AssistantApprovalMode.RequestApproval {
                    kui_ui::svg_el(ui, HAND_APPROVAL_SVG, 15.0, 68.155, p.muted)
                } else {
                    kui::pro_icon(ui, kui::ProIcon.Check, 15.0, p.muted)
                };
                var row = kui_ui::div(ui)
                    .when(interactive) { it.id_u64(kui_ui::eid_index(key(base, "appr-opt"), ai)) }
                    .role(kgpui::Role.ListBoxOption)
                    .selected(sel)
                    .tab_index(0)
                    .relative()
                    .px_pad(8.0)
                    .py_pad(6.0)
                    .rounded(6.0)
                    .bg(if sel && !pill_ready { p.chip } else { kgpui::transparent_black() })
                    .when(!sel) { it.hover_bg(p.hover) }
                    .focus_ring(p.focus)
                    .cursor_pointer()
                    .flex_row()
                    .items_start()
                    .gap(10.0)
                    .child(kui_ui::div(ui).mt(2.0).flex_none().child(ic))
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w_0()
                            .flex_col()
                            .child(
                                kui_ui::text_el(ui, approval_mode_label(ui, mode))
                                    .text_size(13.0)
                                    .font_weight(if sel { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                                    .text_color(item_fg),
                            )
                            .child(
                                kui_ui::text_el(ui, approval_mode_desc(ui, mode))
                                    .text_size(12.0)
                                    .text_color(p.muted),
                            ),
                    );
                if sel {
                    row = row.child(
                        kui_ui::div(ui)
                            .mt(2.0)
                            .flex_none()
                            .child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.ink)),
                    );
                }
                list = list.child(row);
            }

            var appr_root = kui_ui::div(ui)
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
                        .items_center()
                        .justify_between()
                        .gap(8.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "How should actions be approved?", "如何审批外部操作？")).text_size(12.0).text_color(p.faint))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Learn more", "了解更多")).text_size(12.0).text_color(p.muted).whitespace_nowrap()),
                )
                .child(list);
            if interactive { appr_root = appr_root.id_u64(key(base, "menu-approval")); }
            appr_root
        },
        Model => {
            let surf_id = key(base, "mdl-pill-surf");
            let sel_eid = kui_ui::eid_index(key(base, "mdl-opt"), s.selected_model);
            let pill_ready = s.models.len > 0
                && ui.bounds_of(surf_id).size.width >= 1.0
                && ui.bounds_of(sel_eid).size.height >= 1.0;

            var list = kui_ui::div(ui)
                .id_u64(surf_id)
                .relative()
                .w_full()
                .flex_col()
                .gap(1.0);
            if s.models.len > 0 {
                list = list.child(kui::pro_pill_indicator(ui, surf_id, sel_eid, 6.0, p.chip, kgpui::transparent_black(), false));
            }
            for mi in 0..s.models.len {
                let mdl = s.models[mi];
                let sel = mi == s.selected_model;
                let pm_el, has_pm = provider_mark_el(ui, mdl.provider, 15.0, p.ink);
                let lead = if has_pm { pm_el } else { kui::pro_icon(ui, kui::ProIcon.Sparkles, 15.0, p.muted) };

                var row = kui_ui::div(ui)
                    .when(interactive) { it.id_u64(kui_ui::eid_index(key(base, "mdl-opt"), mi)) }
                    .role(kgpui::Role.ListBoxOption)
                    .selected(sel)
                    .tab_index(0)
                    .relative()
                    .px_pad(8.0)
                    .py_pad(6.0)
                    .rounded(6.0)
                    .bg(if sel && !pill_ready { p.chip } else { kgpui::transparent_black() })
                    .when(!sel) { it.hover_bg(p.hover) }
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
                            .child(
                                kui_ui::text_el(ui, mdl.name)
                                    .text_size(13.0)
                                    .font_weight(if sel { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                                    .text_color(if sel { p.strong } else { p.ink })
                                    .truncate(),
                            )
                            .child(
                                kui_ui::text_el(ui, mdl.summary)
                                    .text_size(12.0)
                                    .text_color(p.muted)
                                    .truncate(),
                            ),
                    );
                if sel {
                    row = row.child(
                        kui_ui::div(ui)
                            .mt(2.0)
                            .flex_none()
                            .child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.ink)),
                    );
                }
                list = list.child(row);
            }

            var mdl_root = kui_ui::div(ui)
                .role(kgpui::Role.ListBox)
                .w(260.0)
                .p(4.0)
                .rounded(10.0)
                .bg(card_surface)
                .border_1()
                .border_color(p.line_strong)
                .flex_col()
                .child(list);
            if interactive { mdl_root = mdl_root.id_u64(key(base, "menu-model")); }
            mdl_root
        },
        Folder => {
            let surf_id = key(base, "fld-pill-surf");
            var chosen_eid: u64 = 0;
            for fi in 0..s.folders.len {
                if s.has_active_folder && s.active_folder == s.folders[fi] {
                    chosen_eid = kui_ui::eid_index(key(base, "fld-opt"), fi);
                    break;
                }
            }
            let pill_ready = chosen_eid != 0
                && ui.bounds_of(surf_id).size.width >= 1.0
                && ui.bounds_of(chosen_eid).size.height >= 1.0;

            var rows = kui_ui::div(ui)
                .id_u64(surf_id)
                .relative()
                .w_full()
                .flex_col()
                .gap(1.0);
            if chosen_eid != 0 {
                rows = rows.child(kui::pro_pill_indicator(ui, surf_id, chosen_eid, 6.0, p.chip, kgpui::transparent_black(), false));
            }
            for fi in 0..s.folders.len {
                let fname = s.folders[fi];
                let chosen = s.has_active_folder && s.active_folder == fname;
                var row = kui_ui::div(ui)
                    .when(interactive) { it.id_u64(kui_ui::eid_index(key(base, "fld-opt"), fi)) }
                    .role(kgpui::Role.MenuItem)
                    .selected(chosen)
                    .tab_index(0)
                    .relative()
                    .h(32.0)
                    .px_pad(8.0)
                    .rounded(6.0)
                    .bg(if chosen && !pill_ready { p.chip } else { kgpui::transparent_black() })
                    .when(!chosen) { it.hover_bg(p.hover) }
                    .focus_ring(p.focus)
                    .cursor_pointer()
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .child(tray_folder_icon(ui, 15.0))
                    .child(kui_ui::text_el(ui, fname).flex_1().min_w_0().text_size(13.0).text_color(p.ink).truncate());
                if chosen {
                    row = row.child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.ink));
                }
                rows = rows.child(row);
            }

            var fld_root = kui_ui::div(ui)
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
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Project folders", "项目文件夹")).text_size(12.0).text_color(p.muted)),
                )
                .child(rows);
            if interactive { fld_root = fld_root.id_u64(key(base, "menu-folder")); }
            fld_root
        },
        Apps => {
            var panel = kui_ui::div(ui)
                .when(interactive) { it.id_u64(key(base, "menu-apps")) }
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
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Connected apps", "已连接应用")).text_size(12.0).text_color(p.muted)),
                );

            for ai in 0..s.connected_apps.len {
                let app_rec = s.connected_apps[ai];
                let lead = if app_rec.name == "ClickUp" {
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
                    kui::pro_app_tile(ui, app_rec.name, 18.0)
                };

                let sw_el = if interactive {
                    let sw_id = str(s.id_str, "-app-sw-", ai);
                    let el, next_on = kui::pro_switch_aria(ui, sw_id, app_rec.enabled, app_rec.name);
                    if next_on != app_rec.enabled {
                        s.connected_apps[ai].enabled = next_on;
                        s.emit(AssistantHomeEvent.ToggleIntegration { app: app_rec.name, enabled: next_on });
                    }
                    el
                } else {
                    // Non-interactive static mirror during close fade so closing popovers never intercept clicks
                    let on_bg = if app_rec.enabled { p.blue } else { p.line_strong };
                    let kx: f32 = if app_rec.enabled { 14.0 } else { 2.0 };
                    kui_ui::div(ui)
                        .relative()
                        .w(30.0)
                        .h(18.0)
                        .rounded_full()
                        .bg(on_bg)
                        .flex_none()
                        .child(
                            kui_ui::div(ui)
                                .absolute()
                                .top(2.0)
                                .left(kx)
                                .size(14.0)
                                .rounded_full()
                                .bg(kgpui::white()),
                        )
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
                                .child(kui_ui::text_el(ui, app_rec.name).text_size(13.0).text_color(p.ink)),
                        )
                        .child(sw_el),
                );
            }

            panel
                .child(kui_ui::div(ui).mt(3.0).mb(3.0).ml(6.0).mr(6.0).h(1.0).bg(p.line))
                .child(
                    kui_ui::div(ui)
                        .when(interactive) { it.id_u64(key(base, "apps-manage")) }
                        .role(kgpui::Role.MenuItem)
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
                        .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 13.0, p.faint)),
                )
        },
        None => kui_ui::div(ui),
    }
}

// --- Composer ---

fn render_composer(
    s: AssistantHomeScreen&,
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

    let draft = trim_ws(s.composer_editor.value);
    let can_send = !s.loading && (draft.len > 0 || s.attachments.len > 0);
    let streaming = s.is_streaming();
    let is_alert = s.approval_mode == AssistantApprovalMode.FullAccess;
    let appr_fg = if is_alert { p.red_ink } else { p.muted };

    let cur_model = if s.selected_model >= 0 && s.selected_model < s.models.len {
        s.models[s.selected_model]
    } else {
        model_option_new("auto", "Auto", "", "")
    };

    // Right toolbar controls (Voice dictation vs Model + Mic + Stop/Send)
    var right_bar = kui_ui::div(ui).flex_row().items_center().gap(4.0).flex_none();
    if s.recording {
        let rec_secs: i64 = if s.recording_started >= 0.0 {
            max(0, (kui_ui::now_secs() - s.recording_started) as i64)
        } else {
            0
        };
        let timer_txt: u8[>..] = if rec_secs < 10 {
            str("0:0", rec_secs)
        } else {
            str("0:", rec_secs)
        };
        var bars = kui_ui::div(ui).h(20.0).flex_row().items_center().gap(3.0);
        for bi in 0..9 {
            let bh: f32 = if reduced {
                8.0
            } else {
                4.0 + 12.0 * abs(sin(elapsed_ms / 170.0 + (bi as f32) * 0.65))
            };
            bars = bars.child(kui_ui::div(ui).w(2.0).h(bh).rounded(1.0).bg(p.blue));
        }
        right_bar = kui_ui::div(ui)
            .flex_row()
            .items_center()
            .gap(6.0)
            .flex_none()
            .child(bars)
            .child(
                kui_ui::text_el(ui, timer_txt)
                    .mr(2.0)
                    .text_size(12.0)
                    .text_color(p.muted)
                    .whitespace_nowrap(),
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "rec-cancel"))
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Cancel dictation", "取消语音输入"))
                    .tab_index(0)
                    .size(28.0)
                    .flex_none()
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
                    .child(kui::pro_icon(ui, kui::ProIcon.Close, 14.0, p.ink)),
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "rec-commit"))
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Use dictation", "使用语音文本"))
                    .tab_index(0)
                    .size(28.0)
                    .flex_none()
                    .rounded(8.0)
                    .bg(p.primary)
                    .focus_ring(p.focus)
                    .cursor_pointer()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 15.0, p.on_primary)),
            );
    } else {
        var mdl_btn = kui_ui::div(ui)
            .id_u64(key(base, "composer-model"))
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
        let pm_el, has_pm = provider_mark_el(ui, cur_model.provider, 14.0, p.ink);
        if has_pm {
            mdl_btn = mdl_btn.child(pm_el);
        }
        mdl_btn = mdl_btn
            .child(kui_ui::text_el(ui, cur_model.name).max_w(150.0).text_size(13.0).text_color(p.ink).truncate())
            .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 13.0, p.muted));

        let send_or_stop = if streaming {
            kui_ui::div(ui)
                .id_u64(key(base, "composer-stop"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Stop generation", "停止生成"))
                .tab_index(0)
                .size(28.0)
                .ml(2.0)
                .flex_none()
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
            var send_btn = kui_ui::div(ui)
                .id_u64(key(base, "composer-send"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Send message", "发送消息"))
                .tab_index(0)
                .size(28.0)
                .ml(2.0)
                .flex_none()
                .rounded(8.0)
                .bg(send_bg)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 15.0, if can_send { p.on_primary } else { p.faint }));
            if can_send { send_btn = send_btn.cursor_pointer(); }
            send_btn
        };

        right_bar = right_bar
            .child(mdl_btn)
            .child(home_icon_btn(
                ui,
                key(base, "composer-mic"),
                kui::ProIcon.Mic,
                kui::tr(ui, "Voice dictation", "语音输入"),
                28.0,
                false,
                p,
            ))
            .child(send_or_stop);
    }

    // Write card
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

    // Folded attachment strip (pro_phase + pro_fold)
    let att_amt = kui::pro_phase(ui, key(base, "composer-att-phase"), s.attachments.len > 0, 0.22, 0.18);
    if s.attachments.len > 0 || att_amt > 0.001 {
        var att_strip = kui_ui::div(ui).w_full().px_pad(4.0).pb(8.0).flex_row().flex_wrap().gap(6.0);
        for ai in 0..s.attachments.len {
            let att = s.attachments[ai];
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
                    .child(kui_ui::text_el(ui, att.name).text_size(12.5).text_color(p.ink).whitespace_nowrap())
                    .child(home_icon_btn(
                        ui,
                        kui_ui::eid_index(key(base, "rm-att"), ai),
                        kui::ProIcon.Close,
                        kui::tr(ui, "Remove attachment", "移除附件"),
                        20.0,
                        false,
                        p,
                    )),
            );
        }
        write_card = write_card.child(kui::pro_fold(ui, key(base, "composer-att-fold"), att_amt, 36.0, att_strip));
    }

    // InlineMulti editor vs Voice dictation listening view (pro_view_transition)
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
                        "Listening… Draft a Q3 launch checklist with channel owners…",
                        "正在聆听… 起草一份包含渠道负责人与时间节点的 Q3 发布清单…",
                    ),
                )
                .text_size(13.0)
                .line_height(20.0)
                .text_color(p.muted),
            )
    } else {
        kui_ui::div(ui)
            .w_full()
            .px_pad(4.0)
            .min_h(40.0)
            .child(kui::input_multi(
                ui,
                s.composer_editor,
                ph,
                13.0,
                20.0,
                40.0,
                120.0,
                p.ink,
                p.faint,
                p.accent_soft,
            ))
    };
    write_card = write_card.child(kui::pro_view_transition(
        ui,
        key(base, "composer-input-vtx"),
        if s.recording { 2 } else { 1 },
        input_content,
    ));

    // Toolbar row
    var appr_btn = kui_ui::div(ui)
        .id_u64(key(base, "composer-approval"))
        .role(kgpui::Role.Button)
        .aria_label(approval_mode_label(ui, s.approval_mode))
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
        appr_btn = appr_btn.child(
            kui_ui::text_el(ui, approval_mode_label(ui, s.approval_mode))
                .text_size(13.0)
                .text_color(appr_fg)
                .whitespace_nowrap(),
        );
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
                    .child(home_icon_btn(
                        ui,
                        key(base, "composer-add"),
                        kui::ProIcon.Plus,
                        kui::tr(ui, "Add", "添加"),
                        28.0,
                        s.open_menu == OpenMenu.Add,
                        p,
                    ))
                    .child(appr_btn),
            )
            .child(right_bar),
    );

    // Bottom tray row ("Work in a folder" + "Connect apps" / skeleton)
    let folder_lbl: const u8[:] = if s.has_active_folder && s.active_folder.len > 0 {
        s.active_folder
    } else {
        kui::tr(ui, "Work in a folder", "在文件夹中协作")
    };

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
                    .child(kui::pro_skeleton_bar_shimmer(ui, 13.0, 13.0, 4.0, skel_phase)),
            )
    } else {
        var logos = kui_ui::div(ui).flex_row().items_center().gap(6.0);
        let gm = kui::pro_app_artwork("gmail");
        if gm.len > 0 {
            logos = logos.child(kui_ui::svg_el(ui, gm, 13.0, 24.0, p.ink));
        }
        let sl = kui::pro_app_artwork("slack");
        if sl.len > 0 {
            logos = logos.child(kui_ui::svg_el(ui, sl, 13.0, 24.0, p.ink));
        }
        logos = logos.child(clickup_mark(ui, 13.0));

        kui_ui::div(ui)
            .id_u64(key(base, "tray-apps"))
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
                .id_u64(key(base, "tray-folder"))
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
                    kui_ui::text_el(ui, folder_lbl)
                        .max_w(160.0)
                        .text_size(12.0)
                        .text_color(if s.has_active_folder { p.ink } else { p.muted })
                        .truncate(),
                ),
        )
        .child(tray_apps);

    // Floating popover anchored cleanly above (chat) or below (start) composer without shifting layout flow
    let menu_open = s.open_menu != OpenMenu.None;
    let menu_kind = if menu_open { s.open_menu } else { s.last_menu };
    let align_end = menu_kind == OpenMenu.Model || menu_kind == OpenMenu.Apps;
    let in_chat = s.turns.len > 0;
    let pop_amt = kui::pro_phase(ui, key(base, if in_chat { "composer-pop-chat-pres" } else { "composer-pop-start-pres" }), menu_open, 0.18, 0.12);

    var wrap = kui_ui::div(ui).relative().w_full().flex_col();

    if in_chat && (menu_open || pop_amt > 0.001) {
        let pop_el = render_popover_menu(s, ui, base, menu_kind, menu_open, p);
        let animated = kui_ui::div(ui)
            .relative()
            .top(5.0 * (1.0 - pop_amt))
            .opacity(pop_amt)
            .child(kui::pro_view_transition(ui, key(base, "composer-pop-vtx"), open_menu_key(menu_kind), pop_el));
        var anchor = kui_ui::div(ui)
            .absolute()
            .overlay()
            .z_index(20)
            .bottom(6.0)
            .child(animated);
        if align_end { anchor = anchor.right(0.0); } else { anchor = anchor.left(0.0); }
        wrap = wrap.child(kui_ui::div(ui).relative().w_full().h(0.0).child(anchor));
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
            .child(tray_row),
    );

    if !in_chat && (menu_open || pop_amt > 0.001) {
        let pop_el = render_popover_menu(s, ui, base, menu_kind, menu_open, p);
        let animated = kui_ui::div(ui)
            .relative()
            .top(-5.0 * (1.0 - pop_amt))
            .opacity(pop_amt)
            .child(kui::pro_view_transition(ui, key(base, "composer-pop-start-vtx"), open_menu_key(menu_kind), pop_el));
        var anchor = kui_ui::div(ui)
            .absolute()
            .overlay()
            .z_index(20)
            .top(6.0)
            .child(animated);
        if align_end { anchor = anchor.right(0.0); } else { anchor = anchor.left(0.0); }
        wrap = wrap.child(kui_ui::div(ui).relative().w_full().h(0.0).child(anchor));
    }

    wrap
}

// --- Starter Prompt Chips (Borderless, 4+3 desktop / 6 medium / 4 mobile, sliding hover pill) ---

fn render_one_chip(
    ui: kui_ui::Ui&,
    base: u64,
    chip: StarterPromptChip,
    is_hovered: bool,
    pill_ready: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let fg = if is_hovered { p.ink } else { p.text };
    kui_ui::div(ui)
        .id_u64(chip_eid(base, chip.id))
        .role(kgpui::Role.Button)
        .aria_label(chip.label)
        .tab_index(0)
        .relative()
        .h(32.0)
        .pl(11.0)
        .pr(12.0)
        .rounded(16.0)
        .bg(if is_hovered && !pill_ready { p.hover } else { kgpui::transparent_black() })
        .focus_ring(p.focus)
        .cursor_pointer()
        .flex_row()
        .items_center()
        .gap(7.0)
        .child(kui_ui::svg_el(ui, chip_svg(chip.kind), 15.0, 24.0, fg))
        .child(kui_ui::text_el(ui, chip.label).text_size(12.0).text_color(fg).truncate())
}

fn render_starter_chips(
    s: AssistantHomeScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    start_w: f32,
    skel_phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let state_key: i64 = if s.loading { 2 } else if s.empty || s.chips.len == 0 { 3 } else { 1 };

    let inner = if s.loading {
        kui_ui::div(ui)
            .mt(18.0)
            .w_full()
            .flex_col()
            .items_center()
            .gap(7.0)
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .flex_wrap()
                    .justify_center()
                    .gap(8.0)
                    .child(kui::pro_skeleton_bar_shimmer(ui, 134.0, 28.0, 14.0, skel_phase))
                    .child(kui::pro_skeleton_bar_shimmer(ui, 118.0, 28.0, 14.0, skel_phase))
                    .child(kui::pro_skeleton_bar_shimmer(ui, 130.0, 28.0, 14.0, skel_phase))
                    .child(kui::pro_skeleton_bar_shimmer(ui, 96.0, 28.0, 14.0, skel_phase)),
            )
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .flex_wrap()
                    .justify_center()
                    .gap(8.0)
                    .child(kui::pro_skeleton_bar_shimmer(ui, 112.0, 28.0, 14.0, skel_phase))
                    .child(kui::pro_skeleton_bar_shimmer(ui, 106.0, 28.0, 14.0, skel_phase))
                    .child(kui::pro_skeleton_bar_shimmer(ui, 102.0, 28.0, 14.0, skel_phase)),
            )
    } else if s.empty || s.chips.len == 0 {
        let cta_lbl = kui::tr(ui, "Show suggestions", "显示推荐提示");
        kui_ui::div(ui)
            .mt(12.0)
            .w_full()
            .flex_col()
            .items_center()
            .gap(12.0)
            .child(kui::pro_empty_state(
                ui,
                kui::ProIcon.Sparkles,
                kui::tr(ui, "No quick prompts yet", "暂无快捷提示"),
                kui::tr(
                    ui,
                    "Type any request above or restore the starter suggestions for documents, research, and charts.",
                    "在上方直接输入问题，或恢复文档、深度研究与图表快捷提示。",
                ),
            ))
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "empty-restore-chips"))
                    .role(kgpui::Role.Button)
                    .aria_label(cta_lbl)
                    .tab_index(0)
                    .h(30.0)
                    .px_pad(12.0)
                    .rounded(7.0)
                    .bg(p.primary)
                    .focus_ring(p.focus)
                    .cursor_pointer()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui_ui::text_el(ui, cta_lbl).text_size(12.5).font_medium().text_color(p.on_primary).whitespace_nowrap()),
            )
    } else {
        let visible_limit: i64 = if start_w <= 460.0 {
            4
        } else if start_w <= 650.0 {
            6
        } else {
            s.chips.len
        };
        let visible_n = min(s.chips.len, visible_limit);

        // Live chip hover tracking for sliding pro_pill_indicator
        var hovered_eid: u64 = 0;
        s.hovered_chip.clear();
        for ci in 0..visible_n {
            let ceid = chip_eid(base, s.chips[ci].id);
            if ui.is_hovered(ceid) {
                hovered_eid = ceid;
                s.hovered_chip = buf32(s.chips[ci].id);
                break;
            }
        }

        let surf_id = key(base, "starter-chip-surf");
        let pill_ready = hovered_eid != 0
            && ui.bounds_of(surf_id).size.width >= 1.0
            && ui.bounds_of(hovered_eid).size.height >= 1.0;

        if start_w > 650.0 && visible_n > 4 {
            var row1 = kui_ui::div(ui).flex_row().flex_wrap().justify_center().gap(8.0);
            for ci in 0..4 {
                let ceid = chip_eid(base, s.chips[ci].id);
                row1 = row1.child(render_one_chip(ui, base, s.chips[ci], ceid == hovered_eid, pill_ready, p));
            }
            var row2 = kui_ui::div(ui).flex_row().flex_wrap().justify_center().gap(8.0);
            for ci in 4..visible_n {
                let ceid = chip_eid(base, s.chips[ci].id);
                row2 = row2.child(render_one_chip(ui, base, s.chips[ci], ceid == hovered_eid, pill_ready, p));
            }
            var wrap = kui_ui::div(ui)
                .id_u64(surf_id)
                .relative()
                .mt(18.0)
                .w_full()
                .flex_col()
                .items_center()
                .gap(7.0);
            if hovered_eid != 0 {
                wrap = wrap.child(kui::pro_pill_indicator(ui, surf_id, hovered_eid, 16.0, p.hover, kgpui::transparent_black(), false));
            }
            wrap.child(row1).child(row2)
        } else {
            var wrap = kui_ui::div(ui)
                .id_u64(surf_id)
                .relative()
                .mt(14.0)
                .w_full()
                .flex_row()
                .flex_wrap()
                .justify_center()
                .gap(6.0);
            if hovered_eid != 0 {
                wrap = wrap.child(kui::pro_pill_indicator(ui, surf_id, hovered_eid, 16.0, p.hover, kgpui::transparent_black(), false));
            }
            for ci in 0..visible_n {
                let ceid = chip_eid(base, s.chips[ci].id);
                wrap = wrap.child(render_one_chip(ui, base, s.chips[ci], ceid == hovered_eid, pill_ready, p));
            }
            wrap
        }
    };

    kui_ui::div(ui)
        .w_full()
        .child(kui::pro_view_transition(ui, key(base, "starter-chips-vtx"), state_key, inner))
}

// --- Conversation Turns ---

fn render_turn(
    s: const AssistantHomeScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    turn: AssistantTurn,
    chat_col_w: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    match turn {
        User u => {
            var col = kui_ui::div(ui).w_full().flex_col().items_end().gap(6.0);
            if u.has_folder && u.folder.len > 0 {
                col = col.child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .child(tray_folder_icon(ui, 13.0))
                        .child(kui_ui::text_el(ui, u.folder).text_size(11.5).text_color(p.muted)),
                );
            }
            if u.attachments.len > 0 {
                var att_row = kui_ui::div(ui).flex_row().flex_wrap().justify_end().gap(6.0);
                for ai in 0..u.attachments.len {
                    att_row = att_row.child(
                        kui_ui::div(ui)
                            .h(26.0)
                            .px_pad(8.0)
                            .rounded(7.0)
                            .bg(p.chip)
                            .flex_row()
                            .items_center()
                            .gap(5.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Paperclip, 12.0, p.muted))
                            .child(kui_ui::text_el(ui, u.attachments[ai].name).text_size(12.0).text_color(p.ink).whitespace_nowrap()),
                    );
                }
                col = col.child(att_row);
            }
            let max_bubble = max(160.0, chat_col_w * 0.84);
            col.child(
                kui_ui::div(ui)
                    .max_w(max_bubble)
                    .px_pad(14.0)
                    .py_pad(9.0)
                    .rounded(16.0)
                    .bg(p.chip)
                    .child(kui_ui::text_el(ui, u.text).text_size(13.5).line_height(21.0).text_color(p.ink)),
            )
        },
        Assistant a => {
            let expanded = s.is_trace_expanded(a.id);
            let tr_amt = kui::pro_phase(ui, turn_eid(base, "trace-phase", a.id), expanded, 0.22, 0.18);

            var content_col = kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(turn_eid(base, "trace", a.id))
                        .role(kgpui::Role.Button)
                        .aria_label(a.trace_summary)
                        .expanded(expanded)
                        .tab_index(0)
                        .h(24.0)
                        .px_pad(6.0)
                        .ml(-6.0)
                        .rounded(6.0)
                        .hover_bg(p.hover)
                        .focus_ring(p.focus)
                        .cursor_pointer()
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .child(kui::pro_icon(
                            ui,
                            if expanded { kui::ProIcon.ChevronDown } else { kui::ProIcon.ChevronRight },
                            12.0,
                            p.faint,
                        ))
                        .child(kui_ui::text_el(ui, a.trace_summary).text_size(12.0).text_color(p.muted)),
                );

            if expanded || tr_amt > 0.001 {
                var steps_el = kui_ui::div(ui)
                    .w_full()
                    .pl(10.0)
                    .border_l_1()
                    .border_color(p.line)
                    .flex_col()
                    .gap(4.0);
                for si in 0..a.trace_steps.len {
                    steps_el = steps_el.child(kui_ui::text_el(ui, a.trace_steps[si]).text_size(12.0).text_color(p.muted));
                }
                let est_h = (a.trace_steps.len as f32) * 20.0 + 4.0;
                content_col = content_col.child(kui::pro_fold(ui, turn_eid(base, "trace-fold", a.id), tr_amt, est_h, steps_el));
            }

            content_col = content_col.child(
                kui_ui::text_el(ui, a.text)
                    .text_size(13.5)
                    .line_height(21.0)
                    .text_color(p.ink),
            );

            let copied_recent = s.copied_turn_id.len > 0
                && s.copied_turn_id == a.id
                && (kui_ui::now_secs() - s.copied_at) < 1.6;
            if copied_recent {
                ui.request_animation_frame();
            }

            var actions_row = kui_ui::div(ui).pt(2.0).flex_row().items_center().gap(6.0);
            if a.has_artifact {
                let glyph_c = if a.artifact.is_sheet { p.green } else { p.blue };
                let glyph_svg = if a.artifact.is_sheet { ART_SHEET_SVG } else { ART_DOC_SVG };
                actions_row = actions_row.child(
                    kui_ui::div(ui)
                        .id_u64(turn_eid(base, "art", a.id))
                        .role(kgpui::Role.Button)
                        .aria_label(a.artifact.name)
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
                        .child(kui_ui::text_el(ui, a.artifact.name).text_size(12.0).text_color(p.ink).whitespace_nowrap()),
                );
            }
            if !a.streaming {
                actions_row = actions_row.child(
                    kui_ui::div(ui)
                        .id_u64(turn_eid(base, "copy", a.id))
                        .role(kgpui::Role.Button)
                        .aria_label(if copied_recent { kui::tr(ui, "Copied", "已复制") } else { kui::tr(ui, "Copy reply", "复制回复") })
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
                        .child(kui::pro_icon(
                            ui,
                            if copied_recent { kui::ProIcon.Check } else { kui::ProIcon.Copy },
                            13.5,
                            if copied_recent { p.green_ink } else { p.muted },
                        )),
                );
            }
            content_col = content_col.child(actions_row);

            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_start()
                .gap(12.0)
                .child(kui::agent_avatar(ui, "kui-assistant", 24.0, p.blue, a.streaming))
                .child(content_col)
        },
    }
}

// --- Page Renderer ---

fn render_page(s: AssistantHomeScreen&, ui: kui_ui::Ui&, base: u64, page_w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let reduced = kui::disabled_motion() || ui.reduced_motion;

    let elapsed_ms = max(0.0, ((kui_ui::now_secs() - s.boot_at) * 1000.0) as f32);
    let skel_phase: f32 = if reduced { 0.0 } else { (elapsed_ms / 1000.0) * 0.75 };
    if (s.loading || s.recording || s.is_streaming()) && !reduced {
        ui.request_animation_frame();
    }

    let narrow = page_w < 600.0;
    let compact_composer = page_w < 430.0;

    let body = if s.turns.len == 0 {
        let h_pad: f32 = if narrow { 12.0 } else { 24.0 };
        let start_w = kui_ui::clampf(page_w - h_pad * 2.0, 260.0, 672.0);
        let greeting_text: const u8[:] = if s.has_greeting && s.greeting.len > 0 {
            s.greeting
        } else {
            kui::tr(ui, "Good morning! What's next on your list?", "早上好！今天想先推进哪件事？")
        };

        let center_col = kui_ui::div(ui)
            .flex_none()
            .w_full()
            .max_w(672.0 + h_pad * 2.0)
            .px_pad(h_pad)
            .py_pad(if narrow { 44.0 } else { 64.0 })
            .flex_col()
            .items_center()
            .child(
                kui_ui::text_el(ui, greeting_text)
                    .w_full()
                    .text_size(if narrow { 23.0 } else { 28.0 })
                    .line_height(if narrow { 29.0 } else { 34.0 })
                    .font_medium()
                    .text_color(p.ink)
                    .text_center(),
            )
            .child(
                kui_ui::div(ui)
                    .mt(if narrow { 22.0 } else { 30.0 })
                    .w_full()
                    .child(render_composer(s, ui, base, compact_composer, elapsed_ms, skel_phase, reduced, p)),
            )
            .child(render_starter_chips(s, ui, base, start_w, skel_phase, p));

        kui_ui::div(ui)
            .id_u64(key(base, "start-scroll"))
            .flex_1()
            .min_h_0()
            .w_full()
            .overflow_y_scroll()
            .flex_col()
            .items_center()
            .child(kui_ui::div(ui).flex_1().min_h_0())
            .child(center_col)
            .child(kui_ui::div(ui).flex_1().min_h_0())
    } else {
        let chat_pad: f32 = if narrow { 16.0 } else { 32.0 };
        let chat_col_w = kui_ui::clampf(page_w - chat_pad * 2.0, 220.0, 672.0);
        let new_lbl = kui::tr(ui, "New chat", "新建对话");

        var turns_col = kui_ui::div(ui)
            .flex_none()
            .w_full()
            .max_w(672.0)
            .flex_col()
            .gap(22.0);
        for ti in 0..s.turns.len {
            turns_col = turns_col.child(render_turn(s, ui, base, s.turns[ti], chat_col_w, p));
        }

        kui_ui::div(ui)
            .id_u64(key(base, "turns-body"))
            .size_full()
            .min_h_0()
            .flex_col()
            .overflow_hidden()
            .child(
                kui_ui::div(ui)
                    .h(44.0)
                    .px_pad(16.0)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .child(
                        kui_ui::div(ui)
                            .id_u64(key(base, "back-to-start"))
                            .role(kgpui::Role.Button)
                            .aria_label(new_lbl)
                            .tab_index(0)
                            .h(28.0)
                            .px_pad(9.0)
                            .rounded(7.0)
                            .hover_bg(p.hover)
                            .focus_ring(p.focus)
                            .cursor_pointer()
                            .flex_row()
                            .items_center()
                            .gap(5.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.NewChat, 13.0, p.text))
                            .child(kui_ui::text_el(ui, new_lbl).text_size(12.5).font_medium().text_color(p.text).whitespace_nowrap()),
                    ),
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "chat-scroll"))
                    .flex_1()
                    .min_h_0()
                    .w_full()
                    .overflow_y_scroll()
                    .px_pad(chat_pad)
                    .pt(16.0)
                    .pb(24.0)
                    .flex_col()
                    .items_center()
                    .child(turns_col),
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
                            .child(render_composer(s, ui, base, compact_composer, elapsed_ms, skel_phase, reduced, p)),
                    ),
            )
    };

    var root = kui_ui::div(ui)
        .id_u64(base)
        .relative()
        .size_full()
        .min_h_0()
        .bg(p.panel)
        .flex_col()
        .overflow_hidden();

    // Click-outside overlay scrim emitted BEFORE `body` so floating popovers inside `body` sit above it in tree order!
    if s.open_menu != OpenMenu.None {
        root = root.child(
            kui_ui::div(ui)
                .id_u64(key(base, "pop-scrim"))
                .absolute()
                .overlay()
                .z_index(19)
                .inset_0(),
        );
    }

    let mode_key: i64 = if s.turns.len == 0 { 1 } else { 2 };
    root.child(
        kui::pro_view_transition(ui, key(base, "home-mode-vtx"), mode_key, body)
            .flex_1()
            .min_h_0()
            .size_full(),
    )
}

// --- Top-Level Screen Render (Full AppShell Chat Preset with 12 Items, 4 Groups & Unread Dot) ---

fn render(s: AssistantHomeScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let base = kui_ui::eid_hash(s.id_str);
    let shell_base = key(base, "shell");

    s.update(ui, base, shell_base);

    if s.standalone {
        return s.render_page(ui, base, ui.viewport_w);
    }

    let side_w = s.shell.page_sidebar_width(ui, shell_base);
    let work_w = s.shell.page_panel_width(ui, shell_base);
    let inset: f32 = if side_w == 0.0 {
        16.0
    } else if work_w > 1.0 && ui.viewport_w >= 860.0 {
        12.0
    } else {
        8.0
    };
    let page_w = max(1.0, ui.viewport_w - side_w - work_w - inset);
    let page = s.render_page(ui, base, page_w);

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

    let ws_str: const u8[:] = if s.workspace.len > 0 { s.workspace } else { "Acme" };
    let uname_str: const u8[:] = if s.user_name.len > 0 { s.user_name } else { "Alex Morgan" };
    let uemail_str: const u8[:] = if s.user_email.len > 0 { s.user_email } else { "alex@acme.ai" };

    let root = s.shell.app_shell_page(
        ui,
        page,
        true,
        shell_base,
        ws_str,
        uname_str,
        uemail_str,
        items,
        groups,
    );

    if s.shell.last_event == kui::AppShellEvent.Navigate {
        let lbl = s.shell.last_event_arg;
        if lbl == "New chat" || lbl == "new chat" || lbl == "新建对话" {
            if s.turns.len > 0 {
                s.reset_conversation();
                ui.request_animation_frame();
            }
        }
        s.emit(AssistantHomeEvent.Navigate { label: buf48(lbl) });
    }
    root
}

// --- Session-Isolated Preview Demo ---

var previews: AssistantHomeScreen[24] = [AssistantHomeScreen {}; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 24 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if ui.begin_demo("assistant-home:preview") {
        s = new("assistant-home");
    }
    s.render(ui)
}
