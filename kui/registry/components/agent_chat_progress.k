// AgentChatProgress — AI chat screen with a live step-by-step progress, output,
// and session context panel.
// Source-accurate pure-K port of KUI registry/src/components/agent_chat_progress.rs.

namespace kui_agent_chat_progress;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.draw;
import engine.path;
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

const HAND_APPROVAL_SVG: const u8[:] = "<path d=\"M52.53 32.66V24.85c0-2.75 2.23-4.97 4.97-4.97s4.97 2.22 4.97 4.97v17.18c0 11.29-9.15 20.44-20.45 20.44h-7.78M22.71 39.76l-6.77-7.9c-1.11-1.3-2.73-2.04-4.43-2.04h-.39c-3.01 0-5.45 2.44-5.45 5.45 0 1.08.32 2.13.92 3.02l9.82 14.73c3.94 5.91 10.57 9.45 17.66 9.45\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/><path d=\"M52.53 24.14v-7.81c0-2.75-2.22-4.97-4.97-4.97s-4.97 2.22-4.97 4.97v13.49\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/><path d=\"M42.6 29.82V10.65c0-2.74-2.23-4.97-4.97-4.97s-4.97 2.23-4.97 4.97V28.4\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/><path d=\"M32.66 28.4V16.33c0-2.75-2.23-4.97-4.97-4.97s-4.97 2.22-4.97 4.97v23.43\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";

const PLUG_CONNECTOR_SVG: const u8[:] = "<path d=\"M15.5 2V6M8.5 6V2\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M6.004 7.613C5.937 6.743 6.64 6 7.53 6h8.94c.89 0 1.593.743 1.526 1.613l-.184 2.379a10.02 10.02 0 0 1-1.68 4.785l-.6.885A3.07 3.07 0 0 1 12.984 17h-1.968a3.07 3.07 0 0 1-2.547-1.338l-.601-.885a10.02 10.02 0 0 1-1.68-4.785L6.004 7.613Z\" stroke=\"currentColor\" stroke-width=\"1.9\"/><path d=\"M12 17V22M11 9H13\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";

const GDOC_SVG: const u8[:] = "<path d=\"M14.5 2H6.2A2.2 2.2 0 0 0 4 4.2v15.6A2.2 2.2 0 0 0 6.2 22h11.6a2.2 2.2 0 0 0 2.2-2.2V7.5z\" fill=\"currentColor\"/><path d=\"M14.5 2v3.8a1.7 1.7 0 0 0 1.7 1.7H20z\" fill=\"#A1C2FA\"/><path d=\"M7.5 11h9v1.3h-9zM7.5 13.8h9v1.3h-9zM7.5 16.6h6v1.3h-6z\" fill=\"#ffffff\"/>";

const GSHEET_SVG: const u8[:] = "<path d=\"M14.5 2H6.2A2.2 2.2 0 0 0 4 4.2v15.6A2.2 2.2 0 0 0 6.2 22h11.6a2.2 2.2 0 0 0 2.2-2.2V7.5z\" fill=\"currentColor\"/><path d=\"M14.5 2v3.8a1.7 1.7 0 0 0 1.7 1.7H20z\" fill=\"#87CEAC\"/><path d=\"M7.5 10.5h9v8h-9z\" fill=\"#ffffff\"/><path d=\"M11.4 10.5h1.2v8h-1.2zM7.5 13.1h9v1.1h-9zM7.5 15.8h9v1.1h-9z\" fill=\"currentColor\"/>";

const WORD_SVG: const u8[:] = "<rect x=\"3\" y=\"3\" width=\"18\" height=\"18\" rx=\"3.5\" fill=\"currentColor\"/><path d=\"M6.6 8h1.7l1.2 5.5L10.9 8h1.6l1.4 5.5L15.1 8h1.7l-2.1 8.2h-1.6L11.7 11l-1.4 5.2H8.7z\" fill=\"#ffffff\"/>";

const MARKDOWN_SVG: const u8[:] = "<rect x=\"2.6\" y=\"6.1\" width=\"18.8\" height=\"11.8\" rx=\"2.2\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.4\"/><path d=\"M5.6 15V9h1.7l1.6 2.1L10.5 9h1.7v6h-1.7v-3.5l-1.6 2.1-1.6-2.1V15zm10.6 0-2.7-3.1h1.7V9h2v2.9h1.7z\" fill=\"currentColor\"/>";

// --- Public Domain Types (1:1 parity with Rust agent_chat_progress.rs) ---

enum ProgressStepState {
    Pending,
    Running,
    Done,
}

struct ProgressStep {
    id: u8[..32] = [],
    label: u8[..96] = [],
    state: ProgressStepState = ProgressStepState.Pending,
    earlier: bool = false,
}

enum ToolCallStatus {
    Running,
    Success,
    Error,
}

enum ToolGlyph {
    App { name: u8[..24] },
    Icon { icon: kui::ProIcon },
}

struct ChatToolCall {
    id: u8[..32] = [],
    glyph: ToolGlyph = ToolGlyph.Icon { icon: kui::ProIcon.Bolt },
    name: u8[..48] = [],
    summary: u8[..96] = [],
    duration: u8[..16] = [],
    status: ToolCallStatus = ToolCallStatus.Success,
    args: u8[..256] = [],
    result: u8[..256] = [],
}

enum ChatTurnPart {
    UserBubble { text: u8[..256] },
    ToolCall { call: ChatToolCall },
    Paragraph { text: u8[..320] },
    BulletSummary {
        heading: u8[..96],
        items: u8[..128][..4],
    },
}

enum OutputKind {
    GoogleDoc,
    GoogleSheet,
    WordDoc,
    Markdown,
}

struct SessionOutput {
    id: u8[..32] = [],
    name: u8[..64] = [],
    preview_title: u8[..64] = [],
    preview_excerpt: u8[..160] = [],
    source: u8[..32] = [],
    kind: OutputKind = OutputKind.GoogleDoc,
}

enum ApprovalPolicy {
    RequestApproval,
    AutoSafe,
    AlwaysAsk,
}

enum AgentChatProgressEvent {
    Navigate { label: u8[..64] },
    MessageSent { text: u8[..256] },
    OutputOpened { id: u8[..32] },
    RunStateChanged {
        running: bool,
        paused: bool,
    },
}

enum ComposerPopover {
    None,
    Add,
    Approval,
    Model,
}

struct AgentChatProgressScreen {
    id_str: const u8[:] = "agent-chat-progress",
    shell: kui::AppShell = kui::AppShell { id_str: "agent-chat-progress-shell", .. },
    standalone: bool = false,
    workspace: u8[..48] = [],
    user_name: u8[..48] = [],
    user_email: u8[..64] = [],
    loading: bool = false,
    empty: bool = false,
    composer_editor: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.InlineMulti, .. },
    editor_init: bool = false,
    turns: ChatTurnPart[..20] = [],
    expanded_tools: u8[..32][..16] = [],
    focused_tool_idx: i64 = 0,
    kb_nav_active: bool = false,
    copied_key: u8[..40] = [],
    copied_at: f64 = -10.0,
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    toast_msg: u8[..96] = [],
    steps: ProgressStep[..16] = [],
    show_earlier_steps: bool = false,
    panel_open: bool = true,
    sec_progress_open: bool = true,
    sec_outputs_open: bool = true,
    sec_used_open: bool = true,
    outputs: SessionOutput[..8] = [],
    featured_output: i64 = 0,
    approval_policy: ApprovalPolicy = ApprovalPolicy.RequestApproval,
    selected_model: u8[..32] = [],
    open_popover: ComposerPopover = ComposerPopover.None,
    last_popover: ComposerPopover = ComposerPopover.Model,
    voice_recording: bool = false,
    running: bool = false,
    paused: bool = false,
    last_run_paused: bool = false,
    sim_started: f64 = 0.0,
    sim_accum_ms: f32 = 0.0,
    boot_at: f64 = 0.0,
    measured_width: f32 = 960.0,
    scroll_to_bottom_pending: bool = false,
    scroll_clamp_pending: bool = false,
    events: AgentChatProgressEvent[..16] = [],
}

// --- Fixed-capacity UTF-8 buffer & key helpers ---

fn clamp_utf8(s: const u8[:], cap: i64) -> i64 {
    var n = min(s.len, cap);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    n
}

fn buf16(s: const u8[:]) -> u8[..16] {
    var b: u8[..16] = [];
    let n = clamp_utf8(s, 16);
    if n > 0 { b.append(s[0..n]); }
    b
}

fn buf24(s: const u8[:]) -> u8[..24] {
    var b: u8[..24] = [];
    let n = clamp_utf8(s, 24);
    if n > 0 { b.append(s[0..n]); }
    b
}

fn buf32(s: const u8[:]) -> u8[..32] {
    var b: u8[..32] = [];
    let n = clamp_utf8(s, 32);
    if n > 0 { b.append(s[0..n]); }
    b
}

fn buf40(s: const u8[:]) -> u8[..40] {
    var b: u8[..40] = [];
    let n = clamp_utf8(s, 40);
    if n > 0 { b.append(s[0..n]); }
    b
}

fn buf48(s: const u8[:]) -> u8[..48] {
    var b: u8[..48] = [];
    let n = clamp_utf8(s, 48);
    if n > 0 { b.append(s[0..n]); }
    b
}

fn buf64(s: const u8[:]) -> u8[..64] {
    var b: u8[..64] = [];
    let n = clamp_utf8(s, 64);
    if n > 0 { b.append(s[0..n]); }
    b
}

fn buf96(s: const u8[:]) -> u8[..96] {
    var b: u8[..96] = [];
    let n = clamp_utf8(s, 96);
    if n > 0 { b.append(s[0..n]); }
    b
}

fn buf128(s: const u8[:]) -> u8[..128] {
    var b: u8[..128] = [];
    let n = clamp_utf8(s, 128);
    if n > 0 { b.append(s[0..n]); }
    b
}

fn buf160(s: const u8[:]) -> u8[..160] {
    var b: u8[..160] = [];
    let n = clamp_utf8(s, 160);
    if n > 0 { b.append(s[0..n]); }
    b
}

fn buf256(s: const u8[:]) -> u8[..256] {
    var b: u8[..256] = [];
    let n = clamp_utf8(s, 256);
    if n > 0 { b.append(s[0..n]); }
    b
}

fn buf320(s: const u8[:]) -> u8[..320] {
    var b: u8[..320] = [];
    let n = clamp_utf8(s, 320);
    if n > 0 { b.append(s[0..n]); }
    b
}

fn key(base: u64, name: const u8[:]) -> u64 {
    kui_ui::eid_child(base, name)
}

fn key2(base: u64, prefix: const u8[:], suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(kui_ui::eid_child(base, prefix), suffix)
}

fn trim_ws(s: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    var hi: i64 = s.len;
    while lo < hi && (s[lo] == ' ' || s[lo] == '\t' || s[lo] == '\r' || s[lo] == '\n') { lo += 1; }
    while hi > lo && (s[hi - 1] == ' ' || s[hi - 1] == '\t' || s[hi - 1] == '\r' || s[hi - 1] == '\n') { hi -= 1; }
    s[lo..hi]
}

fn utf8_char_count(s: const u8[:]) -> i64 {
    var n: i64 = 0;
    var pos: i64 = 0;
    while pos < s.len {
        let _, nxt = kui_ui::utf8_next(s, pos);
        pos = nxt;
        n += 1;
    }
    n
}

fn utf8_take_chars(s: const u8[:], count: i64) -> const u8[:] {
    var pos: i64 = 0;
    var n: i64 = 0;
    while pos < s.len && n < count {
        let _, nxt = kui_ui::utf8_next(s, pos);
        pos = nxt;
        n += 1;
    }
    s[0..pos]
}

fn utf8_skip_chars(s: const u8[:], skip: i64) -> const u8[:] {
    var pos: i64 = 0;
    var n: i64 = 0;
    while pos < s.len && n < skip {
        let _, nxt = kui_ui::utf8_next(s, pos);
        pos = nxt;
        n += 1;
    }
    s[pos..s.len]
}

// Truncate long filenames in the middle while keeping the stem tail and extension intact.
// Exact 1:1 port of Rust `middle_truncate`.
fn middle_truncate(name: const u8[:], max_chars: i64) -> u8[..128] {
    let total = utf8_char_count(name);
    if total <= max_chars || max_chars < 6 {
        return buf128(name);
    }
    let budget = max_chars - 1; // 1 char for '…'
    var dot_byte: i64 = -1;
    for i in 0..name.len {
        if name[i] == '.' { dot_byte = i; }
    }
    if dot_byte > 0 {
        let ext = name[dot_byte..name.len];
        let stem = name[0..dot_byte];
        let ext_chars = utf8_char_count(ext);
        if stem.len > 0 && ext_chars + 4 <= budget {
            let remain = budget - ext_chars;
            let tail_keep = max(2, remain / 3);
            let head_keep = remain - tail_keep;
            let stem_len = utf8_char_count(stem);
            let head = utf8_take_chars(stem, head_keep);
            let tail = utf8_skip_chars(stem, max(0, stem_len - tail_keep));
            var out: u8[..128] = [];
            let nh = clamp_utf8(head, 128);
            if nh > 0 { out.append(head[0..nh]); }
            if out.len + 3 <= 128 { out.append("…"); }
            let nt = clamp_utf8(tail, max(0, 128 - out.len));
            if nt > 0 { out.append(tail[0..nt]); }
            let ne = clamp_utf8(ext, max(0, 128 - out.len));
            if ne > 0 { out.append(ext[0..ne]); }
            return out;
        }
    }
    let tail_keep = budget / 2;
    let head_keep = budget - tail_keep;
    let head = utf8_take_chars(name, head_keep);
    let tail = utf8_skip_chars(name, max(0, total - tail_keep));
    var out: u8[..128] = [];
    let nh = clamp_utf8(head, 128);
    if nh > 0 { out.append(head[0..nh]); }
    if out.len + 3 <= 128 { out.append("…"); }
    let nt = clamp_utf8(tail, max(0, 128 - out.len));
    if nt > 0 { out.append(tail[0..nt]); }
    out
}

