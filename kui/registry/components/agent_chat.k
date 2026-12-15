// AgentChat — Orchestrating AI agent chat screen with sub-agent status pills,
// collapsible reasoning steps, artifact chips, live multi-line composer with streaming & menus,
// and a tabbed Summer launch campaign brief inspector panel.
// Direct 1:1 pure-K source-to-source port of upstream KUI `registry/src/components/agent_chat.rs`.

namespace kui_agent_chat;

import std;
import math;
import kgpui;
import engine.color;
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
import components.pro_chrome;
import components.app_shell;

// --- Exact SVG Geometry (byte-for-byte from agent_chat.rs) ---

const SVG_BRAIN_ORCH: const u8[:] = "<path d=\"M7 4.5C5.34315 4.5 4 5.84315 4 7.5C4 8.06866 4.15822 8.60037 4.43304 9.0535C3.04727 9.31855 2 10.537 2 12C2 13.463 3.04727 14.6814 4.43304 14.9465M7 4.5C7 3.11929 8.11929 2 9.5 2C10.8807 2 12 3.11929 12 4.5V19.5C12 20.8807 10.8807 22 9.5 22C8.11929 22 7 20.8807 7 19.5C5.34315 19.5 4 18.1569 4 16.5C4 15.9313 4.15822 15.3996 4.43304 14.9465M7 4.5C7 5.31791 7.39278 6.04408 8 6.50018M4.43304 14.9465C4.78948 14.3588 5.34207 13.9032 6 13.6707\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M17 19.4999C18.6569 19.4999 20 18.1567 20 16.4999C20 15.9312 19.8418 15.3995 19.567 14.9464C20.9527 14.6813 22 13.4629 22 11.9999C22 10.5369 20.9527 9.31843 19.567 9.05338M17 19.4999C17 20.8806 15.8807 21.9999 14.5 21.9999C13.1193 21.9999 12 20.8806 12 19.4999L12 4.49988C12 3.11917 13.1193 1.99988 14.5 1.99988C15.8807 1.99988 17 3.11917 17 4.49988C18.6569 4.49988 20 5.84302 20 7.49988C20 8.06854 19.8418 8.60024 19.567 9.05338M17 19.4999C17 18.682 16.6072 17.9558 16 17.4997M19.567 9.05338C19.2105 9.64109 18.6579 10.0966 18 10.3292\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SVG_RADAR_BRAND: const u8[:] = "<path d=\"M17 12C17 14.7614 14.7614 17 12 17C9.23858 17 7 14.7614 7 12C7 9.23858 9.23858 7 12 7\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"1.9\"></path><path d=\"M14 2.20004C13.3538 2.06886 12.6849 2 12 2C6.47715 2 2 6.47715 2 12C2 17.5228 6.47715 22 12 22C17.5228 22 22 17.5228 22 12C22 11.3151 21.9311 10.6462 21.8 10\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"1.9\"></path><path d=\"M12.0303 11.9625L16.5832 7.4096M19.7404 4.34462L19.1872 2.35748C19.0853 2.03011 18.6914 1.89965 18.4259 2.11662C16.9898 3.29018 15.4254 4.87091 16.703 7.36419C19.2771 8.56455 20.7466 6.94584 21.8733 5.5853C22.0975 5.3146 21.9623 4.90767 21.6247 4.81005L19.7404 4.34462Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SVG_PALETTE_PIPE: const u8[:] = "<path d=\"M22 12C22 6.47715 17.5228 2 12 2C6.47715 2 2 6.47715 2 12C2 17.5228 6.47715 22 12 22C12.8417 22 14 22.1163 14 21C14 20.391 13.6832 19.9212 13.3686 19.4544C12.9082 18.7715 12.4523 18.0953 13 17C13.6667 15.6667 14.7778 15.6667 16.4815 15.6667C17.3334 15.6667 18.3334 15.6667 19.5 15.5C21.601 15.1999 22 13.9084 22 12Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><circle cx=\"9.5\" cy=\"8.5\" r=\"1.5\" stroke=\"currentColor\" stroke-width=\"1.9\"></circle><circle cx=\"16.5\" cy=\"9.5\" r=\"1.5\" stroke=\"currentColor\" stroke-width=\"1.9\"></circle><path d=\"M7.125 15H7M7.25 15C7.25 15.1381 7.13807 15.25 7 15.25C6.86193 15.25 6.75 15.1381 6.75 15C6.75 14.8619 6.86193 14.75 7 14.75C7.13807 14.75 7.25 14.8619 7.25 15Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SVG_HAND_APPROVAL: const u8[:] = "<path d=\"M52.5305 32.6557V24.8463C52.5305 22.1016 54.7555 19.8766 57.5001 19.8766C60.2448 19.8766 62.4698 22.1016 62.4698 24.8463V42.027C62.4698 53.3194 53.3154 62.4735 42.0233 62.4735H34.2388M22.7127 39.7552L15.94 31.8537C14.8314 30.5602 13.2129 29.8159 11.5094 29.8159H11.1235C8.11379 29.8159 5.67395 32.2558 5.67395 35.2655C5.67395 36.3412 5.99241 37.393 6.58919 38.2881L16.4118 53.0221C20.3482 58.9269 26.9753 62.4735 34.0719 62.4735\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M52.534 24.1378V16.3284C52.534 13.5837 50.3091 11.3588 47.5644 11.3588C44.8197 11.3588 42.5948 13.5837 42.5948 16.3284V29.8174\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M42.5958 29.8198V10.6513C42.5958 7.90661 40.3708 5.68163 37.6262 5.68163C34.8815 5.68163 32.6565 7.90661 32.6565 10.6513V28.4\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M32.6576 28.3975V16.3284C32.6576 13.5837 30.4326 11.3588 27.6879 11.3588C24.9433 11.3588 22.7183 13.5837 22.7183 16.3284V39.7567\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
const SVG_SHIRT_THUMB: const u8[:] = "<path d=\"M5.99756 12V17.6841C5.99756 19.4952 5.99756 20.4008 6.58285 20.9635C7.24789 21.6028 9.6154 21.9785 11.9925 21.9991C14.3085 22.0192 16.6337 21.7022 17.4021 20.9635C17.9874 20.4008 17.9874 19.4952 17.9874 17.6841V12\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M5.72228 14.022C4.8566 13.7083 3.22971 13.4394 2.49588 12.7032C1.48592 11.69 2.13864 10.3201 3.37707 7.73891C3.93449 6.5771 5.00094 5.72243 6.24362 5.38452C6.41238 5.33863 6.55884 5.23314 6.65592 5.08755L7.93933 3.08867C7.97639 3.03309 8.02343 2.98533 8.08061 2.95084C8.65909 2.60195 10.0921 1.99998 11.9925 1.99998C13.8929 1.99998 15.2321 2.60195 15.8105 2.95084C15.8677 2.98533 15.9148 3.03309 15.9518 3.08867L17.2721 5.0687C17.3692 5.21429 17.5156 5.31978 17.6844 5.36567C18.9271 5.70358 19.9451 6.45012 20.5026 7.61193C21.8937 10.1413 22.5105 11.6707 21.5005 12.6839C20.7667 13.4201 19.1174 13.7116 18.2517 14.0253\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M6.50098 5.49998L10.7345 8.79261C11.3409 9.26419 11.644 9.49998 12.001 9.49998C12.358 9.49998 12.6611 9.26419 13.2675 8.79261L17.501 5.49998\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M9.50098 2.99998L11.001 8.99998M14.501 2.99998L13.001 8.99998\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SVG_CH_INSTAGRAM: const u8[:] = "<path d=\"M3 12C3 7.75736 3 5.63604 4.31802 4.31802C5.63604 3 7.75736 3 12 3C16.2426 3 18.364 3 19.682 4.31802C21 5.63604 21 7.75736 21 12C21 16.2426 21 18.364 19.682 19.682C18.364 21 16.2426 21 12 21C7.75736 21 5.63604 21 4.31802 19.682C3 18.364 3 16.2426 3 12Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M16 12C16 14.2091 14.2091 16 12 16C9.79086 16 8 14.2091 8 12C8 9.79086 9.79086 8 12 8C14.2091 8 16 9.79086 16 12Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><circle cx=\"17.25\" cy=\"6.75\" r=\"0.9\" fill=\"currentColor\"></circle>";
const SVG_CH_TIKTOK: const u8[:] = "<path d=\"M2.5 12C2.5 7.52166 2.5 5.28249 3.89124 3.89124C5.28249 2.5 7.52166 2.5 12 2.5C16.4783 2.5 18.7175 2.5 20.1088 3.89124C21.5 5.28249 21.5 7.52166 21.5 12C21.5 16.4783 21.5 18.7175 20.1088 20.1088C18.7175 21.5 16.4783 21.5 12 21.5C7.52166 21.5 5.28249 21.5 3.89124 20.1088C2.5 18.7175 2.5 16.4783 2.5 12Z\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M10.5359 11.0075C9.71585 10.8916 7.84666 11.0834 6.93011 12.7782C6.01355 14.4729 6.9373 16.2368 7.51374 16.9069C8.08298 17.5338 9.89226 18.721 11.8114 17.5619C12.2871 17.2746 12.8797 17.0603 13.552 14.8153L13.4738 5.98145C13.3441 6.95419 14.4186 9.23575 17.478 9.5057\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SVG_CH_FACEBOOK: const u8[:] = "<path d=\"M2.5 12C2.5 7.52166 2.5 5.28249 3.89124 3.89124C5.28249 2.5 7.52166 2.5 12 2.5C16.4783 2.5 18.7175 2.5 20.1088 3.89124C21.5 5.28249 21.5 7.52166 21.5 12C21.5 16.4783 21.5 18.7175 20.1088 20.1088C18.7175 21.5 16.4783 21.5 12 21.5C7.52166 21.5 5.28249 21.5 3.89124 20.1088C2.5 18.7175 2.5 16.4783 2.5 12Z\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M16.9265 8.02637H13.9816C12.9378 8.02637 12.0894 8.86847 12.0817 9.91229L11.9964 21.4268M10.082 14.0017H14.8847\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SVG_MAP_PIN: const u8[:] = "<path d=\"M13.6177 21.367C13.1841 21.773 12.6044 22 12.0011 22C11.3978 22 10.8182 21.773 10.3845 21.367C6.41302 17.626 1.09076 13.4469 3.68627 7.37966C5.08963 4.09916 8.45834 2 12.0011 2C15.5439 2 18.9126 4.09916 20.316 7.37966C22.9082 13.4393 17.599 17.6389 13.6177 21.367Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M15.5 11C15.5 12.933 13.933 14.5 12 14.5C10.067 14.5 8.5 12.933 8.5 11C8.5 9.067 10.067 7.5 12 7.5C13.933 7.5 15.5 9.067 15.5 11Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path>";
const SVG_FILE_DOC: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.45\"></path><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"></path><path d=\"M4 6.6h4M4 8.6h2.6\" stroke=\"currentColor\" stroke-width=\"1.1\" stroke-linecap=\"round\"></path>";
const SVG_FILE_SHEET: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.45\"></path><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"></path><rect x=\"3.4\" y=\"5.6\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"6.3\" y=\"5.6\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"3.4\" y=\"7.8\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"6.3\" y=\"7.8\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect>";
const SVG_FILE_FOLDER: const u8[:] = "<path d=\"M1.4 3.1c0-.72.58-1.3 1.3-1.3h1.72c.38 0 .73.19.94.5l.6.9h3.34c.72 0 1.3.58 1.3 1.3V6H1.4Z\" fill=\"currentColor\"></path><path d=\"M1 6.95C.86 6.3 1.36 5.7 2.02 5.7h7.96c.66 0 1.16.6 1.02 1.25l-.5 2.4a1.3 1.3 0 0 1-1.27 1.05H2.77A1.3 1.3 0 0 1 1.5 9.35Z\" fill=\"currentColor\" opacity=\"0.45\"></path>";
const SVG_THUMB_UP: const u8[:] = "<path d=\"M7 11V19C7 19.5523 6.55228 20 6 20H4C3.44772 20 3 19.5523 3 19V12C3 11.4477 3.44772 11 4 11H7ZM7 11L10.6 4.7C11.1 3.8 12.3 3.6 13.1 4.2C13.7 4.7 13.9 5.5 13.7 6.3L12.8 10H18.4C19.8 10 20.8 11.3 20.4 12.7L18.9 18.2C18.6 19.3 17.6 20 16.5 20H9C7.9 20 7 19.1 7 18\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
const SVG_THUMB_DOWN: const u8[:] = "<path d=\"M7 13V5C7 4.44772 6.55228 4 6 4H4C3.44772 4 3 4.44772 3 5V12C3 12.5523 3.44772 13 4 13H7ZM7 13L10.6 19.3C11.1 20.2 12.3 20.4 13.1 19.8C13.7 19.3 13.9 18.5 13.7 17.7L12.8 14H18.4C19.8 14 20.8 12.7 20.4 11.3L18.9 5.8C18.6 4.7 17.6 4 16.5 4H9C7.9 4 7 4.9 7 6\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";

// --- Public Domain Types (1:1 parity with agent_chat.rs) ---

enum AgentChatRole {
    User,
    Assistant,
}

enum AgentChatFeedback {
    None,
    Up,
    Down,
}

enum SellingAngle {
    DesireDriven,
    ProblemSolution,
    SocialProof,
}

enum BriefSection {
    Brief,
    Assets,
    Activity,
}

enum ApprovalMode {
    RequestApproval,
    ApproveEdits,
    AutoRun,
}

enum AgentArtifactKind {
    Doc,
    Sheet,
    Folder,
}

enum ComposerMenu {
    None,
    Add,
    Approval,
    Model,
}

enum WorkTabSlot {
    Brief,
    BrandGuide,
    LaunchBudget,
    ProductPhotos,
    NewTab,
}

struct AgentWorkerChip {
    id: u8[..32] = [],
    label: u8[..40] = [],
    active: bool = false,
}

struct AgentReasoningStep {
    id: u8[..32] = [],
    label: u8[..96] = [],
    duration: u8[..16] = [],
    done: bool = true,
}

struct AgentArtifactRef {
    id: u8[..32] = [],
    name: u8[..32] = [],
    kind: AgentArtifactKind = AgentArtifactKind.Doc,
}

struct AgentChatMessage {
    id: u8[..32] = [],
    role: AgentChatRole = AgentChatRole.User,
    paragraphs: u8[..256][..4] = [],
    has_worked_label: bool = false,
    worked_label: u8[..32] = [],
    reasoning_open: bool = false,
    steps: AgentReasoningStep[..6] = [],
    agents: AgentWorkerChip[..6] = [],
    artifacts: AgentArtifactRef[..4] = [],
    feedback: AgentChatFeedback = AgentChatFeedback.None,
}

struct ChannelToggle {
    id: u8[..16] = [],
    name: u8[..24] = [],
    subtitle: u8[..32] = [],
    enabled: bool = false,
}

enum AgentChatEvent {
    Navigate { label: u8[..64] },
    SendMessage {
        text: u8[..256],
        model: u8[..32],
        attachments: u8[..32][..6],
    },
    StopGeneration,
    SelectModel { model: u8[..32] },
    SelectApproval { mode: ApprovalMode },
    SelectAngle { angle: SellingAngle },
    ToggleChannel {
        id: u8[..16],
        enabled: bool,
    },
    OpenArtifact { id: u8[..32] },
    GenerateAds {
        angle: SellingAngle,
        ad_count: i64,
    },
    CopyMessage { message_id: u8[..32] },
    Regenerate { message_id: u8[..32] },
    Feedback {
        message_id: u8[..32],
        feedback: AgentChatFeedback,
    },
}

struct AgentChatScreen {
    id_str: const u8[:] = "agent-chat",
    shell: kui::AppShell = kui::AppShell { id_str: "agent-chat-shell", .. },
    standalone: bool = false,
    workspace: u8[..32] = [],
    user_name: u8[..40] = [],
    user_email: u8[..48] = [],
    loading: bool = false,
    empty: bool = false,
    chat_title: u8[..64] = [],
    chat_menu_open: bool = false,
    messages: AgentChatMessage[..12] = [],
    copied_msg_id: u8[..32] = [],
    composer_editor: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.InlineMulti, .. },
    editors_init: bool = false,
    composer_was_focused: bool = false,
    composer_menu: ComposerMenu = ComposerMenu.None,
    last_composer_menu: ComposerMenu = ComposerMenu.Model,
    active_model: u8[..32] = [],
    approval_mode: ApprovalMode = ApprovalMode.RequestApproval,
    attachments: u8[..32][..6] = [],
    streaming: bool = false,
    stream_msg_id: u8[..32] = [],
    stream_started_at: f64 = 0.0,
    stream_ratio: f32 = 1.0,
    dictating: bool = false,
    brief_section: BriefSection = BriefSection.Brief,
    selling_angle: SellingAngle = SellingAngle.DesireDriven,
    audience_selected: bool[4] = [true, true, true, true],
    channels: ChannelToggle[3] = [ChannelToggle {}, ChannelToggle {}, ChannelToggle {}],
    ads_generated: bool = false,
    work_tabs: WorkTabSlot[..8] = [],
    active_work_tab: i64 = 0,
    doc_checks: bool[3] = [true, true, false],
    budget_r: i64 = 0,
    budget_c: i64 = 0,
    folder_selected: i64 = 0,
    quick_look_open: bool = false,
    started_at: f64 = 0.0,
    measured_width: f32 = 960.0,
    mobile_sheet_open: bool = false,
    scroll_to_bottom_pending: bool = false,
    next_msg_seq: i64 = 3,
    events: AgentChatEvent[..12] = [],
}

// --- UTF-8 Fixed Buffer & String Helpers ---

fn utf8_trunc(s: const u8[:], cap: i64) -> i64 {
    var n = min(s.len, cap);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    n
}

