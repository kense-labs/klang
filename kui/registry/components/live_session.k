// Real-time multi-agent collaboration block with conversation stream, live plan, and shared context.
// Reference: registry/src/components/live_session.rs

namespace kui_live_session;

import std;
import math;
import engine.motion;
import engine.draw;
import engine.path;
import primitives.editor;
import components.pro_series;
import engine.color;
import engine.geom;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

let ACTIVE_ARC_SVG: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"8.5\" fill=\"none\" stroke=\"currentColor\" stroke-opacity=\"0.22\" stroke-width=\"2.2\"/><path d=\"M12 3.5a8.5 8.5 0 0 1 8.5 8.5\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2.2\" stroke-linecap=\"round\"/>";
let PENDING_RING_SVG: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"8.5\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-dasharray=\"3 3.2\"/>";
let FILE_SHEET_SVG: const u8[:] = "<path d=\"M6.6 2h7.8L20 7.6v12.8c0 1.44-1.16 2.6-2.6 2.6H6.6C5.16 23 4 21.84 4 20.4V4.6C4 3.16 5.16 2 6.6 2Z\" fill=\"currentColor\" opacity=\"0.42\"/><path d=\"M14.4 2v3.6c0 1.1.9 2 2 2H20Z\" fill=\"currentColor\"/>";

enum LiveSessionStatus {
    Running,
    Paused,
    Done,
}

enum SessionStepStatus {
    Pending,
    Active,
    Done,
}

enum StreamMessageKind {
    Chat,
    System,
}

struct StreamAgent {
    id: const u8[:],
    name: const u8[:],
    model: const u8[:],
    seed: const u8[:],
    busy: bool,
}

struct StreamAttachment {
    id: const u8[:],
    name: const u8[:],
    meta: const u8[:],
    preview: const u8[:],
}

struct StreamMessage {
    id: const u8[:],
    from_idx: i64, // 0=you, 1=orchestrator, 2=research, 3=writer
    to_idx: i64,   // -1=none, 0=you, 1=orchestrator, 2=research, 3=writer
    kind: StreamMessageKind,
    text: const u8[:],
    at: const u8[:],
    reply_who: const u8[:],
    reply_snip: const u8[:],
    tool_badge: const u8[:],
    needs_you: bool,
    app_mask: i64, // 1=Linear, 2=Notion, 4=Figma, 8=Stripe
    att_idx: i64,
    seq: i64 = 0,
    body: u8[..256] = [],
    reply_idx: i64 = -1,
}

struct SessionStep {
    id: const u8[:],
    title: const u8[:],
    agent_idx: i64, // 0=you, 1=orchestrator, 2=research, 3=writer
    status: SessionStepStatus,
    duration_label: const u8[:],
    note: u8[..256] = [],
}

struct ContextPart {
    id: const u8[:],
    label: const u8[:],
    tokens: i64,
}

struct SessionContextSpec {
    model: const u8[:],
    limit: i64,
    parts: ContextPart[..8] = [],
    files: ContextPart[..16] = [],
}

enum LiveSessionEvent {
    None,
    FocusAgentChanged,
    MessageSent,
    StatusChanged,
    StepToggled,
    FileOpened,
    ContextCompacted,
}

fn default_agents() -> StreamAgent[>..] {
    [
        StreamAgent { id: "orchestrator", name: "Orchestrator", model: "Opus 5.5", seed: "claude", busy: true },
        StreamAgent { id: "research", name: "Researcher", model: "Sonnet 5.5", seed: "gemini", busy: true },
        StreamAgent { id: "writer", name: "Writer", model: "Opus 5.5", seed: "gpt", busy: true },
    ]
}

fn default_attachments() -> StreamAttachment[>..] {
    [
        StreamAttachment {
            id: "f-matrix", name: "pricing-matrix.csv", meta: "CSV · 4 rows",
            preview: "Vendor,Free tier,Pro seat,Team seat\nLinear,Unlimited members (250 issues),$10/mo,$16/mo\nNotion,Unlimited blocks (10 guests),$12/mo,$18/mo\nFigma,3 collaborative files,$15/mo,$45/mo",
        },
        StreamAttachment {
            id: "f-notes", name: "tier-notes.md", meta: "Markdown · 1.8 KB",
            preview: "# Free Tier Guardrails\n- Unlimited workspace members on Free\n- Cap active agent runs at 250 / month\n- Pro unlocks custom domains & Stripe billing sync",
        },
        StreamAttachment {
            id: "f-copy", name: "pricing-copy.md", meta: "Markdown · 3 plans",
            preview: "# Pricing Plans\n- **Free ($0)**: Unlimited teammates, 250 monthly runs.\n- **Pro ($12 / seat)**: Priority models, shared context, GitHub & Linear sync.\n- **Team ($20–$24 / seat)**: SAML SSO, audit trail, dedicated rate limits.",
        },
    ]
}

fn default_messages() -> StreamMessage[>..] {
    [
        StreamMessage {
            id: "m1", from_idx: 0, to_idx: 1, kind: StreamMessageKind.Chat,
            text: "Launch the new pricing page by Friday – per-seat plans, keep a free tier.",
            at: "14:02", reply_who: "", reply_snip: "", tool_badge: "", needs_you: false, app_mask: 0, att_idx: -1,
        },
        StreamMessage {
            id: "m2", from_idx: 1, to_idx: 2, kind: StreamMessageKind.System,
            text: "Orchestrator started Researcher · Compare Linear, Notion and Figma seat pricing",
            at: "14:02", reply_who: "", reply_snip: "", tool_badge: "", needs_you: false, app_mask: 0, att_idx: -1,
        },
        StreamMessage {
            id: "m3", from_idx: 1, to_idx: 3, kind: StreamMessageKind.System,
            text: "Orchestrator started Writer · Draft short copy for Free, Pro and Team",
            at: "14:03", reply_who: "", reply_snip: "", tool_badge: "", needs_you: false, app_mask: 0, att_idx: -1,
        },
        StreamMessage {
            id: "m4", from_idx: 2, to_idx: 1, kind: StreamMessageKind.Chat,
            text: "Linear $10, Notion $12, Figma $15 per seat. All three keep an unlimited-seat free tier with usage caps.",
            at: "14:04",
            reply_who: "Orchestrator",
            reply_snip: "Find out what Linear, Notion and Figma charge per seat, and what their free tiers allow.",
            tool_badge: "web_search ×6", needs_you: false, app_mask: 1 | 2 | 4, att_idx: 0,
        },
        StreamMessage {
            id: "m5", from_idx: 3, to_idx: 2, kind: StreamMessageKind.Chat,
            text: "Do any of them cap seats on the free tier? I want our headline to promise unlimited teammates on Free.",
            at: "14:04", reply_who: "", reply_snip: "", tool_badge: "", needs_you: false, app_mask: 0, att_idx: -1,
        },
        StreamMessage {
            id: "m6", from_idx: 2, to_idx: 3, kind: StreamMessageKind.Chat,
            text: "None cap seats – Notion limits external guests to 10 and Linear caps active issues at 250.",
            at: "14:05", reply_who: "", reply_snip: "", tool_badge: "", needs_you: false, app_mask: 0, att_idx: 1,
        },
        StreamMessage {
            id: "m7", from_idx: 3, to_idx: 0, kind: StreamMessageKind.Chat,
            text: "Drafted Free ($0) and Pro ($12/seat). Should Team land at $20 or $24 per seat with SSO included?",
            at: "14:06", reply_who: "", reply_snip: "", tool_badge: "", needs_you: true, app_mask: 8, att_idx: 2,
        },
    ]
}

