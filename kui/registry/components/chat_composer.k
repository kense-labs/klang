// Rich AI prompt composer with model picker, voice waveform, app toggles, and tool approval.
// 1:1 source-level pure-K port of KUI registry/src/components/chat_composer.rs.

namespace kui_chat_composer;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.text;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.editor;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

const MAX_MODELS: i64 = 12;
const MAX_APPS: i64 = 12;
const MAX_ATTACHMENTS: i64 = 16;
const MAX_EXITING_ATTACHMENTS: i64 = 8;
const MAX_FOLDERS: i64 = 12;
const MAX_EVENTS: i64 = 16;
const MAX_DICT_WORDS: i64 = 64;

const SVG_HAND_PALM: const u8[:] = "<path d=\"M18 11V6a2 2 0 0 0-2-2 2 2 0 0 0-2 2M14 10V4a2 2 0 0 0-2-2 2 2 0 0 0-2 2v6M10 10.5V6a2 2 0 0 0-2-2 2 2 0 0 0-2 2v8\" stroke=\"currentColor\" stroke-width=\"1.85\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M18 8a2 2 0 1 1 4 0v6a8 8 0 0 1-8 8h-2c-2.8 0-4.5-.86-5.99-2.34l-3.6-3.6a2 2 0 0 1 2.83-2.82L7 15\" stroke=\"currentColor\" stroke-width=\"1.85\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
const SVG_BLUE_FOLDER: const u8[:] = "<path d=\"M1.4 3.1c0-.72.58-1.3 1.3-1.3h1.72c.38 0 .73.19.94.5l.6.9h3.34c.72 0 1.3.58 1.3 1.3V6H1.4Z\" fill=\"currentColor\"></path><path d=\"M1 6.95C.86 6.3 1.36 5.7 2.02 5.7h7.96c.66 0 1.16.6 1.02 1.25l-.5 2.4a1.3 1.3 0 0 1-1.27 1.05H2.77A1.3 1.3 0 0 1 1.5 9.35Z\" fill=\"currentColor\" opacity=\"0.48\"></path>";
const DEFAULT_DICTATION: const u8[:] = "Summarize the open PRs in GitHub, cross-check Linear blockers, and post the release checklist to Slack.";

// --- ElementId Helpers ---

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn key_idx(base: u64, suffix: const u8[:], idx: i64) -> u64 {
    kui_ui::eid_index(kui_ui::eid_child(base, suffix), idx)
}

fn root_eid(id: const u8[:]) -> u64 { kui_ui::eid_hash(id) }
fn editor_eid(base: u64) -> u64 { key(base, "editor") }
fn editor_hit_eid(base: u64) -> u64 { key(base, "editor-hit") }
fn attach_btn_eid(base: u64) -> u64 { key(base, "btn-attach") }
fn approval_btn_eid(base: u64) -> u64 { key(base, "btn-approval-mode") }
fn model_btn_eid(base: u64) -> u64 { key(base, "btn-model-picker") }
fn voice_btn_eid(base: u64) -> u64 { key(base, "btn-voice") }
fn send_btn_eid(base: u64) -> u64 { key(base, "btn-send") }
fn voice_discard_eid(base: u64) -> u64 { key(base, "voice-discard") }
fn voice_commit_eid(base: u64) -> u64 { key(base, "voice-commit") }
fn folder_btn_eid(base: u64) -> u64 { key(base, "btn-folder") }
fn apps_btn_eid(base: u64) -> u64 { key(base, "btn-apps") }
fn tool_inspect_eid(base: u64) -> u64 { key(base, "tool-inspect") }
fn tool_deny_eid(base: u64) -> u64 { key(base, "tool-deny") }
fn tool_allow_eid(base: u64) -> u64 { key(base, "tool-allow") }
fn requeue_tool_eid(base: u64) -> u64 { key(base, "requeue-tool-banner") }
fn enable_composer_eid(base: u64) -> u64 { key(base, "enable-composer") }
fn model_opt_eid(base: u64, idx: i64) -> u64 { key_idx(base, "opt-model", idx) }
fn approval_opt_eid(base: u64, idx: i64) -> u64 { key_idx(base, "opt-appr", idx) }
fn folder_opt_eid(base: u64, idx: i64) -> u64 { key_idx(base, "opt-folder", idx) }
fn app_row_eid(base: u64, idx: i64) -> u64 { key_idx(base, "opt-app-row", idx) }
fn app_switch_id_str(id_str: const u8[:], idx: i64) -> u8[..64] { buf64(str(id_str, "-sw-app-", idx)) }
fn app_switch_eid(id_str: const u8[:], idx: i64) -> u64 { kui_ui::eid_hash(str(id_str, "-sw-app-", idx)) }
fn remove_att_eid(base: u64, att_id: const u8[:]) -> u64 { key(base, str("rm-att-", att_id)) }
fn toast_eid(base: u64) -> u64 { key(base, "composer-toast") }

// --- UTF-8 Buffer & String Helpers ---

fn utf8_clip(s: const u8[:], cap: i64) -> i64 {
    var n = min(s.len, cap);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    n
}