fn buf16(s: const u8[:]) -> u8[..16] {
    var out: u8[..16] = [];
    let n = utf8_trunc(s, 16);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf24(s: const u8[:]) -> u8[..24] {
    var out: u8[..24] = [];
    let n = utf8_trunc(s, 24);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf32(s: const u8[:]) -> u8[..32] {
    var out: u8[..32] = [];
    let n = utf8_trunc(s, 32);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf40(s: const u8[:]) -> u8[..40] {
    var out: u8[..40] = [];
    let n = utf8_trunc(s, 40);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf48(s: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    let n = utf8_trunc(s, 48);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf64(s: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    let n = utf8_trunc(s, 64);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf96(s: const u8[:]) -> u8[..96] {
    var out: u8[..96] = [];
    let n = utf8_trunc(s, 96);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf256(s: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    let n = utf8_trunc(s, 256);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn trim_ws(s: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    var hi: i64 = s.len;
    while lo < hi && (s[lo] == ' ' || s[lo] == '\t' || s[lo] == '\r' || s[lo] == '\n') { lo += 1; }
    while hi > lo && (s[hi - 1] == ' ' || s[hi - 1] == '\t' || s[hi - 1] == '\r' || s[hi - 1] == '\n') { hi -= 1; }
    s[lo..hi]
}

fn eq_ascii_ci(a: const u8[:], b: const u8[:]) -> bool {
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

fn key(base: u64, tag: const u8[:]) -> u64 {
    kui_ui::eid_child(base, tag)
}

fn key_idx(base: u64, tag: const u8[:], idx: i64) -> u64 {
    kui_ui::eid_index(kui_ui::eid_child(base, tag), idx)
}

fn key_idx2(base: u64, tag: const u8[:], a: i64, b: i64) -> u64 {
    kui_ui::eid_index(kui_ui::eid_index(kui_ui::eid_child(base, tag), a), b)
}

// --- Domain Enum & Constructor Helpers ---

fn selling_angle_label(angle: SellingAngle) -> const u8[:] {
    match angle {
        DesireDriven => "Desire-driven",
        ProblemSolution => "Problem–solution",
        SocialProof => "Social proof",
    }
}

fn selling_angle_subtitle(angle: SellingAngle) -> const u8[:] {
    match angle {
        DesireDriven => "The first warm evening",
        ProblemSolution => "Heat, itchy fabrics",
        SocialProof => "412 sold, top reviews",
    }
}

fn selling_angle_signal_bars(angle: SellingAngle) -> i64 {
    match angle {
        DesireDriven => 3,
        ProblemSolution => 2,
        SocialProof => 1,
    }
}

fn selling_angle_idx(angle: SellingAngle) -> i64 {
    match angle {
        DesireDriven => 0,
        ProblemSolution => 1,
        SocialProof => 2,
    }
}

fn brief_section_idx(sec: BriefSection) -> i64 {
    match sec {
        Brief => 0,
        Assets => 1,
        Activity => 2,
    }
}

fn approval_mode_label(ui: const kui_ui::Ui&, mode: ApprovalMode) -> const u8[:] {
    match mode {
        RequestApproval => kui::tr(ui, "Request approval", "请求审批"),
        ApproveEdits => kui::tr(ui, "Approve safe edits", "自动批准安全编辑"),
        AutoRun => kui::tr(ui, "Auto-run in sandbox", "沙盒内自动执行"),
    }
}

fn approval_mode_idx(mode: ApprovalMode) -> i64 {
    match mode {
        RequestApproval => 0,
        ApproveEdits => 1,
        AutoRun => 2,
    }
}

fn composer_menu_idx(m: ComposerMenu) -> i64 {
    match m {
        None => 0,
        Add => 1,
        Approval => 2,
        Model => 3,
    }
}

fn work_tab_id(slot: WorkTabSlot) -> const u8[:] {
    match slot {
        Brief => "summer-launch",
        BrandGuide => "brand-guide.md",
        LaunchBudget => "launch-budget.csv",
        ProductPhotos => "product-photos",
        NewTab => "new-tab",
    }
}

fn work_tab_title(ui: const kui_ui::Ui&, slot: WorkTabSlot) -> const u8[:] {
    match slot {
        Brief => "Summer launch",
        BrandGuide => "brand-guide.md",
        LaunchBudget => "launch-budget.csv",
        ProductPhotos => "product-photos",
        NewTab => kui::tr(ui, "New tab", "新标签页"),
    }
}

fn work_tab_icon(slot: WorkTabSlot) -> kui::ProIcon {
    match slot {
        Brief => kui::ProIcon.Tasks,
        BrandGuide => kui::ProIcon.PageDoc,
        LaunchBudget => kui::ProIcon.ClipboardDoc,
        ProductPhotos => kui::ProIcon.Folder,
        NewTab => kui::ProIcon.Globe,
    }
}

fn work_tab_idx(slot: WorkTabSlot) -> i64 {
    match slot {
        Brief => 0,
        BrandGuide => 1,
        LaunchBudget => 2,
        ProductPhotos => 3,
        NewTab => 4,
    }
}

fn worker_chip(id: const u8[:], label: const u8[:], active: bool) -> AgentWorkerChip {
    AgentWorkerChip { id: buf32(id), label: buf40(label), active: active }
}

fn reasoning_step(id: const u8[:], label: const u8[:], duration: const u8[:], done: bool) -> AgentReasoningStep {
    AgentReasoningStep { id: buf32(id), label: buf96(label), duration: buf16(duration), done: done }
}

fn artifact_ref(id: const u8[:], name: const u8[:], kind: AgentArtifactKind) -> AgentArtifactRef {
    AgentArtifactRef { id: buf32(id), name: buf32(name), kind: kind }
}

fn message_user(id: const u8[:], text: const u8[:]) -> AgentChatMessage {
    var ps: u8[..256][..4] = [];
    ps.push(buf256(text));
    AgentChatMessage {
        id: buf32(id),
        role: AgentChatRole.User,
        paragraphs: ps,
        ..
    }
}

fn message_assistant(id: const u8[:], p0: const u8[:], p1: const u8[:] = "", p2: const u8[:] = "") -> AgentChatMessage {
    var ps: u8[..256][..4] = [];
    if p0.len > 0 { ps.push(buf256(p0)); }
    if p1.len > 0 { ps.push(buf256(p1)); }
    if p2.len > 0 { ps.push(buf256(p2)); }
    AgentChatMessage {
        id: buf32(id),
        role: AgentChatRole.Assistant,
        paragraphs: ps,
        ..
    }
}

fn default_messages() -> AgentChatMessage[..12] {
    var answer = message_assistant(
        "msg-assistant-1",
        "I'll pull your bestseller first, then line up the creative generation.",
        "Your bestseller is the Linen Overshirt (the only product synced so far – Shopify is still importing, so treat that ranking as provisional).",
        "Before I brief and generate the ads, I need one thing I can't infer, because it drives the whole copy structure: how should we sell this shirt?",
    );
    answer.has_worked_label = true;
    answer.worked_label = buf32("Worked for 3m 38s");
    answer.steps.push(reasoning_step("step-shopify", "Synced Shopify catalog · 412 orders this month", "48s", true));
    answer.steps.push(reasoning_step("step-sku", "Ranked Linen Overshirt ($89) as provisional #1 bestseller", "32s", true));
    answer.steps.push(reasoning_step("step-brand", "Extracted Sand / Olive palette & voice rules from brand-guide.md", "1m 14s", true));
    answer.steps.push(reasoning_step("step-brief", "Prepared 3 selling angles and channel aspect specs", "1m 04s", true));
    answer.agents.push(worker_chip("campaign-manager", "Campaign manager", true));
    answer.agents.push(worker_chip("brand-research", "Brand research", false));
    answer.agents.push(worker_chip("creative-pipeline", "Creative pipeline", false));
    answer.agents.push(worker_chip("audience-research", "Audience research", false));
    answer.agents.push(worker_chip("creative-direction", "Creative direction", false));
    answer.artifacts.push(artifact_ref("brand-guide.md", "brand-guide.md", AgentArtifactKind.Doc));
    answer.artifacts.push(artifact_ref("launch-budget.csv", "launch-budget.csv", AgentArtifactKind.Sheet));
    answer.artifacts.push(artifact_ref("product-photos", "product-photos", AgentArtifactKind.Folder));

    var out: AgentChatMessage[..12] = [];
    out.push(message_user("msg-user-1", "Desire-driven"));
    out.push(answer);
    out
}

fn default_channels() -> ChannelToggle[3] {
    [
        ChannelToggle { id: buf16("instagram"), name: buf24("Instagram"), subtitle: buf32("Feed and Story"), enabled: true },
        ChannelToggle { id: buf16("tiktok"), name: buf24("TikTok"), subtitle: buf32("Story format only"), enabled: true },
        ChannelToggle { id: buf16("facebook"), name: buf24("Facebook"), subtitle: buf32("Feed and Banner"), enabled: false },
    ]
}

// --- Constructors, Builders, Getters & Mutators (1:1 parity with agent_chat.rs) ---

fn new(id: const u8[:] = "agent-chat") -> AgentChatScreen {
    var sh = kui::app_shell_new("agent-chat-shell", kui::AppShellLayout.Inset);
    sh = kui::app_shell_with_preset(sh, kui::AppShellPreset.Chat);
    sh = kui::app_shell_with_active(sh, 10); // "Generate on-brand creative"
    sh = kui::app_shell_with_work_area(sh, true, true);
    sh = kui::app_shell_with_panel_width(sh, 344.0);

    var tabs: WorkTabSlot[..8] = [];
    tabs.push(WorkTabSlot.Brief);

    AgentChatScreen {
        id_str: id,
        shell: sh,
        standalone: false,
        workspace: buf32("Acme"),
        user_name: buf40("Alex Morgan"),
        user_email: buf48("alex@acme.ai"),
        loading: false,
        empty: false,
        chat_title: buf64("Generate on-brand creative"),
        chat_menu_open: false,
        messages: default_messages(),
        copied_msg_id: [],
        composer_editor: kui::Editor { id: 0, mode: kui::InputMode.InlineMulti, .. },
        editors_init: false,
        composer_was_focused: false,
        composer_menu: ComposerMenu.None,
        last_composer_menu: ComposerMenu.Model,
        active_model: buf32("Auto"),
        approval_mode: ApprovalMode.RequestApproval,
        attachments: [],
        streaming: false,
        stream_msg_id: [],
        stream_started_at: 0.0,
        stream_ratio: 1.0,
        dictating: false,
        brief_section: BriefSection.Brief,
        selling_angle: SellingAngle.DesireDriven,
        audience_selected: [true, true, true, true],
        channels: default_channels(),
        ads_generated: false,
        work_tabs: tabs,
        active_work_tab: 0,
        doc_checks: [true, true, false],
        budget_r: 0,
        budget_c: 0,
        folder_selected: 0,
        quick_look_open: false,
        started_at: kui_ui::now_secs(),
        measured_width: 960.0,
        mobile_sheet_open: false,
        scroll_to_bottom_pending: false,
        next_msg_seq: 3,
        events: [],
    }
}

fn sync_shell_nav(s: AgentChatScreen&) {
    if s.empty && !s.loading {
        kui::app_shell_set_active(s.shell, 0);
        return;
    }
    if eq_ascii_ci(s.chat_title, "New chat") || s.chat_title == "新建对话" {
        kui::app_shell_set_active(s.shell, 0);
    } else if eq_ascii_ci(s.chat_title, "Q3 launch messaging") {
        kui::app_shell_set_active(s.shell, 3);
    } else if eq_ascii_ci(s.chat_title, "Ad hooks for the linen overshirt") {
        kui::app_shell_set_active(s.shell, 5);
    } else if eq_ascii_ci(s.chat_title, "Q3 budget split by channel") {
        kui::app_shell_set_active(s.shell, 6);
    } else if eq_ascii_ci(s.chat_title, "Generate on-brand creative") {
        kui::app_shell_set_active(s.shell, 10);
    } else if eq_ascii_ci(s.chat_title, "Onboarding email draft") {
        kui::app_shell_set_active(s.shell, 11);
    } else if eq_ascii_ci(s.chat_title, "August content calendar") {
        kui::app_shell_set_active(s.shell, 12);
    }
}

fn with_standalone(s: AgentChatScreen, standalone: bool) -> AgentChatScreen {
    var out = s;
    out.standalone = standalone;
    out
}

fn with_workspace(s: AgentChatScreen, workspace: const u8[:]) -> AgentChatScreen {
    var out = s;
    out.workspace = buf32(workspace);
    if workspace == "Acme" {
        out.shell.workspace_idx = 0;
        out.shell.custom_workspace = "";
    } else if workspace == "Fieldwork" {
        out.shell.workspace_idx = 1;
        out.shell.custom_workspace = "";
    } else if workspace == "Northwind" {
        out.shell.workspace_idx = 2;
        out.shell.custom_workspace = "";
    } else {
        out.shell.workspace_idx = 0;
        out.shell.custom_workspace = "";
    }
    out
}

fn with_user(s: AgentChatScreen, name: const u8[:], email: const u8[:]) -> AgentChatScreen {
    var out = s;
    out.user_name = buf40(name);
    out.user_email = buf48(email);
    out
}

fn with_loading(s: AgentChatScreen, loading: bool) -> AgentChatScreen {
    var out = s;
    out.loading = loading;
    out.sync_shell_nav();
    out
}

fn with_empty(s: AgentChatScreen, empty: bool) -> AgentChatScreen {
    var out = s;
    out.empty = empty;
    out.sync_shell_nav();
    out
}

fn with_messages(s: AgentChatScreen, messages: const AgentChatMessage[:]) -> AgentChatScreen {
    var out = s;
    out.messages.clear();
    for i in 0..min(messages.len, 12) {
        out.messages.push(messages[i]);
    }
    out.next_msg_seq = out.messages.len + 1;
    out
}

fn with_model(s: AgentChatScreen, model: const u8[:]) -> AgentChatScreen {
    var out = s;
    out.active_model = buf32(model);
    out
}

fn is_loading(s: const AgentChatScreen&) -> bool { s.loading }
fn is_empty(s: const AgentChatScreen&) -> bool { s.empty }
fn active_model(s: const AgentChatScreen&) -> const u8[:] { s.active_model }
fn selling_angle(s: const AgentChatScreen&) -> SellingAngle { s.selling_angle }
fn messages(s: const AgentChatScreen&) -> const AgentChatMessage[:] { s.messages }
fn is_streaming(s: const AgentChatScreen&) -> bool { s.streaming }
fn is_panel_open(s: const AgentChatScreen&) -> bool { kui::app_shell_is_panel_open(s.shell) }

fn planned_ad_count(s: const AgentChatScreen&) -> i64 {
    var enabled: i64 = 0;
    for i in 0..3 {
        if s.channels[i].enabled { enabled += 1; }
    }
    enabled * 3
}

fn emit(s: AgentChatScreen&, ev: AgentChatEvent) {
    if s.events.len >= 12 {
        var next: AgentChatEvent[..12] = [];
        for i in 1..s.events.len { next.push(s.events[i]); }
        s.events = next;
    }
    s.events.push(ev);
}

fn push_message(s: AgentChatScreen&, msg: AgentChatMessage) {
    if s.messages.len >= 12 {
        var next: AgentChatMessage[..12] = [];
        for i in 1..s.messages.len { next.push(s.messages[i]); }
        s.messages = next;
    }
    s.messages.push(msg);
}

fn set_loading(s: AgentChatScreen&, loading: bool) {
    if s.loading != loading {
        s.loading = loading;
        s.sync_shell_nav();
    }
}

fn set_empty(s: AgentChatScreen&, empty: bool) {
    if s.empty != empty {
        s.empty = empty;
        s.sync_shell_nav();
    }
}

fn select_angle(s: AgentChatScreen&, angle: SellingAngle) {
    if s.selling_angle != angle {
        s.selling_angle = angle;
        for i in 0..s.messages.len {
            if s.messages[i].role == AgentChatRole.User {
                s.messages[i].paragraphs.clear();
                s.messages[i].paragraphs.push(buf256(selling_angle_label(angle)));
                break;
            }
        }
        s.emit(AgentChatEvent.SelectAngle { angle: angle });
    }
}

fn toggle_channel(s: AgentChatScreen&, id: const u8[:]) {
    for i in 0..3 {
        if s.channels[i].id == id {
            s.channels[i].enabled = !s.channels[i].enabled;
            let en = s.channels[i].enabled;
            let cid = s.channels[i].id;
            s.emit(AgentChatEvent.ToggleChannel { id: cid, enabled: en });
            return;
        }
    }
}

fn open_artifact(s: AgentChatScreen&, art_key: const u8[:]) {
    let slot = if art_key == "brand-guide.md" { WorkTabSlot.BrandGuide }
               else if art_key == "launch-budget.csv" { WorkTabSlot.LaunchBudget }
               else if art_key == "product-photos" { WorkTabSlot.ProductPhotos }
               else if art_key == "summer-launch" { WorkTabSlot.Brief }
               else { WorkTabSlot.NewTab };

    var pos: i64 = -1;
    for i in 0..s.work_tabs.len {
        if s.work_tabs[i] == slot {
            pos = i;
            break;
        }
    }

    if pos >= 0 {
        s.active_work_tab = pos;
    } else if s.active_work_tab >= 0
        && s.active_work_tab < s.work_tabs.len
        && s.work_tabs[s.active_work_tab] == WorkTabSlot.NewTab
        && slot != WorkTabSlot.NewTab
    {
        s.work_tabs[s.active_work_tab] = slot;
    } else if s.work_tabs.len < 8 {
        s.work_tabs.push(slot);
        s.active_work_tab = s.work_tabs.len - 1;
    } else {
        s.work_tabs[7] = slot;
        s.active_work_tab = 7;
    }

    kui::app_shell_set_panel_open(s.shell, true);
    s.emit(AgentChatEvent.OpenArtifact { id: buf32(work_tab_id(slot)) });
}

fn close_work_tab(s: AgentChatScreen&, index: i64) {
    if index < 0 || index >= s.work_tabs.len { return; }
    var next: WorkTabSlot[..8] = [];
    for i in 0..s.work_tabs.len {
        if i != index { next.push(s.work_tabs[i]); }
    }
    s.work_tabs = next;
    if s.work_tabs.len == 0 {
        s.work_tabs.push(WorkTabSlot.Brief);
        s.active_work_tab = 0;
        kui::app_shell_set_panel_open(s.shell, false);
        s.mobile_sheet_open = false;
    } else if s.active_work_tab >= s.work_tabs.len {
        s.active_work_tab = s.work_tabs.len - 1;
    }
}

fn count_utf8_chars(s: const u8[:]) -> i64 {
    var total: i64 = 0;
    var off: i64 = 0;
    while off < s.len {
        let _, nxt = kui_ui::utf8_next(s, off);
        off = nxt;
        total += 1;
    }
    total
}

fn slice_utf8_prefix(s: const u8[:], max_chars: i64) -> const u8[:] {
    if max_chars <= 0 { return ""; }
    var off: i64 = 0;
    var taken: i64 = 0;
    while off < s.len && taken < max_chars {
        let _, nxt = kui_ui::utf8_next(s, off);
        off = nxt;
        taken += 1;
    }
    s[0..off]
}

fn stop_generation(s: AgentChatScreen&) {
    if !s.streaming { return; }
    // Preserve whatever streamed prefix was visible when stopped mid-stream
    if s.stream_ratio < 0.999 && s.stream_msg_id.len > 0 {
        for mi in 0..s.messages.len {
            if s.messages[mi].id == s.stream_msg_id {
                var total_chars: i64 = 0;
                for pi in 0..s.messages[mi].paragraphs.len {
                    total_chars += count_utf8_chars(s.messages[mi].paragraphs[pi]);
                }
                var budget = max(1, ceil(total_chars * s.stream_ratio) as i64);
                var kept: u8[..256][..4] = [];
                for pi in 0..s.messages[mi].paragraphs.len {
                    if budget <= 0 { break; }
                    let plen = count_utf8_chars(s.messages[mi].paragraphs[pi]);
                    if budget >= plen {
                        kept.push(s.messages[mi].paragraphs[pi]);
                        budget -= plen;
                    } else {
                        kept.push(buf256(slice_utf8_prefix(s.messages[mi].paragraphs[pi], budget)));
                        budget = 0;
                    }
                }
                if kept.len > 0 {
                    s.messages[mi].paragraphs = kept;
                }
                break;
            }
        }
    }
    s.streaming = false;
    s.stream_msg_id.clear();
    s.stream_ratio = 1.0;
    s.emit(AgentChatEvent.StopGeneration);
}

fn submit_prompt(s: AgentChatScreen&, raw: const u8[:]) -> bool {
    let trimmed = trim_ws(raw);
    if s.loading || (trimmed.len == 0 && s.attachments.len == 0) {
        return false;
    }
    if s.empty {
        s.empty = false;
        s.messages.clear();
        s.sync_shell_nav();
    }

    var prompt_buf: u8[..256] = [];
    if trimmed.len == 0 {
        format(prompt_buf, "Attached ", s.attachments.len, " file(s)");
    } else {
        prompt_buf = buf256(trimmed);
    }

    let next_idx = s.messages.len + 1;
    var uid_buf: u8[..32] = [];
    format(uid_buf, "msg-u-", next_idx);
    s.push_message(message_user(uid_buf, prompt_buf));

    var aid_buf: u8[..32] = [];
    format(aid_buf, "msg-a-", next_idx);
    var p0_buf: u8[..256] = [];
    format(p0_buf, "Updated the ", selling_angle_label(s.selling_angle), " brief for Linen Overshirt using ", s.active_model, " routing.");
    let ad_n = max(3, s.planned_ad_count());
    var p1_buf: u8[..256] = [];
    format(p1_buf, ad_n, " ad creatives are queued across the enabled channels — review Brief or click Generate ads when ready.");

    var reply = message_assistant(aid_buf, p0_buf, p1_buf);
    reply.has_worked_label = true;
    reply.worked_label = buf32("Worked for 4s");

    var sr_id: u8[..32] = [];
    format(sr_id, "step-route-", next_idx);
    var ss_id: u8[..32] = [];
    format(ss_id, "step-sync-", next_idx);
    reply.steps.push(reasoning_step(sr_id, "Orchestrator routed prompt to Campaign manager & Creative direction", "1.4s", true));
    reply.steps.push(reasoning_step(ss_id, "Synchronized brief constraints with brand-guide.md", "2.6s", true));
    reply.artifacts.push(artifact_ref("brand-guide.md", "brand-guide.md", AgentArtifactKind.Doc));
    s.push_message(reply);

    let sent_atts = s.attachments;
    s.attachments.clear();
    s.streaming = true;
    s.stream_msg_id = aid_buf;
    s.stream_started_at = kui_ui::now_secs();
    s.stream_ratio = 0.08;
    s.scroll_to_bottom_pending = true;
    s.next_msg_seq += 1;

    s.emit(AgentChatEvent.SendMessage {
        text: prompt_buf,
        model: s.active_model,
        attachments: sent_atts,
    });
    true
}

fn toggle_feedback(s: AgentChatScreen&, message_id: const u8[:], vote: AgentChatFeedback) {
    for i in 0..s.messages.len {
        if s.messages[i].id == message_id {
            let next_fb = if s.messages[i].feedback == vote { AgentChatFeedback.None } else { vote };
            s.messages[i].feedback = next_fb;
            let mid = s.messages[i].id;
            s.emit(AgentChatEvent.Feedback { message_id: mid, feedback: next_fb });
            return;
        }
    }
}

fn handle_sidebar_navigate(s: AgentChatScreen&, ui: const kui_ui::Ui&, label: const u8[:]) {
    s.streaming = false;
    s.stream_msg_id.clear();
    s.stream_ratio = 1.0;

    if eq_ascii_ci(label, "new chat") || label == "新建对话" {
        s.empty = false;
        s.chat_title = buf64(kui::tr(ui, "New chat", "新建对话"));
        s.messages.clear();
        s.messages.push(message_assistant(
            "msg-welcome",
            "Ready to coordinate Campaign manager, Brand research, and Creative direction — describe the launch or drop @context to begin.",
        ));
    } else if eq_ascii_ci(label, "generate on-brand creative") {
        s.empty = false;
        s.chat_title = buf64("Generate on-brand creative");
        s.messages = default_messages();
    } else if eq_ascii_ci(label, "q3 launch messaging")
        || eq_ascii_ci(label, "ad hooks for the linen overshirt")
        || eq_ascii_ci(label, "q3 budget split by channel")
        || eq_ascii_ci(label, "onboarding email draft")
        || eq_ascii_ci(label, "august content calendar")
    {
        s.empty = false;
        s.chat_title = buf64(label);
        var hist_p0: u8[..256] = [];
        format(hist_p0, "Loaded history for \"", label, "\". Sub-agents synced the latest Summer launch context and files.");
        var msg = message_assistant("msg-switched", hist_p0);
        msg.has_worked_label = true;
        msg.worked_label = buf32("Worked for 1m 12s");
        msg.steps.push(reasoning_step("step-hist", "Restored workspace thread & campaign artifacts", "1.2s", true));
        msg.artifacts.push(artifact_ref("brand-guide.md", "brand-guide.md", AgentArtifactKind.Doc));
        msg.artifacts.push(artifact_ref("launch-budget.csv", "launch-budget.csv", AgentArtifactKind.Sheet));
        s.messages.clear();
        s.messages.push(message_user("msg-switched-u", label));
        s.messages.push(msg);
    }

    s.emit(AgentChatEvent.Navigate { label: buf64(label) });
}

fn build_nav_groups(
    ui: const kui_ui::Ui&,
    empty: bool,
    items: kui::ShellNavItem[>..]&,
    groups: kui::ShellNavGroup[>..]&,
) {
    items.push(kui::ShellNavItem { id: "new-chat", label: kui::tr(ui, "New chat", "新建对话"), icon: kui::ProIcon.NewChat });
    items.push(kui::ShellNavItem { id: "folders", label: kui::tr(ui, "Folders", "文件夹"), icon: kui::ProIcon.Folder });
    items.push(kui::ShellNavItem { id: "integrations", label: kui::tr(ui, "Integrations", "集成"), icon: kui::ProIcon.Grid });
    groups.push(kui::ShellNavGroup { heading: "", start_idx: 0, count: 3 });

    if !empty {
        let pin_start = items.len;
        items.push(kui::ShellNavItem { id: "q3-messaging", label: "Q3 launch messaging", icon: kui::ProIcon.Pin });
        groups.push(kui::ShellNavGroup { heading: kui::tr(ui, "Pinned", "已置顶"), start_idx: pin_start, count: 1 });
    }

    let proj_start = items.len;
    items.push(kui::ShellNavItem { id: "q3-campaign", label: "Q3 Campaign", icon: kui::ProIcon.ProjectFolder });
    if !empty {
        items.push(kui::ShellNavItem { id: "ad-hooks", label: "Ad hooks for the linen overshirt", icon: kui::ProIcon.Thread, unread: true });
        items.push(kui::ShellNavItem { id: "q3-budget", label: "Q3 budget split by channel", icon: kui::ProIcon.Thread });
    }
    items.push(kui::ShellNavItem { id: "brand-assets", label: "Brand assets", icon: kui::ProIcon.Folder });
    items.push(kui::ShellNavItem { id: "hiring", label: "Hiring", icon: kui::ProIcon.Folder });
    items.push(kui::ShellNavItem { id: "research", label: "Research", icon: kui::ProIcon.Folder });
    groups.push(kui::ShellNavGroup { heading: kui::tr(ui, "Projects", "项目"), start_idx: proj_start, count: items.len - proj_start });

    if !empty {
        let chats_start = items.len;
        items.push(kui::ShellNavItem { id: "generate-creative", label: "Generate on-brand creative", icon: kui::ProIcon.Thread });
        items.push(kui::ShellNavItem { id: "onboarding-email", label: "Onboarding email draft", icon: kui::ProIcon.Thread });
        items.push(kui::ShellNavItem { id: "august-calendar", label: "August content calendar", icon: kui::ProIcon.Thread });
        groups.push(kui::ShellNavGroup { heading: kui::tr(ui, "Chats", "对话"), start_idx: chats_start, count: 3 });
    }
}

// --- Frame Input Update & Streaming Driver ---

fn ensure_editors(s: AgentChatScreen&, base: u64) {
    let comp_id = key(base, "composer-editor");
    if !s.editors_init || s.composer_editor.id != comp_id {
        s.editors_init = true;
        s.composer_editor = kui::Editor {
            id: comp_id,
            mode: kui::InputMode.InlineMulti,
            placeholder: "Ask anything or @ to add context",
            ..
        };
    }
}

fn advance_stream(s: AgentChatScreen&, ui: kui_ui::Ui&, reduced: bool) {
    if !s.streaming { return; }
    if reduced {
        s.streaming = false;
        s.stream_msg_id.clear();
        s.stream_ratio = 1.0;
        return;
    }
    let elapsed_s: f32 = max(0.0, (kui_ui::now_secs() - s.stream_started_at) as f32);
    let ratio: f32 = kui_ui::clampf(elapsed_s / 0.72, 0.08, 1.0);
    s.stream_ratio = ratio;
    if ratio >= 0.999 {
        s.streaming = false;
        s.stream_msg_id.clear();
        s.stream_ratio = 1.0;
    } else {
        ui.request_animation_frame();
    }
}

fn skeleton_phase(s: const AgentChatScreen&, ui: kui_ui::Ui&, reduced: bool) -> f32 {
    if (s.loading || s.dictating || s.streaming) && !reduced {
        ui.request_animation_frame();
        let elapsed = max(0.0, (kui_ui::now_secs() - s.started_at) as f32) * 0.9;
        elapsed - floor(elapsed)
    } else {
        0.25
    }
}

fn process_composer_input(s: AgentChatScreen&, ui: kui_ui::Ui&) {
    if !ui.is_focused(s.composer_editor.id) { return; }

    var has_enter_alias = false;
    var enter_shift = false;
    var enter_cmd = false;
    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.KeyDown {
            let k = ui.event_key_name(ev);
            if k == "Enter" {
                has_enter_alias = true;
                enter_shift = ev.shift;
                enter_cmd = ev.ctrl || ev.meta;
            }
        }
    }

    let ev_out = kui::edit_input(s.composer_editor, ui, false, true);
    if ev_out == kui::EditEvent.Submitted {
        let val = buf256(s.composer_editor.value);
        if s.submit_prompt(val) {
            kui::set_text(s.composer_editor, "");
        }
        return;
    }
    if ev_out == kui::EditEvent.Cancelled {
        if s.streaming {
            s.stop_generation();
        } else if s.dictating || s.composer_menu != ComposerMenu.None {
            s.dictating = false;
            s.composer_menu = ComposerMenu.None;
        } else if s.chat_menu_open || s.quick_look_open {
            s.chat_menu_open = false;
            s.quick_look_open = false;
        }
        return;
    }
    if has_enter_alias {
        if enter_shift && !enter_cmd {
            if s.composer_editor.value.len < 256 {
                kui::insert_text(s.composer_editor, "\n");
            }
        } else {
            let val = buf256(s.composer_editor.value);
            if s.submit_prompt(val) {
                kui::set_text(s.composer_editor, "");
            }
        }
    }
}

fn handle_shortcuts(s: AgentChatScreen&, ui: kui_ui::Ui&, base: u64, editor_focused: bool) {
    if s.shell.cmd_open || s.shell.mobile_side_open || s.shell.ws_menu_open || s.shell.user_menu_open {
        return;
    }

    // Work tab Delete / Backspace when a specific work tab is focused
    for ti in 0..s.work_tabs.len {
        if ui.is_focused(key_idx(base, "ptab", ti)) {
            for ev in ui.events {
                if ev.kind == kui_ui::UiEventKind.KeyDown {
                    let k = ui.event_key_name(ev);
                    if k == "Delete" || k == "Backspace" {
                        s.close_work_tab(ti);
                        return;
                    }
                }
            }
        }
    }

    if editor_focused { return; }

    for ev in ui.events {
        if ev.kind != kui_ui::UiEventKind.KeyDown { continue; }
        let k = ui.event_key_name(ev);

        if k == "/" && !ev.meta && !ev.ctrl && !ev.alt {
            s.composer_menu = ComposerMenu.None;
            s.chat_menu_open = false;
            ui.set_focus(s.composer_editor.id, false);
            return;
        }
        if k == "Escape" {
            if s.streaming {
                s.stop_generation();
                return;
            }
            if s.composer_menu != ComposerMenu.None || s.chat_menu_open || s.quick_look_open || s.dictating || s.mobile_sheet_open {
                s.composer_menu = ComposerMenu.None;
                s.chat_menu_open = false;
                s.quick_look_open = false;
                s.dictating = false;
                s.mobile_sheet_open = false;
                return;
            }
        }
        if (k == "Left" || k == "ArrowLeft") && ev.alt && s.work_tabs.len > 1 {
            s.active_work_tab = if s.active_work_tab == 0 { s.work_tabs.len - 1 } else { s.active_work_tab - 1 };
            return;
        }
        if (k == "Right" || k == "ArrowRight") && ev.alt && s.work_tabs.len > 1 {
            s.active_work_tab = (s.active_work_tab + 1) % s.work_tabs.len;
            return;
        }
    }
}

fn update(s: AgentChatScreen&, ui: kui_ui::Ui&, base: u64, shell_base: u64) {
    s.events.clear();
    s.ensure_editors(base);

    let reduced = kui::disabled_motion() || ui.reduced_motion;
    let is_mobile_panel = ui.viewport_w < 860.0;

    // 1. Pre-check sidebar navigation clicks for zero-lag same-frame thread switches
    if !s.standalone {
        var pre_items: kui::ShellNavItem[>..] = [];
        var pre_groups: kui::ShellNavGroup[>..] = [];
        build_nav_groups(ui, s.empty && !s.loading, pre_items, pre_groups);
        for ni in 0..pre_items.len {
            if ui.was_clicked(kui_ui::eid_index(shell_base, 100 + ni)) {
                s.handle_sidebar_navigate(ui, pre_items[ni].label);
                break;
            }
        }
        // Mobile sheet open via AppShell reopen-panel button on < 860px
        if is_mobile_panel && ui.was_clicked(key(shell_base, "reopen-panel")) {
            if s.work_tabs.len == 0 {
                s.work_tabs.push(WorkTabSlot.Brief);
                s.active_work_tab = 0;
            }
            s.mobile_sheet_open = true;
        }
    }

    // 2. Composer editor input & focus transition
    let comp_foc = ui.is_focused(s.composer_editor.id);
    if comp_foc && !s.composer_was_focused {
        s.composer_menu = ComposerMenu.None;
    }
    s.composer_was_focused = comp_foc;
    if comp_foc {
        s.process_composer_input(ui);
    }

    // 3. Global & focused-tab keyboard shortcuts
    s.handle_shortcuts(ui, base, comp_foc);

    // 4. Scrim dismissals (overlay click-outside)
    if ui.was_clicked(key(base, "cmp-pop-scrim")) {
        s.composer_menu = ComposerMenu.None;
    }
    if ui.was_clicked(key(base, "chat-opt-scrim")) {
        s.chat_menu_open = false;
    }
    if ui.was_clicked(key(base, "mobile-sheet-scrim")) || ui.was_clicked(key(base, "close-mobile-sheet")) {
        s.mobile_sheet_open = false;
    }

    // 5. Top bar & Chat options menu clicks
    if ui.was_clicked(key(base, "crumb-home")) {
        s.emit(AgentChatEvent.Navigate { label: buf64("Home") });
    }
    if ui.was_clicked(key(base, "chat-more")) {
        s.chat_menu_open = !s.chat_menu_open;
        s.composer_menu = ComposerMenu.None;
    }
    for ci in 0..4 {
        if ui.was_clicked(key_idx(base, "copt", ci)) {
            s.chat_menu_open = false;
            if ci == 1 {
                s.open_artifact("summer-launch");
                if is_mobile_panel { s.mobile_sheet_open = true; }
            } else if ci == 3 {
                s.set_empty(true);
            }
        }
    }

    // 6. Empty state CTA
    if ui.was_clicked(key(base, "empty-start-chat")) {
        s.set_empty(false);
        ui.set_focus(s.composer_editor.id, false);
        s.emit(AgentChatEvent.Navigate { label: buf64("New chat") });
    }

    // 7. Thread message interactions (worked folds, worker pills, artifact chips, copy/regen/feedback)
    for mi in 0..s.messages.len {
        if s.messages[mi].role != AgentChatRole.Assistant { continue; }
        if ui.was_clicked(key_idx(base, "worked", mi)) {
            s.messages[mi].reasoning_open = !s.messages[mi].reasoning_open;
        }
        for wi in 0..s.messages[mi].agents.len {
            if ui.was_clicked(key_idx2(base, "worker", mi, wi)) {
                for j in 0..s.messages[mi].agents.len {
                    s.messages[mi].agents[j].active = j == wi;
                }
                kui::app_shell_set_panel_open(s.shell, true);
                if is_mobile_panel { s.mobile_sheet_open = true; }
            }
        }
        for ai in 0..s.messages[mi].artifacts.len {
            if ui.was_clicked(key_idx2(base, "msg-art", mi, ai)) {
                let art_id = s.messages[mi].artifacts[ai].id;
                s.open_artifact(art_id);
                if is_mobile_panel { s.mobile_sheet_open = true; }
            }
        }
        if ui.was_clicked(key_idx(base, "act-copy", mi)) {
            var copy_buf: u8[..1024] = [];
            for pi in 0..s.messages[mi].paragraphs.len {
                if pi > 0 && copy_buf.len + 2 <= 1024 { copy_buf.append("\n\n"); }
                let rem = max(0, 1024 - copy_buf.len);
                let n = utf8_trunc(s.messages[mi].paragraphs[pi], rem);
                if n > 0 { copy_buf.append(s.messages[mi].paragraphs[pi][0..n]); }
            }
            let _ = kui::clipboard_write(ui, copy_buf);
            let mid = s.messages[mi].id;
            s.copied_msg_id = mid;
            s.emit(AgentChatEvent.CopyMessage { message_id: mid });
        }
        if ui.was_clicked(key_idx(base, "act-regen", mi)) {
            s.messages[mi].reasoning_open = false;
            let mid = s.messages[mi].id;
            s.emit(AgentChatEvent.Regenerate { message_id: mid });
        }
        if ui.was_clicked(key_idx(base, "act-up", mi)) {
            let mid = s.messages[mi].id;
            s.toggle_feedback(mid, AgentChatFeedback.Up);
        }
        if ui.was_clicked(key_idx(base, "act-down", mi)) {
            let mid = s.messages[mi].id;
            s.toggle_feedback(mid, AgentChatFeedback.Down);
        }
    }

    // 8. Composer controls, attachment chips, popovers, dictation, send/stop
    for ai in 0..s.attachments.len {
        if ui.was_clicked(key_idx(base, "rm-att", ai)) {
            var next_atts: u8[..32][..6] = [];
            for j in 0..s.attachments.len {
                if j != ai { next_atts.push(s.attachments[j]); }
            }
            s.attachments = next_atts;
            break;
        }
    }
    if ui.was_clicked(key(base, "cmp-plus")) {
        s.composer_menu = if s.composer_menu == ComposerMenu.Add { ComposerMenu.None } else { ComposerMenu.Add };
        s.chat_menu_open = false;
    }
    if ui.was_clicked(key(base, "cmp-approval")) {
        s.composer_menu = if s.composer_menu == ComposerMenu.Approval { ComposerMenu.None } else { ComposerMenu.Approval };
        s.chat_menu_open = false;
    }
    if ui.was_clicked(key(base, "cmp-model")) {
        s.composer_menu = if s.composer_menu == ComposerMenu.Model { ComposerMenu.None } else { ComposerMenu.Model };
        s.chat_menu_open = false;
    }

    let add_files: const u8[:][3] = ["brand-guide.md", "launch-budget.csv", "lookbook-swatch.png"];
    for idx in 0..3 {
        if ui.was_clicked(key_idx(base, "add-item", idx)) {
            let fname = buf32(add_files[idx]);
            var exists = false;
            for a in s.attachments { if a == fname { exists = true; break; } }
            if !exists && s.attachments.len < 6 {
                s.attachments.push(fname);
            }
            s.composer_menu = ComposerMenu.None;
        }
    }

    let appr_modes: ApprovalMode[3] = [ApprovalMode.RequestApproval, ApprovalMode.ApproveEdits, ApprovalMode.AutoRun];
    for idx in 0..3 {
        if ui.was_clicked(key_idx(base, "appr-opt", idx)) {
            s.approval_mode = appr_modes[idx];
            s.composer_menu = ComposerMenu.None;
            s.emit(AgentChatEvent.SelectApproval { mode: appr_modes[idx] });
        }
    }

    let mdl_names: const u8[:][4] = ["Auto", "Claude Sonnet 4.5", "GPT-5", "Gemini 2.5 Pro"];
    for idx in 0..4 {
        if ui.was_clicked(key_idx(base, "mdl-opt", idx)) {
            let chosen = buf32(mdl_names[idx]);
            s.active_model = chosen;
            s.composer_menu = ComposerMenu.None;
            s.emit(AgentChatEvent.SelectModel { model: chosen });
        }
    }

    if ui.was_clicked(key(base, "cmp-mic")) {
        s.dictating = true;
        s.composer_menu = ComposerMenu.None;
    }
    if ui.was_clicked(key(base, "voice-cancel")) {
        s.dictating = false;
    }
    if ui.was_clicked(key(base, "voice-commit")) {
        s.dictating = false;
        kui::set_text(s.composer_editor, "Focus the Story hook on breathable linen for warm summer evenings");
    }
    if ui.was_clicked(key(base, "cmp-stop")) {
        s.stop_generation();
    }
    if ui.was_clicked(key(base, "cmp-send")) {
        let val = buf256(s.composer_editor.value);
        if s.submit_prompt(val) {
            kui::set_text(s.composer_editor, "");
        }
    }

    // 9. Inspector tabs, brief controls, artifacts interactions
    for ti in 0..s.work_tabs.len {
        if ui.was_clicked(key_idx(base, "ptab-x", ti)) {
            s.close_work_tab(ti);
            break;
        }
        if ui.was_clicked(key_idx(base, "ptab", ti)) {
            s.active_work_tab = ti;
        }
    }
    if ui.was_clicked(key(base, "ptab-add")) || ui.was_clicked(key(base, "brief-new-tab")) {
        s.open_artifact("new-tab");
    }

    let brief_secs: BriefSection[3] = [BriefSection.Brief, BriefSection.Assets, BriefSection.Activity];
    for si in 0..3 {
        if ui.was_clicked(key_idx(base, "bseg", si)) {
            s.brief_section = brief_secs[si];
        }
    }

    let angles: SellingAngle[3] = [SellingAngle.DesireDriven, SellingAngle.ProblemSolution, SellingAngle.SocialProof];
    for ai in 0..3 {
        if ui.was_clicked(key_idx(base, "angle", ai)) {
            s.select_angle(angles[ai]);
        }
    }
    for i in 0..4 {
        if ui.was_clicked(key_idx(base, "aud", i)) {
            s.audience_selected[i] = !s.audience_selected[i];
        }
    }
    if ui.was_clicked(kui_ui::eid_hash(str(s.id_str, "-generate-ads-btn"))) {
        s.ads_generated = true;
        s.brief_section = BriefSection.Assets;
        let cnt = s.planned_ad_count();
        s.emit(AgentChatEvent.GenerateAds { angle: s.selling_angle, ad_count: cnt });
    }
    let brief_art_keys: const u8[:][3] = ["brand-guide.md", "launch-budget.csv", "product-photos"];
    for fi in 0..3 {
        if ui.was_clicked(key_idx(base, "brief-art", fi)) {
            s.open_artifact(brief_art_keys[fi]);
        }
    }

    // brand-guide.md checkboxes
    for ci in 0..3 {
        if ui.was_clicked(key_idx(base, "doc-chk", ci)) {
            s.doc_checks[ci] = !s.doc_checks[ci];
        }
    }

    // launch-budget.csv cell selection
    for ri in 0..4 {
        for ci in 0..4 {
            if ui.was_clicked(key_idx2(base, "bcell", ri, ci)) {
                s.budget_r = ri;
                s.budget_c = ci;
            }
        }
    }

    // product-photos Quick Look & folder selection
    if ui.was_clicked(kui_ui::eid_hash(str(s.id_str, "-ql-btn"))) {
        s.quick_look_open = !s.quick_look_open;
    }
    for fi in 0..4 {
        if ui.was_clicked(key_idx(base, "fd-row", fi)) {
            s.folder_selected = fi;
        }
    }

    // NewTab suggested launchers
    let sug_keys: const u8[:][4] = ["summer-launch", "brand-guide.md", "launch-budget.csv", "product-photos"];
    for si in 0..4 {
        if ui.was_clicked(key_idx(base, "sug", si)) {
            s.open_artifact(sug_keys[si]);
        }
    }

    // Remember last open composer menu for smooth exit transitions
    if s.composer_menu != ComposerMenu.None {
        s.last_composer_menu = s.composer_menu;
    }

    // Advance live streaming animation
    s.advance_stream(ui, reduced);
}

// --- Visual Sub-Components ---

fn render_blue_pixel_mark(ui: kui_ui::Ui&, p: kui::ProPalette) -> kui_ui::El {
    let dot_c = if p.dark { p.blue.opacity(0.86) } else { kgpui::hsla(214.0 / 360.0, 1.0, 0.44, 0.77) };
    let pattern: bool[9] = [true, true, true, true, false, true, true, true, false];
    var col = kui_ui::div(ui).size(15.0).flex_none().flex_col().justify_center().gap(1.5);
    for r in 0..3 {
        var row = kui_ui::div(ui).flex_row().items_center().justify_center().gap(1.5);
        for c in 0..3 {
            let on = pattern[r * 3 + c];
            row = row.child(kui_ui::div(ui).size(3.0).rounded(0.8).bg(if on { dot_c } else { dot_c.opacity(0.28) }));
        }
        col = col.child(row);
    }
    col
}

fn render_worker_glyph(ui: kui_ui::Ui&, worker_id: const u8[:], color: kgpui::Hsla) -> kui_ui::El {
    if worker_id == "campaign-manager" {
        return kui::pro_icon(ui, kui::ProIcon.Megaphone, 14.0, color);
    }
    if worker_id == "brand-research" {
        return kui_ui::svg_el(ui, SVG_RADAR_BRAND, 14.0, 24.0, color);
    }
    if worker_id == "creative-pipeline" {
        return kui_ui::svg_el(ui, SVG_PALETTE_PIPE, 14.0, 24.0, color);
    }
    if worker_id == "audience-research" {
        return kui::pro_icon(ui, kui::ProIcon.Users, 14.0, color);
    }
    kui_ui::svg_el(ui, SVG_BRAIN_ORCH, 14.0, 24.0, color)
}

fn render_artifact_glyph(ui: kui_ui::Ui&, kind: AgentArtifactKind, sz: f32, p: kui::ProPalette) -> kui_ui::El {
    match kind {
        Doc => kui_ui::svg_el(ui, SVG_FILE_DOC, sz, 12.0, p.blue),
        Sheet => kui_ui::svg_el(ui, SVG_FILE_SHEET, sz, 12.0, p.green),
        Folder => kui_ui::svg_el(ui, SVG_FILE_FOLDER, sz, 12.0, p.amber),
    }
}

fn render_file_chip(ui: kui_ui::Ui&, eid: u64, art: const AgentArtifactRef&, p: kui::ProPalette) -> kui_ui::El {
    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(art.name)
        .tab_index(0)
        .h(26.0)
        .pl(7.0)
        .pr(9.0)
        .rounded(6.0)
        .bg(p.chip)
        .hover_bg(p.chip_hover)
        .focus_ring(p.focus)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(6.0)
        .cursor_pointer()
        .child(render_artifact_glyph(ui, art.kind, 12.0, p))
        .child(kui_ui::text_el(ui, art.name).text_size(12.0).text_color(p.ink).whitespace_nowrap().truncate())
}

fn render_icon_btn_eid(
    ui: kui_ui::Ui&,
    eid: u64,
    label: const u8[:],
    icon: kui::ProIcon,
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
        .child(kui::pro_icon(ui, icon, max(13.0, size_px * 0.52), if active { p.ink } else { p.muted }))
}

fn render_empty_block(
    ui: kui_ui::Ui&,
    icon: kui::ProIcon,
    title: const u8[:],
    caption: const u8[:],
    has_cta: bool,
    cta_eid: u64,
    cta_label: const u8[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    var box = kui_ui::div(ui)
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
                .child(kui::pro_icon(ui, icon, 18.0, p.muted))
        )
        .child(kui_ui::text_el(ui, title).text_size(14.0).font_medium().text_color(p.ink))
        .child(kui_ui::text_el(ui, caption).max_w(320.0).text_size(13.0).line_height(19.0).text_color(p.muted).text_center());

    if has_cta {
        let hov_c = kui::pro_mix_color(p.primary, p.on_primary, 0.12);
        box = box.child(
            kui_ui::div(ui)
                .id_u64(cta_eid)
                .role(kgpui::Role.Button)
                .aria_label(cta_label)
                .tab_index(0)
                .mt(6.0)
                .h(32.0)
                .px_pad(14.0)
                .rounded(8.0)
                .bg(p.primary)
                .hover_bg(hov_c)
                .focus_ring(p.focus)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::text_el(ui, cta_label).text_size(13.0).font_medium().text_color(p.on_primary).whitespace_nowrap())
        );
    }
    box
}

fn render_thread_loading(ui: kui_ui::Ui&, phase: f32, max_bar: f32, p: kui::ProPalette) -> kui_ui::El {
    let w1 = min(320.0, max_bar);
    let w2 = min(420.0, max_bar);
    let w3 = min(290.0, max_bar);
    let w4 = min(400.0, max_bar);
    let w5 = min(240.0, max_bar);

    kui_ui::div(ui)
        .w_full()
        .max_w(680.0)
        .flex_col()
        .gap(22.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .justify_end()
                .child(
                    kui_ui::div(ui)
                        .px_pad(14.0)
                        .py_pad(10.0)
                        .rounded(12.0)
                        .bg(p.chip)
                        .child(kui::pro_skeleton_bar_shimmer(ui, min(96.0, max_bar), 14.0, 5.0, phase))
                )
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .items_start()
                .gap(14.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, w1, 14.0, 5.0, phase))
                .child(
                    kui_ui::div(ui)
                        .h(28.0)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, 15.0, 15.0, 4.0, phase))
                        .child(kui::pro_skeleton_bar_shimmer(ui, 112.0, 12.0, 4.0, phase))
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_col()
                        .gap(8.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, w2, 14.0, 5.0, phase))
                        .child(kui::pro_skeleton_bar_shimmer(ui, w3, 14.0, 5.0, phase))
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_col()
                        .gap(8.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, w4, 14.0, 5.0, phase))
                        .child(kui::pro_skeleton_bar_shimmer(ui, w5, 14.0, 5.0, phase))
                )
                .child(kui::pro_skeleton_bar_shimmer(ui, 86.0, 12.0, 4.0, phase))
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .flex_wrap()
                        .gap(6.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, 134.0, 30.0, 999.0, phase))
                        .child(kui::pro_skeleton_bar_shimmer(ui, 116.0, 30.0, 999.0, phase))
                        .child(kui::pro_skeleton_bar_shimmer(ui, 124.0, 30.0, 999.0, phase))
                        .child(kui::pro_skeleton_bar_shimmer(ui, 132.0, 30.0, 999.0, phase))
                )
        )
}