fn default_steps() -> SessionStep[>..] {
    [
        SessionStep { id: "s1", title: "Compare per-seat prices across 3 peers", agent_idx: 2, status: SessionStepStatus.Done, duration_label: "1m 24s" },
        SessionStep { id: "s2", title: "Draft the copy for Free, Pro and Team", agent_idx: 3, status: SessionStepStatus.Active, duration_label: "1m 48s" },
        SessionStep { id: "s3", title: "Pick the Team per-seat price", agent_idx: 0, status: SessionStepStatus.Pending, duration_label: "" },
        SessionStep { id: "s4", title: "Verify Stripe price IDs & open PR", agent_idx: 1, status: SessionStepStatus.Pending, duration_label: "" },
    ]
}


fn default_context() -> SessionContextSpec {
    var spec = SessionContextSpec { model: "Opus 5.5",limit: 200000, .. };
    spec.parts.push(ContextPart { id: "talk", label: "Conversation", tokens: 28400 });
    spec.parts.push(ContextPart { id: "files", label: "Shared files", tokens: 24200 });
    spec.parts.push(ContextPart { id: "system", label: "Tools & schema", tokens: 15800 });
    let amounts = [9400,6800,8000];
    let files = default_attachments();
    for i in 0..files.len { spec.files.push(ContextPart { id: files[i].id,label: files[i].name,tokens: amounts[i] }); }
    spec
}

fn used_tokens(spec: const SessionContextSpec&) -> i64 {
    var used = 0;
    for part in spec.parts { used += part.tokens; }
    used
}

fn utilization(spec: const SessionContextSpec&) -> f32 {
    if spec.limit <= 0 { return 0.0; }
    kui_ui::clamp01(spec.used_tokens()*1.0/spec.limit)
}

struct LiveSessionBlock {
    id_str: const u8[:],
    task: const u8[:] = "Launch the new pricing page",
    status: LiveSessionStatus = LiveSessionStatus.Running,
    agents: StreamAgent[..12] = [],
    attachments: StreamAttachment[..16] = [],
    messages: StreamMessage[..64] = [],
    steps: SessionStep[..24] = [],
    context: SessionContextSpec = SessionContextSpec { model: "",limit: 0, .. },
    show_context: bool = true,
    focus_agent_idx: i64 = -1,
    selected_msg_idx: i64 = -1,
    reply_msg_idx: i64 = -1,
    last_reply_idx: i64 = -1,
    mention_target_idx: i64 = -1,
    mention_menu_open: bool = false,
    files_expanded: bool = false,
    preview_file_idx: i64 = -1,
    last_file_idx: i64 = -1,
    hover_part: i64 = -1,
    live: bool = true,
    loading: bool = false,
    empty: bool = false,
    max_height: f32 = 520.0,
    draft: kui::Editor = kui::Editor { id: 0, .. },
    seq: i64 = 0,
    toast: i64 = 0,
    timer: kui::ProToastTimer = kui::ProToastTimer {},
    event: LiveSessionEvent = LiveSessionEvent.None,
    changed_step: i64 = -1,
}

fn new(id: const u8[:] = "live-session") -> LiveSessionBlock {
    var st = LiveSessionBlock { id_str: id, .. };
    st.agents.append(default_agents());
    st.attachments.append(default_attachments());
    st.messages.append(default_messages());
    st.steps.append(default_steps());
    st.context = default_context();
    st.draft = kui::editor_new(str(id,"-composer"));
    st
}

fn with_agents(st: LiveSessionBlock&, value: const StreamAgent[:]) -> bool {
    if value.len > 12 { return false; }
    st.agents.clear();
    st.agents.append(value);
    st.focus_agent_idx = -1;
    st.mention_target_idx = -1;
    true
}

fn with_messages(st: LiveSessionBlock&, value: const StreamMessage[:]) -> bool {
    if value.len > 64 { return false; }
    st.messages.clear();
    st.messages.append(value);
    st.selected_msg_idx = -1;
    st.reply_msg_idx = -1;
    st.last_reply_idx = -1;
    true
}

fn with_steps(st: LiveSessionBlock&, value: const SessionStep[:]) -> bool {
    if value.len > 24 { return false; }
    st.steps.clear();
    st.steps.append(value);
    true
}

fn set_focus_agent(st: LiveSessionBlock&, index: i64) {
    if index == st.focus_agent_idx || index < -1 || index > st.agents.len { return; }
    st.focus_agent_idx = index;
    st.event = LiveSessionEvent.FocusAgentChanged;
}

fn participant(st: const LiveSessionBlock&, ui: const kui_ui::Ui&, index: i64) -> const u8[:] {
    if index == 0 { return kui::tr(ui,"You","你"); }
    if index < 0 || index > st.agents.len { return kui::tr(ui,"Everyone","全部"); }
    st.agents[index-1].name
}

fn message_text(msg: const StreamMessage&) -> const u8[:] {
    if msg.seq > 0 { return msg.body; }
    msg.text
}

fn snippet(msg: const StreamMessage&) -> const u8[:] {
    let text = msg.message_text();
    var n = 0;
    for i in 0..64 {
        if n >= text.len { break; }
        n = kui::following_char(text,n);
    }
    text[0..n]
}

fn involves_agent(st: const LiveSessionBlock&, msg: const StreamMessage&, index: i64) -> bool {
    if index < 0 || msg.from_idx == index || msg.to_idx == index { return true; }
    if msg.kind != StreamMessageKind.System || index > st.agents.len { return false; }
    kui::contains_ci(msg.message_text(),if index == 0 { "you" } else { st.agents[index-1].id })
}

fn notify(st: LiveSessionBlock&, kind: i64) {
    st.toast = kind;
    st.timer = kui::ProToastTimer { started: kui_ui::now_secs(), .. };
}

fn trimmed(s: const u8[:]) -> const u8[:] {
    var start = 0;
    var end = s.len;
    while start < end && s[start] <= 32 { start += 1; }
    while end > start && s[end-1] <= 32 { end -= 1; }
    s[start..end]
}

fn send_steer_message(st: LiveSessionBlock&, raw: const u8[:]) -> bool {
    let text = trimmed(raw);
    if text.len == 0 || text.len > 256 { return false; }
    if st.messages.len >= 64 { st.notify(3); return false; }
    st.seq += 1;
    let target = if st.mention_target_idx >= 1 { st.mention_target_idx } else if st.focus_agent_idx > 0 { st.focus_agent_idx } else { -1 };
    var msg = StreamMessage { id: "user",from_idx: 0,to_idx: target,kind: StreamMessageKind.Chat,text: "",at: "now",
        reply_who: "",reply_snip: "",tool_badge: "",needs_you: false,app_mask: 0,att_idx: -1,seq: st.seq,reply_idx: st.reply_msg_idx, .. };
    msg.body.append(text);
    for i in 0..st.messages.len { st.messages[i].needs_you = false; }
    st.messages.push(msg);
    var idx = -1;
    for i in 0..st.steps.len {
        if st.steps[i].agent_idx == 0 && st.steps[i].status != SessionStepStatus.Done {
            idx = i;
            st.steps[i].status = SessionStepStatus.Done;
            st.steps[i].duration_label = "just now";
            break;
        }
        if idx < 0 && st.steps[i].status == SessionStepStatus.Active { idx = i; }
    }
    if idx >= 0 { st.steps[idx].note = msg.body; }
    if st.show_context {
        for i in 0..st.context.parts.len {
            if st.context.parts[i].id == "talk" { st.context.parts[i].tokens += 1200; break; }
        }
    }
    st.reply_msg_idx = -1;
    st.mention_menu_open = false;
    st.event = LiveSessionEvent.MessageSent;
    st.notify(1);
    true
}