fn buf20(s: const u8[:]) -> u8[..20] {
    var out: u8[..20] = [];
    let n = utf8_clip(s, 20);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf24(s: const u8[:]) -> u8[..24] {
    var out: u8[..24] = [];
    let n = utf8_clip(s, 24);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf32(s: const u8[:]) -> u8[..32] {
    var out: u8[..32] = [];
    let n = utf8_clip(s, 32);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf40(s: const u8[:]) -> u8[..40] {
    var out: u8[..40] = [];
    let n = utf8_clip(s, 40);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf48(s: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    let n = utf8_clip(s, 48);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf64(s: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    let n = utf8_clip(s, 64);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf80(s: const u8[:]) -> u8[..80] {
    var out: u8[..80] = [];
    let n = utf8_clip(s, 80);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf128(s: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    let n = utf8_clip(s, 128);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf192(s: const u8[:]) -> u8[..192] {
    var out: u8[..192] = [];
    let n = utf8_clip(s, 192);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf256(s: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    let n = utf8_clip(s, 256);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn is_ascii_ws(b: u8) -> bool {
    b == ' ' || b == '\t' || b == '\n' || b == '\r'
}

fn trim_ws(s: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    var hi: i64 = s.len;
    while lo < hi && is_ascii_ws(s[lo]) { lo += 1; }
    while hi > lo && is_ascii_ws(s[hi - 1]) { hi -= 1; }
    s[lo..hi]
}

fn eq_ascii_ci(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    var idx: i64 = 0;
    while idx < a.len {
        var ca = a[idx];
        var cb = b[idx];
        if ca >= 'A' && ca <= 'Z' { ca += 32; }
        if cb >= 'A' && cb <= 'Z' { cb += 32; }
        if ca != cb { return false; }
        idx += 1;
    }
    true
}

// --- Public Data Model & Events (1:1 Rust Parity) ---

enum ComposerApprovalMode {
    RequestApproval,
    ApproveEdits,
    Unrestricted,
}

fn label(mode: ComposerApprovalMode, ui: const kui_ui::Ui&) -> const u8[:] {
    match mode {
        RequestApproval => kui::tr(ui, "Request approval", "每次请求审批"),
        ApproveEdits => kui::tr(ui, "Approve edits", "自动批准编辑"),
        Unrestricted => kui::tr(ui, "Unrestricted access", "无限制自主执行"),
    }
}

fn approval_mode_label(mode: ComposerApprovalMode) -> const u8[:] {
    match mode {
        RequestApproval => kui::tr("Request approval", "每次请求审批"),
        ApproveEdits => kui::tr("Approve edits", "自动批准编辑"),
        Unrestricted => kui::tr("Unrestricted access", "无限制自主执行"),
    }
}

fn approval_mode_idx(mode: ComposerApprovalMode) -> i64 {
    match mode {
        RequestApproval => 0,
        ApproveEdits => 1,
        Unrestricted => 2,
    }
}

fn approval_mode_from_idx(idx: i64) -> ComposerApprovalMode {
    if idx == 1 { return ComposerApprovalMode.ApproveEdits; }
    if idx == 2 { return ComposerApprovalMode.Unrestricted; }
    ComposerApprovalMode.RequestApproval
}

struct ChatModelOption {
    id: u8[..32] = [],
    name: u8[..48] = [],
    provider: u8[..24] = [],
    description: u8[..80] = [],
}

fn model_option_new(
    id: const u8[:],
    name: const u8[:],
    provider: const u8[:],
    description: const u8[:],
) -> ChatModelOption {
    ChatModelOption {
        id: buf32(id),
        name: buf48(name),
        provider: buf24(provider),
        description: buf80(description),
    }
}

struct ComposerApp {
    id: u8[..32] = [],
    name: u8[..48] = [],
    connected: bool = false,
}

fn composer_app_new(id: const u8[:], name: const u8[:], connected: bool) -> ComposerApp {
    ComposerApp {
        id: buf32(id),
        name: buf48(name),
        connected: connected,
    }
}

struct ComposerAttachment {
    id: u8[..32] = [],
    name: u8[..48] = [],
    size_label: u8[..20] = [],
}

fn composer_attachment_new(
    id: const u8[:],
    name: const u8[:],
    size_label: const u8[:],
) -> ComposerAttachment {
    ComposerAttachment {
        id: buf32(id),
        name: buf48(name),
        size_label: buf20(size_label),
    }
}

struct ExitingAttachment {
    attachment: ComposerAttachment = ComposerAttachment {},
    started_at: f64 = -10.0,
}

struct PendingToolApproval {
    id: u8[..40] = [],
    app: u8[..24] = [],
    summary: u8[..128] = [],
    payload: u8[..192] = [],
}

fn pending_tool_approval_new(
    id: const u8[:],
    app: const u8[:],
    summary: const u8[:],
    payload: const u8[:],
) -> PendingToolApproval {
    PendingToolApproval {
        id: buf40(id),
        app: buf24(app),
        summary: buf128(summary),
        payload: buf192(payload),
    }
}

enum ChatComposerEvent {
    Send {
        message: u8[..256],
        model_id: u8[..32],
        attachments: ComposerAttachment[..16],
        connected_apps: u8[..32][..12],
        has_folder: bool,
        folder: u8[..64],
    },
    ModelChanged { model: ChatModelOption },
    Attach { attachment: ComposerAttachment },
    RemoveAttachment { id: u8[..32] },
    AppsChanged { app_ids: u8[..32][..12] },
    FolderChanged { has_folder: bool, folder: u8[..64] },
    ApprovalModeChanged { mode: ComposerApprovalMode },
    ToolApprovalDecision { id: u8[..40], approved: bool },
    VoiceRecordingChanged { recording: bool },
}

enum OpenMenu {
    None,
    Model,
    Approval,
    Folder,
    Apps,
}

fn open_menu_idx(m: OpenMenu) -> i64 {
    match m {
        Model => 1,
        Approval => 2,
        Folder => 3,
        Apps => 4,
        None => 0,
    }
}

// --- Defaults & Pure Helpers (1:1 Rust Parity) ---

fn default_models() -> ChatModelOption[..12] {
    var out: ChatModelOption[..12] = [];
    out.push(model_option_new("claude-sonnet", "Claude Sonnet 4.5", "claude", "Fast coding & tool use"));
    out.push(model_option_new("gpt-5", "GPT-5", "openai", "Deep synthesis & planning"));
    out.push(model_option_new("gemini-2.5-pro", "Gemini 2.5 Pro", "gemini", "2M token repository context"));
    out.push(model_option_new("deepseek-r1", "DeepSeek R1", "deepseek", "Open-weight reasoning"));
    out.push(model_option_new("auto", "Auto", "auto", "Picks the best model per message"));
    out
}

fn default_apps() -> ComposerApp[..12] {
    var out: ComposerApp[..12] = [];
    out.push(composer_app_new("gmail", "Gmail", true));
    out.push(composer_app_new("slack", "Slack", true));
    out.push(composer_app_new("linear", "Linear", true));
    out.push(composer_app_new("github", "GitHub", false));
    out.push(composer_app_new("notion", "Notion", false));
    out
}

fn default_attachments() -> ComposerAttachment[..16] {
    var out: ComposerAttachment[..16] = [];
    out.push(composer_attachment_new("att-1", "release-checklist.md", "4.2 KB"));
    out.push(composer_attachment_new("att-2", "latency-budget.csv", "18 KB"));
    out
}

fn default_folders() -> u8[..64][..12] {
    var out: u8[..64][..12] = [];
    out.push(buf64("kense-ui/registry"));
    out.push(buf64("apps/web"));
    out.push(buf64("docs/architecture"));
    out
}

fn default_tool_approval() -> PendingToolApproval {
    pending_tool_approval_new(
        "call-linear-42",
        "linear",
        "Linear MCP wants to create 3 blockers in Q4 Launch",
        "linear.create_issues({ team: \"KUI\", labels: [\"launch\", \"p1\"], count: 3 })",
    )
}

// Compute progressive dictation word split `(confirmed, in_flight)` at `elapsed_secs`.
fn split_dictation_words(transcript: const u8[:], elapsed_secs: f32) -> u8[..256], u8[..256] {
    var confirmed: u8[..256] = [];
    var trailing: u8[..256] = [];
    var w_starts: i64[64] = [0; 64];
    var w_ends: i64[64] = [0; 64];
    var w_count: i64 = 0;
    var pos: i64 = 0;
    while pos < transcript.len && w_count < MAX_DICT_WORDS {
        while pos < transcript.len && is_ascii_ws(transcript[pos]) { pos += 1; }
        if pos >= transcript.len { break; }
        let ws = pos;
        while pos < transcript.len && !is_ascii_ws(transcript[pos]) { pos += 1; }
        w_starts[w_count] = ws;
        w_ends[w_count] = pos;
        w_count += 1;
    }
    if w_count == 0 { return confirmed, trailing; }

    let clamped_secs: f32 = if elapsed_secs < 0.0 { 0.0 } else { elapsed_secs };
    var revealed = (floor(clamped_secs * 5.2) as i64) + 2;
    if revealed > w_count { revealed = w_count; }
    if revealed < 0 { revealed = 0; }

    let settle_at: f32 = w_count / 5.2 + 0.35;
    let confirmed_n: i64 = if revealed >= w_count && clamped_secs > settle_at {
        w_count
    } else if revealed > 2 {
        revealed - 2
    } else {
        0
    };

    var wi: i64 = 0;
    while wi < confirmed_n {
        if wi > 0 && confirmed.len < 256 { confirmed.push(' '); }
        var k = w_starts[wi];
        while k < w_ends[wi] && confirmed.len < 256 {
            confirmed.push(transcript[k]);
            k += 1;
        }
        wi += 1;
    }
    var ti: i64 = confirmed_n;
    while ti < revealed {
        if ti > confirmed_n && trailing.len < 256 { trailing.push(' '); }
        var k = w_starts[ti];
        while k < w_ends[ti] && trailing.len < 256 {
            trailing.push(transcript[k]);
            k += 1;
        }
        ti += 1;
    }
    return confirmed, trailing;
}

// --- ChatComposer State Struct & Public API ---

struct ChatComposer {
    id_str: u8[..48] = [],
    placeholder: u8[..128] = [],
    custom_placeholder: bool = false,
    initial_draft: u8[..256] = [],
    editor: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.InlineMulti, .. },
    editor_focused: bool = false,
    models: ChatModelOption[..12] = [],
    active_model_idx: i64 = 4,
    approval_mode: ComposerApprovalMode = ComposerApprovalMode.RequestApproval,
    approval_requesting_since: f64 = -1.0,
    load_ms: i64 = 1100,
    has_pending_approval: bool = false,
    pending_approval: PendingToolApproval = PendingToolApproval {},
    has_last_approval: bool = false,
    last_approval: PendingToolApproval = PendingToolApproval {},
    inspect_payload_open: bool = false,
    attachments: ComposerAttachment[..16] = [],
    last_attachments: ComposerAttachment[..16] = [],
    exiting_attachments: ExitingAttachment[..8] = [],
    animate_added_chips: bool = false,
    sample_attach_seq: i64 = 0,
    folders: u8[..64][..12] = [],
    has_active_folder: bool = false,
    active_folder: u8[..64] = [],
    apps: ComposerApp[..12] = [],
    dictation_script: u8[..256] = [],
    recording_since: f64 = -1.0,
    open_menu: OpenMenu = OpenMenu.None,
    last_open_menu: OpenMenu = OpenMenu.None,
    menu_cursor: i64 = 0,
    loading: bool = false,
    empty: bool = false,
    measured_width: f32 = 640.0,
    last_vp_w: f32 = 0.0,
    skeleton_clock: kui_ui::PhaseClock = kui_ui::PhaseClock {},
    skeleton_init: bool = false,
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    toast_msg: u8[..128] = [],
    events: ChatComposerEvent[..16] = [],
}

fn new(id: const u8[:] = "chat-composer") -> ChatComposer {
    let id_buf = buf48(id);
    let base = kui_ui::eid_hash(id_buf);
    let models = default_models();
    let auto_idx = if models.len > 0 { models.len - 1 } else { 0 };
    ChatComposer {
        id_str: id_buf,
        placeholder: buf128("Start by typing…"),
        custom_placeholder: false,
        initial_draft: [],
        editor: kui::Editor {
            id: editor_eid(base),
            mode: kui::InputMode.InlineMulti,
            placeholder: "Start by typing…",
            ..
        },
        editor_focused: false,
        models: models,
        active_model_idx: auto_idx,
        approval_mode: ComposerApprovalMode.RequestApproval,
        approval_requesting_since: -1.0,
        load_ms: 1100,
        has_pending_approval: false,
        pending_approval: PendingToolApproval {},
        has_last_approval: true,
        last_approval: default_tool_approval(),
        inspect_payload_open: false,
        attachments: [],
        last_attachments: default_attachments(),
        exiting_attachments: [],
        animate_added_chips: false,
        sample_attach_seq: 0,
        folders: default_folders(),
        has_active_folder: false,
        active_folder: [],
        apps: default_apps(),
        dictation_script: buf256(DEFAULT_DICTATION),
        recording_since: -1.0,
        open_menu: OpenMenu.None,
        last_open_menu: OpenMenu.None,
        menu_cursor: 0,
        loading: false,
        empty: false,
        measured_width: 640.0,
        last_vp_w: 0.0,
        skeleton_clock: kui_ui::phase_clock_new(),
        skeleton_init: false,
        toast_timer: kui::ProToastTimer {},
        toast_msg: [],
        events: [],
    }
}

fn with_placeholder(c: ChatComposer, placeholder: const u8[:]) -> ChatComposer {
    var out = c;
    out.placeholder = buf128(placeholder);
    out.custom_placeholder = true;
    out
}

fn with_draft(c: ChatComposer, draft: const u8[:]) -> ChatComposer {
    var out = c;
    out.initial_draft = buf256(draft);
    kui::set_text(out.editor, draft);
    out
}

fn with_models(c: ChatComposer, models: const ChatModelOption[:]) -> ChatComposer {
    var out = c;
    if models.len > 0 {
        out.models.resize(0);
        var idx: i64 = 0;
        while idx < models.len && idx < MAX_MODELS {
            out.models.push(models[idx]);
            idx += 1;
        }
        out.active_model_idx = 0;
    }
    out
}

fn with_apps(c: ChatComposer, apps: const ComposerApp[:]) -> ChatComposer {
    var out = c;
    out.apps.resize(0);
    var idx: i64 = 0;
    while idx < apps.len && idx < MAX_APPS {
        out.apps.push(apps[idx]);
        idx += 1;
    }
    out
}

fn with_attachments(c: ChatComposer, attachments: const ComposerAttachment[:]) -> ChatComposer {
    var out = c;
    out.attachments.resize(0);
    out.last_attachments.resize(0);
    var idx: i64 = 0;
    while idx < attachments.len && idx < MAX_ATTACHMENTS {
        out.attachments.push(attachments[idx]);
        out.last_attachments.push(attachments[idx]);
        idx += 1;
    }
    out
}

fn with_folders(c: ChatComposer, folders: const u8[:][:]) -> ChatComposer {
    var out = c;
    out.folders.resize(0);
    var idx: i64 = 0;
    while idx < folders.len && idx < MAX_FOLDERS {
        out.folders.push(buf64(folders[idx]));
        idx += 1;
    }
    out
}

fn with_folder(c: ChatComposer, folder: const u8[:]) -> ChatComposer {
    var out = c;
    if folder.len > 0 {
        out.has_active_folder = true;
        out.active_folder = buf64(folder);
    } else {
        out.has_active_folder = false;
        out.active_folder.resize(0);
    }
    out
}

fn with_tool_approval(c: ChatComposer, approval: PendingToolApproval, show: bool = true) -> ChatComposer {
    var out = c;
    if show && (approval.id.len > 0 || approval.summary.len > 0) {
        out.has_pending_approval = true;
        out.pending_approval = approval;
        out.has_last_approval = true;
        out.last_approval = approval;
    } else {
        out.has_pending_approval = false;
    }
    out
}

fn with_dictation(c: ChatComposer, transcript: const u8[:]) -> ChatComposer {
    var out = c;
    out.dictation_script = buf256(transcript);
    out
}

fn with_load_ms(c: ChatComposer, load_ms: i64) -> ChatComposer {
    var out = c;
    out.load_ms = min(5000, max(200, load_ms));
    out
}

fn with_loading(c: ChatComposer, loading: bool) -> ChatComposer {
    var out = c;
    out.loading = loading;
    out
}

fn with_empty(c: ChatComposer, empty: bool) -> ChatComposer {
    var out = c;
    out.empty = empty;
    out
}

// --- Query & Domain Mutation Methods ---

fn emit_event(c: ChatComposer&, ev: ChatComposerEvent) {
    if c.events.len < MAX_EVENTS {
        c.events.push(ev);
    } else {
        var idx: i64 = 1;
        while idx < c.events.len {
            c.events[idx - 1] = c.events[idx];
            idx += 1;
        }
        c.events[c.events.len - 1] = ev;
    }
}

fn clear_events(c: ChatComposer&) {
    c.events.resize(0);
}

fn trigger_toast(c: ChatComposer&, msg: const u8[:]) {
    c.toast_msg = buf128(msg);
    c.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

fn active_model(c: const ChatComposer&) -> ChatModelOption, bool {
    if c.active_model_idx >= 0 && c.active_model_idx < c.models.len {
        return c.models[c.active_model_idx], true;
    }
    return ChatModelOption {}, false;
}

fn connected_app_ids(c: const ChatComposer&) -> u8[..32][..12] {
    var out: u8[..32][..12] = [];
    var idx: i64 = 0;
    while idx < c.apps.len && out.len < MAX_APPS {
        if c.apps[idx].connected {
            out.push(c.apps[idx].id);
        }
        idx += 1;
    }
    out
}

fn is_recording(c: const ChatComposer&) -> bool {
    c.recording_since >= 0.0
}

fn toggle_app(c: ChatComposer&, app_id: const u8[:]) {
    var idx: i64 = 0;
    while idx < c.apps.len {
        if c.apps[idx].id == app_id {
            c.apps[idx].connected = !c.apps[idx].connected;
            let ids = c.connected_app_ids();
            c.emit_event(ChatComposerEvent.AppsChanged { app_ids: ids });
            return;
        }
        idx += 1;
    }
}

fn decide_tool_approval(c: ChatComposer&, approved: bool) {
    if !c.has_pending_approval { return; }
    let req_id = c.pending_approval.id;
    c.has_pending_approval = false;
    c.inspect_payload_open = false;
    let msg: const u8[:] = if approved {
        kui::tr("Approved tool execution", "已批准执行工具调用")
    } else {
        kui::tr("Denied tool execution", "已拒绝工具调用")
    };
    c.trigger_toast(msg);
    c.emit_event(ChatComposerEvent.ToolApprovalDecision { id: req_id, approved: approved });
}

fn decide_tool_approval_ui(c: ChatComposer&, approved: bool, ui: const kui_ui::Ui&) {
    if !c.has_pending_approval { return; }
    let req_id = c.pending_approval.id;
    c.has_pending_approval = false;
    c.inspect_payload_open = false;
    let msg: const u8[:] = if approved {
        kui::tr(ui, "Approved tool execution", "已批准执行工具调用")
    } else {
        kui::tr(ui, "Denied tool execution", "已拒绝工具调用")
    };
    c.trigger_toast(msg);
    c.emit_event(ChatComposerEvent.ToolApprovalDecision { id: req_id, approved: approved });
}

fn add_sample_attachment(c: ChatComposer&) {
    let names: const u8[:][4] = [
        "q4-metrics.json",
        "schema-migration.sql",
        "design-tokens.json",
        "onboarding-flow.md",
    ];
    let sizes: const u8[:][4] = ["12 KB", "6.4 KB", "9.1 KB", "3.8 KB"];
    let slot = c.sample_attach_seq % 4;
    c.sample_attach_seq += 1;
    let att = composer_attachment_new(
        str("att-extra-", c.sample_attach_seq),
        names[slot],
        sizes[slot],
    );
    c.animate_added_chips = true;
    if c.attachments.len < MAX_ATTACHMENTS {
        c.attachments.push(att);
    }
    c.last_attachments = c.attachments;
    c.emit_event(ChatComposerEvent.Attach { attachment: att });
}

fn remove_attachment_by_id(c: ChatComposer&, att_id: const u8[:], rm: bool) {
    var found: i64 = -1;
    var idx: i64 = 0;
    while idx < c.attachments.len {
        if c.attachments[idx].id == att_id {
            found = idx;
            break;
        }
        idx += 1;
    }
    if found < 0 { return; }
    let removed = c.attachments[found];
    if c.attachments.len > 1 && !rm && c.exiting_attachments.len < MAX_EXITING_ATTACHMENTS {
        c.exiting_attachments.push(ExitingAttachment {
            attachment: removed,
            started_at: kui_ui::now_secs(),
        });
    }
    var shift = found;
    while shift + 1 < c.attachments.len {
        c.attachments[shift] = c.attachments[shift + 1];
        shift += 1;
    }
    c.attachments.resize(c.attachments.len - 1);
    c.emit_event(ChatComposerEvent.RemoveAttachment { id: removed.id });
}

fn start_recording(c: ChatComposer&) {
    c.open_menu = OpenMenu.None;
    c.recording_since = kui_ui::now_secs();
    c.emit_event(ChatComposerEvent.VoiceRecordingChanged { recording: true });
}

fn finish_recording(c: ChatComposer&, commit: bool, ui: kui_ui::Ui&) {
    if !c.is_recording() { return; }
    let started = c.recording_since;
    c.recording_since = -1.0;
    let rm = kui::disabled_motion() || ui.reduced_motion;
    if commit {
        let elapsed: f32 = if rm { 99.0 } else { max(0.0, (kui_ui::now_secs() - started) as f32) };
        let conf, trail = split_dictation_words(c.dictation_script, elapsed);
        var combined: u8[..256] = [];
        if conf.len == 0 && trail.len == 0 {
            combined = c.dictation_script;
        } else if trail.len == 0 {
            combined = conf;
        } else if conf.len == 0 {
            combined = trail;
        } else {
            combined = buf256(str(conf, " ", trail));
        }
        let existing = trim_ws(kui::text_value(c.editor));
        var next_draft: u8[..256] = [];
        if existing.len == 0 {
            next_draft = combined;
        } else {
            next_draft = buf256(str(existing, " ", combined));
        }
        kui::set_text(c.editor, next_draft);
        ui.set_focus(c.editor.id, false);
        c.editor_focused = true;
    }
    c.emit_event(ChatComposerEvent.VoiceRecordingChanged { recording: false });
}

fn submit_prompt(c: ChatComposer&, ui: kui_ui::Ui&) -> bool {
    let draft = trim_ws(kui::text_value(c.editor));
    if draft.len == 0 && c.attachments.len == 0 {
        return false;
    }
    var message: u8[..256] = [];
    if draft.len == 0 {
        message = buf256(str("Analyze ", c.attachments.len, " attached files"));
    } else {
        message = buf256(draft);
    }
    kui::set_text(c.editor, "");

    let cur_m, has_m = c.active_model();
    let model_id = if has_m && cur_m.id.len > 0 { cur_m.id } else { buf32("claude-sonnet") };

    if c.attachments.len > 0 {
        c.last_attachments = c.attachments;
    }
    let sent_atts = c.attachments;
    c.attachments.resize(0);
    c.exiting_attachments.resize(0);

    let conn_apps = c.connected_app_ids();
    let has_f = c.has_active_folder;
    let folder = c.active_folder;
    c.open_menu = OpenMenu.None;

    c.trigger_toast(str(kui::tr(ui, "Sent prompt", "已发送指令"), " · ", model_id));
    c.emit_event(ChatComposerEvent.Send {
        message: message,
        model_id: model_id,
        attachments: sent_atts,
        connected_apps: conn_apps,
        has_folder: has_f,
        folder: folder,
    });
    true
}

fn menu_len(c: const ChatComposer&, menu: OpenMenu) -> i64 {
    match menu {
        Model => c.models.len,
        Approval => 3,
        Folder => c.folders.len,
        Apps => c.apps.len,
        None => 0,
    }
}

fn find_active_folder_idx(c: const ChatComposer&) -> i64 {
    if !c.has_active_folder { return 0; }
    var idx: i64 = 0;
    while idx < c.folders.len {
        if c.folders[idx] == c.active_folder { return idx; }
        idx += 1;
    }
    0
}

fn toggle_menu(c: ChatComposer&, target: OpenMenu) {
    if c.open_menu == target {
        c.open_menu = OpenMenu.None;
    } else {
        c.open_menu = target;
        c.last_open_menu = target;
        c.menu_cursor = match target {
            Model => c.active_model_idx,
            Approval => approval_mode_idx(c.approval_mode),
            Folder => c.find_active_folder_idx(),
            Apps => 0,
            None => 0,
        };
    }
}

fn is_auto_model(m: const ChatModelOption&) -> bool {
    eq_ascii_ci(m.provider, "auto") || eq_ascii_ci(m.id, "auto")
}

// --- Input & State Update ---

fn check_menu_hover(c: ChatComposer&, ui: const kui_ui::Ui&, base: u64) {
    if !ui.has_mouse_move() { return; }
    match c.open_menu {
        Model => {
            var idx: i64 = 0;
            while idx < c.models.len {
                if ui.is_hovered(model_opt_eid(base, idx)) {
                    c.menu_cursor = idx;
                    return;
                }
                idx += 1;
            }
        },
        Approval => {
            var idx: i64 = 0;
            while idx < 3 {
                if ui.is_hovered(approval_opt_eid(base, idx)) {
                    c.menu_cursor = idx;
                    return;
                }
                idx += 1;
            }
        },
        Folder => {
            var idx: i64 = 0;
            while idx < c.folders.len {
                if ui.is_hovered(folder_opt_eid(base, idx)) {
                    c.menu_cursor = idx;
                    return;
                }
                idx += 1;
            }
        },
        Apps => {
            var idx: i64 = 0;
            while idx < c.apps.len {
                if ui.is_hovered(app_row_eid(base, idx)) {
                    c.menu_cursor = idx;
                    return;
                }
                idx += 1;
            }
        },
        None => {},
    }
}

fn apply_menu_cursor_pick(c: ChatComposer&) {
    let len = c.menu_len(c.open_menu);
    if len <= 0 { return; }
    let idx = min(len - 1, max(0, c.menu_cursor));
    match c.open_menu {
        Model => {
            c.active_model_idx = idx;
            c.emit_event(ChatComposerEvent.ModelChanged { model: c.models[idx] });
            c.open_menu = OpenMenu.None;
        },
        Approval => {
            let next_mode = approval_mode_from_idx(idx);
            c.approval_requesting_since = -1.0;
            c.approval_mode = next_mode;
            c.emit_event(ChatComposerEvent.ApprovalModeChanged { mode: next_mode });
            c.open_menu = OpenMenu.None;
        },
        Folder => {
            let picked = c.folders[idx];
            if c.has_active_folder && c.active_folder == picked {
                c.has_active_folder = false;
                c.active_folder.resize(0);
            } else {
                c.has_active_folder = true;
                c.active_folder = picked;
            }
            c.emit_event(ChatComposerEvent.FolderChanged {
                has_folder: c.has_active_folder,
                folder: c.active_folder,
            });
            c.open_menu = OpenMenu.None;
        },
        Apps => {
            let app_id = c.apps[idx].id;
            c.toggle_app(app_id);
        },
        None => {},
    }
}

fn process_keyboard(c: ChatComposer&, ui: kui_ui::Ui&, base: u64, ed_is_focused: bool) -> bool {
    var consumed_activate = false;
    var ev_idx: i64 = 0;
    while ev_idx < ui.events.len {
        let ev = ui.events[ev_idx];
        ev_idx += 1;
        if ev.kind != kui_ui::UiEventKind.KeyDown { continue; }
        let k = ui.event_key_name(ev);

        if k == "Escape" {
            if c.open_menu != OpenMenu.None {
                c.open_menu = OpenMenu.None;
                return true;
            }
            if c.is_recording() {
                c.finish_recording(false, ui);
                return true;
            }
            continue;
        }

        if ed_is_focused || c.open_menu == OpenMenu.None { continue; }

        let len = c.menu_len(c.open_menu);
        if len <= 0 { continue; }

        if k == "Down" || k == "ArrowDown" {
            c.menu_cursor = (c.menu_cursor + 1) % len;
        } else if k == "Up" || k == "ArrowUp" {
            c.menu_cursor = if c.menu_cursor <= 0 { len - 1 } else { c.menu_cursor - 1 };
        } else if k == "Home" {
            c.menu_cursor = 0;
        } else if k == "End" {
            c.menu_cursor = len - 1;
        } else if k == "Return" || k == "Enter" || k == "Space" || k == " " {
            if c.open_menu == OpenMenu.Approval && ui.is_focused(requeue_tool_eid(base)) {
                let req = default_tool_approval();
                c.has_last_approval = true;
                c.last_approval = req;
                c.has_pending_approval = true;
                c.pending_approval = req;
                c.inspect_payload_open = false;
                c.open_menu = OpenMenu.None;
                consumed_activate = true;
            } else {
                c.apply_menu_cursor_pick();
                consumed_activate = true;
            }
        }
    }
    consumed_activate
}

fn prune_exiting_attachments(c: ChatComposer&, now: f64, rm: bool) -> bool {
    var kept: ExitingAttachment[..8] = [];
    var idx: i64 = 0;
    while idx < c.exiting_attachments.len {
        let item = c.exiting_attachments[idx];
        let age = now - item.started_at;
        if !rm && age >= 0.0 && age < 0.18 {
            kept.push(item);
        }
        idx += 1;
    }
    c.exiting_attachments = kept;
    c.exiting_attachments.len > 0
}

fn update(c: ChatComposer&, ui: kui_ui::Ui&, base: u64) {
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let now = kui_ui::now_secs();

    // Ensure unique per-instance editor ID is synced.
    let ed_id = editor_eid(base);
    if c.editor.id != ed_id {
        c.editor.id = ed_id;
        c.editor.mode = kui::InputMode.InlineMulti;
    }

    // Empty-state enable CTA.
    if c.empty {
        if ui.was_clicked(enable_composer_eid(base)) {
            c.empty = false;
            ui.request_animation_frame();
        }
        return;
    }
    if c.loading { return; }

    // Clicking editor hit container focuses the frameless inline editor and closes any menu.
    let hit_eid = editor_hit_eid(base);
    if !c.is_recording() && (ui.was_clicked(hit_eid) || ui.is_pressed(hit_eid)) {
        ui.set_focus(c.editor.id, false);
        c.open_menu = OpenMenu.None;
    }

    // Track editor focus transitions (closes open menu on focus).
    let now_focused = !c.is_recording() && ui.is_focused(c.editor.id);
    if now_focused && (!c.editor_focused || ui.was_clicked(c.editor.id)) {
        c.open_menu = OpenMenu.None;
    }
    c.editor_focused = now_focused;

    // 1. Frameless inline editor keyboard & text input (`Return` submits, `Shift+Return` inserts `\n`).
    var ed_ev = kui::EditEvent.None;
    if now_focused {
        var has_enter_alias = false;
        var enter_shift = false;
        var enter_cmd = false;
        var ei: i64 = 0;
        while ei < ui.events.len {
            let ev = ui.events[ei];
            if ev.kind == kui_ui::UiEventKind.KeyDown && ui.event_key_name(ev) == "Enter" {
                has_enter_alias = true;
                enter_shift = ev.shift;
                enter_cmd = ev.ctrl || ev.meta;
            }
            ei += 1;
        }
        ed_ev = kui::edit_input(c.editor, ui, false, true);
        if ed_ev == kui::EditEvent.None && has_enter_alias {
            if enter_cmd || !enter_shift {
                ed_ev = kui::EditEvent.Submitted;
            } else if c.editor.value.len < 256 {
                kui::insert_text(c.editor, "\n");
                ed_ev = kui::EditEvent.Changed;
            }
        }
        if ed_ev == kui::EditEvent.Submitted {
            let _ = c.submit_prompt(ui);
        } else if ed_ev == kui::EditEvent.Cancelled {
            if c.open_menu != OpenMenu.None {
                c.open_menu = OpenMenu.None;
            } else if c.is_recording() {
                c.finish_recording(false, ui);
            } else {
                ui.set_focus(base, false);
                c.editor_focused = false;
            }
        }
    }

    // 2. Popover & recording keyboard navigation (Escape, Up/Down/Home/End, Return/Space).
    let consumed_menu_key = c.process_keyboard(ui, base, now_focused);

    // 3. Hover updates menu cursor only on actual pointer movement.
    c.check_menu_hover(ui, base);

    // 4. Button & popover mouse/click interactions (skipping synthetic activate if menu keyboard consumed it).
    if !consumed_menu_key {
        if ui.was_clicked(attach_btn_eid(base)) {
            c.add_sample_attachment();
        }

        // Attachment chip removal buttons.
        var ri: i64 = 0;
        while ri < c.attachments.len {
            let rm_eid = remove_att_eid(base, c.attachments[ri].id);
            if ui.was_clicked(rm_eid) {
                let target_id = c.attachments[ri].id;
                c.remove_attachment_by_id(target_id, rm);
                break;
            }
            ri += 1;
        }

        // Toolbar triggers.
        if ui.was_clicked(approval_btn_eid(base)) {
            c.toggle_menu(OpenMenu.Approval);
        }
        if ui.was_clicked(model_btn_eid(base)) {
            c.toggle_menu(OpenMenu.Model);
        }
        if ui.was_clicked(folder_btn_eid(base)) {
            c.toggle_menu(OpenMenu.Folder);
        }
        if ui.was_clicked(apps_btn_eid(base)) {
            c.toggle_menu(OpenMenu.Apps);
        }

        // Voice dictation buttons.
        if ui.was_clicked(voice_btn_eid(base)) {
            c.start_recording();
        }
        if ui.was_clicked(voice_discard_eid(base)) {
            c.finish_recording(false, ui);
        }
        if ui.was_clicked(voice_commit_eid(base)) {
            c.finish_recording(true, ui);
        }

        // Inline tool approval banner actions.
        if ui.was_clicked(tool_inspect_eid(base)) {
            c.inspect_payload_open = !c.inspect_payload_open;
        }
        if ui.was_clicked(tool_deny_eid(base)) {
            c.decide_tool_approval_ui(false, ui);
        }
        if ui.was_clicked(tool_allow_eid(base)) {
            c.decide_tool_approval_ui(true, ui);
        }
        if ui.was_clicked(requeue_tool_eid(base)) {
            let req = default_tool_approval();
            c.has_last_approval = true;
            c.last_approval = req;
            c.has_pending_approval = true;
            c.pending_approval = req;
            c.inspect_payload_open = false;
            c.open_menu = OpenMenu.None;
        }

        // Popover option clicks.
        if c.open_menu == OpenMenu.Model {
            var mi: i64 = 0;
            while mi < c.models.len {
                if ui.was_clicked(model_opt_eid(base, mi)) {
                    c.active_model_idx = mi;
                    c.open_menu = OpenMenu.None;
                    c.emit_event(ChatComposerEvent.ModelChanged { model: c.models[mi] });
                    break;
                }
                mi += 1;
            }
        } else if c.open_menu == OpenMenu.Approval {
            var ai: i64 = 0;
            while ai < 3 {
                if ui.was_clicked(approval_opt_eid(base, ai)) {
                    let chosen_mode = approval_mode_from_idx(ai);
                    c.open_menu = OpenMenu.None;
                    if chosen_mode == ComposerApprovalMode.Unrestricted
                        && c.approval_mode != ComposerApprovalMode.Unrestricted
                    {
                        c.approval_requesting_since = now;
                    } else {
                        c.approval_requesting_since = -1.0;
                        c.approval_mode = chosen_mode;
                        c.emit_event(ChatComposerEvent.ApprovalModeChanged { mode: chosen_mode });
                    }
                    break;
                }
                ai += 1;
            }
        } else if c.open_menu == OpenMenu.Folder {
            var fi: i64 = 0;
            while fi < c.folders.len {
                if ui.was_clicked(folder_opt_eid(base, fi)) {
                    let picked = c.folders[fi];
                    if c.has_active_folder && c.active_folder == picked {
                        c.has_active_folder = false;
                        c.active_folder.resize(0);
                    } else {
                        c.has_active_folder = true;
                        c.active_folder = picked;
                    }
                    c.open_menu = OpenMenu.None;
                    c.emit_event(ChatComposerEvent.FolderChanged {
                        has_folder: c.has_active_folder,
                        folder: c.active_folder,
                    });
                    break;
                }
                fi += 1;
            }
        } else if c.open_menu == OpenMenu.Apps {
            var ai: i64 = 0;
            while ai < c.apps.len {
                let row_id = app_row_eid(base, ai);
                let sw_id = app_switch_eid(c.id_str, ai);
                if ui.was_clicked(row_id) || ui.was_clicked(sw_id) {
                    let app_id = c.apps[ai].id;
                    c.toggle_app(app_id);
                    break;
                }
                ai += 1;
            }
        }

        // Send button click.
        if ui.was_clicked(send_btn_eid(base)) {
            let _ = c.submit_prompt(ui);
        }
    }

    // Snapshot last non-empty state for smooth exit folds & popover close transitions.
    if c.has_pending_approval {
        c.has_last_approval = true;
        c.last_approval = c.pending_approval;
    }
    if c.attachments.len > 0 {
        c.last_attachments = c.attachments;
    }
    if c.open_menu != OpenMenu.None {
        c.last_open_menu = c.open_menu;
    }
}

// --- Brand Artwork & Tactile Button Helpers ---

fn render_model_artwork(ui: kui_ui::Ui&, provider: const u8[:], side: f32, p: kui::ProPalette) -> kui_ui::El {
    let art = kui::pro_app_artwork(provider);
    if art.len > 0 {
        return kui_ui::svg_el(ui, art, side, 24.0, p.ink);
    }
    let bm, ok = kui::infer_app_brand(provider);
    if ok {
        return kui::brand_mark_el(ui, bm, side, p.ink);
    }
    kui::pro_icon(ui, kui::ProIcon.Sparkles, side, p.strong)
}

fn render_small_pro_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    lbl: const u8[:],
    has_icon: bool,
    icon: kui::ProIcon,
    style_kind: kui::ProBtnStyle,
    p: kui::ProPalette,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, key(eid, "hov"), ui.is_hovered(eid));
    let down = kui::pro_snappy(ui, key(eid, "prs"), ui.control_pressed(eid));
    let bg_c = match style_kind {
        Primary => p.primary,
        Secondary => p.card,
        Ghost => kgpui::transparent_black(),
        Danger => p.red_soft,
        Subtle => p.subtle,
    };
    let hov_c = match style_kind {
        Primary => kui::pro_mix_color(p.primary, p.on_primary, 0.12),
        Secondary => p.chip_hover,
        Ghost => p.hover,
        Danger => p.red.opacity(0.22),
        Subtle => p.hover,
    };
    let fg_base = match style_kind {
        Primary => p.on_primary,
        Danger => p.red_ink,
        Ghost => p.text,
        _ => p.ink,
    };
    let fg_c = if style_kind == kui::ProBtnStyle.Ghost {
        kui::pro_mix_color(fg_base, p.ink, hov * 0.85)
    } else {
        fg_base
    };
    let bdr_c = match style_kind {
        Primary => kgpui::transparent_black(),
        Ghost => kgpui::transparent_black(),
        Danger => p.red.opacity(0.28),
        _ => p.line_strong,
    };
    let face_bg = kui::pro_mix_color(bg_c, hov_c, hov);
    let inset: f32 = 1.0 * down;
    let icon_sz: f32 = 13.0 * (1.0 - 0.05 * down);

    var inner = kui_ui::div(ui)
        .relative()
        .top(0.5 * down)
        .flex_row()
        .items_center()
        .justify_center()
        .gap(5.0);
    if has_icon {
        inner = inner.child(kui::pro_icon(ui, icon, icon_sz, fg_c));
    }
    inner = inner.child(
        kui_ui::text_el(ui, lbl)
            .text_size(12.5)
            .font_medium()
            .text_color(fg_c)
            .whitespace_nowrap()
    );

    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(lbl)
        .tab_index(0)
        .relative()
        .h(28.0)
        .px_pad(9.0)
        .flex_none()
        .rounded(7.0)
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(
            kui_ui::div(ui)
                .absolute()
                .top(inset)
                .left(inset)
                .right(inset)
                .bottom(inset)
                .rounded(max(4.0, 7.0 - inset * 0.5))
                .bg(face_bg)
                .when(bdr_c.a > 0.001) { it.border_1().border_color(bdr_c) }
        )
        .child(inner)
}

fn render_pro_icon_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    icon: kui::ProIcon,
    side: f32,
    active: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, key(eid, "hov"), ui.is_hovered(eid));
    let down = kui::pro_snappy(ui, key(eid, "prs"), ui.control_pressed(eid));
    let act = kui::pro_phase(ui, key(eid, "act"), active, 0.18, 0.18);
    let base_bg = kui::pro_mix_color(kgpui::transparent_black(), p.chip, act);
    let face_bg = kui::pro_mix_color(base_bg, p.hover, hov * (1.0 - 0.35 * act));
    let fg_mid = kui::pro_mix_color(p.muted, p.ink, act);
    let fg = kui::pro_mix_color(fg_mid, p.ink, hov * 0.75);
    let raw_px = round(side * 0.56);
    let icon_px = min(16.0, max(12.0, raw_px)) * (1.0 - 0.10 * down);
    let inset: f32 = 1.3 * down;

    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .tab_index(0)
        .relative()
        .size(side)
        .flex_none()
        .rounded(7.0)
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(
            kui_ui::div(ui)
                .absolute()
                .top(inset)
                .left(inset)
                .right(inset)
                .bottom(inset)
                .rounded(max(4.0, 7.0 - inset * 0.5))
                .bg(face_bg)
        )
        .child(
            kui_ui::div(ui)
                .relative()
                .top(0.4 * down)
                .child(kui::pro_icon(ui, icon, icon_px, fg))
        )
}

fn render_send_button(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    enabled: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, key(eid, "hov"), ui.is_hovered(eid) && enabled);
    let down = kui::pro_snappy(ui, key(eid, "prs"), ui.control_pressed(eid) && enabled);
    let act = kui::pro_phase(ui, key(eid, "act"), enabled, 0.18, 0.18);

    let rest_bg = if p.dark { kui_ui::rgb(0x27272b) } else { kui_ui::rgb(0xf2f2f4) };
    let rest_bdr = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.06) };
    let base_bg = kui::pro_mix_color(rest_bg, p.primary, act);
    let hover_target = kui::pro_mix_color(p.primary, p.on_primary, 0.14);
    let face_bg = kui::pro_mix_color(base_bg, hover_target, hov * act);
    let bdr = kui::pro_mix_color(rest_bdr, kgpui::transparent_black(), act);
    let fg = kui::pro_mix_color(p.muted, p.on_primary, act);
    let icon_sz: f32 = 15.0 * (1.0 - 0.10 * down);
    let inset: f32 = 1.6 * down;

    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .tab_index(0)
        .ml(2.0)
        .size(28.0)
        .flex_none()
        .relative()
        .rounded(8.0)
        .flex_row()
        .items_center()
        .justify_center()
        .focus_ring(p.focus);
    if enabled {
        btn = btn.cursor_pointer();
    }
    btn
        .child(
            kui_ui::div(ui)
                .absolute()
                .top(inset)
                .left(inset)
                .right(inset)
                .bottom(inset)
                .rounded(max(4.0, 8.0 - inset * 0.5))
                .bg(face_bg)
                .when(bdr.a > 0.005) { it.border_1().border_color(bdr) }
        )
        .child(
            kui_ui::div(ui)
                .relative()
                .top(-0.8 * hov * act + 0.6 * down)
                .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, icon_sz, fg))
        )
}

// --- Loop-Bearing Slice UI Helpers (libtcc -O2 Safe) ---

fn render_single_chip(
    ui: kui_ui::Ui&,
    base: u64,
    att: const ComposerAttachment&,
    animate_in: bool,
    exiting_u: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let chip_eid = key(base, str("chip-in-", att.id));
    let st .= ui.state_of(chip_eid);
    if !st.initialized {
        st.initialized = true;
        if animate_in && !rm {
            st.clock.restart(rm);
        }
    }
    let age, moving = st.clock.time(0.18, rm);
    if moving { ui.request_animation_frame(); }
    let enter_t = kui::pro_ease(kui_ui::clamp01(age / 0.18));
    let t: f32 = if exiting_u >= 0.0 {
        (1.0 - kui::pro_ease(kui_ui::clamp01(exiting_u))) * enter_t
    } else {
        enter_t
    };

    let rm_eid = remove_att_eid(base, att.id);
    let rm_btn = render_pro_icon_btn(ui, rm_eid, "Remove attachment", kui::ProIcon.Close, 18.0, false, p);

    let chip_card = kui_ui::div(ui)
        .h(26.0)
        .pl(7.0)
        .pr(5.0)
        .flex_none()
        .rounded(7.0)
        .bg(p.subtle)
        .border_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(5.0)
        .child(kui::pro_icon(ui, kui::ProIcon.PageDoc, 13.0, p.blue))
        .child(
            kui_ui::text_el(ui, att.name)
                .text_size(12.0)
                .font_medium()
                .text_color(p.ink)
                .whitespace_nowrap()
        )
        .child(
            kui_ui::text_el(ui, att.size_label)
                .text_size(11.0)
                .text_color(p.faint)
                .whitespace_nowrap()
        )
        .child(rm_btn);

    kui_ui::div(ui)
        .relative()
        .top(3.0 * (1.0 - t))
        .opacity(t)
        .child(chip_card)
}

fn render_attachment_chips(
    ui: kui_ui::Ui&,
    base: u64,
    items: const ComposerAttachment[:],
    exiting: const ExitingAttachment[:],
    animate_in: bool,
    now: f64,
    p: kui::ProPalette,
) -> kui_ui::El {
    var row = kui_ui::div(ui)
        .pb(8.0)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(6.0);
    var idx: i64 = 0;
    while idx < items.len {
        row = row.child(render_single_chip(ui, base, items[idx], animate_in, -1.0, p));
        idx += 1;
    }
    var ex_i: i64 = 0;
    while ex_i < exiting.len {
        let u = kui_ui::clamp01(((now - exiting[ex_i].started_at) / 0.18) as f32);
        row = row.child(render_single_chip(ui, base, exiting[ex_i].attachment, animate_in, u, p));
        ex_i += 1;
    }
    row
}

fn render_waveform_bars(ui: kui_ui::Ui&, t: f32, rm: bool, bar_color: kgpui::Hsla) -> kui_ui::El {
    var waveform = kui_ui::div(ui)
        .mr(4.0)
        .h(22.0)
        .flex_row()
        .items_center()
        .gap(3.0);
    var idx: i64 = 0;
    while idx < 14 {
        let bar_h: f32 = if rm {
            6.0 + ((idx * 5) % 10)
        } else {
            let wave = sin(t * 6.8 + idx * 0.62) * 0.5 + 0.5;
            let env = sin((idx / 13.0) * 3.14159265);
            round(4.0 + 13.0 * wave * (0.35 + 0.65 * env)) as f32
        };
        waveform = waveform.child(
            kui_ui::div(ui)
                .w(2.5)
                .h(bar_h)
                .rounded(1.25)
                .bg(bar_color)
        );
        idx += 1;
    }
    waveform
}

fn render_connected_app_marks(
    ui: kui_ui::Ui&,
    apps: const ComposerApp[:],
    p: kui::ProPalette,
) -> kui_ui::El, i64 {
    var marks = kui_ui::div(ui).flex_row().items_center().gap(5.0);
    var shown: i64 = 0;
    var idx: i64 = 0;
    while idx < apps.len && shown < 4 {
        if apps[idx].connected {
            let art = kui::pro_app_artwork(apps[idx].id);
            if art.len > 0 {
                marks = marks.child(kui_ui::svg_el(ui, art, 13.5, 24.0, p.ink));
            } else {
                let bm, ok = kui::infer_app_brand(apps[idx].id);
                if ok {
                    marks = marks.child(kui::brand_mark_el(ui, bm, 13.5, p.ink));
                } else {
                    marks = marks.child(kui::pro_app_tile(ui, apps[idx].id, 14.0));
                }
            }
            shown += 1;
        }
        idx += 1;
    }
    return marks, shown;
}

fn render_model_rows(
    ui: kui_ui::Ui&,
    base: u64,
    models: const ChatModelOption[:],
    active_idx: i64,
    cursor: i64,
    surf_eid: u64,
    pill_ready: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let clamped_cur = if models.len > 0 { min(models.len - 1, max(0, cursor)) } else { 0 };
    var wrap = kui_ui::div(ui)
        .id_u64(surf_eid)
        .relative()
        .w_full()
        .flex_col()
        .gap(2.0);
    if models.len > 0 {
        wrap = wrap.child(kui::pro_pill_indicator(
            ui,
            surf_eid,
            model_opt_eid(base, clamped_cur),
            7.0,
            p.hover,
            kgpui::transparent_black(),
            false,
        ));
    }
    var idx: i64 = 0;
    while idx < models.len {
        let m = models[idx];
        let sel = idx == active_idx;
        let highlighted = idx == clamped_cur;
        let row_eid = model_opt_eid(base, idx);
        let name_el = if sel {
            kui_ui::text_el(ui, m.name).text_size(12.5).font_semibold().text_color(p.strong)
        } else {
            kui_ui::text_el(ui, m.name).text_size(12.5).font_medium().text_color(p.strong)
        };
        let chk_el = kui_ui::div(ui)
            .w(if sel { 15.0 } else { 0.0 })
            .h(15.0)
            .flex_none()
            .overflow_hidden()
            .child(kui::pro_check_draw(ui, key_idx(base, "opt-model-chk", idx), sel, 15.0, false, p.blue));
        wrap = wrap.child(
            kui_ui::div(ui)
                .id_u64(row_eid)
                .role(kgpui::Role.ListBoxOption)
                .aria_label(m.name)
                .selected(sel)
                .tab_index(0)
                .relative()
                .w_full()
                .px_pad(8.0)
                .py_pad(6.0)
                .rounded(7.0)
                .bg(if highlighted && !pill_ready { p.hover } else { kgpui::transparent_black() })
                .cursor_pointer()
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .gap(9.0)
                .child(render_model_artwork(ui, m.provider, 16.0, p))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .child(name_el)
                        .child(kui_ui::text_el(ui, m.description).text_size(11.5).text_color(p.muted).truncate())
                )
                .child(chk_el)
        );
        idx += 1;
    }
    wrap
}