fn render_message(
    s: const AgentChatScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    mi: i64,
    user_max_w: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let msg = s.messages[mi];

    if msg.role == AgentChatRole.User {
        var bubble = kui_ui::div(ui)
            .max_w(user_max_w)
            .px_pad(14.0)
            .py_pad(8.0)
            .rounded(12.0)
            .bg(p.chip)
            .flex_col()
            .gap(4.0);
        for pi in 0..msg.paragraphs.len {
            bubble = bubble.child(
                kui_ui::text_el(ui, msg.paragraphs[pi])
                    .text_size(14.0)
                    .line_height(21.0)
                    .text_color(p.ink)
            );
        }
        return kui_ui::div(ui).w_full().flex_row().justify_end().child(bubble);
    }

    let is_streaming_this = s.streaming && s.stream_msg_id == msg.id;
    var char_budget: i64 = 100000;
    if is_streaming_this {
        var total_c: i64 = 0;
        for pi in 0..msg.paragraphs.len {
            total_c += count_utf8_chars(msg.paragraphs[pi]);
        }
        char_budget = max(1, ceil(total_c * s.stream_ratio) as i64);
    }

    var col = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_start()
        .gap(14.0);

    // First paragraph
    if msg.paragraphs.len > 0 {
        let p0_len = count_utf8_chars(msg.paragraphs[0]);
        let p0_txt = if is_streaming_this && char_budget < p0_len {
            slice_utf8_prefix(msg.paragraphs[0], char_budget)
        } else {
            msg.paragraphs[0]
        };
        if is_streaming_this {
            char_budget = max(0, char_budget - p0_len);
        }
        col = col.child(
            kui_ui::div(ui).w_full().child(
                kui_ui::text_el(ui, p0_txt)
                    .w_full()
                    .text_size(14.0)
                    .line_height(22.4)
                    .text_color(p.ink)
            )
        );
    }

    // Collapsible reasoning / worked duration section with spring pro_fold
    if msg.has_worked_label {
        let is_open = msg.reasoning_open;
        let has_steps = msg.steps.len > 0;
        var wbtn = kui_ui::div(ui)
            .id_u64(key_idx(base, "worked", mi))
            .role(kgpui::Role.Button)
            .aria_label(msg.worked_label)
            .expanded(is_open)
            .tab_index(0)
            .h(30.0)
            .ml(-6.0)
            .px_pad(6.0)
            .rounded(7.0)
            .hover_bg(p.hover)
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .gap(10.0)
            .cursor_pointer()
            .child(render_blue_pixel_mark(ui, p))
            .child(kui_ui::text_el(ui, msg.worked_label).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap());
        if has_steps {
            wbtn = wbtn.child(kui::pro_icon(ui, if is_open { kui::ProIcon.ChevronDown } else { kui::ProIcon.ChevronRight }, 12.0, p.faint));
        }

        var wsec = kui_ui::div(ui)
            .w_full()
            .mt(-4.0)
            .mb(-4.0)
            .flex_col()
            .items_start()
            .gap(4.0)
            .child(wbtn);

        let fold_key = kui_ui::eid_child(key(base, "worked-fold"), msg.id);
        let fold_amt = kui::pro_phase(ui, kui_ui::eid_child(fold_key, "phase"), is_open && has_steps, 0.24, 0.18);
        if fold_amt > 0.001 && has_steps {
            var list = kui_ui::div(ui)
                .w_full()
                .ml(7.0)
                .pl(12.0)
                .border_l_1()
                .border_color(p.line)
                .flex_col()
                .gap(4.0);
            for si in 0..msg.steps.len {
                let st = msg.steps[si];
                list = list.child(
                    kui_ui::div(ui)
                        .w_full()
                        .min_h(24.0)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(kui::pro_icon(
                            ui,
                            if st.done { kui::ProIcon.Check } else { kui::ProIcon.Clock },
                            12.0,
                            if st.done { p.green } else { p.amber },
                        ))
                        .child(kui_ui::text_el(ui, st.label).flex_1().min_w_0().truncate().text_size(12.5).text_color(p.text))
                        .child(kui_ui::text_el(ui, st.duration).flex_none().text_size(11.5).text_color(p.faint).whitespace_nowrap())
                );
            }
            let est_h = (msg.steps.len as f32) * 28.0;
            wsec = wsec.child(kui::pro_fold(ui, fold_key, fold_amt, est_h, list));
        }
        col = col.child(wsec);
    }

    // Remaining paragraphs
    for pi in 1..msg.paragraphs.len {
        if is_streaming_this && char_budget <= 0 { break; }
        let plen = count_utf8_chars(msg.paragraphs[pi]);
        let ptxt = if is_streaming_this && char_budget < plen {
            slice_utf8_prefix(msg.paragraphs[pi], char_budget)
        } else {
            msg.paragraphs[pi]
        };
        if is_streaming_this {
            char_budget = max(0, char_budget - plen);
        }
        col = col.child(
            kui_ui::div(ui).w_full().child(
                kui_ui::text_el(ui, ptxt)
                    .w_full()
                    .text_size(14.0)
                    .line_height(22.4)
                    .text_color(p.ink)
            )
        );
    }

    // Sub-agent status pills with sliding pro_pill_indicator
    if msg.agents.len > 0 {
        let surf_id = kui_ui::eid_child(key(base, "worker-pill"), msg.id);
        var act_wi: i64 = -1;
        for wi in 0..msg.agents.len {
            if msg.agents[wi].active { act_wi = wi; break; }
        }
        let act_eid = if act_wi >= 0 { key_idx2(base, "worker", mi, act_wi) } else { 0 };
        let pill_ready = act_wi >= 0
            && ui.bounds_of(surf_id).size.width >= 1.0
            && ui.bounds_of(act_eid).size.height >= 1.0;

        var pills = kui_ui::div(ui)
            .id_u64(surf_id)
            .relative()
            .w_full()
            .mt(-6.0)
            .flex_row()
            .flex_wrap()
            .gap(6.0);
        if act_wi >= 0 {
            pills = pills.child(kui::pro_pill_indicator(
                ui, surf_id, act_eid, 15.0, p.chip, kgpui::transparent_black(), false,
            ));
        }
        for wi in 0..msg.agents.len {
            let w = msg.agents[wi];
            let active = w.active;
            var pill = kui_ui::div(ui)
                .id_u64(key_idx2(base, "worker", mi, wi))
                .role(kgpui::Role.Button)
                .aria_label(w.label)
                .tab_index(0)
                .relative()
                .h(30.0)
                .pl(10.0)
                .pr(12.0)
                .rounded_full()
                .bg(if active && !pill_ready { p.chip } else { kgpui::transparent_black() })
                .focus_ring(p.focus)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(7.0)
                .cursor_pointer()
                .child(render_worker_glyph(ui, w.id, if active { p.ink } else { p.muted }))
                .child(kui_ui::text_el(ui, w.label).text_size(13.0).text_color(if active { p.ink } else { p.text }).whitespace_nowrap());
            if !active {
                pill = pill.border_1().border_color(p.line_strong).hover_bg(p.hover);
            }
            pills = pills.child(pill);
        }

        col = col
            .child(
                kui_ui::div(ui).pt(4.0).child(
                    kui_ui::text_el(ui, kui::tr(ui, "Agents working", "协作中的智能体"))
                        .text_size(12.5)
                        .text_color(p.muted)
                )
            )
            .child(pills);
    }

    // Artifact chips row
    if msg.artifacts.len > 0 {
        var files_row = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(6.0);
        for ai in 0..msg.artifacts.len {
            files_row = files_row.child(render_file_chip(ui, key_idx2(base, "msg-art", mi, ai), msg.artifacts[ai], p));
        }
        col = col.child(files_row);
    }

    // Copy / Regenerate / Feedback action bar
    let is_copied = s.copied_msg_id.len > 0 && s.copied_msg_id == msg.id;
    let is_up = msg.feedback == AgentChatFeedback.Up;
    let is_down = msg.feedback == AgentChatFeedback.Down;

    let actions = kui_ui::div(ui)
        .mt(-2.0)
        .ml(-4.0)
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(render_icon_btn_eid(
            ui,
            key_idx(base, "act-copy", mi),
            kui::tr(ui, "Copy response", "复制回复"),
            if is_copied { kui::ProIcon.Check } else { kui::ProIcon.Copy },
            26.0,
            is_copied,
            p,
        ))
        .child(render_icon_btn_eid(
            ui,
            key_idx(base, "act-regen", mi),
            kui::tr(ui, "Regenerate response", "重新生成"),
            kui::ProIcon.Refresh,
            26.0,
            false,
            p,
        ))
        .child(
            kui_ui::div(ui)
                .id_u64(key_idx(base, "act-up", mi))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Helpful response", "有帮助"))
                .tab_index(0)
                .size(26.0)
                .flex_none()
                .rounded(7.0)
                .bg(if is_up { p.chip } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui_ui::svg_el(ui, SVG_THUMB_UP, 14.0, 24.0, if is_up { p.green_ink } else { p.muted }))
        )
        .child(
            kui_ui::div(ui)
                .id_u64(key_idx(base, "act-down", mi))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Unhelpful response", "无帮助"))
                .tab_index(0)
                .size(26.0)
                .flex_none()
                .rounded(7.0)
                .bg(if is_down { p.chip } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui_ui::svg_el(ui, SVG_THUMB_DOWN, 14.0, 24.0, if is_down { p.red_ink } else { p.muted }))
        );

    col.child(actions)
}