fn toggle_step(st: LiveSessionBlock&, i: i64) {
    if i < 0 || i >= st.steps.len { return; }
    st.steps[i].status = if st.steps[i].status == SessionStepStatus.Done { SessionStepStatus.Pending } else { SessionStepStatus.Done };
    var all = true;
    for step in st.steps { if step.status != SessionStepStatus.Done { all = false; break; } }
    if all { st.status = LiveSessionStatus.Done; }
    else if st.status == LiveSessionStatus.Done { st.status = LiveSessionStatus.Running; }
    st.changed_step = i;
    st.event = LiveSessionEvent.StepToggled;
}

fn remove_file(st: LiveSessionBlock&, i: i64) {
    let ctx .= st.context;
    if i < 0 || i >= ctx.files.len { return; }
    for j in (i+1)..ctx.files.len { ctx.files[j-1] = ctx.files[j]; }
    ctx.files.pop();
    var tokens = 0;
    for file in ctx.files { tokens += file.tokens; }
    for j in 0..ctx.parts.len { if ctx.parts[j].id == "files" { ctx.parts[j].tokens = tokens; } }
}

fn compact_context(st: LiveSessionBlock&) {
    for i in 0..st.context.parts.len {
        if st.context.parts[i].id != "talk" { continue; }
        st.context.parts[i].tokens = max(6400,st.context.parts[i].tokens/2);
        st.event = LiveSessionEvent.ContextCompacted;
        st.notify(2);
        break;
    }
}


fn update(st: LiveSessionBlock&, ui: kui_ui::Ui&, base: u64) {
    st.event = LiveSessionEvent.None;
    st.changed_step = -1;
    if st.loading || st.empty { return; }
    if st.preview_file_idx >= 0 {
        if ui.key_pressed_named("Escape") || ui.was_clicked(kui_ui::eid_child(base,"backdrop")) ||
           ui.was_clicked(kui_ui::eid_hash(str(st.id_str,"-close"))) { st.preview_file_idx = -1; }
        return;
    }
    if ui.key_pressed_named("Escape") {
        if st.mention_menu_open { st.mention_menu_open = false; }
        else if ui.is_focused(st.draft.id) {
            if st.reply_msg_idx >= 0 { st.reply_msg_idx = -1; } else { ui.clear_focus(); }
        } else if st.selected_msg_idx >= 0 { st.selected_msg_idx = -1; }
        else { st.set_focus_agent(-1); }
        return;
    }
    if st.mention_menu_open {
        for i in 0..(st.agents.len+1) {
            if ui.was_clicked(kui_ui::eid_index(base,20+i)) {
                st.mention_target_idx = if i == 0 { -1 } else { i };
                st.mention_menu_open = false;
                ui.set_focus(st.draft.id);
                return;
            }
        }
    }
    if ui.was_clicked(kui_ui::eid_child(base,"editor")) { ui.set_focus(st.draft.id); }
    var command = false;
    for e in ui.events { if e.ctrl || e.meta { command = true; } }
    if !command && !ui.is_focused(st.draft.id) {
        let n = st.agents.len+2;
        if ui.key_pressed_named("Left") { st.set_focus_agent((st.focus_agent_idx+n)%n-1); }
        if ui.key_pressed_named("Right") { st.set_focus_agent((st.focus_agent_idx+2)%n-1); }
    }
    let ev = kui::edit_input(st.draft,ui);
    if ev == kui::EditEvent.Changed && st.draft.value.len > 0 && st.draft.value[st.draft.value.len-1] == '@' {
        st.mention_menu_open = true;
    }
    if ev == kui::EditEvent.Submitted || ui.was_clicked(kui_ui::eid_child(base,"send")) {
        if st.send_steer_message(st.draft.text_value()) {
            st.draft.set_text("");
            ui.state_of(kui_ui::eid_child(base,"stream")).scroll_y = 100000.0;
        }
        return;
    }
    if ui.was_clicked(kui_ui::eid_child(base,"at")) { st.mention_menu_open = !st.mention_menu_open; return; }
    if ui.was_clicked(kui_ui::eid_child(base,"reset")) { st.mention_target_idx = -1; }
    if ui.was_clicked(kui_ui::eid_hash(str(st.id_str,"-clear-reply"))) { st.reply_msg_idx = -1; }
    if ui.clicked_eid != 0 && !ui.is_focused(st.draft.id) { st.mention_menu_open = false; }
    for i in 0..(st.agents.len+2) {
        if ui.was_clicked(kui_ui::eid_index(base,1+i)) { st.set_focus_agent(if st.focus_agent_idx == i-1 { -1 } else { i-1 }); }
    }
    for i in 0..st.messages.len {
        let msg .= st.messages[i];
        if ui.was_clicked(kui_ui::eid_index(base,300+i)) {
            st.reply_msg_idx = i;
            st.last_reply_idx = i;
            if msg.from_idx > 0 { st.mention_target_idx = msg.from_idx; }
            ui.set_focus(st.draft.id);
        }
        if ui.was_clicked(kui_ui::eid_index(base,200+i)) && msg.att_idx >= 0 && msg.att_idx < st.attachments.len {
            st.preview_file_idx = msg.att_idx;
            st.last_file_idx = msg.att_idx;
            st.selected_msg_idx = i;
            st.event = LiveSessionEvent.FileOpened;
            return;
        }
        if ui.was_clicked(kui_ui::eid_index(base,100+i)) { st.selected_msg_idx = if st.selected_msg_idx == i { -1 } else { i }; }
    }
    if ui.was_clicked(kui_ui::eid_hash(str(st.id_str,"-pause"))) {
        st.status = if st.status == LiveSessionStatus.Running { LiveSessionStatus.Paused } else { LiveSessionStatus.Running };
        st.event = LiveSessionEvent.StatusChanged;
    }
    for i in 0..st.steps.len { if ui.was_clicked(kui_ui::eid_index(base,400+i)) { st.toggle_step(i); } }
    st.hover_part = -1;
    for i in 0..st.context.parts.len {
        let key = kui_ui::eid_index(base,500+i);
        if ui.is_hovered(key) { st.hover_part = i; }
        if ui.was_clicked(key) && st.context.parts[i].id == "files" && st.context.files.len > 0 { st.files_expanded = !st.files_expanded; }
    }
    if st.files_expanded {
        for i in 0..st.context.files.len {
            if ui.was_clicked(kui_ui::eid_hash(str(st.id_str,"-remove-",i))) { st.remove_file(i); break; }
        }
    }
    if ui.was_clicked(kui_ui::eid_hash(str(st.id_str,"-compact"))) { st.compact_context(); }
}