fn format_live_tool_args(raw: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    let pre: const u8[:] = "{\n  \"channel\": \"#sales-follow-ups\",\n  \"note\": \"";
    out.append(pre);
    let max_body = 256 - 4; // room for "\"\n}"
    for i in 0..raw.len {
        let ch = raw[i];
        if ch == '"' || ch == '\\' {
            if out.len + 2 > max_body { break; }
            out.push('\\');
            out.push(ch);
        } else if ch == '\n' {
            if out.len + 2 > max_body { break; }
            out.push('\\');
            out.push('n');
        } else if ch == '\r' {
            if out.len + 2 > max_body { break; }
            out.push('\\');
            out.push('r');
        } else if ch == '\t' {
            if out.len + 2 > max_body { break; }
            out.push('\\');
            out.push('t');
        } else {
            if out.len + 1 > max_body { break; }
            out.push(ch);
        }
    }
    while out.len > pre.len && (out[out.len - 1] & 0xc0) == 0x80 {
        out.resize(out.len - 1);
    }
    if out.len > pre.len && out[out.len - 1] >= 0xc0 {
        out.resize(out.len - 1);
    }
    let suf: const u8[:] = "\"\n}";
    if out.len + suf.len <= 256 { out.append(suf); }
    out
}

// --- Constructors & Default Seed Data (1:1 parity with Rust L205-336) ---

fn progress_step_new(id: const u8[:], label: const u8[:], state: ProgressStepState) -> ProgressStep {
    ProgressStep {
        id: buf32(id),
        label: buf96(label),
        state: state,
        earlier: false,
    }
}

fn with_earlier(step: ProgressStep, earlier: bool) -> ProgressStep {
    var out = step;
    out.earlier = earlier;
    out
}

fn default_turns() -> ChatTurnPart[..20] {
    var turns: ChatTurnPart[..20] = [];
    turns.push(ChatTurnPart.UserBubble {
        text: buf256("Can you automate the follow-up after our sales calls? The notes are in Notion, the team list is in Drive."),
    });
    turns.push(ChatTurnPart.ToolCall {
        call: ChatToolCall {
            id: buf32("tc-notion"),
            glyph: ToolGlyph.App { name: buf24("notion") },
            name: buf48("notion.search"),
            summary: buf96("Searched your call notes in Notion"),
            duration: buf16("4.2s"),
            status: ToolCallStatus.Success,
            args: buf256("{\n  \"query\": \"Sales call notes\",\n  \"limit\": 12,\n  \"sort\": \"last_edited_time\"\n}"),
            result: buf256("{\n  \"pages_matched\": 12,\n  \"structure\": [\"Thank-you\", \"Agreed next step\", \"Offer link\"]\n}"),
        },
    });
    turns.push(ChatTurnPart.Paragraph {
        text: buf320("I read your last twelve call notes. Every follow-up has the same three parts: a thank-you, the next step you agreed on and the offer as a link."),
    });
    turns.push(ChatTurnPart.ToolCall {
        call: ChatToolCall {
            id: buf32("tc-drive"),
            glyph: ToolGlyph.App { name: buf24("google drive") },
            name: buf48("drive.read_file"),
            summary: buf96("Read Team Directory (Meetings)"),
            duration: buf16("1.8s"),
            status: ToolCallStatus.Success,
            args: buf256("{\n  \"file\": \"Team Directory\",\n  \"tab\": \"Meetings\"\n}"),
            result: buf256("{\n  \"rows\": 28,\n  \"internal_domain\": \"acme.com\"\n}"),
        },
    });
    var bullets: u8[..128][..4] = [];
    bullets.push(buf128("The notes are read as soon as the call ends in Notion"));
    bullets.push(buf128("Everyone in the Team Directory counts as your side, the rest as the customer"));
    bullets.push(buf128("A follow-up email is drafted from the offer template and waits in Slack for your OK"));
    turns.push(ChatTurnPart.BulletSummary {
        heading: buf96("What happens after each call now:"),
        items: bullets,
    });
    turns.push(ChatTurnPart.UserBubble {
        text: buf256("Why did the first draft treat Jo from our team as the customer?"),
    });
    turns.push(ChatTurnPart.ToolCall {
        call: ChatToolCall {
            id: buf32("tc-directory"),
            glyph: ToolGlyph.Icon { icon: kui::ProIcon.Users },
            name: buf48("directory.match_people"),
            summary: buf96("Checked the call's people against the team list"),
            duration: buf16("2.6s"),
            status: ToolCallStatus.Success,
            args: buf256("{\n  \"call\": \"Northwind demo\",\n  \"attendees\": [\"alex@acme.com\", \"jo.lee@gmail.com\", \"maya@northwind.co\"]\n}"),
            result: buf256("{\n  \"unmatched_internal\": \"jo.lee@gmail.com\",\n  \"added_alias\": true\n}"),
        },
    });
    turns.push(ChatTurnPart.Paragraph {
        text: buf320("Jo joined the call with a personal Gmail address, and only work addresses were in the Team Directory. I added Jo's Gmail there – the next draft counts Jo as your side. If more of you join from personal addresses, add them to the list the same way."),
    });
    turns
}

fn default_steps() -> ProgressStep[..16] {
    var steps: ProgressStep[..16] = [];
    steps.push(progress_step_new("step-1", "Read last twelve call notes in Notion", ProgressStepState.Done).with_earlier(true));
    steps.push(progress_step_new("step-2", "Match attendees with Team Directory", ProgressStepState.Done).with_earlier(true));
    steps.push(progress_step_new("step-3", "Connect Slack approval webhook", ProgressStepState.Done).with_earlier(true));
    steps.push(progress_step_new("step-4", "Draft a test email for Northwind", ProgressStepState.Pending));
    steps.push(progress_step_new("step-5", "Fix how team and customer are told apart", ProgressStepState.Done));
    steps
}

fn default_outputs() -> SessionOutput[..8] {
    var outs: SessionOutput[..8] = [];
    outs.push(SessionOutput {
        id: buf32("out-northwind"),
        name: buf64("Northwind – follow-up email"),
        preview_title: buf64("Northwind: follow-up"),
        preview_excerpt: buf160("Thanks for the demo today – here is what we agreed on and the offer we promised."),
        source: buf32("Google Docs"),
        kind: OutputKind.GoogleDoc,
    });
    outs.push(SessionOutput {
        id: buf32("out-directory"),
        name: buf64("Team Directory"),
        preview_title: buf64("Team Directory · Meetings"),
        preview_excerpt: buf160("29 team members · work and personal aliases matched before drafting customer recaps."),
        source: buf32("Google Sheets"),
        kind: OutputKind.GoogleSheet,
    });
    outs.push(SessionOutput {
        id: buf32("out-offer"),
        name: buf64("Offer template.docx"),
        preview_title: buf64("Enterprise Offer Template"),
        preview_excerpt: buf160("Standard Q3 commercial summary, rollout milestones, and mutual next-step checklist."),
        source: buf32("Word"),
        kind: OutputKind.WordDoc,
    });
    outs.push(SessionOutput {
        id: buf32("out-notes"),
        name: buf64("call-notes-summary.md"),
        preview_title: buf64("Call Notes Summary"),
        preview_excerpt: buf160("Twelve recent discovery and demo calls distilled into recurring follow-up patterns."),
        source: buf32("Markdown"),
        kind: OutputKind.Markdown,
    });
    outs
}

// --- Screen Constructor, Builders, Getters & Mutators ---

fn new(id: const u8[:] = "agent-chat-progress") -> AgentChatProgressScreen {
    let base = kui_ui::eid_hash(id);
    var sh = kui::app_shell_new(id, kui::AppShellLayout.Inset)
        .app_shell_with_side_cards(false)
        .app_shell_with_work_area(false, false)
        .app_shell_with_active(5);
    let now = kui_ui::now_secs();
    AgentChatProgressScreen {
        id_str: id,
        shell: sh,
        standalone: false,
        workspace: buf48("Acme"),
        user_name: buf48("Alex Morgan"),
        user_email: buf64("alex@acme.ai"),
        loading: false,
        empty: false,
        composer_editor: kui::Editor {
            id: key(base, "composer-ed"),
            mode: kui::InputMode.InlineMulti,
            ..
        },
        editor_init: true,
        turns: default_turns(),
        expanded_tools: [],
        focused_tool_idx: 0,
        kb_nav_active: false,
        copied_key: [],
        copied_at: -10.0,
        toast_timer: kui::ProToastTimer {},
        toast_msg: [],
        steps: default_steps(),
        show_earlier_steps: false,
        panel_open: true,
        sec_progress_open: true,
        sec_outputs_open: true,
        sec_used_open: true,
        outputs: default_outputs(),
        featured_output: 0,
        approval_policy: ApprovalPolicy.RequestApproval,
        selected_model: buf32("Auto"),
        open_popover: ComposerPopover.None,
        last_popover: ComposerPopover.Model,
        voice_recording: false,
        running: false,
        paused: false,
        last_run_paused: false,
        sim_started: now,
        sim_accum_ms: 0.0,
        boot_at: now,
        measured_width: 960.0,
        scroll_to_bottom_pending: false,
        scroll_clamp_pending: false,
        events: [],
    }
}

fn with_standalone(s: AgentChatProgressScreen, standalone: bool) -> AgentChatProgressScreen {
    var out = s;
    out.standalone = standalone;
    out
}

fn with_workspace(s: AgentChatProgressScreen, workspace: const u8[:]) -> AgentChatProgressScreen {
    var out = s;
    out.workspace = buf48(workspace);
    out
}

fn with_user(s: AgentChatProgressScreen, name: const u8[:], email: const u8[:]) -> AgentChatProgressScreen {
    var out = s;
    out.user_name = buf48(name);
    out.user_email = buf64(email);
    out
}

fn with_loading(s: AgentChatProgressScreen, loading: bool) -> AgentChatProgressScreen {
    var out = s;
    out.loading = loading;
    out.shell.active_nav = if out.empty && !out.loading { 0 } else { 5 };
    out
}

fn with_empty(s: AgentChatProgressScreen, empty: bool) -> AgentChatProgressScreen {
    var out = s;
    out.empty = empty;
    out.shell.active_nav = if out.empty && !out.loading { 0 } else { 5 };
    out
}

fn with_steps(s: AgentChatProgressScreen, steps: const ProgressStep[:]) -> AgentChatProgressScreen {
    var out = s;
    out.steps.resize(0);
    let n = min(steps.len, 16);
    for i in 0..n { out.steps.push(steps[i]); }
    out
}

fn set_loading(s: AgentChatProgressScreen&, loading: bool) {
    if s.loading != loading {
        s.loading = loading;
        s.shell.active_nav = if s.empty && !s.loading { 0 } else { 5 };
    }
}

fn set_empty(s: AgentChatProgressScreen&, empty: bool) {
    if s.empty != empty {
        s.empty = empty;
        s.shell.active_nav = if s.empty && !s.loading { 0 } else { 5 };
    }
}

fn emit(s: AgentChatProgressScreen&, ev: AgentChatProgressEvent) {
    if s.events.len < 16 { s.events.push(ev); }
}