fn composer_field_height(draft: const u8[:]) -> f32 {
    var nl_lines: i64 = 1;
    var chars: i64 = 0;
    var off: i64 = 0;
    while off < draft.len {
        if draft[off] == '\n' { nl_lines += 1; }
        let _, nxt = kui_ui::utf8_next(draft, off);
        off = nxt;
        chars += 1;
    }
    let wrap_lines = (chars / 62) + 1;
    let lines = min(7, max(2, max(nl_lines, wrap_lines)));
    lines * 20.0
}

fn render_model_lead(ui: kui_ui::Ui&, model: const u8[:], sz: f32, fallback_sparkles: bool, p: kui::ProPalette) -> kui_ui::El, bool {
    if model == "Claude Sonnet 4.5" {
        return kui::brand_mark_el(ui, kui::BrandMark.Claude, sz, p.ink), true;
    }
    if model == "GPT-5" {
        return kui::brand_mark_el(ui, kui::BrandMark.OpenAi, sz, p.ink), true;
    }
    if model == "Gemini 2.5 Pro" {
        return kui::brand_mark_el(ui, kui::BrandMark.Gemini, sz, p.ink), true;
    }
    if fallback_sparkles {
        return kui::pro_icon(ui, kui::ProIcon.Sparkles, sz, p.muted), true;
    }
    return kui_ui::div(ui), false;
}