fn target(ui: kui_ui::Ui&, id: u64, label: const u8[:], active: bool = false) -> kui_ui::El {
    let p = kui::pro_palette();
    let press = kui::pro_snappy(ui,kui_ui::eid_child(id,"press"),ui.is_pressed(id));
    kui_ui::div(ui).id_u64(id).role(kgpui::Role.Button).tab_index(0).selected(active).cursor_pointer().focus_ring(p.focus)
        .aria_label(label).relative().top(0.5*press).rounded(8.0).hover_bg(p.hover)
}

fn avatar(st: const LiveSessionBlock&, ui: kui_ui::Ui&, i: i64, size: f32, t: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    if i <= 0 || i > st.agents.len {
        return kui_ui::div(ui).size(size).rounded(5.0).bg(p.accent_soft).flex_row().items_center().justify_center()
            .child(kui_ui::text_el(ui,kui::tr(ui,"Y","你")).text_size(10.0).font_medium().text_color(p.text));
    }
    let a = st.agents[i-1];
    let tone = if i == 2 { p.purple } else if i == 3 { p.teal } else { p.blue };
    var icon = kui::pro_agent_avatar(ui,a.seed,size);
    if st.live && a.busy && st.status == LiveSessionStatus.Running { icon = icon.border_color(tone.opacity(0.32+0.28*t)); }
    icon
}

fn tabs(st: const LiveSessionBlock&, ui: kui_ui::Ui&, base: u64, pulse: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let track = kui_ui::eid_child(base,"tabs");
    let selected = kui_ui::eid_index(base,st.focus_agent_idx+2);
    var strip = kui_ui::div(ui).id_u64(track).relative().flex_1().min_w_0().flex_row().flex_wrap().items_center().gap(3.0)
        .child(kui::pro_pill_indicator(ui,track,selected,7.0,p.chip_hover,p.line,false));
    for i in 0..(st.agents.len+2) {
        let id = kui_ui::eid_index(base,1+i);
        let label = st.participant(ui,i-1);
        var tab = target(ui,id,label,id == selected).role(kgpui::Role.Tab).h(28.0).flex_none().flex_row().items_center()
            .px_pad(if i == 0 { 9.0 } else { 8.0 }).gap(6.0);
        if i > 0 { tab = tab.child(st.avatar(ui,i-1,18.0,pulse)); }
        strip = strip.child(tab.child(kui_ui::text_el(ui,label).text_size(12.5).font_medium()
            .text_color(if id == selected { p.strong } else { p.muted }).whitespace_nowrap()));
    }
    let status = match st.status {
        Running => if st.live { kui::tr(ui,"Live","实时协作") } else { kui::tr(ui,"Active","进行中") },
        Paused => kui::tr(ui,"Paused","已暂停"),
        Done => kui::tr(ui,"Done","已完成"),
    };
    let tone = match st.status { Running => p.blue, Paused => p.amber, Done => p.green };
    kui_ui::div(ui).w_full().flex_none().pb(6.0).flex_row().items_center().gap(10.0)
        .child(strip)
        .child(kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0)
            .child(kui_ui::div(ui).size(6.0).rounded_full().bg(tone))
            .child(kui::pro_swap_label(ui,kui_ui::eid_child(base,"live-label"),status,12.0,p.muted)))
}

fn message_header(st: const LiveSessionBlock&, ui: kui_ui::Ui&, base: u64, i: i64) -> kui_ui::El {
    let p = kui::pro_palette();
    let m .= st.messages[i];
    var names = kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(6.0).min_w_0()
        .child(kui_ui::text_el(ui,st.participant(ui,m.from_idx)).text_size(12.5).line_height(20.0).font_medium().text_color(p.strong));
    if m.to_idx >= 0 {
        names = names.child(kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(5.0).bg(p.chip).flex_row().items_center()
            .child(kui_ui::text_el(ui,str("→ ",st.participant(ui,m.to_idx))).text_size(11.0).text_color(p.text).whitespace_nowrap()));
    }
    if m.tool_badge.len > 0 {
        names = names.child(kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(5.0).bg(p.chip).flex_row().items_center().gap(4.0)
            .child(kui::pro_icon(ui,kui::ProIcon.Globe,11.0,p.muted))
            .child(kui_ui::text_el(ui,m.tool_badge).text_size(11.0).text_color(p.text).whitespace_nowrap()));
    }
    if m.needs_you {
        names = names.child(kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(5.0).bg(p.amber_soft).flex_row().items_center()
            .child(kui_ui::text_el(ui,kui::tr(ui,"Needs you","待你确认")).text_size(11.0).text_color(p.amber_ink)));
    }
    let reply = kui::tr(ui,"Reply","回复");
    let right = kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0)
        .child(target(ui,kui_ui::eid_index(base,300+i),reply).h(18.0).px_pad(5.0).flex_row().items_center()
            .child(kui_ui::text_el(ui,reply).text_size(11.0).text_color(p.muted)))
        .child(kui_ui::text_el(ui,m.at).text_size(11.5).text_color(p.faint));
    kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().justify_between().gap(6.0).child(names).child(right)
}


fn file_icon(ui: kui_ui::Ui&, size: f32, color: kgpui::Hsla) -> kui_ui::El {
    kui_ui::svg_el(ui,FILE_SHEET_SVG,size,24.0,color)
}