fn render_approval_rows(
    ui: kui_ui::Ui&,
    base: u64,
    active_mode: ComposerApprovalMode,
    cursor: i64,
    surf_eid: u64,
    pill_ready: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let clamped_cur = min(2, max(0, cursor));
    let modes: ComposerApprovalMode[3] = [
        ComposerApprovalMode.RequestApproval,
        ComposerApprovalMode.ApproveEdits,
        ComposerApprovalMode.Unrestricted,
    ];
    let descs: const u8[:][3] = [
        kui::tr(ui, "Ask before running external tools", "执行外部工具前确认"),
        kui::tr(ui, "Auto-apply file edits, ask on network", "自动写入代码，联网前询问"),
        kui::tr(ui, "Run commands & tools without prompts", "无需确认直接自主执行"),
    ];

    var wrap = kui_ui::div(ui)
        .id_u64(surf_eid)
        .relative()
        .w_full()
        .flex_col()
        .gap(2.0)
        .child(kui::pro_pill_indicator(
            ui,
            surf_eid,
            approval_opt_eid(base, clamped_cur),
            7.0,
            p.hover,
            kgpui::transparent_black(),
            false,
        ));

    var idx: i64 = 0;
    while idx < 3 {
        let mode = modes[idx];
        let sel = mode == active_mode;
        let highlighted = idx == clamped_cur;
        let alert_tone = mode == ComposerApprovalMode.Unrestricted;
        let mode_lbl = mode.label(ui);
        let chk_el = kui_ui::div(ui)
            .w(if sel { 15.0 } else { 0.0 })
            .h(15.0)
            .flex_none()
            .overflow_hidden()
            .child(kui::pro_check_draw(ui, key_idx(base, "opt-appr-chk", idx), sel, 15.0, false, p.blue));
        wrap = wrap.child(
            kui_ui::div(ui)
                .id_u64(approval_opt_eid(base, idx))
                .role(kgpui::Role.ListBoxOption)
                .aria_label(mode_lbl)
                .selected(sel)
                .tab_index(0)
                .relative()
                .w_full()
                .px_pad(8.0)
                .py_pad(6.0)
                .rounded(7.0)
                .bg(if highlighted && !pill_ready { p.hover } else { kgpui::transparent_black() })
                .cursor_pointer()
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .child(
                            kui_ui::text_el(ui, mode_lbl)
                                .text_size(12.5)
                                .font_medium()
                                .text_color(if alert_tone { p.red_ink } else { p.strong })
                        )
                        .child(kui_ui::text_el(ui, descs[idx]).text_size(11.5).text_color(p.muted))
                )
                .child(chk_el)
        );
        idx += 1;
    }
    wrap
}