fn render_composer(
    s: const AgentChatScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    narrow: bool,
    phase: f32,
    field_h: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let trimmed = trim_ws(s.composer_editor.value);
    let can_send = !s.loading && (trimmed.len > 0 || s.attachments.len > 0);

    var wrap = kui_ui::div(ui)
        .w_full()
        .max_w(744.0)
        .pt(8.0)
        .pb(if narrow { 10.0 } else { 24.0 })
        .px_pad(if narrow { 12.0 } else { 32.0 })
        .relative()
        .flex_col()
        .gap(8.0);

    // Route line: [avatar] Orchestrator  Routes each request
    wrap = wrap.child(
        kui_ui::div(ui)
            .w_full()
            .flex_row()
            .items_center()
            .gap(8.0)
            .child(
                kui_ui::div(ui)
                    .size(22.0)
                    .flex_none()
                    .rounded_full()
                    .bg(p.chip)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui_ui::svg_el(ui, SVG_BRAIN_ORCH, 12.0, 24.0, p.ink))
            )
            .child(kui_ui::text_el(ui, kui::tr(ui, "Orchestrator", "编排器")).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
            .child(kui_ui::text_el(ui, kui::tr(ui, "Routes each request", "按需路由每条请求")).text_size(13.0).text_color(p.muted).truncate())
    );

    // Attachment pills with spring pro_fold
    let att_fold_id = key(base, "cmp-att-fold");
    let att_amt = kui::pro_phase(ui, kui_ui::eid_child(att_fold_id, "phase"), s.attachments.len > 0, 0.22, 0.16);
    if att_amt > 0.001 && s.attachments.len > 0 {
        var att_row = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(6.0);
        for ai in 0..s.attachments.len {
            att_row = att_row.child(
                kui_ui::div(ui)
                    .h(26.0)
                    .pl(8.0)
                    .pr(5.0)
                    .rounded(7.0)
                    .bg(p.chip)
                    .border_1()
                    .border_color(p.line)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Paperclip, 12.0, p.muted))
                    .child(kui_ui::text_el(ui, s.attachments[ai]).text_size(12.0).text_color(p.ink).whitespace_nowrap())
                    .child(
                        kui_ui::div(ui)
                            .id_u64(key_idx(base, "rm-att", ai))
                            .role(kgpui::Role.Button)
                            .aria_label(kui::tr(ui, "Remove attachment", "移除附件"))
                            .tab_index(0)
                            .size(18.0)
                            .flex_none()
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
        wrap = wrap.child(kui::pro_fold(ui, att_fold_id, att_amt, 32.0, att_row));
    }

    // Left toolbar: '+' add + approval mode picker
    let appr_open = s.composer_menu == ComposerMenu.Approval;
    var appr_btn = kui_ui::div(ui)
        .id_u64(key(base, "cmp-approval"))
        .role(kgpui::Role.Button)
        .aria_label(approval_mode_label(ui, s.approval_mode))
        .expanded(appr_open)
        .tab_index(0)
        .h(28.0)
        .pl(8.0)
        .pr(10.0)
        .rounded(8.0)
        .bg(if appr_open { p.hover } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(6.0)
        .cursor_pointer()
        .child(kui_ui::svg_el(ui, SVG_HAND_APPROVAL, 15.0, 68.155, p.muted));
    if !narrow {
        appr_btn = appr_btn.child(
            kui_ui::text_el(ui, approval_mode_label(ui, s.approval_mode))
                .text_size(13.0)
                .text_color(p.muted)
                .whitespace_nowrap()
        );
    }

    let left_tools = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(4.0)
        .child(render_icon_btn_eid(
            ui,
            key(base, "cmp-plus"),
            kui::tr(ui, "Add to the chat", "添加到对话"),
            kui::ProIcon.Plus,
            28.0,
            s.composer_menu == ComposerMenu.Add,
            p,
        ))
        .child(appr_btn);

    // Right toolbar: either 7-bar voice dictation OR model picker + mic + send/stop
    var right_tools = kui_ui::div(ui).flex_row().items_center();
    if s.dictating {
        var wave = kui_ui::div(ui).mr(4.0).h(20.0).flex_row().items_center().gap(3.0);
        for i in 0..7 {
            let h_bar: f32 = 5.0 + 11.0 * abs(sin((phase as f64) * TAU + i * 0.7)) as f32;
            wave = wave.child(kui_ui::div(ui).w(2.0).h(h_bar).rounded(1.0).bg(p.blue));
        }
        right_tools = right_tools
            .gap(6.0)
            .child(wave)
            .child(render_icon_btn_eid(
                ui,
                key(base, "voice-cancel"),
                kui::tr(ui, "Cancel dictation", "取消语音输入"),
                kui::ProIcon.Close,
                28.0,
                false,
                p,
            ))
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "voice-commit"))
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Finish dictation", "完成语音输入"))
                    .tab_index(0)
                    .size(28.0)
                    .flex_none()
                    .rounded(8.0)
                    .bg(p.primary)
                    .focus_ring(p.focus)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 15.0, p.on_primary))
            );
    } else {
        let mdl_open = s.composer_menu == ComposerMenu.Model;
        let lead_el, has_lead = render_model_lead(ui, s.active_model, 13.0, false, p);
        var mdl_btn = kui_ui::div(ui)
            .id_u64(key(base, "cmp-model"))
            .role(kgpui::Role.Button)
            .aria_label(s.active_model)
            .expanded(mdl_open)
            .tab_index(0)
            .h(28.0)
            .pl(8.0)
            .pr(6.0)
            .rounded(8.0)
            .bg(if mdl_open { p.hover } else { kgpui::transparent_black() })
            .hover_bg(p.hover)
            .focus_ring(p.focus)
            .flex_none()
            .flex_row()
            .items_center()
            .gap(5.0)
            .cursor_pointer();
        if has_lead { mdl_btn = mdl_btn.child(lead_el); }
        mdl_btn = mdl_btn
            .child(kui_ui::text_el(ui, s.active_model).max_w(136.0).truncate().text_size(13.0).text_color(p.ink).whitespace_nowrap())
            .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 13.0, p.muted));

        let submit_btn = if s.streaming {
            kui_ui::div(ui)
                .id_u64(key(base, "cmp-stop"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Stop response", "停止生成"))
                .tab_index(0)
                .size(28.0)
                .ml(2.0)
                .flex_none()
                .rounded(8.0)
                .bg(p.chip_hover)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui_ui::div(ui).size(9.0).rounded(2.0).bg(p.ink))
        } else {
            var sbtn = kui_ui::div(ui)
                .id_u64(key(base, "cmp-send"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Send message", "发送消息"))
                .tab_index(0)
                .size(28.0)
                .ml(2.0)
                .flex_none()
                .rounded(8.0)
                .bg(if can_send { p.primary } else { p.chip })
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 16.0, if can_send { p.on_primary } else { p.faint }));
            if can_send { sbtn = sbtn.cursor_pointer(); }
            sbtn
        };

        right_tools = right_tools
            .gap(4.0)
            .child(mdl_btn)
            .child(render_icon_btn_eid(
                ui,
                key(base, "cmp-mic"),
                kui::tr(ui, "Dictate message", "语音输入"),
                kui::ProIcon.Mic,
                28.0,
                false,
                p,
            ))
            .child(submit_btn);
    }

    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { p.card };
    let ph = kui::tr(ui, "Ask anything or @ to add context", "输入问题，或输入 @ 添加上下文");
    let composer_card = kui_ui::div(ui)
        .w_full()
        .rounded(16.0)
        .bg(card_bg)
        .border_1()
        .border_color(p.line)
        .pt(14.0)
        .px_pad(10.0)
        .pb(10.0)
        .flex_col()
        .gap(14.0)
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
                    40.0,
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
        );

    wrap.child(composer_card)
}

fn render_composer_popover_overlay(
    s: const AgentChatScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    page_w: f32,
    narrow: bool,
    field_h: f32,
    p: kui::ProPalette,
) -> kui_ui::El, bool {
    let menu_open = s.composer_menu != ComposerMenu.None;
    let amt = kui::pro_phase(ui, key(base, "cmp-pop-pres"), menu_open, 0.18, 0.12);
    if !menu_open && amt <= 0.001 {
        return kui_ui::div(ui), false;
    }

    let menu = if menu_open { s.composer_menu } else { s.last_composer_menu };
    let align_end = menu == ComposerMenu.Model;
    let max_pop_w = max(180.0, page_w - 24.0);

    var pop = kui_ui::div(ui);
    match menu {
        Add => {
            let add_labels: const u8[:][3] = ["Attach brand-guide.md", "Attach launch-budget.csv", "Upload product photo"];
            let add_icons: kui::ProIcon[3] = [kui::ProIcon.Paperclip, kui::ProIcon.ClipboardDoc, kui::ProIcon.Upload];
            pop = kui_ui::div(ui)
                .w(min(240.0, max_pop_w))
                .p(5.0)
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line_strong)
                .shadow_md()
                .flex_col()
                .gap(2.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Add to the chat", "添加到对话")).px_pad(8.0).py_pad(4.0).text_size(11.5).text_color(p.faint));
            for idx in 0..3 {
                pop = pop.child(
                    kui_ui::div(ui)
                        .id_u64(key_idx(base, "add-item", idx))
                        .role(kgpui::Role.MenuItem)
                        .aria_label(add_labels[idx])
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
                        .child(kui_ui::text_el(ui, add_labels[idx]).text_size(12.5).text_color(p.ink).truncate())
                );
            }
        },
        Approval => {
            let surf_id = key(base, "cmp-appr-pill");
            let sel_idx = approval_mode_idx(s.approval_mode);
            let sel_eid = key_idx(base, "appr-opt", sel_idx);
            let pill_ready = ui.bounds_of(surf_id).size.width >= 1.0 && ui.bounds_of(sel_eid).size.height >= 1.0;
            let modes: ApprovalMode[3] = [ApprovalMode.RequestApproval, ApprovalMode.ApproveEdits, ApprovalMode.AutoRun];

            var list = kui_ui::div(ui)
                .id_u64(surf_id)
                .relative()
                .w_full()
                .flex_col()
                .gap(2.0)
                .child(kui::pro_pill_indicator(ui, surf_id, sel_eid, 7.0, p.chip, kgpui::transparent_black(), false));
            for idx in 0..3 {
                let sel = idx == sel_idx;
                let lbl = approval_mode_label(ui, modes[idx]);
                var row = kui_ui::div(ui)
                    .id_u64(key_idx(base, "appr-opt", idx))
                    .role(kgpui::Role.ListBoxOption)
                    .aria_label(lbl)
                    .selected(sel)
                    .tab_index(0)
                    .relative()
                    .w_full()
                    .h(30.0)
                    .px_pad(8.0)
                    .rounded(7.0)
                    .bg(if sel && !pill_ready { p.chip } else { kgpui::transparent_black() })
                    .focus_ring(p.focus)
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .cursor_pointer()
                    .child(kui_ui::text_el(ui, lbl).text_size(12.5).text_color(p.ink).truncate());
                if !sel { row = row.hover_bg(p.hover); }
                if sel { row = row.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)); }
                list = list.child(row);
            }

            pop = kui_ui::div(ui)
                .w(min(250.0, max_pop_w))
                .p(5.0)
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line_strong)
                .shadow_md()
                .flex_col()
                .gap(2.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "How should actions be approved?", "操作审批策略")).px_pad(8.0).py_pad(4.0).text_size(11.5).text_color(p.faint))
                .child(list);
        },
        _ => {
            // Model menu
            let surf_id = key(base, "cmp-mdl-pill");
            let m_names: const u8[:][4] = ["Auto", "Claude Sonnet 4.5", "GPT-5", "Gemini 2.5 Pro"];
            let m_descs: const u8[:][4] = ["Routes per sub-agent", "Best for copy & briefs", "Deep reasoning", "Long multimodal context"];
            var sel_idx: i64 = 0;
            for idx in 0..4 {
                if s.active_model == m_names[idx] { sel_idx = idx; break; }
            }
            let sel_eid = key_idx(base, "mdl-opt", sel_idx);
            let pill_ready = ui.bounds_of(surf_id).size.width >= 1.0 && ui.bounds_of(sel_eid).size.height >= 1.0;

            var list = kui_ui::div(ui)
                .id_u64(surf_id)
                .relative()
                .w_full()
                .flex_col()
                .gap(2.0)
                .child(kui::pro_pill_indicator(ui, surf_id, sel_eid, 7.0, p.chip, kgpui::transparent_black(), false));
            for idx in 0..4 {
                let sel = idx == sel_idx;
                let lead, _ = render_model_lead(ui, m_names[idx], 14.0, true, p);
                var row = kui_ui::div(ui)
                    .id_u64(key_idx(base, "mdl-opt", idx))
                    .role(kgpui::Role.ListBoxOption)
                    .aria_label(m_names[idx])
                    .selected(sel)
                    .tab_index(0)
                    .relative()
                    .w_full()
                    .py_pad(6.0)
                    .px_pad(8.0)
                    .rounded(7.0)
                    .bg(if sel && !pill_ready { p.chip } else { kgpui::transparent_black() })
                    .focus_ring(p.focus)
                    .flex_row()
                    .items_center()
                    .gap(9.0)
                    .cursor_pointer()
                    .child(lead)
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w_0()
                            .flex_col()
                            .child(
                                kui_ui::text_el(ui, m_names[idx])
                                    .text_size(12.5)
                                    .font_weight(if sel { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                                    .text_color(p.ink)
                                    .truncate()
                            )
                            .child(kui_ui::text_el(ui, m_descs[idx]).text_size(11.5).text_color(p.muted).truncate())
                    );
                if !sel { row = row.hover_bg(p.hover); }
                if sel { row = row.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)); }
                list = list.child(row);
            }

            pop = kui_ui::div(ui)
                .w(min(256.0, max_pop_w))
                .p(5.0)
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line_strong)
                .shadow_md()
                .flex_col()
                .gap(2.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Select a model", "选择模型")).px_pad(8.0).py_pad(4.0).text_size(11.5).text_color(p.faint))
                .child(list);
        },
    }

    let inner_w = min(page_w, 744.0);
    let side_pad: f32 = if narrow { 12.0 } else { 32.0 };
    let side_x: f32 = max(12.0, (page_w - inner_w) * 0.5 + side_pad);
    let pop_bottom: f32 = (if narrow { 10.0 } else { 24.0 }) + field_h + 76.0 - 5.0 * (1.0 - amt);

    let vtx = kui::pro_view_transition(ui, key(base, "cmp-pop-vtx"), composer_menu_idx(menu), pop);
    var card_wrap = kui_ui::div(ui)
        .absolute()
        .bottom(pop_bottom)
        .opacity(amt)
        .child(vtx);
    if align_end {
        card_wrap = card_wrap.right(side_x);
    } else {
        card_wrap = card_wrap.left(side_x);
    }
    if menu_open {
        card_wrap = card_wrap.id_u64(key(base, "cmp-pop-card"));
        ui.nodes[card_wrap.idx].style.stop_propagation = true;
    }

    var scrim = kui_ui::div(ui)
        .absolute()
        .overlay()
        .z_index(24)
        .inset_0()
        .child(card_wrap);
    if menu_open {
        scrim = scrim.id_u64(key(base, "cmp-pop-scrim"));
    }
    return scrim, true;
}