fn message_row(st: const LiveSessionBlock&, ui: kui_ui::Ui&, base: u64, i: i64, w: f32, pulse: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let m .= st.messages[i];
    let id = kui_ui::eid_index(base,100+i);
    let dim = kui::pro_phase(ui,kui_ui::eid_child(id,"dim"),!st.involves_agent(m,st.focus_agent_idx),0.22,0.22);
    if m.kind == StreamMessageKind.System {
        return kui_ui::div(ui).w_full().pl(32.0).py_pad(3.0).flex_row().flex_none().items_center().gap(6.0).opacity(1.0-0.70*dim)
            .child(kui_ui::div(ui).size(4.0).rounded_full().bg(p.faint))
            .child(kui_ui::text_el(ui,m.message_text()).flex_1().min_w_0().truncate().text_size(12.0).line_height(19.0).text_color(p.muted));
    }
    let mine = m.from_idx == 0;
    let selected = st.selected_msg_idx == i;
    let t = kui::pro_phase(ui,kui_ui::eid_child(id,"selected"),selected,0.20,0.20);
    let border = if m.needs_you { p.amber.opacity(0.45) } else { p.line };
    let width = min(490.0,w-(if mine { 0.0 } else { 32.0 }));
    let quoted = m.reply_idx >= 0 && m.reply_idx < st.messages.len;
    let natural = if mine && !quoted { max(236.0,kui_ui::measure_text_width(m.message_text(),13.0)+26.0) } else { width };
    var bubble = kui_ui::div(ui).w(min(width,natural)).flex_col().flex_none().rounded(8.0)
        .border_1().border_color(kui::pro_mix_color(border,p.blue.opacity(0.58),t)).bg(if mine { p.subtle } else { p.card })
        .px_pad(12.0).py_pad(9.0).gap(6.0);
    if !mine { bubble = bubble.id_u64(id).cursor_pointer().shadow_sm(); }
    if quoted || m.reply_who.len > 0 {
        let who = if quoted { st.participant(ui,st.messages[m.reply_idx].from_idx) } else { m.reply_who };
        let quote = if quoted { st.messages[m.reply_idx].snippet() } else { m.reply_snip };
        bubble = bubble.child(kui_ui::div(ui).w_full().px_pad(8.0).py_pad(5.0).rounded(7.0).bg(p.chip).flex_col().gap(1.0)
            .child(kui_ui::text_el(ui,who).text_size(11.0).line_height(17.0).font_medium().text_color(p.text))
            .child(kui_ui::text_el(ui,quote).text_size(11.5).line_height(18.0).text_color(p.muted).truncate()));
    }
    bubble = bubble.child(st.message_header(ui,base,i))
        .child(kui_ui::text_el(ui,m.message_text()).w_full().text_size(13.0).line_height(19.0).text_color(if selected { p.ink } else { p.text }));
    if m.app_mask != 0 || m.att_idx >= 0 {
        var files = kui_ui::div(ui).w_full().pt(4.0).flex_row().flex_wrap().items_center().gap(6.0);
        let apps: const u8[:][4] = ["Linear","Notion","Figma","Stripe"];
        for j in 0..4 {
            if (m.app_mask & (1 << j)) == 0 { continue; }
            files = files.child(kui_ui::div(ui).h(22.0).px_pad(6.0).rounded(6.0).bg(p.chip).flex_row().items_center().gap(5.0)
                .child(kui::pro_app_tile(ui,apps[j],14.0)).child(kui_ui::text_el(ui,apps[j]).text_size(11.5).text_color(p.text)));
        }
        if m.att_idx >= 0 && m.att_idx < st.attachments.len {
            let name = st.attachments[m.att_idx].name;
            files = files.child(target(ui,kui_ui::eid_index(base,200+i),name).h(24.0).px_pad(8.0).bg(p.chip)
                .border_1().border_color(p.line_strong).flex_row().items_center().gap(5.0).hover_bg(p.chip_hover)
                .child(file_icon(ui,12.0,p.blue)).child(kui_ui::text_el(ui,name).text_size(12.0).text_color(p.ink).truncate()));
        }
        bubble = bubble.child(files);
    }
    var row = kui_ui::div(ui).w_full().flex_none().flex_row().items_start().gap(10.0);
    if mine { row = row.justify_end(); }
    else { row = row.child(st.avatar(ui,m.from_idx,22.0,pulse).mt(4.0)); }
    var enter: f32 = 1.0;
    if m.seq > 0 {
        let key = kui_ui::eid_child(id,"enter");
        if !ui.state_of(key).initialized { let _ = kui::pro_phase(ui,key,false,0.24,0.24); }
        enter = kui::pro_phase(ui,key,true,0.24,0.24);
    }
    row.relative().top(6.0*(1.0-enter)).opacity(enter*(1.0-0.70*dim)).child(bubble)
}

fn mention_menu(st: const LiveSessionBlock&, ui: kui_ui::Ui&, base: u64, t: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    var menu = kui_ui::div(ui).id_u64(kui_ui::eid_child(base,"mention-menu")).absolute().bottom(94.0-5.0*(1.0-t)).left(8.0)
        .w(224.0).p(4.0).rounded(8.0).bg(p.card).border_1().border_color(p.line_strong).shadow_lg().flex_col().gap(2.0).opacity(t);
    for i in 0..(st.agents.len+1) {
        let id = kui_ui::eid_index(base,20+i);
        let sel = if i == 0 { st.mention_target_idx < 0 } else { i == st.mention_target_idx };
        let label = if i == 0 { str(kui::tr(ui,"Everyone","全部成员")) } else { str("@",st.agents[i-1].name) };
        var row = target(ui,id,label,sel).w_full().h(28.0).px_pad(8.0).flex_row().items_center().gap(6.0)
            .bg(if sel { p.chip } else { kgpui::transparent_black() })
            .child(kui_ui::text_el(ui,label).flex_1().min_w_0().text_size(12.5).text_color(p.ink).truncate());
        if i > 0 { row = row.child(kui_ui::text_el(ui,st.agents[i-1].model).text_size(11.0).text_color(p.muted)); }
        if sel { row = row.child(kui::pro_check_draw(ui,kui_ui::eid_child(id,"check"),true,13.0,false,p.accent_info)); }
        menu = menu.child(row);
    }
    menu
}

fn composer(st: const LiveSessionBlock&, ui: kui_ui::Ui&, base: u64) -> kui_ui::El {
    let p = kui::pro_palette();
    let enabled = trimmed(st.draft.value).len > 0;
    let amount = kui::pro_phase(ui,kui_ui::eid_child(base,"can-send"),enabled,0.18,0.18);
    let send = target(ui,kui_ui::eid_child(base,"send"),kui::tr(ui,"Send message","发送")).size(28.0).flex_none().rounded_full()
        .bg(kui::pro_mix_color(p.chip,p.primary,amount)).flex_row().items_center().justify_center().disabled(!enabled)
        .child(kui::pro_icon(ui,kui::ProIcon.ArrowUp,14.0,kui::pro_mix_color(p.faint,p.on_primary,amount)));
    let recipient = if st.mention_target_idx > 0 { str(kui::tr(ui,"to @","发给 @"),st.participant(ui,st.mention_target_idx)) }
        else { str(kui::tr(ui,"to everyone","发给全部智能体")) };
    var footer = kui_ui::div(ui).w_full().flex_row().items_center().gap(6.0)
        .child(target(ui,kui_ui::eid_child(base,"at"),kui::tr(ui,"Mention an agent","指定智能体"),st.mention_menu_open)
            .size(26.0).rounded_full().bg(if st.mention_menu_open { p.accent_soft } else { p.chip }).flex_row().items_center().justify_center()
            .child(kui_ui::text_el(ui,"@").text_size(13.0).font_medium().text_color(p.text)))
        .child(kui_ui::text_el(ui,recipient).text_size(12.0).text_color(p.muted).truncate());
    if st.mention_target_idx > 0 {
        let reset = kui::tr(ui,"Reset","清除");
        footer = footer.child(target(ui,kui_ui::eid_child(base,"reset"),reset).h(18.0).px_pad(5.0).flex_row().items_center()
            .child(kui_ui::text_el(ui,reset).text_size(11.0).text_color(p.faint)));
    }
    footer = footer.child(kui_ui::div(ui).flex_1()).child(send);
    let hint = kui::tr(ui,"Message the team or steer the active step…","向团队发送指令或引导当前步骤…");
    let input = kui_ui::div(ui).id_u64(kui_ui::eid_child(base,"editor")).w_full().min_h(24.0).flex_row().items_center().cursor_text()
        .child(kui::input_line(ui,st.draft,hint,13.0,22.0,p.ink,p.muted,p.accent_soft));
    var card = kui_ui::div(ui).w_full().flex_none().flex_col().px_pad(12.0).py_pad(10.0).gap(8.0).rounded(8.0).bg(p.card)
        .border_1().border_color(if ui.is_focus_visible(st.draft.id) { p.focus } else { p.line_strong }).shadow_sm();
    let reply = st.reply_msg_idx >= 0;
    let progress = kui::pro_phase(ui,kui_ui::eid_child(base,"reply"),reply,0.24,0.18);
    let shown = if reply { st.reply_msg_idx } else { st.last_reply_idx };
    if (reply || progress > 0.001) && shown >= 0 && shown < st.messages.len {
        let m .= st.messages[shown];
        let clear,_ = kui::pro_icon_btn(ui,str(st.id_str,"-clear-reply"),kui::ProIcon.Close,kui::tr(ui,"Clear reply","取消回复"),20.0);
        let quote = kui_ui::div(ui).w_full().px_pad(8.0).py_pad(4.0).rounded(7.0).bg(p.chip).flex_row().items_center().gap(6.0)
            .child(kui_ui::text_el(ui,st.participant(ui,m.from_idx)).text_size(11.5).font_medium().text_color(p.ink))
            .child(kui_ui::text_el(ui,m.snippet()).flex_1().min_w_0().truncate().text_size(11.5).text_color(p.muted)).child(clear);
        card = card.child(kui::pro_fold(ui,kui_ui::eid_child(base,"reply-row"),progress,28.0,quote));
    } else { card = card.child(kui_ui::div(ui).h(0.0)); }
    let t = kui::pro_phase(ui,kui_ui::eid_child(base,"mention-presence"),st.mention_menu_open,0.20,0.15);
    var wrap = kui_ui::div(ui).w_full().relative().flex_col().flex_none().pt(8.0).child(card.child(input).child(footer));
    if st.mention_menu_open || t > 0.001 { wrap = wrap.child(st.mention_menu(ui,base,kui::pro_ease(t))); }
    wrap
}