fn trigger_toast(s: AgentChatProgressScreen&, msg: const u8[:]) {
    s.toast_msg = buf96(msg);
    s.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

fn step_counts(s: const AgentChatProgressScreen&) -> i64, i64 {
    var done: i64 = 0;
    for st in s.steps {
        if st.state == ProgressStepState.Done { done += 1; }
    }
    return done, s.steps.len;
}

fn progress_ratio(s: const AgentChatProgressScreen&) -> f32 {
    let done, total = s.step_counts();
    if total == 0 { return 0.0; }
    (done as f32) / total
}

fn toggle_earlier_steps(s: AgentChatProgressScreen&) {
    s.show_earlier_steps = !s.show_earlier_steps;
}

fn is_tool_expanded(s: const AgentChatProgressScreen&, id: const u8[:]) -> bool {
    for x in s.expanded_tools {
        if x == id { return true; }
    }
    false
}

fn toggle_tool_trace(s: AgentChatProgressScreen&, id: const u8[:]) {
    for i in 0..s.expanded_tools.len {
        if s.expanded_tools[i] == id {
            for j in i..(s.expanded_tools.len - 1) {
                s.expanded_tools[j] = s.expanded_tools[j + 1];
            }
            s.expanded_tools.resize(s.expanded_tools.len - 1);
            return;
        }
    }
    if s.expanded_tools.len < 16 {
        s.expanded_tools.push(buf32(id));
    }
}

fn replay_progress(s: AgentChatProgressScreen&) {
    if s.loading || s.empty { return; }
    var first_marked = false;
    for i in 0..s.steps.len {
        if s.steps[i].earlier {
            s.steps[i].state = ProgressStepState.Done;
        } else if !first_marked {
            s.steps[i].state = ProgressStepState.Running;
            first_marked = true;
        } else {
            s.steps[i].state = ProgressStepState.Pending;
        }
    }
    s.running = true;
    s.paused = false;
    s.last_run_paused = false;
    s.sim_accum_ms = 0.0;
    s.sim_started = kui_ui::now_secs();
    s.emit(AgentChatProgressEvent.RunStateChanged { running: true, paused: false });
}

fn stop_progress(s: AgentChatProgressScreen&) {
    if !s.running { return; }
    s.sim_accum_ms += ((kui_ui::now_secs() - s.sim_started) as f32) * 1000.0;
    s.running = false;
    s.paused = true;
    s.last_run_paused = true;
    s.emit(AgentChatProgressEvent.RunStateChanged { running: false, paused: true });
}

fn resume_progress(s: AgentChatProgressScreen&) {
    if s.loading || s.empty || !s.paused { return; }
    s.running = true;
    s.paused = false;
    s.last_run_paused = false;
    s.sim_started = kui_ui::now_secs();
    s.emit(AgentChatProgressEvent.RunStateChanged { running: true, paused: false });
}

fn send_message(s: AgentChatProgressScreen&, raw_in: const u8[:]) -> bool {
    if s.loading || s.empty { return false; }
    let raw = trim_ws(raw_in);
    if raw.len == 0 { return false; }

    let msg_buf = buf256(raw);
    let args_buf = format_live_tool_args(raw);
    let next_idx = s.turns.len + 1;
    let tc_id_s: u8[>..] = str("tc-live-", next_idx);
    let tc_id_buf = buf32(tc_id_s);

    // Keep room for 3 parts even after many follow-up sends
    while s.turns.len + 3 > 20 && s.turns.len > 0 {
        for j in 0..(s.turns.len - 1) { s.turns[j] = s.turns[j + 1]; }
        s.turns.resize(s.turns.len - 1);
    }
    s.turns.push(ChatTurnPart.UserBubble { text: msg_buf });
    s.turns.push(ChatTurnPart.ToolCall {
        call: ChatToolCall {
            id: tc_id_buf,
            glyph: ToolGlyph.App { name: buf24("slack") },
            name: buf48("slack.post_draft"),
            summary: buf96("Prepared updated Northwind follow-up preview"),
            duration: buf16("0.9s"),
            status: ToolCallStatus.Running,
            args: args_buf,
            result: buf256("{\n  \"ok\": true,\n  \"preview_ts\": \"1732350912.0042\"\n}"),
        },
    });
    s.turns.push(ChatTurnPart.Paragraph {
        text: buf320("Updated the Northwind follow-up draft and queued it in Slack for approval."),
    });

    for i in 0..s.steps.len {
        if s.steps[i].state == ProgressStepState.Running {
            s.steps[i].state = ProgressStepState.Done;
        }
    }
    if s.steps.len < 16 {
        let step_id_s: u8[>..] = str("step-live-", s.steps.len + 1);
        s.steps.push(progress_step_new(
            step_id_s,
            "Queue updated Northwind draft in Slack",
            ProgressStepState.Running,
        ));
    }

    s.composer_editor.set_text("");
    s.running = true;
    s.paused = false;
    s.last_run_paused = false;
    s.sim_accum_ms = 0.0;
    s.sim_started = kui_ui::now_secs();
    s.open_popover = ComposerPopover.None;
    s.scroll_to_bottom_pending = true;
    s.emit(AgentChatProgressEvent.MessageSent { text: msg_buf });
    s.emit(AgentChatProgressEvent.RunStateChanged { running: true, paused: false });
    true
}

fn tick_simulation(s: AgentChatProgressScreen&, ui: kui_ui::Ui&) {
    if !s.running || s.loading || s.empty { return; }
    let elapsed_ms = s.sim_accum_ms + ((kui_ui::now_secs() - s.sim_started) as f32) * 1000.0;
    var non_earlier: i64[16] = [0; 16];
    var ne_count: i64 = 0;
    for i in 0..s.steps.len {
        if !s.steps[i].earlier && ne_count < 16 {
            non_earlier[ne_count] = i;
            ne_count += 1;
        }
    }
    if ne_count == 0 {
        s.running = false;
        return;
    }
    let stage = floor(max(0.0, elapsed_ms) / 1300.0) as i64;
    for pos in 0..ne_count {
        let idx = non_earlier[pos];
        if pos < stage {
            s.steps[idx].state = ProgressStepState.Done;
        } else if pos == stage {
            s.steps[idx].state = ProgressStepState.Running;
        } else {
            s.steps[idx].state = ProgressStepState.Pending;
        }
    }
    if stage >= ne_count {
        s.running = false;
        s.paused = false;
        for i in 0..s.turns.len {
            let tc_running = match s.turns[i] {
                ToolCall tc => tc.call.status == ToolCallStatus.Running,
                _ => false,
            };
            if tc_running {
                var updated = match s.turns[i] {
                    ToolCall tc => tc.call,
                    _ => ChatToolCall {},
                };
                updated.status = ToolCallStatus.Success;
                updated.duration = buf16("1.4s");
                s.turns[i] = ChatTurnPart.ToolCall { call: updated };
            }
        }
        s.emit(AgentChatProgressEvent.RunStateChanged { running: false, paused: false });
        s.trigger_toast(kui::tr(ui, "Progress complete", "进度已完成"));
    } else {
        ui.request_animation_frame();
    }
}

// --- Artwork & Icon Helpers ---

fn render_output_glyph(ui: kui_ui::Ui&, kind: OutputKind, side: f32, p: kui::ProPalette) -> kui_ui::El {
    match kind {
        GoogleDoc => kui_ui::svg_el(ui, GDOC_SVG, side, 24.0, kui_ui::rgb(0x4285F4)),
        GoogleSheet => kui_ui::svg_el(ui, GSHEET_SVG, side, 24.0, kui_ui::rgb(0x0F9D58)),
        WordDoc => kui_ui::svg_el(ui, WORD_SVG, side, 24.0, kui_ui::rgb(0x2B579A)),
        Markdown => kui_ui::svg_el(ui, MARKDOWN_SVG, side, 24.0, p.ink),
    }
}

fn render_app_artwork(
    ui: kui_ui::Ui&,
    app: const u8[:],
    side: f32,
    fallback: kui::ProIcon,
    p: kui::ProPalette,
) -> kui_ui::El {
    let artwork = kui::pro_app_artwork(app);
    if artwork.len > 0 {
        return kui_ui::svg_el(ui, artwork, side, 24.0, p.ink);
    }
    let bm, ok = kui::infer_app_brand(app);
    if ok {
        return kui::brand_mark_el(ui, bm, side, p.ink);
    }
    kui::pro_icon(ui, fallback, side, p.muted)
}

fn icon_btn(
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
        .flex_row()
        .items_center()
        .justify_center()
        .rounded(7.0)
        .bg(if active { p.select } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .cursor_pointer()
        .child(kui::pro_icon(ui, icon, max(13.0, size_px * 0.52), if active { p.ink } else { p.muted }))
}

fn small_btn_icon(
    ui: kui_ui::Ui&,
    eid: u64,
    interactive: bool,
    icon: kui::ProIcon,
    label: const u8[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    var el = kui_ui::div(ui)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(if interactive { 0 } else { -1 })
        .h(26.0)
        .px_pad(9.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .gap(5.0)
        .rounded(7.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .hover_bg(p.chip_hover)
        .focus_ring(p.focus)
        .cursor_pointer()
        .child(kui::pro_icon(ui, icon, 13.0, p.ink))
        .child(kui_ui::text_el(ui, label).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap());
    if interactive { el = el.id_u64(eid); }
    el
}

fn policy_idx(pol: ApprovalPolicy) -> i64 {
    match pol {
        RequestApproval => 0,
        AutoSafe => 1,
        AlwaysAsk => 2,
    }
}

fn policy_from_idx(idx: i64) -> ApprovalPolicy {
    match idx {
        1 => ApprovalPolicy.AutoSafe,
        2 => ApprovalPolicy.AlwaysAsk,
        _ => ApprovalPolicy.RequestApproval,
    }
}

fn policy_label(ui: const kui_ui::Ui&, pol: ApprovalPolicy) -> const u8[:] {
    match pol {
        RequestApproval => kui::tr(ui, "Request approval", "请求审批"),
        AutoSafe => kui::tr(ui, "Auto-approve safe", "安全自动通过"),
        AlwaysAsk => kui::tr(ui, "Always ask", "每次询问"),
    }
}

fn model_idx_of(name: const u8[:]) -> i64 {
    if name == "Claude Sonnet 4.5" { return 1; }
    if name == "GPT-5" { return 2; }
    if name == "Gemini 2.5 Pro" { return 3; }
    0
}

fn model_name_of(idx: i64) -> const u8[:] {
    match idx {
        1 => "Claude Sonnet 4.5",
        2 => "GPT-5",
        3 => "Gemini 2.5 Pro",
        _ => "Auto",
    }
}

// --- Frame Input & State Update (runs BEFORE layout so zero stale frames) ---

fn update(s: AgentChatProgressScreen&, ui: kui_ui::Ui&, base: u64, narrow: bool) {
    s.events.resize(0);

    // Ensure composer editor has stable ElementId
    let ed_id = key(base, "composer-ed");
    if !s.editor_init || s.composer_editor.id != ed_id {
        s.composer_editor.id = ed_id;
        s.composer_editor.mode = kui::InputMode.InlineMulti;
        s.editor_init = true;
    }

    let is_loading = s.loading;
    let is_empty = !is_loading && s.empty;
    let now = kui_ui::now_secs();
    let shell_modal_open = !s.standalone && (
        s.shell.cmd_open || s.shell.ws_menu_open || s.shell.user_menu_open || s.shell.mobile_side_open
    );

    // 1. Composer editor typing & Cmd/Ctrl+Enter or Enter submit
    let editor_focused = ui.is_focused(s.composer_editor.id);
    if !shell_modal_open {
        let ed_ev = kui::edit_input(s.composer_editor, ui, false, true);
        if ed_ev == kui::EditEvent.Submitted {
            let draft = buf256(s.composer_editor.value);
            let _ = s.send_message(draft);
        }
    }

    // 2. Top-bar buttons
    if ui.was_clicked(key(base, "bar-run-toggle")) {
        if s.paused { s.resume_progress(); }
        else if s.running { s.stop_progress(); }
    }
    if ui.was_clicked(key(base, "prg-open-btn")) {
        s.panel_open = !s.panel_open;
        if s.panel_open { s.open_popover = ComposerPopover.None; }
    }
    if ui.was_clicked(key(base, "narrow-side-scrim")) {
        s.panel_open = false;
    }

    // 3. Empty state CTA
    if is_empty && ui.was_clicked(key(base, "empty-start-chat")) {
        s.emit(AgentChatProgressEvent.Navigate { label: buf64("New chat") });
    }

    // 4. Tool call header clicks & copy buttons (real clipboard write + timed toast!)
    if !is_loading && !is_empty {
        for i in 0..s.turns.len {
            let is_tc = match s.turns[i] { ToolCall _ => true, _ => false };
            if !is_tc { continue; }
            let tc = match s.turns[i] { ToolCall t => t.call, _ => ChatToolCall {} };
            let head_id = key2(base, "tclc-head-", tc.id);
            if ui.was_clicked(head_id) {
                s.kb_nav_active = false;
                s.toggle_tool_trace(tc.id);
            }
            let copy_args_id = key2(base, "copy-args-", tc.id);
            if ui.was_clicked(copy_args_id) {
                let _ = kui::clipboard_write(ui, tc.args);
                let ak: u8[>..] = str(tc.id, "-args");
                s.copied_key = buf40(ak);
                s.copied_at = now;
                s.trigger_toast(kui::tr(ui, "Copied arguments", "已复制参数"));
                ui.request_animation_frame();
            }
            let copy_res_id = key2(base, "copy-res-", tc.id);
            if ui.was_clicked(copy_res_id) {
                let _ = kui::clipboard_write(ui, tc.result);
                let rk: u8[>..] = str(tc.id, "-res");
                s.copied_key = buf40(rk);
                s.copied_at = now;
                s.trigger_toast(kui::tr(ui, "Copied result", "已复制结果"));
                ui.request_animation_frame();
            }
        }
    }

    // 5. Composer buttons & popover option clicks
    let add_tags: (const u8[:])[4] = ["@upload ", "@notion ", "@drive ", "@slack "];
    let add_keys: (const u8[:])[4] = ["upload", "notion", "drive", "slack"];
    for ai in 0..4 {
        if ui.was_clicked(key2(base, "add-opt-", add_keys[ai])) {
            let cur = buf256(s.composer_editor.value);
            let combined: u8[>..] = str(cur, add_tags[ai]);
            s.composer_editor.set_text(combined);
            s.open_popover = ComposerPopover.None;
        }
    }
    for pi in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(key(base, "pol-opt"), pi)) {
            s.approval_policy = policy_from_idx(pi);
            s.open_popover = ComposerPopover.None;
        }
    }
    for mi in 0..4 {
        if ui.was_clicked(kui_ui::eid_index(key(base, "mdl-opt"), mi)) {
            s.selected_model = buf32(model_name_of(mi));
            s.open_popover = ComposerPopover.None;
        }
    }
    if ui.was_clicked(key(base, "ccc-plus")) {
        s.open_popover = if s.open_popover == ComposerPopover.Add { ComposerPopover.None } else { ComposerPopover.Add };
    }
    if ui.was_clicked(key(base, "ccc-approval")) {
        s.open_popover = if s.open_popover == ComposerPopover.Approval { ComposerPopover.None } else { ComposerPopover.Approval };
    }
    if ui.was_clicked(key(base, "ccc-model")) {
        s.open_popover = if s.open_popover == ComposerPopover.Model { ComposerPopover.None } else { ComposerPopover.Model };
    }
    if ui.was_clicked(key(base, "ccc-mic")) {
        s.voice_recording = !s.voice_recording;
        if !s.voice_recording && s.composer_editor.value.len == 0 {
            s.composer_editor.set_text("Send the updated Northwind follow-up test to Slack.");
        }
    }
    if ui.was_clicked(key(base, "ccc-stop")) {
        s.stop_progress();
    }
    if ui.was_clicked(key(base, "ccc-send")) {
        let draft = buf256(s.composer_editor.value);
        let _ = s.send_message(draft);
    }

    // 6. Side panel section toggles, earlier steps, run control, close, outputs
    if ui.was_clicked(key(base, "sec-progress-btn")) { s.sec_progress_open = !s.sec_progress_open; }
    if ui.was_clicked(key(base, "earlier-steps-btn")) { s.toggle_earlier_steps(); }
    if ui.was_clicked(key(base, "sec-outputs-btn")) { s.sec_outputs_open = !s.sec_outputs_open; }
    if ui.was_clicked(key(base, "sec-used-btn")) { s.sec_used_open = !s.sec_used_open; }
    if ui.was_clicked(key(base, "prg-close-btn")) { s.panel_open = false; }
    if !is_loading && !is_empty && ui.was_clicked(key(base, "prg-ctrl-btn")) {
        if s.running { s.stop_progress(); }
        else if s.paused { s.resume_progress(); }
        else { s.replay_progress(); }
    }
    if !is_loading && !is_empty && s.outputs.len > 0 {
        let feat_idx = min(max(0, s.featured_output), s.outputs.len - 1);
        if ui.was_clicked(key(base, "featured-output")) {
            let feat = s.outputs[feat_idx];
            s.emit(AgentChatProgressEvent.OutputOpened { id: feat.id });
            s.emit(AgentChatProgressEvent.Navigate { label: buf64("Folders") });
            let msg: u8[>..] = str(kui::tr(ui, "Opened ", "已打开 "), feat.name);
            s.trigger_toast(msg);
        }
        for oi in 0..s.outputs.len {
            if ui.was_clicked(kui_ui::eid_index(key(base, "out-row"), oi)) {
                s.featured_output = oi;
                let out_item = s.outputs[oi];
                s.emit(AgentChatProgressEvent.OutputOpened { id: out_item.id });
            }
        }
    }

    // 7. Screen-level keyboard shortcuts (exact Rust L2983-3059 priority & bindings)
    if !shell_modal_open {
        // Collect tool IDs for j/k/Enter/Space keyboard navigation
        var tool_indices: i64[20] = [0; 20];
        var tool_count: i64 = 0;
        if !is_loading && !is_empty {
            for i in 0..s.turns.len {
                let is_tc = match s.turns[i] { ToolCall _ => true, _ => false };
                if is_tc && tool_count < 20 {
                    tool_indices[tool_count] = i;
                    tool_count += 1;
                }
            }
        }
        let button_focused = ui.focused_eid != 0 && ui.focused_eid != key(base, "page") && ui.focused_eid != base;

        for ev in ui.events {
            if ev.kind == kui_ui::UiEventKind.KeyDown {
                let k = ui.event_key_name(ev);
                if k == "Escape" {
                    if s.open_popover != ComposerPopover.None {
                        s.open_popover = ComposerPopover.None;
                    } else if narrow && s.panel_open {
                        s.panel_open = false;
                    } else if s.voice_recording {
                        s.voice_recording = false;
                    } else if s.running {
                        s.stop_progress();
                    }
                    break;
                }
                if editor_focused {
                    continue;
                }
                if ev.ctrl || ev.meta || ev.alt {
                    continue;
                }
                if k == "/" {
                    ui.set_focus(s.composer_editor.id, true);
                } else if (k == "j" || k == "Down" || k == "ArrowDown") && tool_count > 0 {
                    s.kb_nav_active = true;
                    s.focused_tool_idx = (s.focused_tool_idx + 1) % tool_count;
                } else if (k == "k" || k == "Up" || k == "ArrowUp") && tool_count > 0 {
                    s.kb_nav_active = true;
                    s.focused_tool_idx = if s.focused_tool_idx > 0 { s.focused_tool_idx - 1 } else { tool_count - 1 };
                } else if (k == "Return" || k == "Enter" || k == "Space" || k == " ") && tool_count > 0 && !button_focused {
                    s.kb_nav_active = true;
                    let idx = min(max(0, s.focused_tool_idx), tool_count - 1);
                    let turn_i = tool_indices[idx];
                    let tc_id = match s.turns[turn_i] { ToolCall t => t.call.id, _ => buf32("") };
                    if tc_id.len > 0 { s.toggle_tool_trace(tc_id); }
                } else if k == "e" {
                    s.toggle_earlier_steps();
                } else if k == "p" || k == "[" {
                    s.panel_open = !s.panel_open;
                    if s.panel_open { s.open_popover = ComposerPopover.None; }
                } else if k == "r" {
                    s.replay_progress();
                }
            } else if ev.kind == kui_ui::UiEventKind.TextInput && !editor_focused && !ev.ctrl && !ev.meta && !ev.alt {
                if ev.codepoint == '/' {
                    ui.set_focus(s.composer_editor.id, true);
                } else if ev.codepoint == 'j' && tool_count > 0 {
                    s.kb_nav_active = true;
                    s.focused_tool_idx = (s.focused_tool_idx + 1) % tool_count;
                } else if ev.codepoint == 'k' && tool_count > 0 {
                    s.kb_nav_active = true;
                    s.focused_tool_idx = if s.focused_tool_idx > 0 { s.focused_tool_idx - 1 } else { tool_count - 1 };
                } else if ev.codepoint == 'e' {
                    s.toggle_earlier_steps();
                } else if ev.codepoint == 'p' || ev.codepoint == '[' {
                    s.panel_open = !s.panel_open;
                    if s.panel_open { s.open_popover = ComposerPopover.None; }
                } else if ev.codepoint == 'r' {
                    s.replay_progress();
                }
            }
        }
    }

    // 8. Remember last popover & run state for smooth exit animations
    if s.open_popover != ComposerPopover.None {
        s.last_popover = s.open_popover;
    }
    if s.running || s.paused {
        s.last_run_paused = s.paused;
    }

    // 9. Advance live progress simulation
    s.tick_simulation(ui);
}

// --- Tool Call Card Renderer (Rust L890-1172) ---

fn render_tool_card(
    s: const AgentChatProgressScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    tc: const ChatToolCall&,
    kb_focused: bool,
    now: f64,
    spin_phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let is_open = s.is_tool_expanded(tc.id);
    let head_id = key2(base, "tclc-head-", tc.id);
    let card_id = key2(base, "tclc-", tc.id);

    let lead_icon = match tc.glyph {
        App a => render_app_artwork(ui, a.name, 15.0, kui::ProIcon.Bolt, p),
        Icon ic => kui::pro_icon(ui, ic.icon, 16.0, p.muted),
    };

    let status_mark = match tc.status {
        Success => kui_ui::div(ui)
            .size(14.0).rounded_full().bg(p.blue).flex_none()
            .flex_row().items_center().justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.Check, 9.0, kui_ui::rgb(0xFFFFFF))),
        Running => kui::pro_progress_ring(ui, 0.28 + 0.55 * spin_phase, 14.0, p.blue, 1.6),
        Error => kui_ui::div(ui)
            .size(14.0).rounded_full().bg(p.red).flex_none()
            .flex_row().items_center().justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.Close, 9.0, kui_ui::rgb(0xFFFFFF))),
    };

    let dur_color = match tc.status {
        Error => p.red,
        _ => p.muted,
    };

    let aria_lbl: u8[>..] = str(tc.name, " — ", tc.summary);
    let mid_row = kui_ui::div(ui)
        .flex_1().min_w_0().flex_row().gap(8.0).overflow_hidden()
        .child(
            kui_ui::text_el(ui, tc.name)
                .flex_none().whitespace_nowrap().font_mono().text_size(12.0).font_medium().text_color(p.strong),
        )
        .child(
            kui_ui::text_el(ui, tc.summary)
                .flex_1().min_w_0().truncate().text_size(13.0).text_color(p.text),
        );
    ui.nodes[mid_row.idx].style.align_items = kui_ui::Align.Baseline;

    let head = kui_ui::div(ui)
        .id_u64(head_id)
        .role(kgpui::Role.Button)
        .aria_label(aria_lbl)
        .tab_index(0)
        .expanded(is_open)
        .min_h(44.0)
        .px_pad(14.0)
        .flex_row()
        .items_center()
        .gap(10.0)
        .cursor_pointer()
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .child(
            kui_ui::div(ui)
                .size(16.0).flex_none().flex_row().items_center().justify_center()
                .child(lead_icon),
        )
        .child(mid_row)
        .child(
            kui_ui::div(ui)
                .flex_none().flex_row().items_center().gap(6.0)
                .child(status_mark)
                .child(kui_ui::text_el(ui, tc.duration).whitespace_nowrap().text_size(12.0).text_color(dur_color)),
        )
        .child(kui::pro_icon(
            ui,
            if is_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown },
            12.0,
            p.muted,
        ));

    var card = kui_ui::div(ui)
        .id_u64(card_id)
        .w_full()
        .mt(2.0)
        .mb(2.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(if kb_focused { p.focus } else { p.line })
        .overflow_hidden()
        .flex_col()
        .child(head);

    let fold_amt = kui::pro_phase(ui, key2(base, "tclc-phase-", tc.id), is_open, 0.22, 0.18);
    if is_open || fold_amt > 0.001 {
        let code_bg = if p.dark { kui_ui::rgb(0x212123) } else { kui_ui::rgb(0xFAFAFA) };
        let ak: u8[>..] = str(tc.id, "-args");
        let rk: u8[>..] = str(tc.id, "-res");
        let copy_active = (now - s.copied_at) < 1.6;
        let args_copied = copy_active && s.copied_key == ak;
        let res_copied = copy_active && s.copied_key == rk;

        let copy_args_el = icon_btn(
            ui,
            key2(base, "copy-args-", tc.id),
            if args_copied { kui::ProIcon.Check } else { kui::ProIcon.Copy },
            kui::tr(ui, "Copy arguments", "复制参数"),
            26.0,
            args_copied,
            p,
        );
        let copy_res_el = icon_btn(
            ui,
            key2(base, "copy-res-", tc.id),
            if res_copied { kui::ProIcon.Check } else { kui::ProIcon.Copy },
            kui::tr(ui, "Copy result", "复制结果"),
            26.0,
            res_copied,
            p,
        );

        let body = kui_ui::div(ui)
            .w_full()
            .px_pad(14.0)
            .pt(12.0)
            .pb(14.0)
            .border_t_1()
            .border_color(p.line)
            .flex_col()
            .gap(12.0)
            .child(
                kui_ui::div(ui)
                    .w_full().flex_col().gap(6.0)
                    .child(
                        kui_ui::div(ui)
                            .h(26.0).flex_row().items_center().justify_between()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "ARGUMENTS", "调用参数")).text_size(10.0).font_medium().text_color(p.muted))
                            .child(copy_args_el),
                    )
                    .child(
                        kui_ui::div(ui)
                            .w_full().p(10.0).rounded(8.0).bg(code_bg).border_1().border_color(p.line)
                            .child(kui_ui::text_el(ui, tc.args).font_mono().text_size(12.0).line_height(19.0).text_color(p.text)),
                    ),
            )
            .child(
                kui_ui::div(ui)
                    .w_full().flex_col().gap(6.0)
                    .child(
                        kui_ui::div(ui)
                            .h(26.0).flex_row().items_center().justify_between()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "RESULT", "返回结果")).text_size(10.0).font_medium().text_color(p.muted))
                            .child(copy_res_el),
                    )
                    .child(
                        kui_ui::div(ui)
                            .w_full().p(10.0).rounded(8.0).bg(code_bg).border_1().border_color(p.line)
                            .child(kui_ui::text_el(ui, tc.result).font_mono().text_size(12.0).line_height(19.0).text_color(p.text)),
                    ),
            );
        card = card.child(kui::pro_fold(ui, key2(base, "tclc-fold-", tc.id), fold_amt, 250.0, body));
    }

    card
}