// --- Right-Hand Inspector Panel & Campaign Brief ---

fn render_brief_loading(ui: kui_ui::Ui&, phase: f32, p: kui::ProPalette) -> kui_ui::El {
    kui_ui::div(ui)
        .w_full()
        .p(12.0)
        .flex_col()
        .gap(16.0)
        .child(kui::pro_skeleton_bar_shimmer(ui, 280.0, 32.0, 10.0, phase))
        .child(
            kui_ui::div(ui)
                .w_full()
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line_strong)
                .p(12.0)
                .flex_row()
                .items_center()
                .gap(12.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 40.0, 40.0, 10.0, phase))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .flex_col()
                        .gap(6.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, 110.0, 13.0, 4.0, phase))
                        .child(kui::pro_skeleton_bar_shimmer(ui, 136.0, 11.0, 4.0, phase))
                )
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(8.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 84.0, 11.0, 4.0, phase))
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .rounded(12.0)
                        .bg(p.card)
                        .border_1()
                        .border_color(p.line_strong)
                        .p(12.0)
                        .flex_col()
                        .gap(12.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, 240.0, 28.0, 8.0, phase))
                        .child(kui::pro_skeleton_bar_shimmer(ui, 220.0, 28.0, 8.0, phase))
                        .child(kui::pro_skeleton_bar_shimmer(ui, 210.0, 28.0, 8.0, phase))
                )
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(8.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 72.0, 11.0, 4.0, phase))
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .rounded(12.0)
                        .bg(p.card)
                        .border_1()
                        .border_color(p.line_strong)
                        .p(12.0)
                        .flex_row()
                        .flex_wrap()
                        .gap(8.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, 88.0, 24.0, 999.0, phase))
                        .child(kui::pro_skeleton_bar_shimmer(ui, 56.0, 24.0, 999.0, phase))
                        .child(kui::pro_skeleton_bar_shimmer(ui, 96.0, 24.0, 999.0, phase))
                )
        )
}

fn render_brief_tab(s: AgentChatScreen&, ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El {
    // Segmented control: Brief | Assets | Activity with sliding pro_pill_indicator
    let seg_surf = key(base, "brief-seg-pill");
    let seg_idx = brief_section_idx(s.brief_section);
    let seg_sel_eid = key_idx(base, "bseg", seg_idx);
    let seg_pill_ready = ui.bounds_of(seg_surf).size.width >= 1.0 && ui.bounds_of(seg_sel_eid).size.height >= 1.0;

    let seg_labels: const u8[:][3] = [
        kui::tr(ui, "Brief", "简报"),
        kui::tr(ui, "Assets", "素材"),
        kui::tr(ui, "Activity", "动态"),
    ];
    var seg = kui_ui::div(ui)
        .id_u64(seg_surf)
        .relative()
        .w_full()
        .p(3.0)
        .rounded(10.0)
        .bg(p.chip)
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(kui::pro_pill_indicator(ui, seg_surf, seg_sel_eid, 7.0, p.card, p.line_soft, true));

    for si in 0..3 {
        let sel = si == seg_idx;
        var tab = kui_ui::div(ui)
            .id_u64(key_idx(base, "bseg", si))
            .role(kgpui::Role.Tab)
            .aria_label(seg_labels[si])
            .selected(sel)
            .tab_index(0)
            .relative()
            .flex_1()
            .h(26.0)
            .rounded(7.0)
            .bg(if sel && !seg_pill_ready { p.card } else { kgpui::transparent_black() })
            .focus_ring(p.focus)
            .cursor_pointer()
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui_ui::text_el(ui, seg_labels[si]).text_size(13.0).font_medium().text_color(if sel { p.ink } else { p.muted }).whitespace_nowrap());
        if sel && !seg_pill_ready {
            tab = tab.border_1().border_color(p.line_soft).shadow_sm();
        }
        seg = seg.child(tab);
    }

    if s.empty {
        let title = match s.brief_section {
            Brief => kui::tr(ui, "Campaign brief", "推广简报"),
            Assets => kui::tr(ui, "Generated assets", "生成素材"),
            Activity => kui::tr(ui, "Agent activity", "智能体动态"),
        };
        let desc = match s.brief_section {
            Brief => kui::tr(ui, "Product ranking, selling angles, audience segments, and channel specs appear here once a chat starts.", "开启对话后，畅销单品、卖点切入角、目标用户与渠道规格将显示在此处。"),
            Assets => kui::tr(ui, "Feed, Story, and Banner ad variations generated from your brief will show up here.", "基于简报生成的动态流、快拍与横幅广告稿将展示在此处。"),
            Activity => kui::tr(ui, "Every tool call, sync step, and sub-agent handoff is logged here in chronological order.", "每次工具调用、数据同步与子智能体交接都会按时间顺序记录在此。"),
        };
        return kui_ui::div(ui)
            .w_full()
            .p(12.0)
            .flex_col()
            .gap(18.0)
            .child(seg)
            .child(render_empty_block(ui, kui::ProIcon.Tasks, title, desc, false, 0, "", p));
    }

    var content = kui_ui::div(ui).w_full();
    match s.brief_section {
        Brief => {
            // 1. Product card
            let thumb_bg = if p.dark { kui_ui::rgb(0x3a3329) } else { kui_ui::rgb(0xefeada) };
            let thumb_fg = if p.dark { kui_ui::rgb(0xd9cda5) } else { kui_ui::rgb(0xb25e00) };
            let product_card = kui_ui::div(ui)
                .w_full()
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line_strong)
                .py_pad(10.0)
                .px_pad(12.0)
                .flex_row()
                .items_center()
                .gap(12.0)
                .child(
                    kui_ui::div(ui)
                        .size(40.0)
                        .flex_none()
                        .rounded(10.0)
                        .bg(thumb_bg)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui_ui::svg_el(ui, SVG_SHIRT_THUMB, 18.0, 24.0, thumb_fg))
                )
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .child(kui_ui::text_el(ui, "Linen Overshirt").text_size(13.0).line_height(20.0).font_medium().text_color(p.strong).truncate())
                        .child(kui_ui::text_el(ui, "$89 · 412 sold this month").text_size(12.0).line_height(17.0).text_color(p.muted).truncate())
                )
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .px_pad(8.0)
                        .py_pad(2.0)
                        .rounded_full()
                        .bg(p.green_soft)
                        .child(kui_ui::text_el(ui, "Bestseller").text_size(12.0).font_medium().text_color(p.green_ink).whitespace_nowrap())
                );

            // 2. Selling angle radio card with sliding pro_pill_indicator
            let angle_surf = key(base, "angle-radio-pill");
            let angle_idx = selling_angle_idx(s.selling_angle);
            let angle_sel_eid = key_idx(base, "angle", angle_idx);
            let angle_pill_ready = ui.bounds_of(angle_surf).size.width >= 1.0 && ui.bounds_of(angle_sel_eid).size.height >= 1.0;
            let off_bar = if p.dark { kui_ui::rgb(0x3a3a3f) } else { kui_ui::rgb(0xd9d9d9) };
            let angles: SellingAngle[3] = [SellingAngle.DesireDriven, SellingAngle.ProblemSolution, SellingAngle.SocialProof];

            var angle_card = kui_ui::div(ui)
                .id_u64(angle_surf)
                .relative()
                .w_full()
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line_strong)
                .p(4.0)
                .flex_col()
                .gap(2.0)
                .child(kui::pro_pill_indicator(ui, angle_surf, angle_sel_eid, 10.0, p.chip, kgpui::transparent_black(), false));

            for ai in 0..3 {
                let ang = angles[ai];
                let checked = ai == angle_idx;
                let bars_on = selling_angle_signal_bars(ang);
                var signal = kui_ui::div(ui).h(11.0).flex_none().flex_row().items_end().gap(2.0);
                let bhs: f32[3] = [5.0, 8.0, 11.0];
                for bi in 0..3 {
                    signal = signal.child(kui_ui::div(ui).w(3.0).h(bhs[bi]).rounded(1.0).bg(if bi < bars_on { p.green_ink } else { off_bar }));
                }
                let radio = if checked {
                    kui_ui::div(ui)
                        .size(14.0)
                        .flex_none()
                        .rounded_full()
                        .bg(p.ink)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui_ui::div(ui).size(6.0).rounded_full().bg(p.card))
                } else {
                    kui_ui::div(ui).size(14.0).flex_none().rounded_full().border_1().border_color(p.line_strong)
                };
                var arow = kui_ui::div(ui)
                    .id_u64(key_idx(base, "angle", ai))
                    .role(kgpui::Role.RadioButton)
                    .aria_label(selling_angle_label(ang))
                    .checked(checked)
                    .tab_index(0)
                    .relative()
                    .w_full()
                    .min_h(46.0)
                    .px_pad(8.0)
                    .rounded(10.0)
                    .bg(if checked && !angle_pill_ready { p.chip } else { kgpui::transparent_black() })
                    .focus_ring(p.focus)
                    .flex_row()
                    .items_center()
                    .gap(10.0)
                    .cursor_pointer()
                    .child(radio)
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w_0()
                            .flex_col()
                            .child(kui_ui::text_el(ui, selling_angle_label(ang)).text_size(13.0).line_height(18.0).font_medium().text_color(if checked { p.ink } else { p.text }).truncate())
                            .child(kui_ui::text_el(ui, selling_angle_subtitle(ang)).text_size(12.0).line_height(17.0).text_color(p.faint).truncate())
                    )
                    .child(signal);
                if !checked { arow = arow.hover_bg(p.hover); }
                angle_card = angle_card.child(arow);
            }

            // 3. Audience pills
            let audiences: const u8[:][4] = ["Women 25–34", "Urban", "Warm climates", "Linen & natural fabrics"];
            var aud_wrap = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(8.0);
            for i in 0..4 {
                let on = s.audience_selected[i];
                var pill = kui_ui::div(ui)
                    .id_u64(key_idx(base, "aud", i))
                    .role(kgpui::Role.Button)
                    .aria_label(audiences[i])
                    .tab_index(0)
                    .px_pad(10.0)
                    .py_pad(4.0)
                    .rounded_full()
                    .border_1()
                    .border_color(if on { p.line_strong } else { p.line })
                    .hover_bg(p.hover)
                    .focus_ring(p.focus)
                    .cursor_pointer()
                    .child(kui_ui::text_el(ui, audiences[i]).text_size(12.5).text_color(if on { p.text } else { p.faint }).whitespace_nowrap());
                if !on { pill = pill.opacity(0.55); }
                aud_wrap = aud_wrap.child(pill);
            }

            // 4. Channels card with pro_switch_aria (built before go_bar so ad_count updates on the exact same frame!)
            let ch_svgs: const u8[:][3] = [SVG_CH_INSTAGRAM, SVG_CH_TIKTOK, SVG_CH_FACEBOOK];
            var ch_card = kui_ui::div(ui)
                .w_full()
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line_strong)
                .py_pad(4.0)
                .px_pad(12.0)
                .flex_col();
            for ci in 0..3 {
                let prev_en = s.channels[ci].enabled;
                let sw_id = str(s.id_str, "-ch-sw-", ci);
                let sw_el, next_en = kui::pro_switch_aria(ui, sw_id, prev_en, s.channels[ci].name, 34.0, 20.0, false);
                if next_en != prev_en {
                    let cid = s.channels[ci].id;
                    s.toggle_channel(cid);
                }
                var crow = kui_ui::div(ui)
                    .w_full()
                    .min_h(46.0)
                    .flex_row()
                    .items_center()
                    .gap(11.0)
                    .child(kui_ui::svg_el(ui, ch_svgs[ci], 16.0, 24.0, p.muted))
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w_0()
                            .flex_col()
                            .child(kui_ui::text_el(ui, s.channels[ci].name).text_size(13.0).font_medium().text_color(p.ink))
                            .child(kui_ui::text_el(ui, s.channels[ci].subtitle).text_size(12.0).text_color(p.muted))
                    )
                    .child(sw_el);
                if ci > 0 { crow = crow.border_t_1().border_color(p.line_soft); }
                ch_card = ch_card.child(crow);
            }

            // 5. Go bar ("6 ads" · "~2 min" · Generate ads)
            let ad_count = s.planned_ad_count();
            let gen_lbl = if s.ads_generated { kui::tr(ui, "View assets", "查看素材") } else { kui::tr(ui, "Generate ads", "生成广告") };
            let gen_btn, _ = kui::pro_btn(ui, str(s.id_str, "-generate-ads-btn"), gen_lbl, kui::ProBtnStyle.Primary, 28.0);
            let go_bar = kui_ui::div(ui)
                .w_full()
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line_strong)
                .py_pad(8.0)
                .pl(12.0)
                .pr(10.0)
                .flex_row()
                .flex_wrap()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .child(
                            kui_ui::div(ui)
                                .flex_none()
                                .px_pad(9.0)
                                .py_pad(3.0)
                                .rounded_full()
                                .border_1()
                                .border_color(p.line_strong)
                                .child(kui_ui::text_el(ui, str(ad_count, " ", kui::tr(ui, "ads", "组广告"))).text_size(12.0).font_medium().text_color(p.text).whitespace_nowrap())
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_none()
                                .px_pad(9.0)
                                .py_pad(3.0)
                                .rounded_full()
                                .border_1()
                                .border_color(p.line_strong)
                                .child(kui_ui::text_el(ui, "~2 min").text_size(12.0).font_medium().text_color(p.text).whitespace_nowrap())
                        )
                )
                .child(gen_btn.flex_none());

            // 6. Palette & Formats card
            let sw_names: const u8[:][4] = ["Sand", "Olive", "Off-white", "Ink"];
            let sw_cols: kgpui::Hsla[4] = [kui_ui::rgb(0xe7dec8), kui_ui::rgb(0xe5ad19), kui_ui::rgb(0xf5f4ee), kui_ui::rgb(0x1f1f23)];
            var sw_row = kui_ui::div(ui).flex_row().flex_wrap().gap(14.0);
            for i in 0..4 {
                sw_row = sw_row.child(
                    kui_ui::div(ui)
                        .flex_col()
                        .items_center()
                        .gap(6.0)
                        .child(kui_ui::div(ui).size(22.0).rounded_full().bg(sw_cols[i]).border_1().border_color(p.line_strong))
                        .child(kui_ui::text_el(ui, sw_names[i]).text_size(12.0).text_color(p.muted))
                );
            }
            let palette_card = kui_ui::div(ui)
                .w_full()
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line_strong)
                .p(12.0)
                .flex_col()
                .gap(16.0)
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(10.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Palette", "配色")).text_size(12.0).font_medium().text_color(p.muted))
                        .child(sw_row)
                )
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(10.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Formats", "版式规格")).text_size(12.0).font_medium().text_color(p.muted))
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .items_end()
                                .gap(16.0)
                                .child(
                                    kui_ui::div(ui).min_h(44.0).flex_col().items_center().justify_end().gap(6.0)
                                        .child(kui_ui::div(ui).w(20.0).h(20.0).rounded(4.0).border_1().border_color(p.faint))
                                        .child(kui_ui::text_el(ui, "Feed").text_size(12.0).text_color(p.muted))
                                )
                                .child(
                                    kui_ui::div(ui).min_h(44.0).flex_col().items_center().justify_end().gap(6.0)
                                        .child(kui_ui::div(ui).w(14.0).h(24.0).rounded(4.0).border_1().border_color(p.faint))
                                        .child(kui_ui::text_el(ui, "Story").text_size(12.0).text_color(p.muted))
                                )
                                .child(
                                    kui_ui::div(ui).min_h(44.0).flex_col().items_center().justify_end().gap(6.0)
                                        .child(kui_ui::div(ui).w(28.0).h(16.0).rounded(4.0).border_1().border_color(p.faint))
                                        .child(kui_ui::text_el(ui, "Banner").text_size(12.0).text_color(p.muted))
                                )
                        )
                );

            // 7. Details card
            let details_card = kui_ui::div(ui)
                .w_full()
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line_strong)
                .p(12.0)
                .flex_col()
                .gap(10.0)
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(12.0)
                        .child(kui_ui::div(ui).flex_row().items_center().gap(8.0).child(kui::pro_icon(ui, kui::ProIcon.Calendar, 14.0, p.muted)).child(kui_ui::text_el(ui, kui::tr(ui, "Launch window", "投放周期")).text_size(13.0).text_color(p.muted)))
                        .child(kui_ui::text_el(ui, "May 12 – Jun 9").text_size(13.0).font_medium().text_color(p.ink))
                )
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(12.0)
                        .child(kui_ui::div(ui).flex_row().items_center().gap(8.0).child(kui::pro_icon(ui, kui::ProIcon.Coins, 14.0, p.muted)).child(kui_ui::text_el(ui, kui::tr(ui, "Daily budget", "日预算")).text_size(13.0).text_color(p.muted)))
                        .child(kui_ui::text_el(ui, "$450 / day").text_size(13.0).font_medium().text_color(p.ink))
                )
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(12.0)
                        .child(kui_ui::div(ui).flex_row().items_center().gap(8.0).child(kui_ui::svg_el(ui, SVG_MAP_PIN, 14.0, 24.0, p.muted)).child(kui_ui::text_el(ui, kui::tr(ui, "Markets", "目标市场")).text_size(13.0).text_color(p.muted)))
                        .child(kui_ui::text_el(ui, "US, UK, AU").text_size(13.0).font_medium().text_color(p.ink))
                );

            // 8. Files section (artifact chips + 22px '+' New tab button)
            let b_files: AgentArtifactRef[3] = [
                artifact_ref("brand-guide.md", "brand-guide.md", AgentArtifactKind.Doc),
                artifact_ref("launch-budget.csv", "launch-budget.csv", AgentArtifactKind.Sheet),
                artifact_ref("product-photos", "product-photos", AgentArtifactKind.Folder),
            ];
            var files_wrap = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(6.0);
            for fi in 0..3 {
                files_wrap = files_wrap.child(render_file_chip(ui, key_idx(base, "brief-art", fi), b_files[fi], p));
            }
            let files_section = kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .px_pad(4.0)
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Files", "关联文件")).text_size(12.0).font_medium().text_color(p.muted))
                        .child(render_icon_btn_eid(
                            ui,
                            key(base, "brief-new-tab"),
                            kui::tr(ui, "New tab", "新标签页"),
                            kui::ProIcon.Plus,
                            22.0,
                            false,
                            p,
                        ))
                )
                .child(files_wrap);

            content = kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(16.0)
                .child(product_card)
                .child(
                    kui_ui::div(ui).w_full().flex_col().gap(8.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Selling angle", "核心卖点切入角")).px_pad(4.0).text_size(12.0).font_medium().text_color(p.muted))
                        .child(angle_card)
                )
                .child(
                    kui_ui::div(ui).w_full().flex_col().gap(8.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Audience", "目标用户")).px_pad(4.0).text_size(12.0).font_medium().text_color(p.muted))
                        .child(kui_ui::div(ui).w_full().rounded(12.0).bg(p.card).border_1().border_color(p.line_strong).p(12.0).child(aud_wrap))
                )
                .child(go_bar)
                .child(
                    kui_ui::div(ui).w_full().flex_col().gap(8.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Channels", "投放渠道")).px_pad(4.0).text_size(12.0).font_medium().text_color(p.muted))
                        .child(ch_card)
                )
                .child(palette_card)
                .child(
                    kui_ui::div(ui).w_full().flex_col().gap(8.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Details", "投放详情")).px_pad(4.0).text_size(12.0).font_medium().text_color(p.muted))
                        .child(details_card)
                )
                .child(files_section);
        },
        Assets => {
            let h0 = match s.selling_angle { ProblemSolution => "Zero itch. Pure airflow above 80°F.", SocialProof => "412 sold this month · 4.9★ rated.", DesireDriven => "The first warm evening, dressed." };
            let h1 = match s.selling_angle { ProblemSolution => "Ditch heavy twill for washed linen.", SocialProof => "\"The only summer layer I pack.\"", DesireDriven => "Airy 170 gsm linen that catches the breeze." };
            let h2 = match s.selling_angle { ProblemSolution => "Stays cool on the commute.", SocialProof => "Back in Sand & Olive — #1 bestseller.", DesireDriven => "Unbuttoned at 7 PM — Linen Overshirt." };
            let h3 = match s.selling_angle { ProblemSolution => "Pre-washed weave, soft from day one.", SocialProof => "Verified summer staple across 400+ orders.", DesireDriven => "Cut relaxed for golden-hour layering." };
            let heads: const u8[:][4] = [h0, h1, h2, h3];
            let chs: const u8[:][4] = ["IG Feed", "TikTok", "IG Story", "Feed"];
            let rats: const u8[:][4] = ["1:1", "9:16", "9:16", "4:5"];
            let bgs: kgpui::Hsla[4] = [kui_ui::rgb(0xe7dec8), kui_ui::rgb(0x2c2820), kui_ui::rgb(0xdccaa5), kui_ui::rgb(0x3b3526)];
            let fgs: kgpui::Hsla[4] = [kui_ui::rgb(0x1e1b16), kui_ui::rgb(0xf5f0e2), kui_ui::rgb(0x1c1914), kui_ui::rgb(0xf2ebd9)];

            var rows = kui_ui::div(ui).w_full().flex_col().gap(12.0);
            for ri in 0..2 {
                var row = kui_ui::div(ui).w_full().flex_row().gap(10.0);
                for ci in 0..2 {
                    let idx = ri * 2 + ci;
                    row = row.child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w_0()
                            .flex_col()
                            .gap(6.0)
                            .child(
                                kui_ui::div(ui)
                                    .w_full()
                                    .h(116.0)
                                    .p(11.0)
                                    .rounded(12.0)
                                    .bg(bgs[idx])
                                    .border_1()
                                    .border_color(p.line)
                                    .flex_col()
                                    .justify_between()
                                    .child(kui_ui::text_el(ui, heads[idx]).text_size(14.0).line_height(17.5).font_medium().text_color(fgs[idx]))
                                    .child(kui_ui::text_el(ui, "Acme · $89").text_size(11.0).text_color(fgs[idx].opacity(0.7)))
                            )
                            .child(
                                kui_ui::div(ui)
                                    .w_full()
                                    .flex_row()
                                    .items_center()
                                    .justify_between()
                                    .child(kui_ui::text_el(ui, chs[idx]).text_size(12.0).font_medium().text_color(p.ink))
                                    .child(kui_ui::text_el(ui, rats[idx]).text_size(12.0).text_color(p.muted))
                            )
                    );
                }
                rows = rows.child(row);
            }
            content = rows;
        },
        Activity => {
            let ev_icons: kui::ProIcon[4] = [kui::ProIcon.Megaphone, kui::ProIcon.Sparkles, kui::ProIcon.Users, kui::ProIcon.Database];
            let ev_txts: const u8[:][4] = [
                "Campaign manager drafted brief from Linen Overshirt",
                "Creative direction aligned Sand & Olive swatches",
                "Audience research matched warm-climate segment",
                "Shopify sync imported 412 orders for Q3 launch",
            ];
            let ev_when: const u8[:][4] = ["Just now", "1m ago", "2m ago", "3m ago"];
            var card = kui_ui::div(ui)
                .w_full()
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line_strong)
                .pt(14.0)
                .px_pad(12.0)
                .pb(4.0)
                .flex_col();
            for ei in 0..4 {
                var item = kui_ui::div(ui)
                    .relative()
                    .w_full()
                    .pb(16.0)
                    .flex_row()
                    .items_start()
                    .gap(12.0);
                if ei + 1 < 4 {
                    item = item.child(
                        kui_ui::div(ui)
                            .id_u64(key_idx(base, "act-line", ei))
                            .absolute()
                            .left(13.0)
                            .top(28.0)
                            .bottom(2.0)
                            .w(1.0)
                            .bg(p.line)
                    );
                }
                item = item
                    .child(
                        kui_ui::div(ui)
                            .size(27.0)
                            .flex_none()
                            .rounded_full()
                            .border_1()
                            .border_color(p.line_strong)
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .child(kui::pro_icon(ui, ev_icons[ei], 13.0, p.muted))
                    )
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w_0()
                            .pt(2.0)
                            .flex_col()
                            .gap(2.0)
                            .child(kui_ui::text_el(ui, ev_txts[ei]).text_size(12.5).line_height(18.0).text_color(p.ink))
                            .child(kui_ui::text_el(ui, ev_when[ei]).text_size(11.5).text_color(p.faint))
                    );
                card = card.child(item);
            }
            content = card;
        },
    }

    let sec_vtx_key: i64 = if s.brief_section == BriefSection.Assets {
        10 + selling_angle_idx(s.selling_angle)
    } else {
        seg_idx
    };

    kui_ui::div(ui)
        .w_full()
        .p(12.0)
        .flex_col()
        .gap(16.0)
        .child(seg)
        .child(kui::pro_view_transition(ui, key(base, "brief-sec-vtx"), sec_vtx_key, content))
}