fn transcript(st: const LiveSessionBlock&, ui: kui_ui::Ui&, base: u64, w: f32, stacked: bool, pulse: f32) -> kui_ui::El {
    let h = if stacked { min(max(st.max_height,260.0),360.0) } else { 392.0 };
    var rows = kui_ui::div(ui).id_u64(kui_ui::eid_child(base,"stream")).w_full().h(h).flex_none().overflow_y_scroll()
        .pr(4.0).py_pad(6.0).flex_col().gap(10.0);
    for i in 0..st.messages.len { rows = rows.child(st.message_row(ui,base,i,w-4.0,pulse)); }
    kui_ui::div(ui).w(w).flex_none().flex_col().child(st.tabs(ui,base,pulse)).child(rows).child(st.composer(ui,base))
}


fn step_title(ui: kui_ui::Ui&, key: u64, step: const SessionStep&, running: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let active = step.status == SessionStepStatus.Active;
    if !active || !running {
        return kui_ui::text_el(ui,step.title).flex_1().min_w_0().truncate().text_size(12.5).line_height(20.0)
            .text_color(if active { p.ink } else if step.status == SessionStepStatus.Done { p.text } else { p.muted });
    }
    kui::pro_shimmer_text(ui,key,step.title,p.ink,p.blue,12.5,20.0).flex_1().min_w_0().overflow_hidden()
}

fn plan_row(st: const LiveSessionBlock&, ui: kui_ui::Ui&, base: u64, i: i64) -> kui_ui::El {
    let p = kui::pro_palette();
    let step .= st.steps[i];
    let id = kui_ui::eid_index(base,400+i);
    let done = step.status == SessionStepStatus.Done;
    let active = step.status == SessionStepStatus.Active;
    let you = step.agent_idx == 0;
    let dim = kui::pro_phase(ui,kui_ui::eid_child(id,"dim"),st.focus_agent_idx >= 0 && st.focus_agent_idx != step.agent_idx,0.22,0.22);
    let checked = kui::pro_check_draw(ui,kui_ui::eid_child(id,"check"),done,15.0,false,p.blue);
    let icon = if done { checked } else { kui_ui::svg_el(ui,if active { ACTIVE_ARC_SVG } else { PENDING_RING_SVG },15.0,24.0,if active { p.blue } else { p.faint }) };
    var row = target(ui,id,step.title,done).w_full().flex_row().items_center().gap(9.0).px_pad(4.0).py_pad(2.0)
        .child(icon.flex_none()).child(step_title(ui,kui_ui::eid_child(id,"shim"),step,st.status == LiveSessionStatus.Running))
        .child(kui_ui::div(ui).h(18.0).px_pad(5.0).rounded(5.0).bg(if you { p.amber_soft } else { p.chip }).flex_row().items_center()
            .child(kui_ui::text_el(ui,st.participant(ui,step.agent_idx)).text_size(10.5).text_color(if you { p.amber_ink } else { p.text })));
    if step.duration_label.len > 0 {
        row = row.child(kui_ui::text_el(ui,step.duration_label).text_size(11.5).text_color(p.muted).whitespace_nowrap());
    }
    var wrap = kui_ui::div(ui).relative().w_full().flex_none().py_pad(3.0).flex_col().opacity(1.0-0.64*dim);
    if i+1 < st.steps.len {
        wrap = wrap.child(kui_ui::div(ui).absolute().left(11.5).top(23.0).bottom(-4.0).w(1.0).bg(p.line_strong));
    }
    wrap = wrap.child(row);
    let note = kui::pro_phase(ui,kui_ui::eid_child(id,"note"),step.note.len > 0,0.22,0.22);
    if step.note.len > 0 {
        let body = kui_ui::div(ui).ml(28.0).mt(4.0).px_pad(8.0).py_pad(4.0).bg(p.subtle).rounded(8.0).border_1().border_color(p.line)
            .child(kui_ui::text_el(ui,str("↳ ",step.note)).text_size(11.5).line_height(18.0).text_color(p.text));
        wrap = wrap.child(kui::pro_fold(ui,kui_ui::eid_child(id,"note-fold"),note,28.0,body));
    }
    wrap
}

fn plan(st: const LiveSessionBlock&, ui: kui_ui::Ui&, base: u64) -> kui_ui::El {
    let p = kui::pro_palette();
    let paused = st.status == LiveSessionStatus.Paused;
    let running = st.status == LiveSessionStatus.Running;
    let accent = if running { p.blue } else if paused { p.amber } else { p.green };
    var done = 0;
    var rows = kui_ui::div(ui).w_full().flex_col().px_pad(14.0).py_pad(10.0);
    for i in 0..st.steps.len {
        if st.steps[i].status == SessionStepStatus.Done { done += 1; }
        rows = rows.child(st.plan_row(ui,base,i));
    }
    let n = max(st.steps.len,1);
    let status = if running { kui::tr(ui,"Running · 4m 12s","运行中 · 4m 12s") } else if paused { kui::tr(ui,"Paused","已暂停") } else { kui::tr(ui,"Completed","已完成") };
    let label = str(kui::tr(ui,"Step ","步骤 "),min(done+1,n),"/",n," · ",status);
    let btn,_ = kui::pro_icon_btn(ui,str(st.id_str,"-pause"),if running { kui::ProIcon.Pause } else { kui::ProIcon.Play },
        kui::tr(ui,"Pause or resume plan","暂停或恢复计划"),28.0,paused);
    let bar,_ = kui::pro_rolling_value(ui,kui_ui::eid_child(base,"plan-ratio"),done*1.0/n);
    let head = kui_ui::div(ui).w_full().px_pad(14.0).pt(12.0).pb(10.0).gap(8.0).border_b_1().border_color(p.line).flex_col()
        .child(kui_ui::div(ui).w_full().h(40.0).flex_row().items_center().gap(10.0)
            .child(kui::pro_icon(ui,kui::ProIcon.Sparkles,15.0,accent))
            .child(kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0)
                .child(kui_ui::text_el(ui,st.task).truncate().text_size(13.0).font_medium().text_color(p.strong))
                .child(kui::pro_swap_label(ui,kui_ui::eid_child(base,"status"),label,11.5,p.muted))).child(btn))
        .child(kui::pro_spring_bar(ui,bar as f32,accent,4.0).bg(p.chip));
    kui_ui::div(ui).id_u64(kui_ui::eid_child(base,"plan")).w_full().flex_none().flex_col().rounded(8.0).shadow_sm()
        .border_1().border_color(p.line).bg(p.card).child(head).child(rows)
}