// --- Composer & Floating Popovers (Rust L1174-1820) ---

fn render_composer_popover(
    s: const AgentChatProgressScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    which: ComposerPopover,
    interactive: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    match which {
        Add => {
            let add_keys: (const u8[:])[4] = ["upload", "notion", "drive", "slack"];
            let add_labels: (const u8[:])[4] = [
                kui::tr(ui, "Upload file or screenshot", "上传文件或截图"),
                kui::tr(ui, "Reference Notion page", "引用 Notion 页面"),
                kui::tr(ui, "Attach from Google Drive", "从 Google Drive 添加"),
                kui::tr(ui, "Share to Slack channel", "分享至 Slack 频道"),
            ];
            var pop = kui_ui::div(ui)
                .w(236.0).p(5.0).rounded(12.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md()
                .flex_col().gap(2.0)
                .child(
                    kui_ui::div(ui).px_pad(8.0).py_pad(4.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Add to the chat", "添加到对话")).text_size(11.5).text_color(p.faint)),
                );
            for ai in 0..4 {
                let icon_el = match ai {
                    0 => kui::pro_icon(ui, kui::ProIcon.Paperclip, 14.0, p.muted),
                    1 => render_app_artwork(ui, "notion", 14.0, kui::ProIcon.Link, p),
                    2 => render_app_artwork(ui, "google drive", 14.0, kui::ProIcon.Link, p),
                    _ => render_app_artwork(ui, "slack", 14.0, kui::ProIcon.Link, p),
                };
                var row = kui_ui::div(ui)
                    .role(kgpui::Role.MenuItem)
                    .aria_label(add_labels[ai])
                    .tab_index(if interactive { 0 } else { -1 })
                    .h(30.0).px_pad(8.0).rounded(7.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                    .flex_row().items_center().gap(8.0)
                    .child(icon_el)
                    .child(kui_ui::text_el(ui, add_labels[ai]).text_size(12.5).text_color(p.ink));
                if interactive { row = row.id_u64(key2(base, "add-opt-", add_keys[ai])); }
                pop = pop.child(row);
            }
            pop
        },
        Approval => {
            let pol_titles: (const u8[:])[3] = [
                kui::tr(ui, "Request approval", "请求审批"),
                kui::tr(ui, "Auto-approve safe", "安全自动通过"),
                kui::tr(ui, "Always ask", "每次询问"),
            ];
            let pol_descs: (const u8[:])[3] = [
                kui::tr(ui, "Ask before sending emails or editing sheets", "发送邮件或改表前询问"),
                kui::tr(ui, "Run read-only and draft tools automatically", "只读与草稿工具自动执行"),
                kui::tr(ui, "Confirm every external connector call", "每次外部连接器调用均需确认"),
            ];
            let cur_pol = policy_idx(s.approval_policy);
            let surface_id = key(base, "ccc-pol-pill");
            let active_opt_id = kui_ui::eid_index(key(base, "pol-opt"), cur_pol);
            let pill_ready = ui.bounds_of(surface_id).size.width >= 1.0 && ui.bounds_of(active_opt_id).size.height >= 1.0;

            var list = kui_ui::div(ui)
                .id_u64(surface_id)
                .relative().w_full().flex_col().gap(2.0)
                .child(kui::pro_pill_indicator(
                    ui, surface_id, active_opt_id, 7.0, p.chip, kgpui::transparent_black(), false,
                ));
            for pi in 0..3 {
                let sel = cur_pol == pi;
                var row = kui_ui::div(ui)
                    .role(kgpui::Role.ListBoxOption)
                    .aria_label(pol_titles[pi])
                    .selected(sel)
                    .tab_index(if interactive { 0 } else { -1 })
                    .relative().px_pad(8.0).py_pad(6.0).rounded(7.0).cursor_pointer()
                    .bg(if sel && !pill_ready { p.chip } else { kgpui::transparent_black() })
                    .focus_ring(p.focus)
                    .flex_row().items_start().justify_between().gap(8.0)
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(1.0)
                            .child(
                                kui_ui::text_el(ui, pol_titles[pi])
                                    .text_size(12.5)
                                    .font_weight(if sel { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                                    .text_color(p.ink),
                            )
                            .child(kui_ui::text_el(ui, pol_descs[pi]).text_size(11.5).text_color(p.muted)),
                    );
                if interactive { row = row.id_u64(kui_ui::eid_index(key(base, "pol-opt"), pi)); }
                if !sel { row = row.hover_bg(p.hover); }
                if sel {
                    row = row.child(kui_ui::div(ui).pt(2.0).flex_none().child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)));
                }
                list = list.child(row);
            }
            kui_ui::div(ui)
                .w(248.0).p(5.0).rounded(12.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md()
                .flex_col().gap(2.0)
                .child(
                    kui_ui::div(ui).px_pad(8.0).py_pad(4.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "How should actions be approved?", "操作审批策略")).text_size(11.5).text_color(p.faint)),
                )
                .child(list)
        },
        _ => {
            let cur_mi = model_idx_of(s.selected_model);
            let surface_id = key(base, "ccc-mdl-pill");
            let active_opt_id = kui_ui::eid_index(key(base, "mdl-opt"), cur_mi);
            let pill_ready = ui.bounds_of(surface_id).size.width >= 1.0 && ui.bounds_of(active_opt_id).size.height >= 1.0;

            var list = kui_ui::div(ui)
                .id_u64(surface_id)
                .relative().w_full().flex_col().gap(2.0)
                .child(kui::pro_pill_indicator(
                    ui, surface_id, active_opt_id, 7.0, p.chip, kgpui::transparent_black(), false,
                ));
            for mi in 0..4 {
                let m_name = model_name_of(mi);
                let sel = cur_mi == mi;
                let brand_el = match mi {
                    1 => render_app_artwork(ui, "claude", 14.0, kui::ProIcon.Sparkles, p),
                    2 => render_app_artwork(ui, "openai", 14.0, kui::ProIcon.Sparkles, p),
                    3 => render_app_artwork(ui, "gemini", 14.0, kui::ProIcon.Sparkles, p),
                    _ => kui::pro_icon(ui, kui::ProIcon.Sparkles, 14.0, p.muted),
                };
                var row = kui_ui::div(ui)
                    .role(kgpui::Role.ListBoxOption)
                    .aria_label(m_name)
                    .selected(sel)
                    .tab_index(if interactive { 0 } else { -1 })
                    .relative().h(30.0).px_pad(8.0).rounded(7.0).cursor_pointer()
                    .bg(if sel && !pill_ready { p.chip } else { kgpui::transparent_black() })
                    .focus_ring(p.focus)
                    .flex_row().items_center().justify_between().gap(8.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(7.0)
                            .child(brand_el)
                            .child(kui_ui::text_el(ui, m_name).text_size(12.5).text_color(p.ink)),
                    );
                if interactive { row = row.id_u64(kui_ui::eid_index(key(base, "mdl-opt"), mi)); }
                if !sel { row = row.hover_bg(p.hover); }
                if sel {
                    row = row.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink));
                }
                list = list.child(row);
            }
            kui_ui::div(ui)
                .w(220.0).p(5.0).rounded(12.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md()
                .flex_col().gap(2.0)
                .child(
                    kui_ui::div(ui).px_pad(8.0).py_pad(4.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Select a model", "选择模型")).text_size(11.5).text_color(p.faint)),
                )
                .child(list)
        },
    }
}

fn render_composer(
    s: const AgentChatProgressScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    narrow: bool,
    reduced: bool,
    spin_phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let has_text = trim_ws(s.composer_editor.value).len > 0;
    let can_send = has_text && !s.loading && !s.empty;
    let appr_lbl = policy_label(ui, s.approval_policy);
    let ph = kui::tr(ui, "Reply…", "回复…");

    var wrapper = kui_ui::div(ui)
        .w_full()
        .max_w(680.0)
        .relative()
        .flex_col();

    // Floating composer popover (zero layout jump: h(0) anchor + absolute().overlay())
    let pop_open = s.open_popover != ComposerPopover.None;
    let which = if pop_open { s.open_popover } else { s.last_popover };
    let pop_is_model = which == ComposerPopover.Model;
    let pop_amt = kui::pro_phase(ui, key(base, "ccc-pop-pres"), pop_open, 0.18, 0.12);
    if pop_open || pop_amt > 0.001 {
        let pop_key: i64 = match which { Add => 1, Approval => 2, Model => 3, None => 0 };
        let menu_el = render_composer_popover(s, ui, base, which, pop_open, p);
        let animated = kui_ui::div(ui)
            .mb(-5.0 * (1.0 - pop_amt))
            .opacity(pop_amt)
            .child(kui::pro_view_transition(ui, key(base, "ccc-pop-vtx"), pop_key, menu_el));
        var anchored = kui_ui::div(ui)
            .absolute()
            .overlay()
            .z_index(12)
            .bottom(8.0)
            .child(animated);
        if pop_is_model { anchored = anchored.right(0.0); } else { anchored = anchored.left(0.0); }
        wrapper = wrapper.child(kui_ui::div(ui).relative().w_full().h(0.0).child(anchored));
    }

    let plus_el = icon_btn(
        ui,
        key(base, "ccc-plus"),
        kui::ProIcon.Plus,
        kui::tr(ui, "Add to the chat", "添加到对话"),
        28.0,
        s.open_popover == ComposerPopover.Add,
        p,
    );

    var appr_btn = kui_ui::div(ui)
        .id_u64(key(base, "ccc-approval"))
        .role(kgpui::Role.Button)
        .aria_label(appr_lbl)
        .tab_index(0)
        .expanded(s.open_popover == ComposerPopover.Approval)
        .h(28.0)
        .px_pad(8.0)
        .rounded(8.0)
        .bg(if s.open_popover == ComposerPopover.Approval { p.hover } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(6.0)
        .flex_none()
        .cursor_pointer()
        .child(kui_ui::svg_el(ui, HAND_APPROVAL_SVG, 15.0, 68.155, p.muted));
    if !narrow {
        appr_btn = appr_btn.child(kui_ui::text_el(ui, appr_lbl).whitespace_nowrap().text_size(13.0).text_color(p.muted));
    }

    let model_btn = kui_ui::div(ui)
        .id_u64(key(base, "ccc-model"))
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Select a model", "选择模型"))
        .tab_index(0)
        .expanded(s.open_popover == ComposerPopover.Model)
        .h(28.0)
        .pl(8.0)
        .pr(6.0)
        .rounded(8.0)
        .bg(if s.open_popover == ComposerPopover.Model { p.hover } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(4.0)
        .flex_none()
        .cursor_pointer()
        .child(kui_ui::text_el(ui, s.selected_model).whitespace_nowrap().text_size(13.0).text_color(p.ink))
        .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 13.0, p.muted));

    let mic_el = icon_btn(
        ui,
        key(base, "ccc-mic"),
        kui::ProIcon.Mic,
        kui::tr(ui, "Voice dictation", "语音输入"),
        28.0,
        s.voice_recording,
        p,
    );

    let action_btn = if s.running {
        kui_ui::div(ui)
            .id_u64(key(base, "ccc-stop"))
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Stop response", "停止生成"))
            .tab_index(0)
            .size(28.0)
            .rounded(8.0)
            .bg(p.primary)
            .focus_ring(p.focus)
            .cursor_pointer()
            .flex_none()
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui_ui::div(ui).size(9.0).rounded(2.0).bg(p.on_primary))
    } else {
        var b = kui_ui::div(ui)
            .id_u64(key(base, "ccc-send"))
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Send message", "发送消息"))
            .tab_index(0)
            .size(28.0)
            .rounded(8.0)
            .bg(if can_send { p.primary } else { p.chip })
            .focus_ring(p.focus)
            .flex_none()
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 15.0, if can_send { p.on_primary } else { p.faint }));
        if can_send { b = b.cursor_pointer(); }
        b
    };

    var right_controls = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(4.0)
        .flex_none()
        .child(model_btn);

    let voice_amt = kui::pro_phase(ui, key(base, "ccc-voice-pres"), s.voice_recording, 0.16, 0.12);
    if s.voice_recording || voice_amt > 0.001 {
        var wave_row = kui_ui::div(ui).mr(4.0).opacity(voice_amt).flex_row().items_center().gap(3.0);
        for bi in 0..5 {
            let bh: f32 = if reduced {
                8.0
            } else {
                round(abs(sin(spin_phase * 6.283185 + bi * 0.9)) * 9.0 + 4.0)
            };
            wave_row = wave_row.child(kui_ui::div(ui).w(2.0).h(bh).rounded(1.0).bg(p.blue));
        }
        if !narrow {
            wave_row = wave_row.child(
                kui_ui::text_el(ui, kui::tr(ui, "Listening…", "正在聆听…"))
                    .ml(3.0).whitespace_nowrap().text_size(11.5).text_color(p.blue),
            );
        }
        right_controls = right_controls.child(wave_row);
    }

    right_controls = right_controls
        .child(mic_el)
        .child(action_btn);

    let card = kui_ui::div(ui)
        .w_full()
        .rounded(16.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .pt(14.0)
        .px_pad(10.0)
        .pb(10.0)
        .flex_col()
        .child(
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
                    140.0,
                    p.ink,
                    p.faint,
                    p.accent_soft,
                )),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .mt(10.0)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(4.0)
                        .min_w_0()
                        .child(plus_el)
                        .child(appr_btn),
                )
                .child(right_controls),
        );

    wrapper = wrapper.child(card);

    kui_ui::div(ui)
        .w_full()
        .px_pad(if narrow { 12.0 } else { 24.0 })
        .pb(if narrow { 10.0 } else { 20.0 })
        .flex_none()
        .flex_col()
        .items_center()
        .child(wrapper)
}