fn render_folder_rows(
    ui: kui_ui::Ui&,
    base: u64,
    folders: const u8[..64][:],
    has_active: bool,
    active_folder: const u8[:],
    cursor: i64,
    surf_eid: u64,
    pill_ready: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let clamped_cur = if folders.len > 0 { min(folders.len - 1, max(0, cursor)) } else { 0 };
    var wrap = kui_ui::div(ui)
        .id_u64(surf_eid)
        .relative()
        .w_full()
        .flex_col()
        .gap(2.0);
    if folders.len > 0 {
        wrap = wrap.child(kui::pro_pill_indicator(
            ui,
            surf_eid,
            folder_opt_eid(base, clamped_cur),
            7.0,
            p.hover,
            kgpui::transparent_black(),
            false,
        ));
    }
    var idx: i64 = 0;
    while idx < folders.len {
        let folder = folders[idx];
        let sel = has_active && folder == active_folder;
        let highlighted = idx == clamped_cur;
        let chk_el = kui_ui::div(ui)
            .w(if sel { 15.0 } else { 0.0 })
            .h(15.0)
            .flex_none()
            .overflow_hidden()
            .child(kui::pro_check_draw(ui, key_idx(base, "opt-folder-chk", idx), sel, 15.0, false, p.blue));
        wrap = wrap.child(
            kui_ui::div(ui)
                .id_u64(folder_opt_eid(base, idx))
                .role(kgpui::Role.ListBoxOption)
                .aria_label(folder)
                .selected(sel)
                .tab_index(0)
                .relative()
                .w_full()
                .h(30.0)
                .px_pad(8.0)
                .rounded(7.0)
                .bg(if highlighted && !pill_ready { p.hover } else { kgpui::transparent_black() })
                .cursor_pointer()
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Folder, 14.0, p.blue))
                .child(kui_ui::text_el(ui, folder).flex_1().truncate().text_size(12.5).text_color(p.strong))
                .child(chk_el)
        );
        idx += 1;
    }
    wrap
}