fn render_artifact_tab(s: AgentChatScreen&, ui: kui_ui::Ui&, base: u64, slot: WorkTabSlot, p: kui::ProPalette) -> kui_ui::El {
    match slot {
        Brief => render_brief_tab(s, ui, base, p),
        BrandGuide => {
            let checks: const u8[:][3] = [
                "Lead with tactile coolness & natural drape",
                "Keep headlines <= 7 words in sentence case",
                "Pair Sand (#E7DEC8) backgrounds with Ink typography",
            ];
            var chk_list = kui_ui::div(ui).w_full().flex_col().gap(6.0);
            for ci in 0..3 {
                let done = s.doc_checks[ci];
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

                var txt_wrap = kui_ui::div(ui)
                    .relative()
                    .flex_1()
                    .min_w_0()
                    .child(kui_ui::text_el(ui, checks[ci]).text_size(12.5).text_color(if done { p.muted } else { p.ink }));
                if done {
                    txt_wrap = txt_wrap.child(
                        kui_ui::div(ui)
                            .id_u64(key_idx(base, "doc-strike", ci))
                            .absolute()
                            .left(0.0)
                            .right(0.0)
                            .top(9.0)
                            .h(1.0)
                            .bg(p.muted)
                    );
                }

                chk_list = chk_list.child(
                    kui_ui::div(ui)
                        .id_u64(key_idx(base, "doc-chk", ci))
                        .role(kgpui::Role.CheckBox)
                        .aria_label(checks[ci])
                        .checked(done)
                        .tab_index(0)
                        .w_full()
                        .py_pad(3.0)
                        .px_pad(4.0)
                        .rounded(5.0)
                        .hover_bg(p.hover)
                        .focus_ring(p.focus)
                        .cursor_pointer()
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(box)
                        .child(txt_wrap)
                );
            }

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
                                .size(28.0)
                                .flex_none()
                                .rounded(7.0)
                                .bg(p.chip)
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .child(render_artifact_glyph(ui, AgentArtifactKind.Doc, 13.0, p))
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_col()
                                .child(kui_ui::text_el(ui, "brand-guide.md").text_size(13.0).font_medium().text_color(p.ink))
                                .child(kui_ui::text_el(ui, "Brand assets · Updated 12m ago").text_size(11.5).text_color(p.muted))
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .pt(8.0)
                        .border_t_1()
                        .border_color(p.line_soft)
                        .flex_col()
                        .gap(10.0)
                        .child(kui_ui::text_el(ui, "Summer Linen — Voice & Palette").text_size(15.0).font_medium().text_color(p.ink))
                        .child(kui_ui::text_el(ui, "Write like a friend recommending one well-made piece before a weekend trip. Avoid urgency countdowns or exclamation marks.").text_size(12.5).line_height(19.5).text_color(p.text))
                        .child(chk_list)
                )
        },
        LaunchBudget => {
            let cells: const u8[:][16] = [
                "Instagram", "$210", "52%", "3.4x",
                "TikTok", "$150", "33%", "3.1x",
                "Facebook", "$90", "15%", "2.6x",
                "Total", "$450", "100%", "3.2x",
            ];
            let col_letters: const u8[:][4] = ["A", "B", "C", "D"];
            let sr = min(3, max(0, s.budget_r));
            let sc = min(3, max(0, s.budget_c));
            let ref_str = str(col_letters[sc], sr + 2);
            let val_str = cells[sr * 4 + sc];

            var table = kui_ui::div(ui)
                .w_full()
                .rounded(8.0)
                .border_1()
                .border_color(p.line)
                .overflow_hidden()
                .flex_col()
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .h(26.0)
                        .bg(p.chip)
                        .px_pad(8.0)
                        .flex_row()
                        .items_center()
                        .child(kui_ui::div(ui).flex_1().child(kui_ui::text_el(ui, "Channel").text_size(11.5).font_medium().text_color(p.muted)))
                        .child(kui_ui::div(ui).flex_1().child(kui_ui::text_el(ui, "Daily").text_size(11.5).font_medium().text_color(p.muted)))
                        .child(kui_ui::div(ui).flex_1().child(kui_ui::text_el(ui, "Share").text_size(11.5).font_medium().text_color(p.muted)))
                        .child(kui_ui::div(ui).flex_1().child(kui_ui::text_el(ui, "ROAS").text_size(11.5).font_medium().text_color(p.muted)))
                );
            for ri in 0..4 {
                var trow = kui_ui::div(ui).w_full().h(28.0).border_t_1().border_color(p.line_soft).flex_row().items_center();
                for ci in 0..4 {
                    let is_sel = sr == ri && sc == ci;
                    var cell = kui_ui::div(ui)
                        .id_u64(key_idx2(base, "bcell", ri, ci))
                        .role(kgpui::Role.Cell)
                        .aria_label(cells[ri * 4 + ci])
                        .tab_index(0)
                        .flex_1()
                        .h_full()
                        .px_pad(8.0)
                        .focus_ring(p.focus)
                        .cursor_pointer()
                        .flex_row()
                        .items_center()
                        .child(
                            kui_ui::text_el(ui, cells[ri * 4 + ci])
                                .text_size(12.0)
                                .font_weight(if ri == 3 { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                                .text_color(p.ink)
                                .truncate()
                        );
                    if is_sel { cell = cell.bg(p.accent_soft).border_1().border_color(p.blue); }
                    trow = trow.child(cell);
                }
                table = table.child(trow);
            }

            kui_ui::div(ui)
                .w_full()
                .p(14.0)
                .flex_col()
                .gap(12.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(10.0)
                        .child(
                            kui_ui::div(ui)
                                .size(28.0)
                                .flex_none()
                                .rounded(7.0)
                                .bg(p.chip)
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .child(render_artifact_glyph(ui, AgentArtifactKind.Sheet, 13.0, p))
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_col()
                                .child(kui_ui::text_el(ui, "launch-budget.csv").text_size(13.0).font_medium().text_color(p.ink))
                                .child(kui_ui::text_el(ui, "Q3 Campaign · Just now").text_size(11.5).text_color(p.muted))
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .h(28.0)
                        .rounded(6.0)
                        .border_1()
                        .border_color(p.line_strong)
                        .flex_row()
                        .items_center()
                        .child(
                            kui_ui::div(ui)
                                .w(46.0)
                                .h_full()
                                .border_r_1()
                                .border_color(p.line_strong)
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .child(kui_ui::text_el(ui, ref_str).text_size(12.0).text_color(p.ink))
                        )
                        .child(
                            kui_ui::div(ui)
                                .w(24.0)
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .child(kui_ui::text_el(ui, "fx").text_size(12.0).text_color(p.faint))
                        )
                        .child(kui_ui::div(ui).px_pad(6.0).child(kui_ui::text_el(ui, val_str).text_size(12.0).text_color(p.ink)))
                )
                .child(table)
        },
        ProductPhotos => {
            let fnames: const u8[:][4] = [
                "overshirt-sand-front.jpg",
                "overshirt-olive-detail.jpg",
                "collar-weave-macro.png",
                "lookbook-warm-evening.jpg",
            ];
            let fsizes: const u8[:][4] = ["4.2 MB", "3.8 MB", "5.1 MB", "3.4 MB"];
            let fmods: const u8[:][4] = ["Today", "Today", "Yesterday", "May 4"];
            let sel = min(3, max(0, s.folder_selected));

            let ql_btn, _ = kui::pro_btn_icon(
                ui,
                str(s.id_str, "-ql-btn"),
                kui::ProIcon.Eye,
                kui::tr(ui, "Quick Look", "快速预览"),
                kui::ProBtnStyle.Secondary,
                28.0,
            );

            var col = kui_ui::div(ui)
                .w_full()
                .p(14.0)
                .flex_col()
                .gap(12.0)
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
                                .gap(10.0)
                                .child(
                                    kui_ui::div(ui)
                                        .size(28.0)
                                        .flex_none()
                                        .rounded(7.0)
                                        .bg(p.chip)
                                        .flex_row()
                                        .items_center()
                                        .justify_center()
                                        .child(render_artifact_glyph(ui, AgentArtifactKind.Folder, 13.0, p))
                                )
                                .child(
                                    kui_ui::div(ui)
                                        .flex_col()
                                        .child(kui_ui::text_el(ui, "product-photos").text_size(13.0).font_medium().text_color(p.ink))
                                        .child(kui_ui::text_el(ui, "4 items · 16.5 MB").text_size(11.5).text_color(p.muted))
                                )
                        )
                        .child(ql_btn)
                );

            // Quick Look preview card with pro_fold + pro_view_transition
            let ql_fold_id = key(base, "ql-photo-fold");
            let ql_amt = kui::pro_phase(ui, kui_ui::eid_child(ql_fold_id, "phase"), s.quick_look_open, 0.24, 0.18);
            if ql_amt > 0.001 {
                let ql_card = kui_ui::div(ui)
                    .w_full()
                    .rounded(10.0)
                    .bg(p.card)
                    .border_1()
                    .border_color(p.line_strong)
                    .p(12.0)
                    .flex_col()
                    .gap(8.0)
                    .child(
                        kui_ui::div(ui)
                            .w_full()
                            .h(96.0)
                            .rounded(8.0)
                            .bg(kui_ui::rgb(0xe7dec8))
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .child(kui_ui::svg_el(ui, SVG_SHIRT_THUMB, 34.0, 24.0, kui_ui::rgb(0x4a3d28)))
                    )
                    .child(
                        kui_ui::div(ui)
                            .w_full()
                            .flex_row()
                            .items_center()
                            .justify_between()
                            .child(kui_ui::text_el(ui, fnames[sel]).text_size(12.0).text_color(p.ink).truncate())
                            .child(kui_ui::text_el(ui, fsizes[sel]).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                    );
                let ql_vtx = kui::pro_view_transition(ui, key(base, "ql-photo-vtx"), sel, ql_card);
                col = col.child(kui::pro_fold(ui, ql_fold_id, ql_amt, 146.0, ql_vtx));
            }

            // Folder file list with sliding pro_pill_indicator
            let fd_surf = key(base, "fd-row-pill");
            let fd_sel_eid = key_idx(base, "fd-row", sel);
            let fd_pill_ready = ui.bounds_of(fd_surf).size.width >= 1.0 && ui.bounds_of(fd_sel_eid).size.height >= 1.0;

            var flist = kui_ui::div(ui)
                .id_u64(fd_surf)
                .relative()
                .w_full()
                .rounded(8.0)
                .border_1()
                .border_color(p.line)
                .overflow_hidden()
                .flex_col()
                .child(kui::pro_pill_indicator(ui, fd_surf, fd_sel_eid, 0.0, p.accent_soft, kgpui::transparent_black(), false));
            for fi in 0..4 {
                let is_sel = fi == sel;
                var row = kui_ui::div(ui)
                    .id_u64(key_idx(base, "fd-row", fi))
                    .role(kgpui::Role.ListBoxOption)
                    .aria_label(fnames[fi])
                    .selected(is_sel)
                    .tab_index(0)
                    .relative()
                    .w_full()
                    .h(32.0)
                    .px_pad(10.0)
                    .bg(if is_sel && !fd_pill_ready { p.accent_soft } else { kgpui::transparent_black() })
                    .focus_ring(p.focus)
                    .cursor_pointer()
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.PageDoc, 13.0, p.pink))
                    .child(kui_ui::text_el(ui, fnames[fi]).flex_1().min_w_0().truncate().text_size(12.5).text_color(p.ink))
                    .child(kui_ui::text_el(ui, str(fsizes[fi], " · ", fmods[fi])).text_size(11.5).text_color(p.muted).whitespace_nowrap());
                if fi > 0 { row = row.border_t_1().border_color(p.line_soft); }
                if !is_sel { row = row.hover_bg(p.hover); }
                flist = flist.child(row);
            }
            col.child(flist)
        },
        NewTab => {
            let sug_names: const u8[:][4] = ["Summer launch", "brand-guide.md", "launch-budget.csv", "product-photos"];
            let sug_metas: const u8[:][4] = ["Campaign brief", "Brand assets", "Channel sheet", "4 studio photos"];
            var card = kui_ui::div(ui)
                .w_full()
                .rounded(10.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .overflow_hidden()
                .flex_col();
            for si in 0..4 {
                var row = kui_ui::div(ui)
                    .id_u64(key_idx(base, "sug", si))
                    .role(kgpui::Role.Button)
                    .aria_label(sug_names[si])
                    .tab_index(0)
                    .w_full()
                    .h(38.0)
                    .px_pad(10.0)
                    .hover_bg(p.hover)
                    .focus_ring(p.focus)
                    .cursor_pointer()
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .child(kui_ui::text_el(ui, sug_names[si]).text_size(12.5).font_medium().text_color(p.ink))
                    .child(kui_ui::text_el(ui, sug_metas[si]).text_size(11.5).text_color(p.muted));
                if si > 0 { row = row.border_t_1().border_color(p.line_soft); }
                card = card.child(row);
            }
            kui_ui::div(ui)
                .w_full()
                .p(14.0)
                .flex_col()
                .gap(12.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Suggested", "推荐打开")).text_size(12.0).font_medium().text_color(p.faint))
                .child(card)
        },
    }
}