// --- Progress / Outputs / Used Side Panel (Rust L1822-2577) ---

fn render_step_row(
    ui: kui_ui::Ui&,
    base: u64,
    step: const ProgressStep&,
    is_last: bool,
    spin_phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let chk_id = key2(base, "step-chk-", step.id);
    let mark = match step.state {
        Done => kui::pro_check_draw(ui, chk_id, true, 16.0, false, p.muted),
        Running => {
            let _ = kui::pro_phase(ui, chk_id, false, 0.25, 0.25);
            kui::pro_progress_ring(ui, 0.25 + 0.60 * spin_phase, 16.0, p.blue, 1.8)
        },
        Pending => kui::pro_check_draw(ui, chk_id, false, 16.0, false, p.muted),
    };

    let lbl_el = match step.state {
        Running => kui::pro_shimmer_text(ui, key2(base, "step-shim-", step.id), step.label, p.ink, p.blue, 12.5, 18.0),
        _ => kui_ui::text_el(ui, step.label).text_size(12.5).line_height(18.0).text_color(p.muted),
    };

    var row = kui_ui::div(ui)
        .w_full()
        .relative()
        .pl(26.0)
        .pb(if is_last { 0.0 } else { 9.0 });

    if !is_last {
        row = row.child(
            kui_ui::div(ui)
                .absolute()
                .left(7.0)
                .top(17.0)
                .bottom(0.0)
                .w(2.0)
                .rounded(1.0)
                .bg(p.line_strong),
        );
    }

    row
        .child(kui_ui::div(ui).absolute().top(1.0).left(0.0).child(mark))
        .child(lbl_el)
}