fn amount_label(ui: kui_ui::Ui&, key: u64, n: i64, suffix: const u8[:], fs: f32, color: kgpui::Hsla, bold: bool = false) -> kui_ui::El {
    let percent = suffix == "%";
    let v,dy = kui::pro_rolling_value(ui,key,if percent { n as f64 } else { n/1000.0 });
    var el = kui_ui::text_el(ui,str(kui_series::number(v,if percent { 0 } else { 1 },false),suffix))
        .relative().top(dy).text_size(fs).text_color(color).whitespace_nowrap();
    if bold { el = el.font_medium(); }
    el
}

fn cells(st: const LiveSessionBlock&, ui: kui_ui::Ui&, base: u64) -> kui_ui::El {
    let p = kui::pro_palette();
    let palette = [p.blue,p.purple,p.teal,p.amber];
    let spec .= st.context;
    var owners: i64[..60] = [];
    for i in 0..spec.parts.len {
        let n = spec.parts[i].tokens;
        let count = max(if n > 0 { 1 } else { 0 },(n*60+spec.limit/2)/max(1,spec.limit));
        for j in 0..min(60-owners.len,count) { owners.push(i); }
    }
    var grid = kui_ui::div(ui).w_full().flex_col().gap(2.5);
    for r in 0..3 {
        var row = kui_ui::div(ui).w_full().flex_row().gap(2.5);
        for c in 0..20 {
            let index = r*20+c;
            let owner = if index < owners.len { owners[index] } else { -1 };
            let dim = st.hover_part >= 0 && owner != st.hover_part;
            let key = kui_ui::eid_index(base,600+index);
            let on = kui::pro_phase(ui,key,owner >= 0,0.24,0.24);
            let alpha = kui::pro_phase(ui,kui_ui::eid_child(key,"dim"),dim,0.24,0.24);
            let color = palette[max(owner,0)%4];
            row = row.child(kui_ui::div(ui).flex_1().h(8.0).rounded(2.0).bg(kui::pro_mix_color(p.chip,color,on*(1.0-0.75*alpha))));
        }
        grid = grid.child(row);
    }
    grid
}

fn file_list(st: const LiveSessionBlock&, ui: kui_ui::Ui&, base: u64) -> kui_ui::El {
    let p = kui::pro_palette();
    var files = kui_ui::div(ui).w_full().flex_col().pl(20.0).pb(4.0).gap(2.0);
    for i in 0..st.context.files.len {
        let file = st.context.files[i];
        let btn,_ = kui::pro_icon_btn(ui,str(st.id_str,"-remove-",i),kui::ProIcon.Close,str(kui::tr(ui,"Remove ","移除 "),file.label),18.0);
        files = files.child(kui_ui::div(ui).w_full().h(24.0).pr(6.0).flex_row().items_center().gap(6.0)
            .child(file_icon(ui,10.0,p.muted))
            .child(kui_ui::text_el(ui,file.label).flex_1().min_w_0().truncate().text_size(11.5).text_color(p.text))
            .child(amount_label(ui,kui_ui::eid_index(base,700+i),file.tokens,"k",11.5,p.faint)).child(btn));
    }
    files
}

fn context_card(st: const LiveSessionBlock&, ui: kui_ui::Ui&, base: u64) -> kui_ui::El {
    let p = kui::pro_palette();
    let palette = [p.blue,p.purple,p.teal,p.amber];
    let spec .= st.context;
    let used = spec.used_tokens();
    let limit = max(1,spec.limit);
    let pct = (used*100+limit/2)/limit;
    let head = kui_ui::div(ui).w_full().h(20.0).flex_row().items_center().justify_between().gap(8.0)
        .child(kui_ui::text_el(ui,kui::tr(ui,"Shared context","共享上下文")).text_size(13.0).font_medium().text_color(p.strong))
        .child(kui_ui::div(ui).h(20.0).px_pad(6.0).rounded(5.0).bg(p.chip).flex_row().gap(5.0).items_center()
            .child(kui::brand_mark_el(ui,kui::BrandMark.Claude,11.0,p.text))
            .child(kui_ui::text_el(ui,spec.model).text_size(11.0).font_medium().text_color(p.text)));
    let fg = if pct >= 85 { p.red_ink } else if pct >= 65 { p.amber_ink } else { p.text };
    let bg = if pct >= 85 { p.red_soft } else if pct >= 65 { p.amber_soft } else { p.chip };
    let summary = kui_ui::div(ui).w_full().h(36.0).pt(5.0).flex_row().items_center().gap(6.0)
        .child(amount_label(ui,kui_ui::eid_child(base,"total"),used,"k",22.0,p.strong,true))
        .child(kui_ui::text_el(ui,str(kui::tr(ui,"of ","/ "),limit/1000,"k")).flex_1().mt(6.0).text_size(12.0).text_color(p.muted))
        .child(kui_ui::div(ui).h(20.0).mt(9.0).px_pad(6.0).rounded(5.0).bg(bg).flex_row().items_center()
            .child(amount_label(ui,kui_ui::eid_child(base,"pct"),pct,"%",11.5,fg,true)));
    var list = kui_ui::div(ui).w_full().flex_col().gap(2.0);
    for i in 0..spec.parts.len {
        let part = spec.parts[i];
        let id = kui_ui::eid_index(base,500+i);
        let files = part.id == "files" && spec.files.len > 0;
        let opened = files && st.files_expanded;
        let tint = palette[i%4];
        let frac,_ = kui::pro_rolling_value(ui,kui_ui::eid_child(id,"ratio"),part.tokens*1.0/limit);
        var row = target(ui,id,part.label,opened).w_full().h(28.0).px_pad(6.0).flex_row().items_center().gap(8.0)
            .child(kui_ui::div(ui).size(8.0).rounded(2.0).bg(tint))
            .child(kui_ui::text_el(ui,part.label).text_size(12.5).text_color(p.text).flex_1().min_w_0().truncate())
            .child(kui::pro_spring_bar(ui,frac as f32,tint,4.0).w(38.0).bg(p.chip))
            .child(amount_label(ui,kui_ui::eid_child(id,"num"),part.tokens,"k",12.0,p.muted));
        if files { row = row.child(kui::pro_icon(ui,if opened { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown },12.0,p.muted)); }
        var wrap = kui_ui::div(ui).w_full().flex_col().child(row);
        let amount = kui::pro_phase(ui,kui_ui::eid_child(id,"fold"),opened,0.22,0.22);
        if files && (opened || amount > 0.001) {
            wrap = wrap.child(kui::pro_fold(ui,kui_ui::eid_child(id,"list"),amount,26.0*spec.files.len+2.0,st.file_list(ui,base)));
        }
        list = list.child(wrap);
    }
    let compact,_ = kui::pro_btn(ui,str(st.id_str,"-compact"),kui::tr(ui,"Compact","压缩"),kui::ProBtnStyle.Secondary,28.0);
    let footer = kui_ui::div(ui).w_full().h(40.0).px_pad(14.0).border_t_1().border_color(p.line).flex_row().items_center().justify_between()
        .child(amount_label(ui,kui_ui::eid_child(base,"free"),max(0,limit-used),kui::tr(ui,"k free","k 剩余可用"),12.0,p.muted)).child(compact);
    kui_ui::div(ui).id_u64(kui_ui::eid_child(base,"context")).w_full().flex_none().flex_col().rounded(8.0).shadow_sm()
        .bg(p.card).border_1().border_color(p.line)
        .child(kui_ui::div(ui).w_full().p(14.0).gap(8.0).flex_col().child(head).child(summary).child(st.cells(ui,base)).child(list))
        .child(footer)
}