fn render_app_rows(
    ui: kui_ui::Ui&,
    id_str: const u8[:],
    base: u64,
    apps: const ComposerApp[:],
    cursor: i64,
    surf_eid: u64,
    pill_ready: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let clamped_cur = if apps.len > 0 { min(apps.len - 1, max(0, cursor)) } else { 0 };
    var wrap = kui_ui::div(ui)
        .id_u64(surf_eid)
        .relative()
        .w_full()
        .flex_col()
        .gap(2.0);
    if apps.len > 0 {
        wrap = wrap.child(kui::pro_pill_indicator(
            ui,
            surf_eid,
            app_row_eid(base, clamped_cur),
            7.0,
            p.hover,
            kgpui::transparent_black(),
            false,
        ));
    }
    var idx: i64 = 0;
    while idx < apps.len {
        let app_item = apps[idx];
        let highlighted = idx == clamped_cur;
        let sw_str = app_switch_id_str(id_str, idx);
        let sw_eid = kui_ui::eid_hash(sw_str);
        // `update()` already flipped `app_item.connected` on click; pass pre-click value so
        // `pro_switch_aria` flips once to `app_item.connected` on this exact frame.
        let sw_in = if ui.was_clicked(sw_eid) { !app_item.connected } else { app_item.connected };
        let sw_el, _ = kui::pro_switch_aria(ui, sw_str, sw_in, app_item.name, 34.0, 20.0, false);
        wrap = wrap.child(
            kui_ui::div(ui)
                .id_u64(app_row_eid(base, idx))
                .relative()
                .w_full()
                .h(34.0)
                .px_pad(8.0)
                .rounded(7.0)
                .bg(if highlighted && !pill_ready { p.hover } else { kgpui::transparent_black() })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(kui::pro_app_tile(ui, app_item.id, 18.0))
                        .child(kui_ui::text_el(ui, app_item.name).text_size(12.5).font_medium().text_color(p.strong))
                )
                .child(sw_el)
        );
        idx += 1;
    }
    wrap
}