fn render_side_panel(
    s: const AgentChatProgressScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    panel_w: f32,
    skel_phase: f32,
    spin_phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let is_loading = s.loading;
    let is_empty = !is_loading && s.empty;
    let ratio = s.progress_ratio();

    var earlier_idx: i64[16] = [0; 16];
    var earlier_count: i64 = 0;
    var recent_idx: i64[16] = [0; 16];
    var recent_count: i64 = 0;
    for i in 0..s.steps.len {
        if s.steps[i].earlier {
            earlier_idx[earlier_count] = i;
            earlier_count += 1;
        } else {
            recent_idx[recent_count] = i;
            recent_count += 1;
        }
    }

    // Section 1: Progress
    let progress_head = kui_ui::div(ui)
        .w_full().pr(56.0).flex_row().items_center()
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "sec-progress-btn"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Progress", "进度"))
                .tab_index(0)
                .expanded(s.sec_progress_open)
                .h(26.0).px_pad(6.0).ml(-6.0).rounded(7.0)
                .hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                .flex_row().items_center().gap(5.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Progress", "进度")).text_size(13.0).font_medium().text_color(p.ink))
                .child(kui::pro_icon(
                    ui,
                    if s.sec_progress_open { kui::ProIcon.ChevronDown } else { kui::ProIcon.ChevronRight },
                    12.0,
                    p.muted,
                )),
        );

    var progress_sec = kui_ui::div(ui)
        .w_full().py_pad(12.0).flex_col()
        .child(progress_head);

    let prog_amt = kui::pro_phase(ui, key(base, "sec-progress-phase"), s.sec_progress_open, 0.22, 0.18);
    if s.sec_progress_open || prog_amt > 0.001 {
        var progress_body = kui_ui::div(ui);
        if is_loading {
            let widths: f32[3] = [104.0, 162.0, 148.0];
            var skel_steps = kui_ui::div(ui).w_full().pt(10.0).flex_col().gap(10.0);
            for wi in 0..3 {
                skel_steps = skel_steps.child(
                    kui_ui::div(ui).flex_row().items_center().gap(10.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, 16.0, 16.0, 99.0, skel_phase))
                        .child(kui::pro_skeleton_bar_shimmer(ui, widths[wi], 12.0, 4.0, skel_phase)),
                );
            }
            progress_body = skel_steps;
        } else if is_empty || s.steps.len == 0 {
            progress_body = kui_ui::div(ui)
                .w_full().pt(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "No steps yet", "暂无步骤")).text_size(12.5).line_height(18.0).text_color(p.muted));
        } else {
            var trail = kui_ui::div(ui)
                .w_full().pt(6.0).flex_col()
                .child(
                    kui_ui::div(ui).w_full().pb(10.0).child(kui::pro_spring_bar_keyed(
                        ui,
                        key(base, "sec-progress-bar"),
                        ratio,
                        if s.paused { p.amber } else { p.blue },
                        p.chip,
                        3.0,
                        1.5,
                    )),
                );

            if earlier_count > 0 {
                let earlier_lbl: u8[>..] = if s.show_earlier_steps {
                    str(kui::tr(ui, "Hide earlier steps", "收起早期步骤"))
                } else {
                    str(earlier_count, " ", kui::tr(ui, "earlier steps", "个早期步骤"))
                };
                trail = trail.child(
                    kui_ui::div(ui)
                        .w_full().relative().pl(26.0).pb(9.0)
                        .child(
                            kui_ui::div(ui)
                                .absolute().left(7.0).top(3.0).bottom(0.0).w(2.0)
                                .flex_col().justify_between()
                                .child(kui_ui::div(ui).w(2.0).h(3.0).rounded(1.0).bg(p.line_strong))
                                .child(kui_ui::div(ui).w(2.0).h(3.0).rounded(1.0).bg(p.line_strong))
                                .child(kui_ui::div(ui).w(2.0).h(3.0).rounded(1.0).bg(p.line_strong)),
                        )
                        .child(
                            kui_ui::div(ui)
                                .id_u64(key(base, "earlier-steps-btn"))
                                .role(kgpui::Role.Button)
                                .aria_label(earlier_lbl)
                                .tab_index(0)
                                .expanded(s.show_earlier_steps)
                                .ml(-6.0).px_pad(6.0).py_pad(2.0).rounded(6.0)
                                .hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                                .flex_row().items_center().gap(4.0)
                                .child(kui_ui::text_el(ui, earlier_lbl).text_size(12.5).line_height(18.0).text_color(p.muted)),
                        ),
                );

                let earlier_amt = kui::pro_phase(ui, key(base, "earlier-steps-phase"), s.show_earlier_steps, 0.22, 0.18);
                if s.show_earlier_steps || earlier_amt > 0.001 {
                    let has_recent = recent_count > 0;
                    var earlier_col = kui_ui::div(ui).w_full().flex_col();
                    for si in 0..earlier_count {
                        let is_last = !has_recent && si + 1 == earlier_count;
                        earlier_col = earlier_col.child(render_step_row(
                            ui, base, s.steps[earlier_idx[si]], is_last, spin_phase, p,
                        ));
                    }
                    trail = trail.child(kui::pro_fold(
                        ui,
                        key(base, "earlier-steps-fold"),
                        earlier_amt,
                        earlier_count * 27.0,
                        earlier_col,
                    ));
                }
            }

            for si in 0..recent_count {
                let is_last = si + 1 == recent_count;
                trail = trail.child(render_step_row(
                    ui, base, s.steps[recent_idx[si]], is_last, spin_phase, p,
                ));
            }
            progress_body = trail;
        }
        progress_sec = progress_sec.child(kui::pro_fold(
            ui, key(base, "sec-progress-fold"), prog_amt, 148.0, progress_body,
        ));
    }

    // Section 2: Outputs (omitted when empty)
    let show_outputs = !is_empty && (is_loading || s.outputs.len > 0);
    var outputs_sec = kui_ui::div(ui);
    if show_outputs {
        let out_head = kui_ui::div(ui)
            .w_full().flex_row().items_center()
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "sec-outputs-btn"))
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Outputs", "产出文件"))
                    .tab_index(0)
                    .expanded(s.sec_outputs_open)
                    .h(26.0).px_pad(6.0).ml(-6.0).rounded(7.0)
                    .hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                    .flex_row().items_center().gap(5.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Outputs", "产出文件")).text_size(13.0).font_medium().text_color(p.ink))
                    .child(kui::pro_icon(
                        ui,
                        if s.sec_outputs_open { kui::ProIcon.ChevronDown } else { kui::ProIcon.ChevronRight },
                        12.0,
                        p.muted,
                    )),
            );
        outputs_sec = kui_ui::div(ui)
            .w_full().py_pad(12.0).border_t_1().border_color(p.line).flex_col()
            .child(out_head);

        let out_amt = kui::pro_phase(ui, key(base, "sec-outputs-phase"), s.sec_outputs_open, 0.22, 0.18);
        if s.sec_outputs_open || out_amt > 0.001 {
            var out_body = kui_ui::div(ui);
            if is_loading {
                let row_ws: f32[3] = [120.0, 134.0, 142.0];
                var skel = kui_ui::div(ui)
                    .w_full().pt(6.0).flex_col()
                    .child(kui::pro_skeleton_bar_shimmer(ui, 266.0, 128.0, 10.0, skel_phase).mb(8.0))
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(9.0).mb(10.0)
                            .child(kui::pro_skeleton_bar_shimmer(ui, 18.0, 18.0, 4.0, skel_phase))
                            .child(
                                kui_ui::div(ui).flex_col().gap(4.0)
                                    .child(kui::pro_skeleton_bar_shimmer(ui, 148.0, 12.0, 4.0, skel_phase))
                                    .child(kui::pro_skeleton_bar_shimmer(ui, 72.0, 10.0, 4.0, skel_phase)),
                            ),
                    );
                for ri in 0..3 {
                    skel = skel.child(
                        kui_ui::div(ui).h(30.0).flex_row().items_center().justify_between()
                            .child(
                                kui_ui::div(ui).flex_row().items_center().gap(9.0)
                                    .child(kui::pro_skeleton_bar_shimmer(ui, 16.0, 16.0, 4.0, skel_phase))
                                    .child(kui::pro_skeleton_bar_shimmer(ui, row_ws[ri], 11.0, 4.0, skel_phase)),
                            )
                            .child(kui::pro_skeleton_bar_shimmer(ui, 52.0, 10.0, 4.0, skel_phase)),
                    );
                }
                out_body = skel;
            } else {
                let feat_idx = min(max(0, s.featured_output), s.outputs.len - 1);
                let feat = s.outputs[feat_idx];
                let feat_eid = key(base, "featured-output");
                let feat_hovered = ui.is_hovered(feat_eid);
                let feat_name_tr = middle_truncate(feat.name, 28);

                let preview_btn = kui_ui::div(ui)
                    .id_u64(feat_eid)
                    .role(kgpui::Role.Button)
                    .aria_label(feat.name)
                    .tab_index(0)
                    .w_full().pt(2.0).flex_col().gap(6.0).cursor_pointer().focus_ring(p.focus)
                    .child(
                        kui_ui::div(ui)
                            .w_full().h(132.0).px_pad(18.0).py_pad(16.0)
                            .rounded(10.0).bg(p.panel).border_1()
                            .border_color(if feat_hovered { p.line_strong } else { p.line })
                            .overflow_hidden().flex_col().gap(6.0)
                            .child(kui_ui::text_el(ui, feat.preview_title).text_size(15.0).line_height(20.0).font_medium().text_color(p.ink))
                            .child(kui_ui::text_el(ui, feat.preview_excerpt).text_size(10.5).line_height(15.0).text_color(p.text))
                            .child(
                                kui_ui::div(ui).pt(4.0).w_full().flex_col().gap(6.0)
                                    .child(kui_ui::div(ui).w_full().h(5.0).rounded(3.0).bg(p.chip))
                                    .child(kui_ui::div(ui).w_pct(0.82).h(5.0).rounded(3.0).bg(p.chip))
                                    .child(kui_ui::div(ui).w_pct(0.64).h(5.0).rounded(3.0).bg(p.chip)),
                            ),
                    )
                    .child(
                        kui_ui::div(ui)
                            .w_full().flex_row().items_center().gap(9.0).min_w_0()
                            .child(render_output_glyph(ui, feat.kind, 18.0, p))
                            .child(
                                kui_ui::div(ui).flex_1().min_w_0().flex_col()
                                    .child(kui_ui::text_el(ui, feat_name_tr).truncate().text_size(12.5).line_height(18.0).text_color(p.ink))
                                    .child(kui_ui::text_el(ui, feat.source).text_size(11.5).line_height(16.0).text_color(p.muted)),
                            ),
                    );

                var out_list = kui_ui::div(ui).w_full().mt(8.0).ml(-4.0).mr(-4.0).flex_col().gap(1.0);
                for oi in 0..s.outputs.len {
                    if oi == feat_idx { continue; }
                    let o = s.outputs[oi];
                    let row_aria: u8[>..] = str(o.name, " (", o.source, ")");
                    let o_name_tr = middle_truncate(o.name, 24);
                    out_list = out_list.child(
                        kui_ui::div(ui)
                            .id_u64(kui_ui::eid_index(key(base, "out-row"), oi))
                            .role(kgpui::Role.Button)
                            .aria_label(row_aria)
                            .tab_index(0)
                            .w_full().h(32.0).px_pad(4.0).rounded(7.0)
                            .hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                            .flex_row().items_center().gap(9.0)
                            .child(
                                kui_ui::div(ui).size(18.0).flex_none().flex_row().items_center().justify_center()
                                    .child(render_output_glyph(ui, o.kind, 17.0, p)),
                            )
                            .child(kui_ui::text_el(ui, o_name_tr).flex_1().min_w_0().truncate().text_size(12.5).line_height(18.0).text_color(p.text))
                            .child(kui_ui::text_el(ui, o.source).flex_none().whitespace_nowrap().text_size(11.5).line_height(16.0).text_color(p.muted)),
                    );
                }

                out_body = kui_ui::div(ui)
                    .w_full().pt(6.0).flex_col()
                    .child(kui::pro_view_transition(ui, key(base, "feat-out-vtx"), feat_idx, preview_btn))
                    .child(out_list);
            }
            outputs_sec = outputs_sec.child(kui::pro_fold(
                ui, key(base, "sec-outputs-fold"), out_amt, 250.0, out_body,
            ));
        }
    }

    // Section 3: Used in this session (omitted when empty)
    var used_sec = kui_ui::div(ui);
    if !is_empty {
        let used_head = kui_ui::div(ui)
            .w_full().flex_row().items_center()
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "sec-used-btn"))
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Used in this session", "本次会话使用"))
                    .tab_index(0)
                    .expanded(s.sec_used_open)
                    .h(26.0).px_pad(6.0).ml(-6.0).rounded(7.0)
                    .hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                    .flex_row().items_center().gap(5.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Used in this session", "本次会话使用")).text_size(13.0).font_medium().text_color(p.ink))
                    .child(kui::pro_icon(
                        ui,
                        if s.sec_used_open { kui::ProIcon.ChevronDown } else { kui::ProIcon.ChevronRight },
                        12.0,
                        p.muted,
                    )),
            );
        used_sec = kui_ui::div(ui)
            .w_full().py_pad(12.0).border_t_1().border_color(p.line).flex_col()
            .child(used_head);

        let used_amt = kui::pro_phase(ui, key(base, "sec-used-phase"), s.sec_used_open, 0.22, 0.18);
        if s.sec_used_open || used_amt > 0.001 {
            var used_body = kui_ui::div(ui);
            if is_loading {
                let meta_ws: f32[4] = [110.0, 84.0, 72.0, 94.0];
                var skel = kui_ui::div(ui).w_full().pt(6.0).flex_col();
                for mi in 0..4 {
                    skel = skel.child(
                        kui_ui::div(ui).h(30.0).flex_row().items_center().justify_between()
                            .child(
                                kui_ui::div(ui).flex_row().items_center().gap(9.0)
                                    .child(kui::pro_skeleton_bar_shimmer(ui, 16.0, 16.0, 4.0, skel_phase))
                                    .child(kui::pro_skeleton_bar_shimmer(ui, 76.0, 11.0, 4.0, skel_phase)),
                            )
                            .child(kui::pro_skeleton_bar_shimmer(ui, meta_ws[mi], 11.0, 4.0, skel_phase)),
                    );
                }
                used_body = skel;
            } else {
                let connectors_logos = kui_ui::div(ui)
                    .flex_row().items_center().gap(6.0).flex_none()
                    .child(render_app_artwork(ui, "notion", 14.0, kui::ProIcon.Link, p))
                    .child(render_app_artwork(ui, "google drive", 14.0, kui::ProIcon.Link, p))
                    .child(render_app_artwork(ui, "slack", 14.0, kui::ProIcon.Link, p));
                let upload_tr = middle_truncate("call-screenshot.png +1", 24);
                used_body = kui_ui::div(ui)
                    .w_full().pt(6.0).mt(4.0).ml(-4.0).mr(-4.0).flex_col().gap(1.0)
                    .child(
                        kui_ui::div(ui).w_full().h(32.0).px_pad(4.0).flex_row().items_center().gap(9.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Paperclip, 15.0, p.muted))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Uploads", "上传附件")).flex_1().min_w_0().text_size(12.5).text_color(p.text))
                            .child(kui_ui::text_el(ui, upload_tr).flex_none().whitespace_nowrap().text_size(11.5).text_color(p.muted)),
                    )
                    .child(
                        kui_ui::div(ui).w_full().h(32.0).px_pad(4.0).flex_row().items_center().gap(9.0)
                            .child(kui_ui::svg_el(ui, PLUG_CONNECTOR_SVG, 15.0, 24.0, p.muted))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Connectors", "连接器")).flex_1().min_w_0().text_size(12.5).text_color(p.text))
                            .child(connectors_logos),
                    )
                    .child(
                        kui_ui::div(ui).w_full().h(32.0).px_pad(4.0).flex_row().items_center().gap(9.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Globe, 15.0, p.muted))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Web search", "网页搜索")).flex_1().min_w_0().text_size(12.5).text_color(p.text))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "2 pages", "2 个网页")).flex_none().whitespace_nowrap().text_size(11.5).text_color(p.muted)),
                    )
                    .child(
                        kui_ui::div(ui).w_full().h(32.0).px_pad(4.0).flex_row().items_center().gap(9.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 15.0, p.muted))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Skills", "技能")).flex_1().min_w_0().text_size(12.5).text_color(p.text))
                            .child(kui_ui::text_el(ui, "sales-follow-up").flex_none().whitespace_nowrap().text_size(11.5).text_color(p.muted)),
                    );
            }
            used_sec = used_sec.child(kui::pro_fold(
                ui, key(base, "sec-used-fold"), used_amt, 140.0, used_body,
            ));
        }
    }

    // Top-right controls (Replay/Pause/Play + Hide)
    let run_ctrl_icon = if s.running {
        kui::ProIcon.Pause
    } else if s.paused {
        kui::ProIcon.Play
    } else {
        kui::ProIcon.Refresh
    };
    let run_ctrl_aria = if s.running {
        kui::tr(ui, "Pause progress", "暂停进度")
    } else if s.paused {
        kui::tr(ui, "Resume progress", "继续进度")
    } else {
        kui::tr(ui, "Replay progress", "重播进度")
    };

    var top_ctrls = kui_ui::div(ui)
        .absolute()
        .top(12.0)
        .right(12.0)
        .flex_row()
        .items_center()
        .gap(2.0);
    if !is_loading && !is_empty {
        top_ctrls = top_ctrls.child(icon_btn(
            ui,
            key(base, "prg-ctrl-btn"),
            run_ctrl_icon,
            run_ctrl_aria,
            26.0,
            s.running || s.paused,
            p,
        ));
    }
    top_ctrls = top_ctrls.child(icon_btn(
        ui,
        key(base, "prg-close-btn"),
        kui::ProIcon.Close,
        kui::tr(ui, "Hide progress", "隐藏进度"),
        26.0,
        false,
        p,
    ));

    var side = kui_ui::div(ui)
        .id_u64(key(base, "prg-side-scroll"))
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Progress", "进度面板"))
        .relative()
        .w(panel_w)
        .h_full()
        .flex_none()
        .border_l_1()
        .border_color(p.line)
        .bg(p.panel)
        .overflow_y_scroll()
        .px_pad(16.0)
        .pb(20.0)
        .flex_col()
        .child(progress_sec);
    if show_outputs { side = side.child(outputs_sec); }
    if !is_empty { side = side.child(used_sec); }
    side = side.child(top_ctrls);
    side
}