fn render_inspector_body(
    s: AgentChatScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El, const u8[:], kui::ProIcon {
    let active_slot = if s.active_work_tab >= 0 && s.active_work_tab < s.work_tabs.len {
        s.work_tabs[s.active_work_tab]
    } else {
        WorkTabSlot.Brief
    };
    let title = work_tab_title(ui, active_slot);
    let icon = work_tab_icon(active_slot);

    if s.loading {
        return render_brief_loading(ui, phase, p), title, icon;
    }

    var root = kui_ui::div(ui).w_full().flex_col();

    // Dynamic work-area tab strip (hidden when only 1 tab open, matching Rust agent_chat.rs:4219!)
    if s.work_tabs.len > 1 {
        let ptab_surf = key(base, "ptab-pill");
        let act_wrap_eid = key_idx(base, "ptab-wrap", s.active_work_tab);
        let ptab_ready = ui.bounds_of(ptab_surf).size.width >= 1.0 && ui.bounds_of(act_wrap_eid).size.height >= 1.0;

        var strip = kui_ui::div(ui)
            .id_u64(ptab_surf)
            .relative()
            .w_full()
            .px_pad(10.0)
            .py_pad(6.0)
            .border_b_1()
            .border_color(p.line_soft)
            .flex_row()
            .flex_wrap()
            .items_center()
            .gap(4.0)
            .child(kui::pro_pill_indicator(ui, ptab_surf, act_wrap_eid, 6.0, p.chip, kgpui::transparent_black(), false));

        for ti in 0..s.work_tabs.len {
            let slot = s.work_tabs[ti];
            let sel = ti == s.active_work_tab;
            let t_lbl = work_tab_title(ui, slot);
            var tab_wrap = kui_ui::div(ui)
                .id_u64(key_idx(base, "ptab-wrap", ti))
                .relative()
                .h(26.0)
                .pl(8.0)
                .pr(4.0)
                .rounded(6.0)
                .bg(if sel && !ptab_ready { p.chip } else { kgpui::transparent_black() })
                .flex_none()
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(key_idx(base, "ptab", ti))
                        .role(kgpui::Role.Tab)
                        .aria_label(t_lbl)
                        .selected(sel)
                        .tab_index(0)
                        .focus_ring(p.focus)
                        .cursor_pointer()
                        .child(
                            kui_ui::text_el(ui, t_lbl)
                                .text_size(12.0)
                                .font_weight(if sel { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                                .text_color(if sel { p.ink } else { p.muted })
                                .whitespace_nowrap()
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(key_idx(base, "ptab-x", ti))
                        .role(kgpui::Role.Button)
                        .aria_label(str("Close ", t_lbl))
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
            if !sel { tab_wrap = tab_wrap.hover_bg(p.hover); }
            strip = strip.child(tab_wrap);
        }

        strip = strip.child(render_icon_btn_eid(
            ui,
            key(base, "ptab-add"),
            kui::tr(ui, "New tab", "新标签页"),
            kui::ProIcon.Plus,
            24.0,
            false,
            p,
        ));
        root = root.child(strip);
    }

    let body_key: i64 = work_tab_idx(active_slot) * 4 + (if s.empty { 1 } else { 0 });
    let tab_body = render_artifact_tab(s, ui, base, active_slot, p);
    root = root.child(kui::pro_view_transition(ui, key(base, "ptab-body-vtx"), body_key, tab_body));
    return root, title, icon;
}

// --- Center Chat Page ---

fn render_page(s: AgentChatScreen&, ui: kui_ui::Ui&, base: u64, est_page_w: f32, phase: f32, p: kui::ProPalette) -> kui_ui::El {
    let page_id = key(base, "page");
    let measured = ui.bounds_of(page_id).size.width;
    let page_w = if measured > 10.0 { measured } else { est_page_w };
    s.measured_width = page_w;
    let narrow = page_w < 600.0;
    let panel_open = s.standalone || kui::app_shell_is_panel_open(s.shell);

    // Top bar: Home / Chat title / Chat options
    var crumbs = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .flex_row()
        .items_center()
        .gap(8.0);
    if !narrow {
        crumbs = crumbs
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "crumb-home"))
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Home", "首页"))
                    .tab_index(0)
                    .h(26.0)
                    .px_pad(4.0)
                    .rounded(6.0)
                    .hover_bg(p.hover)
                    .focus_ring(p.focus)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .gap(7.0)
                    .cursor_pointer()
                    .child(kui::pro_icon(ui, kui::ProIcon.NewChat, 15.0, p.muted))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Home", "首页")).text_size(13.0).text_color(p.muted).whitespace_nowrap())
            )
            .child(kui_ui::text_el(ui, "/").flex_none().text_size(13.0).text_color(p.faint));
    }
    if s.loading {
        crumbs = crumbs.child(kui::pro_skeleton_bar_shimmer(ui, 154.0, 13.0, 5.0, phase));
    } else {
        let title_txt: const u8[:] = if s.empty { kui::tr(ui, "New chat", "新建对话") } else { s.chat_title };
        crumbs = crumbs.child(
            kui_ui::text_el(ui, title_txt)
                .flex_shrink(1.0)
                .min_w_0()
                .truncate()
                .text_size(13.0)
                .font_medium()
                .text_color(p.ink)
        );
    }
    if !s.loading && !s.empty {
        crumbs = crumbs.child(render_icon_btn_eid(
            ui,
            key(base, "chat-more"),
            kui::tr(ui, "Chat options", "对话选项"),
            kui::ProIcon.MoreHorizontal,
            24.0,
            s.chat_menu_open,
            p,
        ));
    }

    let top_bar = kui_ui::div(ui)
        .w_full()
        .h(48.0)
        .flex_none()
        .pl(if narrow { 48.0 } else { 20.0 })
        .pr(if !panel_open { 52.0 } else { 12.0 })
        .flex_row()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(crumbs);

    // Thread body
    let thread_pad_x: f32 = if narrow { 16.0 } else { 32.0 };
    let inner_avail = max(140.0, min(680.0, page_w - thread_pad_x * 2.0));
    let user_max_w = max(140.0, inner_avail * 0.80);

    var thread_body = kui_ui::div(ui).w_full();
    if s.loading {
        thread_body = render_thread_loading(ui, phase, inner_avail, p);
    } else if s.empty {
        thread_body = kui_ui::div(ui)
            .w_full()
            .min_h(320.0)
            .flex_row()
            .items_center()
            .justify_center()
            .child(render_empty_block(
                ui,
                kui::ProIcon.Thread,
                kui::tr(ui, "No chats yet", "暂无对话"),
                kui::tr(ui, "Start a conversation with the orchestrator — sub-agents and the campaign brief fill in beside it.", "与编排助手开启对话——协作智能体与推广简报将在右侧实时联动生成。"),
                true,
                key(base, "empty-start-chat"),
                kui::tr(ui, "Start a chat", "开始对话"),
                p,
            ));
    } else {
        var col = kui_ui::div(ui)
            .w_full()
            .max_w(680.0)
            .flex_col()
            .gap(22.0);
        for mi in 0..s.messages.len {
            col = col.child(render_message(s, ui, base, mi, user_max_w, p));
        }
        thread_body = col;
    }

    let thread_scroll_id = key(base, "thread-scroll");
    if s.scroll_to_bottom_pending {
        ui.state_of(thread_scroll_id).scroll_y = 99999.0;
        s.scroll_to_bottom_pending = false;
    }

    let thread_vtx_key: i64 = (kui_ui::eid_hash(s.chat_title) as i64) * 4 + (if s.loading { 2 } else { 0 }) + (if s.empty { 1 } else { 0 });
    let thread_scroll = kui_ui::div(ui)
        .id_u64(thread_scroll_id)
        .flex_1()
        .min_h_0()
        .w_full()
        .overflow_y_scroll()
        .pt(if narrow { 20.0 } else { 32.0 })
        .px_pad(thread_pad_x)
        .pb(16.0)
        .flex_col()
        .child(
            kui::pro_view_transition(
                ui,
                key(base, "thread-body-vtx"),
                thread_vtx_key,
                kui_ui::div(ui).w_full().flex_col().items_center().child(thread_body),
            ).flex_none()
        );

    let field_h = composer_field_height(s.composer_editor.value);
    let composer_wrap = kui_ui::div(ui)
        .w_full()
        .flex_none()
        .flex_col()
        .items_center()
        .child(render_composer(s, ui, base, narrow, phase, field_h, p));

    var page = kui_ui::div(ui)
        .id_u64(page_id)
        .size_full()
        .min_h_0()
        .relative()
        .bg(p.panel)
        .overflow_hidden()
        .flex_col()
        .child(top_bar)
        .child(thread_scroll)
        .child(composer_wrap);

    // Floating composer popover overlay with pro_phase + click-outside scrim
    let cmp_pop_el, has_cmp_pop = render_composer_popover_overlay(s, ui, base, page_w, narrow, field_h, p);
    if has_cmp_pop {
        page = page.child(cmp_pop_el);
    }

    // Floating chat options popover with pro_phase + click-outside scrim
    let copt_amt = kui::pro_phase(ui, key(base, "chat-opt-pres"), s.chat_menu_open, 0.18, 0.12);
    if s.chat_menu_open || copt_amt > 0.001 {
        let copt_icons: kui::ProIcon[4] = [kui::ProIcon.Pin, kui::ProIcon.Tasks, kui::ProIcon.Copy, kui::ProIcon.Trash];
        let copt_labels: const u8[:][4] = [
            kui::tr(ui, "Pin conversation", "置顶对话"),
            kui::tr(ui, "Open brief", "打开简报"),
            kui::tr(ui, "Duplicate thread", "复制会话"),
            kui::tr(ui, "Clear messages", "清空消息"),
        ];
        var copt_card = kui_ui::div(ui)
            .absolute()
            .top(42.0 - 5.0 * (1.0 - copt_amt))
            .left(if narrow { min(140.0, max(12.0, page_w - 208.0)) } else { 180.0 })
            .opacity(copt_amt)
            .w(196.0)
            .p(5.0)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .shadow_md()
            .flex_col()
            .gap(2.0);
        if s.chat_menu_open {
            copt_card = copt_card.id_u64(key(base, "chat-opt-pop"));
            ui.nodes[copt_card.idx].style.stop_propagation = true;
        }
        for idx in 0..4 {
            let danger = idx == 3;
            copt_card = copt_card.child(
                kui_ui::div(ui)
                    .id_u64(key_idx(base, "copt", idx))
                    .role(kgpui::Role.MenuItem)
                    .aria_label(copt_labels[idx])
                    .tab_index(0)
                    .w_full()
                    .h(30.0)
                    .px_pad(8.0)
                    .rounded(7.0)
                    .hover_bg(if danger { p.red_soft } else { p.hover })
                    .focus_ring(p.focus)
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .cursor_pointer()
                    .child(kui::pro_icon(ui, copt_icons[idx], 14.0, if danger { p.red_ink } else { p.muted }))
                    .child(kui_ui::text_el(ui, copt_labels[idx]).text_size(12.5).text_color(if danger { p.red_ink } else { p.ink }).truncate())
            );
        }
        var copt_scrim = kui_ui::div(ui)
            .absolute()
            .overlay()
            .z_index(24)
            .inset_0()
            .child(copt_card);
        if s.chat_menu_open {
            copt_scrim = copt_scrim.id_u64(key(base, "chat-opt-scrim"));
        }
        page = page.child(copt_scrim);
    }

    // Mobile (< 860px) or standalone slide-over inspector sheet when explicitly opened
    if s.standalone || ui.viewport_w < 860.0 {
        let sheet_open = s.mobile_sheet_open;
        let sheet_amt = kui::pro_phase(ui, key(base, "mobile-sheet-pres"), sheet_open, 0.22, 0.16);
        if sheet_open || sheet_amt > 0.001 {
            let insp_body, insp_title, insp_icon = render_inspector_body(s, ui, base, phase, p);
            let base_alpha: f32 = if p.dark { 0.50 } else { 0.22 };
            let sheet_w = min(344.0, max(240.0, page_w * 0.92));
            var sheet_card = kui_ui::div(ui)
                .mr(-28.0 * (1.0 - sheet_amt))
                .opacity(sheet_amt)
                .w(sheet_w)
                .h_full()
                .bg(p.panel)
                .border_l_1()
                .border_color(p.line_strong)
                .flex_col()
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .h(44.0)
                        .flex_none()
                        .px_pad(12.0)
                        .border_b_1()
                        .border_color(p.line_soft)
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(8.0)
                        .child(
                            kui_ui::div(ui)
                                .h(28.0)
                                .min_w_0()
                                .rounded(7.0)
                                .bg(p.chip)
                                .px_pad(8.0)
                                .flex_row()
                                .items_center()
                                .gap(6.0)
                                .child(kui::pro_icon(ui, insp_icon, 13.0, p.muted).flex_none())
                                .child(kui_ui::text_el(ui, insp_title).min_w_0().text_size(12.5).font_medium().text_color(p.ink).truncate())
                        )
                        .child(render_icon_btn_eid(
                            ui,
                            key(base, "close-mobile-sheet"),
                            kui::tr(ui, "Close work area", "关闭工作区"),
                            kui::ProIcon.Close,
                            28.0,
                            false,
                            p,
                        ))
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "mobile-sheet-scroll"))
                        .flex_1()
                        .min_h_0()
                        .w_full()
                        .overflow_y_scroll()
                        .flex_col()
                        .child(insp_body.flex_none())
                );
            if sheet_open {
                sheet_card = sheet_card.id_u64(key(base, "mobile-sheet-card"));
                ui.nodes[sheet_card.idx].style.stop_propagation = true;
            }
            var sheet_scrim = kui_ui::div(ui)
                .absolute()
                .overlay()
                .z_index(25)
                .inset_0()
                .bg(kgpui::hsla(0.0, 0.0, 0.0, base_alpha * sheet_amt))
                .flex_row()
                .justify_end()
                .child(sheet_card);
            if sheet_open {
                sheet_scrim = sheet_scrim.id_u64(key(base, "mobile-sheet-scrim"));
            }
            page = page.child(sheet_scrim);
        }
    }

    page
}

// --- Top-Level Screen Render (Full AppShell + Inspector Panel) ---

fn render(s: AgentChatScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(s.id_str);
    let shell_base = key(base, "shell");

    s.update(ui, base, shell_base);

    let reduced = kui::disabled_motion() || ui.reduced_motion;
    let phase = s.skeleton_phase(ui, reduced);

    if s.standalone {
        return s.render_page(ui, base, ui.viewport_w, phase, p);
    }

    let side_w = s.shell.page_sidebar_width(ui, shell_base);
    s.shell.has_work_area = true;
    let was_open = s.shell.panel_open;
    let insp_w = s.shell.page_panel_width(ui, shell_base);
    if !was_open && s.shell.panel_open && s.work_tabs.len == 0 {
        s.work_tabs.push(WorkTabSlot.Brief);
        s.active_work_tab = 0;
    }
    if was_open != s.shell.panel_open {
        ui.request_animation_frame();
    }

    let inset: f32 = if side_w == 0.0 { 16.0 } else if insp_w > 1.0 && ui.viewport_w >= 860.0 { 6.0 } else { 10.0 };
    let est_page_w = max(1.0, ui.viewport_w - side_w - insp_w - inset);
    let page = s.render_page(ui, base, est_page_w, phase, p);

    var panel = kui_ui::div(ui);
    if insp_w > 1.0 && ui.viewport_w >= 860.0 {
        let insp_body, insp_title, insp_icon = render_inspector_body(s, ui, base, phase, p);
        panel = s.shell.inspector_panel(ui, shell_base, insp_title, insp_icon, insp_body);
    }

    var nav_items: kui::ShellNavItem[>..] = [];
    var nav_groups: kui::ShellNavGroup[>..] = [];
    build_nav_groups(ui, s.empty && !s.loading, nav_items, nav_groups);

    let ws_name: const u8[:] = if s.workspace.len > 0 { s.workspace } else { "Acme" };
    let uname: const u8[:] = if s.user_name.len > 0 { s.user_name } else { "Alex Morgan" };
    let uemail: const u8[:] = if s.user_email.len > 0 { s.user_email } else { "alex@acme.ai" };

    let root = s.shell.app_shell_page(
        ui,
        page,
        true,
        shell_base,
        ws_name,
        uname,
        uemail,
        nav_items,
        nav_groups,
        panel.idx,
        insp_w,
    );

    // Handle AppShell command palette / user menu navigation events if they occurred inside app_shell_page
    if s.shell.last_event == kui::AppShellEvent.Navigate && s.events.len == 0 {
        let nav_lbl = buf64(s.shell.last_event_arg);
        if nav_lbl.len > 0 {
            s.handle_sidebar_navigate(ui, nav_lbl);
            ui.request_animation_frame();
        }
    }

    root
}

var previews: AgentChatScreen[16] = [AgentChatScreen {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if ui.begin_demo("agent-chat:preview") {
        s = new("agent-chat");
    }
    s.render(ui)
}