// --- Section Renderers ---

fn render_popover_section(
    c: const ChatComposer&,
    ui: kui_ui::Ui&,
    base: u64,
    width: f32,
    p: kui::ProPalette,
) -> kui_ui::El, bool {
    let popover_open = c.open_menu != OpenMenu.None;
    let pop_amt = kui::pro_phase(ui, key(base, "composer-popover"), popover_open, 0.20, 0.15);
    if !popover_open && pop_amt <= 0.001 {
        return kui_ui::div(ui), false;
    }
    let shown = if popover_open { c.open_menu } else { c.last_open_menu };
    if shown == OpenMenu.None {
        return kui_ui::div(ui), false;
    }

    let align_right = shown == OpenMenu.Model || shown == OpenMenu.Apps;
    let pop_w = min(276.0, max(200.0, width - 24.0));

    var panel = kui_ui::div(ui)
        .w(pop_w)
        .p(5.0)
        .rounded(11.0)
        .bg(if p.dark { kui_ui::rgb(0x202024) } else { kui_ui::rgb(0xffffff) })
        .border_1()
        .border_color(p.line_strong)
        .shadow_lg()
        .flex_col()
        .gap(2.0);

    match shown {
        Model => {
            let surf_eid = key(base, "pop-pill-menu-model");
            let clamped = if c.models.len > 0 { min(c.models.len - 1, max(0, c.menu_cursor)) } else { 0 };
            let pill_ready = c.models.len > 0
                && ui.bounds_of(surf_eid).size.width >= 1.0
                && ui.bounds_of(model_opt_eid(base, clamped)).size.height >= 1.0;
            panel = panel
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "SELECT MODEL", "选择模型"))
                        .px_pad(8.0).py_pad(4.0).text_size(11.0).font_semibold().text_color(p.muted)
                )
                .child(render_model_rows(ui, base, c.models, c.active_model_idx, c.menu_cursor, surf_eid, pill_ready, p));
        },
        Approval => {
            let surf_eid = key(base, "pop-pill-menu-approval");
            let clamped = min(2, max(0, c.menu_cursor));
            let pill_ready = ui.bounds_of(surf_eid).size.width >= 1.0
                && ui.bounds_of(approval_opt_eid(base, clamped)).size.height >= 1.0;
            panel = panel.child(render_approval_rows(ui, base, c.approval_mode, c.menu_cursor, surf_eid, pill_ready, p));
            if !c.has_pending_approval {
                panel = panel.child(
                    kui_ui::div(ui)
                        .mt(3.0)
                        .pt(3.0)
                        .border_t_1()
                        .border_color(p.line)
                        .child(render_small_pro_btn(
                            ui,
                            requeue_tool_eid(base),
                            kui::tr(ui, "Simulate tool approval request", "模拟工具权限请求"),
                            true,
                            kui::ProIcon.Shield,
                            kui::ProBtnStyle.Ghost,
                            p,
                        ))
                );
            }
        },
        Folder => {
            let surf_eid = key(base, "pop-pill-menu-folder");
            let clamped = if c.folders.len > 0 { min(c.folders.len - 1, max(0, c.menu_cursor)) } else { 0 };
            let pill_ready = c.folders.len > 0
                && ui.bounds_of(surf_eid).size.width >= 1.0
                && ui.bounds_of(folder_opt_eid(base, clamped)).size.height >= 1.0;
            panel = panel
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "WORKSPACE FOLDER", "工作区目录"))
                        .px_pad(8.0).py_pad(4.0).text_size(11.0).font_semibold().text_color(p.muted)
                )
                .child(render_folder_rows(
                    ui,
                    base,
                    c.folders,
                    c.has_active_folder,
                    c.active_folder,
                    c.menu_cursor,
                    surf_eid,
                    pill_ready,
                    p,
                ));
        },
        Apps => {
            let surf_eid = key(base, "pop-pill-menu-apps");
            let clamped = if c.apps.len > 0 { min(c.apps.len - 1, max(0, c.menu_cursor)) } else { 0 };
            let pill_ready = c.apps.len > 0
                && ui.bounds_of(surf_eid).size.width >= 1.0
                && ui.bounds_of(app_row_eid(base, clamped)).size.height >= 1.0;
            panel = panel
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "CONNECTED APPS", "已连接的工具应用"))
                        .px_pad(8.0).py_pad(4.0).text_size(11.0).font_semibold().text_color(p.muted)
                )
                .child(render_app_rows(ui, c.id_str, base, c.apps, c.menu_cursor, surf_eid, pill_ready, p));
        },
        None => {},
    }

    let vtx = kui::pro_view_transition(ui, key(base, "composer-pop-vtx"), open_menu_idx(shown), panel);
    var align_row = kui_ui::div(ui).w_full().mb(8.0).flex_row();
    if align_right {
        align_row = align_row.justify_end();
    }
    align_row = align_row.child(kui_ui::div(ui).w(pop_w).child(vtx));

    let dy: f32 = 5.0 * (1.0 - pop_amt);
    let presence = kui_ui::div(ui)
        .relative()
        .w_full()
        .top(dy)
        .opacity(pop_amt)
        .child(align_row);
    return presence, true;
}