// --- Inner Page Renderer (Rust L2579-3102) ---

fn render_page(
    s: AgentChatProgressScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    page_w: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let reduced = kui::disabled_motion() || ui.reduced_motion;
    let now = kui_ui::now_secs();
    let elapsed_s: f32 = max(0.0, (now - s.sim_started) as f32);
    if (s.loading || s.voice_recording) && !reduced {
        ui.request_animation_frame();
    }
    if (now - s.copied_at) < 1.6 && !reduced {
        ui.request_animation_frame();
    }

    let skel_phase: f32 = if reduced { 0.3 } else { (elapsed_s * 0.85) - floor(elapsed_s * 0.85) };
    let spin_phase: f32 = if reduced { 0.5 } else { (elapsed_s * 1.25) - floor(elapsed_s * 1.25) };

    s.measured_width = page_w;
    let narrow = page_w < 720.0;
    let is_loading = s.loading;
    let is_empty = !is_loading && s.empty;
    let out_count: i64 = if is_empty { 0 } else { s.outputs.len };
    let ratio = s.progress_ratio();

    // Handle pending scroll-to-bottom on thread-scroll container
    let scroll_eid = key(base, "thread-scroll");
    if s.scroll_to_bottom_pending {
        s.scroll_to_bottom_pending = false;
        s.scroll_clamp_pending = true;
        ui.state_of(scroll_eid).scroll_y = 100000.0;
    } else if s.scroll_clamp_pending {
        s.scroll_clamp_pending = false;
        let col_h = ui.bounds_of(key(base, "thread-col")).size.height;
        let view_h = ui.bounds_of(scroll_eid).size.height;
        if col_h > 0.0 && view_h > 0.0 {
            let max_s = max(0.0, col_h - view_h);
            let rst .= ui.state_of(scroll_eid);
            if rst.scroll_y > max_s { rst.scroll_y = max_s; }
        }
    }

    // 1. Top header bar above chat (Rust L2603-2726)
    let run_visible = s.running || s.paused;
    let bar_run_amt = kui::pro_phase(ui, key(base, "bar-run-pres"), run_visible, 0.18, 0.14);
    var left_bar = kui_ui::div(ui).flex_row().items_center().min_w_0();
    if run_visible || bar_run_amt > 0.001 {
        let show_paused = if run_visible { s.paused } else { s.last_run_paused };
        let status_lbl = if !show_paused && s.running {
            kui::pro_shimmer_text(
                ui,
                key(base, "bar-working-shim"),
                kui::tr(ui, "Working…", "执行中…"),
                p.muted,
                p.ink,
                12.0,
                16.8,
            )
        } else {
            kui_ui::text_el(ui, if show_paused { kui::tr(ui, "Paused", "已暂停") } else { kui::tr(ui, "Working…", "执行中…") })
                .whitespace_nowrap().text_size(12.0).text_color(p.muted)
        };
        let status_el = kui_ui::div(ui)
            .flex_row().items_center().gap(6.0)
            .opacity(bar_run_amt)
            .mt(-3.0 * (1.0 - bar_run_amt))
            .child(kui::pro_progress_ring(
                ui,
                if s.running { 0.3 + 0.5 * spin_phase } else { ratio },
                14.0,
                if show_paused { p.amber } else { p.blue },
                1.8,
            ))
            .child(status_lbl)
            .child(small_btn_icon(
                ui,
                key(base, "bar-run-toggle"),
                run_visible,
                if show_paused { kui::ProIcon.Play } else { kui::ProIcon.Pause },
                if show_paused { kui::tr(ui, "Resume", "继续") } else { kui::tr(ui, "Stop", "停止") },
                p,
            ));
        left_bar = left_bar.child(status_el);
    }

    var right_bar = kui_ui::div(ui).flex_row().items_center().gap(8.0).flex_none();
    if !s.panel_open || narrow {
        let aria_s: u8[>..] = if out_count > 0 {
            str("Progress (", out_count, " outputs)")
        } else {
            str("Progress")
        };
        var open_btn = kui_ui::div(ui)
            .id_u64(key(base, "prg-open-btn"))
            .role(kgpui::Role.Button)
            .aria_label(aria_s)
            .tab_index(0)
            .expanded(s.panel_open)
            .h(28.0).px_pad(8.0).rounded(8.0)
            .hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
            .flex_row().items_center().gap(6.0)
            .child(kui::pro_progress_ring(ui, ratio, 13.0, p.blue, 1.6))
            .child(kui_ui::text_el(ui, kui::tr(ui, "Progress", "进度")).whitespace_nowrap().text_size(12.0).font_medium().text_color(p.text));
        if out_count > 0 {
            let cnt_s: u8[>..] = str(out_count);
            open_btn = open_btn.child(
                kui_ui::div(ui)
                    .px_pad(5.0).h(18.0).rounded_full().bg(p.chip)
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, cnt_s).text_size(11.0).text_color(p.muted)),
            );
        }
        right_bar = right_bar.child(open_btn);
    }

    let top_bar = kui_ui::div(ui)
        .id_u64(key(base, "top-bar"))
        .w_full()
        .h(48.0)
        .pl(if narrow { 48.0 } else { 20.0 })
        .pr(12.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(left_bar)
        .child(right_bar);

    // 2. Main thread scroll area (Rust L2728-2911)
    var thread_body = kui_ui::div(ui);
    if is_loading {
        let skel_w1 = min(280.0, max(120.0, page_w - 80.0));
        let skel_w2 = min(196.0, max(96.0, page_w - 120.0));
        let skel_p1 = min(420.0, max(140.0, page_w - 64.0));
        let skel_p2 = min(360.0, max(120.0, page_w - 96.0));
        thread_body = kui_ui::div(ui)
            .max_w(680.0).w_full().flex_col().gap(16.0)
            .child(
                kui_ui::div(ui).w_full().flex_row().justify_end()
                    .child(
                        kui_ui::div(ui).px_pad(14.0).py_pad(11.0).rounded(16.0).bg(p.chip).flex_col().gap(6.0)
                            .child(kui::pro_skeleton_bar_shimmer(ui, skel_w1, 12.0, 4.0, skel_phase))
                            .child(kui::pro_skeleton_bar_shimmer(ui, skel_w2, 12.0, 4.0, skel_phase)),
                    ),
            )
            .child(
                kui_ui::div(ui).w_full().h(44.0).px_pad(14.0).rounded(10.0).bg(p.card).border_1().border_color(p.line)
                    .flex_row().items_center().gap(10.0)
                    .child(kui::pro_skeleton_bar_shimmer(ui, 16.0, 16.0, 4.0, skel_phase))
                    .child(kui::pro_skeleton_bar_shimmer(ui, 96.0, 12.0, 4.0, skel_phase))
                    .child(kui::pro_skeleton_bar_shimmer(ui, min(180.0, max(60.0, page_w - 220.0)), 12.0, 4.0, skel_phase))
                    .child(kui_ui::div(ui).flex_1())
                    .child(kui::pro_skeleton_bar_shimmer(ui, 42.0, 12.0, 4.0, skel_phase)),
            )
            .child(
                kui_ui::div(ui).w_full().flex_col().gap(7.0)
                    .child(kui::pro_skeleton_bar_shimmer(ui, skel_p1, 12.0, 4.0, skel_phase))
                    .child(kui::pro_skeleton_bar_shimmer(ui, skel_p2, 12.0, 4.0, skel_phase)),
            )
            .child(
                kui_ui::div(ui).w_full().h(44.0).px_pad(14.0).rounded(10.0).bg(p.card).border_1().border_color(p.line)
                    .flex_row().items_center().gap(10.0)
                    .child(kui::pro_skeleton_bar_shimmer(ui, 16.0, 16.0, 4.0, skel_phase))
                    .child(kui::pro_skeleton_bar_shimmer(ui, 88.0, 12.0, 4.0, skel_phase))
                    .child(kui::pro_skeleton_bar_shimmer(ui, min(164.0, max(60.0, page_w - 220.0)), 12.0, 4.0, skel_phase))
                    .child(kui_ui::div(ui).flex_1())
                    .child(kui::pro_skeleton_bar_shimmer(ui, 38.0, 12.0, 4.0, skel_phase)),
            );
    } else if is_empty {
        let cta_lbl = kui::tr(ui, "Start a chat", "开始对话");
        thread_body = kui_ui::div(ui)
            .w_full().min_h(320.0).flex_col().items_center().justify_center()
            .child(
                kui_ui::div(ui)
                    .max_w(360.0).p(28.0).flex_col().items_center().justify_center().gap(10.0)
                    .child(
                        kui_ui::div(ui)
                            .size(40.0).rounded(10.0).bg(p.subtle).border_1().border_color(p.line)
                            .flex_row().items_center().justify_center()
                            .child(kui::pro_icon(ui, kui::ProIcon.Thread, 18.0, p.muted)),
                    )
                    .child(kui_ui::text_el(ui, kui::tr(ui, "No chats yet", "暂无对话")).text_size(14.0).font_medium().text_color(p.ink))
                    .child(
                        kui_ui::text_el(
                            ui,
                            kui::tr(
                                ui,
                                "Ask a question or hand off a task — progress and outputs stay beside the conversation.",
                                "提问或交办任务后，步骤进度与产出文件会同步显示在对话旁侧。",
                            ),
                        )
                        .text_size(12.5).line_height(18.5).text_color(p.muted).text_center(),
                    )
                    .child(
                        kui_ui::div(ui)
                            .id_u64(key(base, "empty-start-chat"))
                            .role(kgpui::Role.Button)
                            .aria_label(cta_lbl)
                            .tab_index(0)
                            .mt(4.0).h(32.0).px_pad(14.0).rounded(8.0)
                            .bg(p.primary).focus_ring(p.focus).cursor_pointer()
                            .flex_row().items_center().justify_center()
                            .child(kui_ui::text_el(ui, cta_lbl).text_size(13.0).font_medium().text_color(p.on_primary).whitespace_nowrap()),
                    ),
            );
    } else {
        var col = kui_ui::div(ui)
            .id_u64(key(base, "thread-col"))
            .max_w(680.0).w_full().flex_col().gap(14.0);
        var tool_ord: i64 = 0;
        for i in 0..s.turns.len {
            match s.turns[i] {
                UserBubble u => {
                    col = col.child(
                        kui_ui::div(ui).w_full().flex_row().justify_end()
                            .child(
                                kui_ui::div(ui)
                                    .max_w(520.0).mt(4.0).px_pad(14.0).py_pad(9.0).rounded(16.0).bg(p.chip)
                                    .child(kui_ui::text_el(ui, u.text).text_size(14.0).line_height(21.0).text_color(p.ink)),
                            ),
                    );
                },
                ToolCall t => {
                    let kb_focused = s.kb_nav_active && tool_ord == s.focused_tool_idx;
                    tool_ord += 1;
                    col = col.child(render_tool_card(s, ui, base, t.call, kb_focused, now, spin_phase, p));
                },
                Paragraph pr => {
                    col = col.child(
                        kui_ui::text_el(ui, pr.text)
                            .w_full().text_size(14.0).line_height(22.0).text_color(p.ink),
                    );
                },
                BulletSummary bs => {
                    var list_col = kui_ui::div(ui).w_full().pl(6.0).flex_col().gap(3.0);
                    for bi in 0..bs.items.len {
                        list_col = list_col.child(
                            kui_ui::div(ui).w_full().flex_row().items_start().gap(8.0)
                                .child(kui_ui::text_el(ui, "•").text_size(14.0).line_height(22.0).text_color(p.muted))
                                .child(kui_ui::text_el(ui, bs.items[bi]).flex_1().min_w_0().text_size(14.0).line_height(22.0).text_color(p.ink)),
                        );
                    }
                    col = col.child(
                        kui_ui::div(ui).w_full().flex_col().gap(6.0)
                            .child(kui_ui::text_el(ui, bs.heading).text_size(14.0).line_height(22.0).font_semibold().text_color(p.ink))
                            .child(list_col),
                    );
                },
            }
        }
        thread_body = col;
    }

    let thread_state_key: i64 = if is_loading { 1 } else if is_empty { 2 } else { 3 };
    let thread_vtx = kui::pro_view_transition(
        ui,
        key(base, "thread-state-vtx"),
        thread_state_key,
        kui_ui::div(ui).w_full().flex_col().items_center().child(thread_body),
    );

    let composer_el = render_composer(s, ui, base, narrow, reduced, spin_phase, p);

    let main_col = kui_ui::div(ui)
        .flex_1().min_w_0().min_h_0().h_full().flex_col().overflow_hidden()
        .child(top_bar)
        .child(
            kui_ui::div(ui)
                .id_u64(scroll_eid)
                .flex_1().min_h_0().w_full().overflow_y_scroll()
                .pt(8.0)
                .px_pad(if narrow { 16.0 } else { 24.0 })
                .pb(if narrow { 16.0 } else { 24.0 })
                .flex_col()
                .child(thread_vtx.flex_none()),
        )
        .child(composer_el);

    var page = kui_ui::div(ui)
        .id_u64(key(base, "page"))
        .relative()
        .size_full()
        .min_h_0()
        .overflow_hidden()
        .bg(p.panel)
        .flex_row()
        .child(main_col);

    // 3. Desktop spring-sliding 300px Progress panel OR Mobile <720px overlay drawer with backdrop scrim
    let side_w: f32 = if narrow {
        0.0
    } else {
        kui::pro_spring_f32(ui, key(base, "side-panel-w"), if s.panel_open { 300.0 } else { 0.0 }, 0.24)
    };
    if !narrow && side_w > 0.5 {
        let side_el = render_side_panel(s, ui, base, 300.0, skel_phase, spin_phase, p);
        page = page.child(
            kui_ui::div(ui)
                .id_u64(key(base, "desktop-side-wrap"))
                .w(round(side_w)).h_full().flex_none().overflow_hidden()
                .child(side_el),
        );
    }

    if narrow {
        let drawer_amt = kui::pro_phase(ui, key(base, "narrow-side-pres"), s.panel_open, 0.22, 0.16);
        if s.panel_open || drawer_amt > 0.001 {
            let drawer_w = min(300.0, max(240.0, page_w));
            let side_el = render_side_panel(s, ui, base, drawer_w, skel_phase, spin_phase, p);
            let drawer_wrap = kui_ui::div(ui)
                .h_full()
                .mr(-24.0 * (1.0 - drawer_amt))
                .opacity(drawer_amt)
                .child(side_el);
            ui.nodes[drawer_wrap.idx].style.stop_propagation = true;

            let scrim_alpha: f32 = (if p.dark { 0.36 } else { 0.14 }) * drawer_amt;
            var scrim = kui_ui::div(ui)
                .absolute()
                .inset_0()
                .bg(kgpui::hsla(0.0, 0.0, 0.0, scrim_alpha))
                .flex_row()
                .justify_end()
                .child(drawer_wrap);
            if s.panel_open {
                scrim = scrim.id_u64(key(base, "narrow-side-scrim"));
            }
            page = page.child(scrim);
        }
    }

    // 4. Timed toast notification (copy / output open / run complete)
    if s.toast_msg.len > 0 {
        let toast_el = kui::pro_timed_toast(ui, key(base, "prg-toast"), s.toast_timer, s.toast_msg);
        page = page.child(toast_el);
    }

    page
}