fn preview(st: const LiveSessionBlock&, ui: kui_ui::Ui&, base: u64, width: f32, t: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let file = st.attachments[st.last_file_idx];
    let close,_ = kui::pro_icon_btn(ui,str(st.id_str,"-close"),kui::ProIcon.Close,kui::tr(ui,"Close preview","关闭预览"),26.0);
    let head = kui_ui::div(ui).w_full().h(61.0).px_pad(14.0).border_b_1().border_color(p.line).flex_row().gap(8.0).items_center()
        .child(file_icon(ui,14.0,p.blue))
        .child(kui_ui::div(ui).flex_col().flex_1().min_w_0()
            .child(kui_ui::text_el(ui,file.name).truncate().font_medium().text_size(13.0).text_color(p.strong))
            .child(kui_ui::text_el(ui,file.meta).text_size(11.5).text_color(p.muted))).child(close);
    var body = kui_ui::div(ui).w_full().p(14.0).bg(p.subtle).flex_col();
    var w: f32 = 258.0;
    var start = 0;
    for end in 0..(file.preview.len+1) {
        if end < file.preview.len && file.preview[end] != '\n' { continue; }
        let line = file.preview[start..end];
        w = max(w,kui_ui::measure_text_width(line,12.0)+30.0);
        body = body.child(kui_ui::text_el(ui,line).w_full().text_size(12.0).line_height(18.0).text_color(p.ink));
        start = end+1;
    }
    let dialog = kui_ui::div(ui).id_u64(kui_ui::eid_child(base,"dialog")).relative().top(8.0*(1.0-t)).opacity(t)
        .w(min(min(w,460.0),width-32.0)).rounded(8.0).border_1().border_color(p.line_strong).bg(p.card).shadow_lg()
        .overflow_hidden().flex_col().child(head).child(body);
    kui_ui::div(ui).id_u64(kui_ui::eid_child(base,"backdrop")).absolute().inset_0().flex_row().items_center().justify_center()
        .bg(kgpui::hsla(0.0,0.0,0.0,(if p.dark { 0.58 } else { 0.36 })*t)).child(dialog)
}

fn render(st: LiveSessionBlock&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(st.id_str);
    st.update(ui,base);
    let measured = ui.bounds_of(base).size.width;
    let width = if measured > 10.0 && measured <= ui.viewport_w { measured } else { ui.viewport_w };
    if measured <= 10.0 { ui.request_animation_frame(); }
    let compact = width-36.0 < 480.0;
    let inset = if compact { 14.0 } else if width-48.0 < 980.0 { 18.0 } else { 24.0 };
    let inner = width-2.0*inset;
    let stacked = inner < 820.0;
    let rm = kui::disabled_motion() || ui.reduced_motion;
    if !rm && (st.loading || (st.live && st.status == LiveSessionStatus.Running && !st.empty)) { ui.request_animation_frame(); }
    var root = kui_ui::div(ui).id_u64(base).relative().w_full().flex_none().flex_col().aria_label(st.task);
    var content = kui_ui::div(ui).w_full().flex_none().items_start().gap(16.0);
    if stacked { content = content.flex_col(); } else { content = content.flex_row(); }
    if st.loading {
        for i in 0..2 {
            var card = kui_ui::div(ui).h(420.0).p(16.0).rounded(8.0).border_1().border_color(p.line).bg(p.card).flex_col().gap(12.0);
            if stacked { card = card.w_full(); } else if i == 0 { card = card.flex_1(); } else { card = card.w(308.0); }
            for j in 0..(3-i) {
                let alpha = if rm { 1.0 } else { (0.72+0.28*sin(kui_ui::now_secs()*5.71199+j*0.94+i*0.63)) as f32 };
                let w: f32 = if i == 1 { if j == 0 { 160.0 } else { 220.0 } } else if j == 0 { 220.0 } else if j == 1 { 280.0 } else { 260.0 };
                let h: f32 = if i == 1 { if j == 0 { 18.0 } else { 120.0 } } else if j == 0 { 20.0 } else { 64.0 };
                card = card.child(kui::pro_skeleton_bar(ui,w,h).opacity(alpha));
            }
            content = content.child(card);
        }
        return root.p(16.0).child(content);
    }
    if st.empty {
        return root.p(16.0).child(kui_ui::div(ui).w_full().bg(p.card).rounded(8.0).border_1().border_color(p.line)
            .child(kui::pro_empty_state(ui,kui::ProIcon.Sparkles,kui::tr(ui,"No active agent session","当前没有运行中的协作会话"),
                kui::tr(ui,"Assign a goal to launch your agent team, follow their messages, and steer each step live.","指派目标即可启动多智能体团队，实时查看协作对话并引导每一步计划。"))));
    }
    let pulse = if rm { 0.5 } else { (0.5+0.5*sin(kui_ui::now_secs()*4.0)) as f32 };
    let left = st.transcript(ui,base,if stacked { inner } else { inner-324.0 },stacked,pulse);
    var rail = kui_ui::div(ui).w(if stacked { inner } else { 308.0 }).flex_none().flex_col().gap(12.0).child(st.plan(ui,base));
    if st.show_context { rail = rail.child(st.context_card(ui,base)); }
    root = root.px_pad(inset).py_pad(if compact { 16.0 } else { 20.0 }).child(content.child(left).child(rail));
    let appear = kui::pro_phase(ui,kui_ui::eid_child(base,"modal"),st.preview_file_idx >= 0,0.22,0.18);
    if (appear > 0.001 || st.preview_file_idx >= 0) && st.last_file_idx >= 0 && st.last_file_idx < st.attachments.len {
        root = root.child(st.preview(ui,base,width,kui::pro_ease(appear)));
    }
    if st.toast != 0 {
        let msg = if st.toast == 1 { kui::tr(ui,"Sent steer note to team","已向智能体团队发送引导指令") }
            else if st.toast == 2 { kui::tr(ui,"Compacted earlier conversation turns","已压缩早期对话上下文") }
            else { kui::tr(ui,"Session message limit reached","会话消息已达上限") };
        root = root.child(kui::pro_timed_toast(ui,kui_ui::eid_child(base,"toast"),st.timer,msg));
    }
    root
}

var previews: LiveSessionBlock[24] = [LiveSessionBlock { id_str: "live-session", .. };24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let st .= previews[ui.preview_slot];
    if kui_ui::begin_demo(ui,"demo:live-session:session") { st = new(); }
    st.render(ui)
}