fn render_approval_banner_fold(
    c: const ChatComposer&,
    ui: kui_ui::Ui&,
    base: u64,
    p: kui::ProPalette,
) -> kui_ui::El, bool {
    let banner_open = c.has_pending_approval;
    let banner_amt = kui::pro_phase(ui, key(base, "tool-approval-phase"), banner_open, 0.24, 0.24);
    if !banner_open && banner_amt <= 0.001 {
        return kui_ui::div(ui), false;
    }
    if !c.has_pending_approval && !c.has_last_approval {
        return kui_ui::div(ui), false;
    }
    let req = if c.has_pending_approval { c.pending_approval } else { c.last_approval };

    var body = kui_ui::div(ui)
        .w_full()
        .px_pad(10.0)
        .pt(8.0)
        .pb(6.0)
        .flex_col()
        .gap(4.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .flex_wrap()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .min_w_0()
                        .flex_1()
                        .child(kui::pro_app_tile(ui, req.app, 18.0))
                        .child(
                            kui_ui::text_el(ui, req.summary)
                                .flex_1()
                                .min_w_0()
                                .truncate()
                                .text_size(12.0)
                                .font_medium()
                                .text_color(p.ink)
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .child(render_small_pro_btn(
                            ui,
                            tool_inspect_eid(base),
                            kui::tr(ui, "Inspect", "查看参数"),
                            false,
                            kui::ProIcon.Eye,
                            kui::ProBtnStyle.Ghost,
                            p,
                        ))
                        .child(render_small_pro_btn(
                            ui,
                            tool_deny_eid(base),
                            kui::tr(ui, "Deny", "拒绝"),
                            false,
                            kui::ProIcon.Close,
                            kui::ProBtnStyle.Secondary,
                            p,
                        ))
                        .child(render_small_pro_btn(
                            ui,
                            tool_allow_eid(base),
                            kui::tr(ui, "Allow", "允许执行"),
                            true,
                            kui::ProIcon.Check,
                            kui::ProBtnStyle.Primary,
                            p,
                        ))
                )
        );

    let payload_amt = kui::pro_phase(ui, key(base, "tool-payload-phase"), c.inspect_payload_open, 0.24, 0.24);
    if c.inspect_payload_open || payload_amt > 0.001 {
        let payload_card = kui_ui::div(ui)
            .pt(2.0)
            .child(
                kui_ui::div(ui)
                    .px_pad(8.0)
                    .py_pad(5.0)
                    .rounded(6.0)
                    .bg(p.card)
                    .border_1()
                    .border_color(p.line)
                    .child(kui_ui::text_el(ui, req.payload).text_size(11.0).text_color(p.text))
            );
        body = body.child(kui::pro_fold(
            ui,
            key(base, "tool-payload-fold"),
            kui::pro_ease(payload_amt),
            34.0,
            payload_card,
        ));
    }

    let folded = kui::pro_fold(
        ui,
        key(base, "tool-approval-fold"),
        kui::pro_ease(banner_amt),
        54.0,
        body,
    );
    return folded, true;
}

// --- Top-Level Render ---