// --- Top-Level Screen Renderer with Inset AppShell (Rust L477-574, L3105-3113) ---

fn render(s: AgentChatProgressScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(s.id_str);
    let shell_base = key(base, "shell");

    // Compute exact container width so update() & render_page() share the same `narrow` breakpoint
    var page_w: f32 = ui.viewport_w;
    if !s.standalone {
        let side_w = s.shell.page_sidebar_width(ui, shell_base);
        let inset: f32 = if side_w == 0.0 { 18.0 } else { 10.0 };
        page_w = max(1.0, ui.viewport_w - side_w - inset);
    }
    let narrow = page_w < 720.0;

    s.update(ui, base, narrow);
    let page = s.render_page(ui, base, page_w, p);

    if s.standalone {
        return page;
    }

    let is_empty = !s.loading && s.empty;
    s.shell.layout = kui::AppShellLayout.Inset;
    s.shell.side_cards = false;
    s.shell.has_work_area = false;
    s.shell.panel_open = false;

    if is_empty {
        let items: kui::ShellNavItem[3] = [
            kui::ShellNavItem { id: "new-chat", label: kui::tr(ui, "New chat", "新建对话"), icon: kui::ProIcon.NewChat },
            kui::ShellNavItem { id: "folders", label: kui::tr(ui, "Folders", "文件夹"), icon: kui::ProIcon.Folder },
            kui::ShellNavItem { id: "integrations", label: kui::tr(ui, "Integrations", "集成"), icon: kui::ProIcon.Grid },
        ];
        let groups: kui::ShellNavGroup[1] = [
            kui::ShellNavGroup { heading: "", start_idx: 0, count: 3 },
        ];
        let ws_buf = s.workspace;
        let un_buf = s.user_name;
        let ue_buf = s.user_email;
        let root = s.shell.app_shell_page(
            ui, page, true, shell_base, ws_buf, un_buf, ue_buf, items, groups, -1, 0.0,
        );
        if s.shell.last_event == kui::AppShellEvent.Navigate && s.shell.last_event_arg.len > 0 {
            s.emit(AgentChatProgressEvent.Navigate { label: buf64(s.shell.last_event_arg) });
        }
        return root;
    }

    let items: kui::ShellNavItem[13] = [
        kui::ShellNavItem { id: "new-chat", label: kui::tr(ui, "New chat", "新建对话"), icon: kui::ProIcon.NewChat },
        kui::ShellNavItem { id: "folders", label: kui::tr(ui, "Folders", "文件夹"), icon: kui::ProIcon.Folder },
        kui::ShellNavItem { id: "integrations", label: kui::tr(ui, "Integrations", "集成"), icon: kui::ProIcon.Grid },
        kui::ShellNavItem { id: "q3-launch-msg", label: "Q3 launch messaging", icon: kui::ProIcon.Pin },
        kui::ShellNavItem { id: "q3-campaign", label: "Q3 Campaign", icon: kui::ProIcon.ProjectFolder },
        kui::ShellNavItem { id: "follow-up-sales", label: "Follow-up after sales calls", icon: kui::ProIcon.Thread },
        kui::ShellNavItem { id: "ad-hooks-linen", label: "Ad hooks for the linen overshirt", icon: kui::ProIcon.Thread, unread: true },
        kui::ShellNavItem { id: "q3-budget-split", label: "Q3 budget split by channel", icon: kui::ProIcon.Thread },
        kui::ShellNavItem { id: "brand-assets", label: "Brand assets", icon: kui::ProIcon.Folder },
        kui::ShellNavItem { id: "hiring", label: "Hiring", icon: kui::ProIcon.Folder },
        kui::ShellNavItem { id: "research", label: "Research", icon: kui::ProIcon.Folder },
        kui::ShellNavItem { id: "onboarding-email", label: "Onboarding email draft", icon: kui::ProIcon.Thread },
        kui::ShellNavItem { id: "august-calendar", label: "August content calendar", icon: kui::ProIcon.Thread },
    ];
    let groups: kui::ShellNavGroup[4] = [
        kui::ShellNavGroup { heading: "", start_idx: 0, count: 3 },
        kui::ShellNavGroup { heading: kui::tr(ui, "Pinned", "已置顶"), start_idx: 3, count: 1 },
        kui::ShellNavGroup { heading: kui::tr(ui, "Projects", "项目"), start_idx: 4, count: 7 },
        kui::ShellNavGroup { heading: kui::tr(ui, "Chats", "对话"), start_idx: 11, count: 2 },
    ];
    let ws_buf = s.workspace;
    let un_buf = s.user_name;
    let ue_buf = s.user_email;
    let root = s.shell.app_shell_page(
        ui, page, true, shell_base, ws_buf, un_buf, ue_buf, items, groups, -1, 0.0,
    );
    if s.shell.last_event == kui::AppShellEvent.Navigate && s.shell.last_event_arg.len > 0 {
        s.emit(AgentChatProgressEvent.Navigate { label: buf64(s.shell.last_event_arg) });
    }
    root
}

// Session-isolated demo previews (16 slots, zero state leakage across sessions)
var previews: AgentChatProgressScreen[16] = [AgentChatProgressScreen {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if kui_ui::begin_demo(ui, "agent-chat-progress:preview") {
        s = new("agent-chat-progress");
    }
    s.render(ui)
}