fn render(c: ChatComposer&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let base = root_eid(c.id_str);

    // Measure actual container width via `ui.bounds_of` (breakpoint < 440.0).
    let measured = ui.bounds_of(base).size.width;
    let vp_changed = abs(ui.viewport_w - c.last_vp_w) > 0.5;
    c.last_vp_w = ui.viewport_w;
    let width: f32 = if measured > 10.0 && !vp_changed {
        measured
    } else if ui.viewport_w > 10.0 {
        ui.viewport_w
    } else {
        c.measured_width
    };
    if abs(c.measured_width - width) > 1.0 {
        c.measured_width = width;
        ui.request_animation_frame();
    }
    let compact = width < 440.0;

    // Handle input, keyboard navigation, and state updates.
    c.update(ui, base);

    let now = kui_ui::now_secs();

    // Settle simulated Unrestricted elevation handshake after `load_ms` (default 1100ms).
    var requesting_access = false;
    if c.approval_requesting_since >= 0.0 {
        let elapsed_ms = ((now - c.approval_requesting_since) * 1000.0) as i64;
        if rm || elapsed_ms >= c.load_ms {
            c.approval_requesting_since = -1.0;
            c.approval_mode = ComposerApprovalMode.Unrestricted;
            c.emit_event(ChatComposerEvent.ApprovalModeChanged {
                mode: ComposerApprovalMode.Unrestricted,
            });
        } else {
            requesting_access = true;
            ui.request_animation_frame();
        }
    }

    // Loading skeleton state (`p.tray` card + two shimmer bars).
    if c.loading {
        if !c.skeleton_init {
            c.skeleton_init = true;
            c.skeleton_clock.restart(rm);
        }
        let sk_age = c.skeleton_clock.age(rm);
        let sk_phase = if rm { 0.0 } else { (sk_age / 1.4) - floor(sk_age / 1.4) };
        if !rm { ui.request_animation_frame(); }
        let bar1_w = min(480.0, max(120.0, width - 60.0));
        let bar2_w = min(320.0, max(96.0, width - 60.0));
        return kui_ui::div(ui)
            .id_u64(base)
            .w_full()
            .flex_row()
            .justify_center()
            .p(16.0)
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .max_w(620.0)
                    .p(14.0)
                    .rounded(16.0)
                    .bg(p.tray)
                    .border_1()
                    .border_color(p.line)
                    .flex_col()
                    .gap(10.0)
                    .child(kui::pro_skeleton_bar_shimmer(ui, bar1_w, 46.0, 10.0, sk_phase + 0.3))
                    .child(kui::pro_skeleton_bar_shimmer(ui, bar2_w, 24.0, 6.0, sk_phase + 0.6))
            );
    }

    // Empty / disabled state (`"Composer disabled"` + `"Enable composer"` CTA).
    if c.empty {
        return kui_ui::div(ui)
            .id_u64(base)
            .w_full()
            .flex_row()
            .justify_center()
            .p(16.0)
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .max_w(620.0)
                    .rounded(14.0)
                    .bg(p.card)
                    .border_1()
                    .border_color(p.line)
                    .child(
                        kui_ui::div(ui)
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
                                    .child(kui::pro_icon(ui, kui::ProIcon.NewChat, 18.0, p.muted))
                            )
                            .child(
                                kui_ui::text_el(ui, kui::tr(ui, "Composer disabled", "输入器当前未启用"))
                                    .text_size(14.0)
                                    .font_medium()
                                    .text_color(p.ink)
                            )
                            .child(
                                kui_ui::text_el(
                                    ui,
                                    kui::tr(
                                        ui,
                                        "Connect a model provider to start prompting and running tools.",
                                        "请先启用模型提供方以开始对话并调用已连接的应用工具。",
                                    ),
                                )
                                .max_w(320.0)
                                .text_size(13.0)
                                .line_height(19.0)
                                .text_color(p.muted)
                                .text_center()
                            )
                            .child(
                                kui_ui::div(ui)
                                    .pt(4.0)
                                    .child(render_small_pro_btn(
                                        ui,
                                        enable_composer_eid(base),
                                        kui::tr(ui, "Enable composer", "启用输入器"),
                                        false,
                                        kui::ProIcon.NewChat,
                                        kui::ProBtnStyle.Secondary,
                                        p,
                                    ))
                            )
                    )
            );
    }

    let recording = c.is_recording();
    let rec_elapsed: f32 = if recording {
        if !rm { ui.request_animation_frame(); }
        max(0.0, (now - c.recording_since) as f32)
    } else {
        0.0
    };

    if c.prune_exiting_attachments(now, rm) {
        ui.request_animation_frame();
    }

    let draft_trimmed = trim_ws(kui::text_value(c.editor));
    let draft_non_empty = draft_trimmed.len > 0 || c.attachments.len > 0;

    // 1. Inline Tool Approval Banner fold.
    let approval_banner_el, has_approval_banner = render_approval_banner_fold(c, ui, base, p);

    // 2. Attachment Chips fold inside write card.
    let chips_open = c.attachments.len > 0 || c.exiting_attachments.len > 0;
    let chips_amt = kui::pro_phase(ui, key(base, "att-chips-phase"), chips_open, 0.24, 0.24);
    let has_chips_fold = chips_open || chips_amt > 0.001;

    // 3. Message Editor or Live Voice Dictation Draft Surface.
    let ph: const u8[:] = if c.custom_placeholder {
        c.placeholder
    } else {
        kui::tr(ui, "Start by typing…", "开始输入…")
    };
    let field_area = if recording {
        let conf, trail = split_dictation_words(c.dictation_script, if rm { 99.0 } else { rec_elapsed });
        var dict_area = kui_ui::div(ui)
            .min_h(44.0)
            .px_pad(4.0)
            .flex_row()
            .flex_wrap()
            .items_start()
            .gap_x(4.0);
        if conf.len > 0 {
            dict_area = dict_area.child(kui_ui::text_el(ui, conf).text_size(13.0).line_height(20.0).text_color(p.strong));
        }
        if trail.len > 0 {
            dict_area = dict_area.child(kui_ui::text_el(ui, trail).text_size(13.0).line_height(20.0).text_color(p.muted));
        }
        dict_area
    } else {
        kui_ui::div(ui)
            .id_u64(editor_hit_eid(base))
            .min_h(44.0)
            .px_pad(4.0)
            .w_full()
            .cursor_text()
            .child(kui::input_multi(
                ui,
                c.editor,
                ph,
                14.0,
                21.0,
                44.0,
                160.0,
                p.ink,
                p.muted,
                p.accent_soft,
            ))
    };

    // 4. Toolbar inside write card.
    let active_m_val, has_active_m = c.active_model();
    let active_m = if has_active_m {
        active_m_val
    } else {
        model_option_new("claude-sonnet", "Claude Sonnet 4.5", "claude", "")
    };
    let is_unrestricted = c.approval_mode == ComposerApprovalMode.Unrestricted;
    let appr_fg = if is_unrestricted { p.red_ink } else { p.text };
    let appr_open = c.open_menu == OpenMenu.Approval;
    let appr_eid = approval_btn_eid(base);
    let appr_down = kui::pro_snappy(ui, key(appr_eid, "prs"), ui.control_pressed(appr_eid));

    var appr_btn = kui_ui::div(ui)
        .id_u64(appr_eid)
        .role(kgpui::Role.Button)
        .aria_label(c.approval_mode.label(ui))
        .expanded(appr_open)
        .tab_index(0)
        .relative()
        .h(28.0)
        .px_pad(8.0)
        .flex_none()
        .rounded(8.0)
        .bg(if appr_open { if is_unrestricted { p.red_soft } else { p.hover } } else { kgpui::transparent_black() })
        .hover_bg(if is_unrestricted { p.red_soft } else { p.hover })
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(6.0);
    var appr_inner = kui_ui::div(ui)
        .relative()
        .top(0.4 * appr_down)
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(kui::pro_svg(ui, SVG_HAND_PALM, 14.0, 24.0, appr_fg));
    if !compact {
        if requesting_access {
            appr_inner = appr_inner.child(kui::pro_shimmer_text(
                ui,
                key(base, "req-shim"),
                kui::tr(ui, "Requesting access…", "正在请求权限…"),
                p.muted,
                p.strong,
                12.5,
                17.5,
            ));
        } else {
            appr_inner = appr_inner.child(kui::pro_swap_label(
                ui,
                key(base, "appr-mode-lbl"),
                c.approval_mode.label(ui),
                12.5,
                appr_fg,
                false,
            ));
        }
    }
    appr_btn = appr_btn.child(appr_inner);

    let left_tools = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(4.0)
        .min_w_0()
        .child(render_pro_icon_btn(
            ui,
            attach_btn_eid(base),
            kui::tr(ui, "Add attachment", "添加附件"),
            kui::ProIcon.Plus,
            28.0,
            false,
            p,
        ))
        .child(appr_btn);

    let right_tools = if recording {
        let commit_eid = voice_commit_eid(base);
        let commit_hov = kui::pro_snappy(ui, key(commit_eid, "hov"), ui.is_hovered(commit_eid));
        let commit_down = kui::pro_snappy(ui, key(commit_eid, "prs"), ui.control_pressed(commit_eid));
        let commit_bg = kui::pro_mix_color(p.primary, kui::pro_mix_color(p.primary, p.on_primary, 0.14), commit_hov);
        let commit_inset: f32 = 1.2 * commit_down;
        kui_ui::div(ui)
            .flex_none()
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(render_waveform_bars(ui, rec_elapsed, rm, p.blue))
            .child(render_pro_icon_btn(
                ui,
                voice_discard_eid(base),
                kui::tr(ui, "Discard recording", "放弃录音"),
                kui::ProIcon.Close,
                28.0,
                false,
                p,
            ))
            .child(
                kui_ui::div(ui)
                    .id_u64(commit_eid)
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Use recording", "使用语音转写"))
                    .tab_index(0)
                    .relative()
                    .size(28.0)
                    .flex_none()
                    .rounded(8.0)
                    .cursor_pointer()
                    .focus_ring(p.focus)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(
                        kui_ui::div(ui)
                            .absolute()
                            .top(commit_inset)
                            .left(commit_inset)
                            .right(commit_inset)
                            .bottom(commit_inset)
                            .rounded(max(4.0, 8.0 - commit_inset * 0.5))
                            .bg(commit_bg)
                    )
                    .child(
                        kui_ui::div(ui)
                            .relative()
                            .top(0.4 * commit_down)
                            .child(kui::pro_icon(ui, kui::ProIcon.Check, 15.0 * (1.0 - 0.08 * commit_down), p.on_primary))
                    )
            )
    } else {
        let model_open = c.open_menu == OpenMenu.Model;
        let auto_model = is_auto_model(active_m);
        let mdl_eid = model_btn_eid(base);
        let mdl_down = kui::pro_snappy(ui, key(mdl_eid, "prs"), ui.control_pressed(mdl_eid));
        var mdl_inner = kui_ui::div(ui)
            .relative()
            .top(0.4 * mdl_down)
            .flex_row()
            .items_center()
            .gap(5.0);
        if !auto_model {
            mdl_inner = mdl_inner.child(render_model_artwork(ui, active_m.provider, 14.0, p));
        }
        mdl_inner = mdl_inner
            .child(
                kui_ui::div(ui)
                    .max_w(if compact { 100.0 } else { 150.0 })
                    .overflow_hidden()
                    .child(kui::pro_swap_label(
                        ui,
                        key(base, "active-model-lbl"),
                        active_m.name,
                        13.0,
                        p.ink,
                        true,
                    ))
            )
            .child(kui::pro_icon(
                ui,
                if model_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown },
                13.0,
                p.muted,
            ));

        let mdl_btn = kui_ui::div(ui)
            .id_u64(mdl_eid)
            .role(kgpui::Role.Button)
            .aria_label(str("Model: ", active_m.name))
            .expanded(model_open)
            .tab_index(0)
            .h(28.0)
            .pl(8.0)
            .pr(6.0)
            .flex_none()
            .rounded(8.0)
            .bg(if model_open { p.hover } else { kgpui::transparent_black() })
            .hover_bg(p.hover)
            .cursor_pointer()
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .child(mdl_inner);

        kui_ui::div(ui)
            .flex_none()
            .flex_row()
            .items_center()
            .gap(4.0)
            .child(mdl_btn)
            .child(render_pro_icon_btn(
                ui,
                voice_btn_eid(base),
                kui::tr(ui, "Voice input", "语音输入"),
                kui::ProIcon.Mic,
                28.0,
                false,
                p,
            ))
            .child(render_send_button(
                ui,
                send_btn_eid(base),
                kui::tr(ui, "Send message", "发送消息"),
                draft_non_empty,
                p,
            ))
    };

    var write_card = kui_ui::div(ui)
        .w_full()
        .p(14.0)
        .pb(10.0)
        .rounded(15.0)
        .bg(p.card)
        .border_1()
        .border_color(if c.editor_focused { p.line_strong } else { p.line })
        .shadow_sm()
        .flex_col();

    if has_chips_fold {
        let chips_row = if chips_open {
            render_attachment_chips(ui, base, c.attachments, c.exiting_attachments, c.animate_added_chips, now, p)
        } else {
            render_attachment_chips(ui, base, c.last_attachments, [], c.animate_added_chips, now, p)
        };
        write_card = write_card.child(kui::pro_fold(
            ui,
            key(base, "att-chips-fold"),
            kui::pro_ease(chips_amt),
            34.0,
            chips_row,
        ));
    }

    write_card = write_card
        .child(field_area)
        .child(
            kui_ui::div(ui)
                .mt(12.0)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(left_tools)
                .child(right_tools)
        );

    // 5. Bottom Tray Footer: Folder picker (left) + Connected apps with multicolor marks (right).
    let folder_lbl: const u8[:] = if c.has_active_folder {
        c.active_folder
    } else {
        kui::tr(ui, "Work in a folder", "选择工作目录")
    };
    let app_marks, shown_apps = render_connected_app_marks(ui, c.apps, p);
    var apps_btn = kui_ui::div(ui)
        .id_u64(apps_btn_eid(base))
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Connect apps", "连接应用"))
        .expanded(c.open_menu == OpenMenu.Apps)
        .tab_index(0)
        .h(26.0)
        .px_pad(8.0)
        .flex_none()
        .rounded(8.0)
        .bg(if c.open_menu == OpenMenu.Apps { p.hover } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(7.0)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Connect apps", "连接应用"))
                .text_size(12.5)
                .text_color(p.muted)
                .whitespace_nowrap()
        );
    if shown_apps > 0 {
        apps_btn = apps_btn.child(app_marks);
    }

    let folder_slot = if c.folders.len > 0 {
        kui_ui::div(ui)
            .id_u64(folder_btn_eid(base))
            .role(kgpui::Role.Button)
            .aria_label(folder_lbl)
            .expanded(c.open_menu == OpenMenu.Folder)
            .tab_index(0)
            .h(26.0)
            .px_pad(8.0)
            .min_w_0()
            .rounded(8.0)
            .bg(if c.open_menu == OpenMenu.Folder { p.hover } else { kgpui::transparent_black() })
            .hover_bg(p.hover)
            .cursor_pointer()
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(kui::pro_svg(ui, SVG_BLUE_FOLDER, 14.0, 12.0, kui_ui::rgb(0x0099ff)))
            .child(
                kui_ui::text_el(ui, folder_lbl)
                    .truncate()
                    .text_size(12.5)
                    .text_color(if c.has_active_folder { p.ink } else { p.muted })
                    .whitespace_nowrap()
            )
    } else {
        kui_ui::div(ui)
    };

    let tray_footer = kui_ui::div(ui)
        .h(34.0)
        .px_pad(8.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(folder_slot)
        .child(apps_btn);

    // 6. Floating Popover above outer tray.
    let popover_el, has_popover = render_popover_section(c, ui, base, width, p);

    let outer_tray_bg = if p.dark { kui_ui::rgb(0x161618) } else { kui_ui::rgb(0xf4f4f5) };
    var outer_tray = kui_ui::div(ui)
        .w_full()
        .p(3.0)
        .rounded(18.0)
        .bg(outer_tray_bg)
        .border_1()
        .border_color(p.line)
        .shadow_md()
        .flex_col();
    if has_approval_banner {
        outer_tray = outer_tray.child(approval_banner_el);
    }
    outer_tray = outer_tray.child(write_card).child(tray_footer);

    var container = kui_ui::div(ui)
        .w_full()
        .max_w(620.0)
        .flex_col();
    if has_popover {
        container = container.child(popover_el);
    }
    container = container.child(outer_tray);

    var root = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Message composer", "消息输入框"))
        .relative()
        .w_full()
        .min_w_0()
        .p(if compact { 12.0 } else { 20.0 })
        .flex_col()
        .items_center()
        .child(container);

    // 7. Floating animated toast (`pro_timed_toast`, zero layout shift).
    if c.toast_msg.len > 0 && c.toast_timer.started >= 0.0 {
        root = root.child(kui::pro_timed_toast(ui, toast_eid(base), c.toast_timer, c.toast_msg));
    }
    root
}

// --- Session-Isolated Preview Demo (previews[16] + unique per-slot editor IDs) ---

var previews: ChatComposer[16] = [ChatComposer {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("chat-composer"); }
    buf48(str("chat-composer-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let composer .= previews[slot];
    if kui_ui::begin_demo(ui, str("demo:chat_composer:session:", slot)) {
        let sid = preview_slot_id(slot);
        composer = new(sid);
    }
    composer.render(ui)
}
