// AgentChatProgress — AI chat screen with expandable Notion/Drive/Directory tool
// call cards paired with a collapsible Progress / Outputs / Used-in-this-session panel.
// Source-to-source pure-K port of KUI registry/src/components/agent_chat_progress.rs.

namespace kui_agent_chat_progress;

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

let HAND_APPROVAL_SVG: const u8[:] = "<path d=\"M52.53 32.66V24.85c0-2.75 2.23-4.97 4.97-4.97s4.97 2.22 4.97 4.97v17.18c0 11.29-9.15 20.44-20.45 20.44h-7.78M22.71 39.76l-6.77-7.9c-1.11-1.3-2.73-2.04-4.43-2.04h-.39c-3.01 0-5.45 2.44-5.45 5.45 0 1.08.32 2.13.92 3.02l9.82 14.73c3.94 5.91 10.57 9.45 17.66 9.45\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/><path d=\"M52.53 24.14v-7.81c0-2.75-2.22-4.97-4.97-4.97s-4.97 2.22-4.97 4.97v13.49\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/><path d=\"M42.6 29.82V10.65c0-2.74-2.23-4.97-4.97-4.97s-4.97 2.23-4.97 4.97V28.4\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/><path d=\"M32.66 28.4V16.33c0-2.75-2.23-4.97-4.97-4.97s-4.97 2.22-4.97 4.97v23.43\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";

let PLUG_CONNECTOR_SVG: const u8[:] = "<path d=\"M15.5 2V6M8.5 6V2\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M6.004 7.613C5.937 6.743 6.64 6 7.53 6h8.94c.89 0 1.593.743 1.526 1.613l-.184 2.379a10.02 10.02 0 0 1-1.68 4.785l-.6.885A3.07 3.07 0 0 1 12.984 17h-1.968a3.07 3.07 0 0 1-2.547-1.338l-.601-.885a10.02 10.02 0 0 1-1.68-4.785L6.004 7.613Z\" stroke=\"currentColor\" stroke-width=\"1.9\"/><path d=\"M12 17V22M11 9H13\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";

let GDOC_SVG: const u8[:] = "<path d=\"M14.5 2H6.2A2.2 2.2 0 0 0 4 4.2v15.6A2.2 2.2 0 0 0 6.2 22h11.6a2.2 2.2 0 0 0 2.2-2.2V7.5z\" fill=\"currentColor\"/><path d=\"M14.5 2v3.8a1.7 1.7 0 0 0 1.7 1.7H20z\" fill=\"#A1C2FA\"/><path d=\"M7.5 11h9v1.3h-9zM7.5 13.8h9v1.3h-9zM7.5 16.6h6v1.3h-6z\" fill=\"#ffffff\"/>";

let GSHEET_SVG: const u8[:] = "<path d=\"M14.5 2H6.2A2.2 2.2 0 0 0 4 4.2v15.6A2.2 2.2 0 0 0 6.2 22h11.6a2.2 2.2 0 0 0 2.2-2.2V7.5z\" fill=\"currentColor\"/><path d=\"M14.5 2v3.8a1.7 1.7 0 0 0 1.7 1.7H20z\" fill=\"#87CEAC\"/><path d=\"M7.5 10.5h9v8h-9z\" fill=\"#ffffff\"/><path d=\"M11.4 10.5h1.2v8h-1.2zM7.5 13.1h9v1.1h-9zM7.5 15.8h9v1.1h-9z\" fill=\"currentColor\"/>";

let WORD_SVG: const u8[:] = "<rect x=\"3\" y=\"3\" width=\"18\" height=\"18\" rx=\"3.5\" fill=\"currentColor\"/><path d=\"M6.6 8h1.7l1.2 5.5L10.9 8h1.6l1.4 5.5L15.1 8h1.7l-2.1 8.2h-1.6L11.7 11l-1.4 5.2H8.7z\" fill=\"#ffffff\"/>";

let MARKDOWN_SVG: const u8[:] = "<rect x=\"2.6\" y=\"6.1\" width=\"18.8\" height=\"11.8\" rx=\"2.2\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.4\"/><path d=\"M5.6 15V9h1.7l1.6 2.1L10.5 9h1.7v6h-1.7v-3.5l-1.6 2.1-1.6-2.1V15zm10.6 0-2.7-3.1h1.7V9h2v2.9h1.7z\" fill=\"currentColor\"/>";

enum ProgressStepState {
    Pending,
    Running,
    Done,
}

enum ToolCallStatus {
    Running,
    Success,
    Error,
}

enum OutputKind {
    GoogleDoc,
    GoogleSheet,
    WordDoc,
    Markdown,
}

enum ApprovalPolicy {
    RequestApproval,
    AutoSafe,
    AlwaysAsk,
}

enum ComposerPopover {
    None,
    Add,
    Approval,
    Model,
}

struct ChatToolCall {
    id: const u8[:],
    app_kind: i64, // 0=Notion, 1=Drive, 2=Users, 3=Slack
    name: const u8[:],
    summary: const u8[:],
    duration: const u8[:],
    status: ToolCallStatus,
    args: const u8[:],
    result: const u8[:],
}

struct SessionOutput {
    id: const u8[:],
    name: const u8[:],
    preview_title: const u8[:],
    preview_excerpt: const u8[:],
    source: const u8[:],
    kind: OutputKind,
}

struct State {
    id_str: const u8[:],
    standalone: bool = false,
    active_nav: i64 = 5, // "Follow-up after sales calls"
    sidebar_open: bool = true,
    panel_open: bool = true,
    sec_progress_open: bool = true,
    sec_outputs_open: bool = true,
    sec_used_open: bool = true,
    show_earlier_steps: bool = false,
    featured_output: i64 = 0,
    expanded_mask: i64 = 0, // bit 0=notion, 1=drive, 2=directory, 3=live
    copied_slot: i64 = 0,   // 0=none, 1..8 = args/res
    copied_until: f32 = 0.0,
    approval_policy: ApprovalPolicy = ApprovalPolicy.RequestApproval,
    model_idx: i64 = 0,     // 0=Auto, 1=Claude Sonnet 4.5, 2=GPT-5, 3=Gemini 2.5 Pro
    open_popover: ComposerPopover = ComposerPopover.None,
    voice_recording: bool = false,
    running: bool = false,
    paused: bool = false,
    sim_start_s: f32 = 0.0,
    sim_accum_ms: f32 = 0.0,
    sim_stage: i64 = 0,     // 0=default (step4 pending, step5 done), 1+=live progress
    has_sent_live: bool = false,
}

fn new(id: const u8[:] = "agent-chat-progress") -> State {
    State {
        id_str: id,
        standalone: false,
        active_nav: 5,
        sidebar_open: true,
        panel_open: true,
        sec_progress_open: true,
        sec_outputs_open: true,
        sec_used_open: true,
        show_earlier_steps: false,
        featured_output: 0,
        expanded_mask: 0,
        copied_slot: 0,
        copied_until: 0.0,
        approval_policy: ApprovalPolicy.RequestApproval,
        model_idx: 0,
        open_popover: ComposerPopover.None,
        voice_recording: false,
        running: false,
        paused: false,
        sim_start_s: 0.0,
        sim_accum_ms: 0.0,
        sim_stage: 0,
        has_sent_live: false,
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

fn approval_policy_idx(pol: ApprovalPolicy) -> i64 {
    match pol {
        RequestApproval => 0,
        AutoSafe => 1,
        AlwaysAsk => 2,
    }
}

fn approval_policy_from_idx(idx: i64) -> ApprovalPolicy {
    match idx {
        1 => ApprovalPolicy.AutoSafe,
        2 => ApprovalPolicy.AlwaysAsk,
        _ => ApprovalPolicy.RequestApproval,
    }
}

fn popover_idx(pop: ComposerPopover) -> i64 {
    match pop {
        None => 0,
        Add => 1,
        Approval => 2,
        Model => 3,
    }
}

fn popover_from_idx(idx: i64) -> ComposerPopover {
    match idx {
        1 => ComposerPopover.Add,
        2 => ComposerPopover.Approval,
        3 => ComposerPopover.Model,
        _ => ComposerPopover.None,
    }
}

fn render_output_glyph(ui: kui_ui::Ui&, kind: OutputKind, side: f32, p: kui::ProPalette) -> kui_ui::El {
    match kind {
        GoogleDoc => kui_ui::svg_el(ui, GDOC_SVG, side, 24.0, kui_ui::rgb(0x4285F4)),
        GoogleSheet => kui_ui::svg_el(ui, GSHEET_SVG, side, 24.0, kui_ui::rgb(0x0F9D58)),
        WordDoc => kui_ui::svg_el(ui, WORD_SVG, side, 24.0, kui_ui::rgb(0x2B579A)),
        Markdown => kui_ui::svg_el(ui, MARKDOWN_SVG, side, 24.0, p.ink),
    }
}

fn render_tool_lead_icon(ui: kui_ui::Ui&, app_kind: i64, p: kui::ProPalette) -> kui_ui::El {
    match app_kind {
        0 => kui::brand_mark_el(ui, kui::BrandMark.Notion, 15.0, p.ink),
        1 => kui::brand_mark_el(ui, kui::BrandMark.Drive, 15.0, p.green),
        3 => kui::brand_mark_el(ui, kui::BrandMark.Slack, 15.0, p.purple),
        _ => kui::pro_icon(ui, kui::ProIcon.Users, 15.0, p.muted),
    }
}

fn default_outputs() -> SessionOutput[4] {
    [
        SessionOutput {
            id: "out-northwind",
            name: "Northwind – follow-up email",
            preview_title: "Northwind: follow-up",
            preview_excerpt: "Thanks for the demo today – here is what we agreed on and the offer we promised.",
            source: "Google Docs",
            kind: OutputKind.GoogleDoc,
        },
        SessionOutput {
            id: "out-directory",
            name: "Team Directory",
            preview_title: "Team Directory · Meetings",
            preview_excerpt: "29 team members · work and personal aliases matched before drafting customer recaps.",
            source: "Google Sheets",
            kind: OutputKind.GoogleSheet,
        },
        SessionOutput {
            id: "out-offer",
            name: "Offer template.docx",
            preview_title: "Enterprise Offer Template",
            preview_excerpt: "Standard Q3 commercial summary, rollout milestones, and mutual next-step checklist.",
            source: "Word",
            kind: OutputKind.WordDoc,
        },
        SessionOutput {
            id: "out-notes",
            name: "call-notes-summary.md",
            preview_title: "Call Notes Summary",
            preview_excerpt: "Twelve recent discovery and demo calls distilled into recurring follow-up patterns.",
            source: "Markdown",
            kind: OutputKind.Markdown,
        },
    ]
}

fn render_tool_card(
    st: State&,
    ui: kui_ui::Ui&,
    base: u64,
    bit_idx: i64,
    tc: ChatToolCall,
    now_s: f32,
    spin_phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let bit = (1 as i64) << bit_idx;
    let is_open = (st.expanded_mask & bit) != 0;
    let head_id = kui_ui::eid_child(base, tc.id);
    if ui.was_clicked(head_id) {
        st.expanded_mask = st.expanded_mask ^ bit;
    }

    let copy_args_slot = bit_idx * 2 + 1;
    let copy_res_slot = bit_idx * 2 + 2;
    let args_copied = st.copied_slot == copy_args_slot && now_s < st.copied_until;
    let res_copied = st.copied_slot == copy_res_slot && now_s < st.copied_until;

    let copy_args_el, args_clicked = kui::pro_icon_btn(
        ui,
        str(st.id_str, ":copy-args:", tc.id),
        if args_copied { kui::ProIcon.Check } else { kui::ProIcon.Copy },
        kui::tr(ui, "Copy arguments", "复制参数"),
        24.0,
        args_copied,
    );
    let copy_res_el, res_clicked = kui::pro_icon_btn(
        ui,
        str(st.id_str, ":copy-res:", tc.id),
        if res_copied { kui::ProIcon.Check } else { kui::ProIcon.Copy },
        kui::tr(ui, "Copy result", "复制结果"),
        24.0,
        res_copied,
    );
    if args_clicked {
        st.copied_slot = copy_args_slot;
        st.copied_until = now_s + 1.6;
    }
    if res_clicked {
        st.copied_slot = copy_res_slot;
        st.copied_until = now_s + 1.6;
    }

    let status_mark = match tc.status {
        Success => kui_ui::div(ui)
            .size(14.0).rounded_full().bg(p.blue).flex_none()
            .flex_row().items_center().justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.Check, 9.0, kui_ui::rgb(0xFFFFFF))),
        Running => kui::pro_progress_ring(ui, 0.28 + 0.55 * spin_phase, 14.0, p.blue),
        Error => kui_ui::div(ui)
            .size(14.0).rounded_full().bg(p.red).flex_none()
            .flex_row().items_center().justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.Close, 9.0, kui_ui::rgb(0xFFFFFF))),
    };

    let dur_color = match tc.status {
        Error => p.red,
        _ => p.muted,
    };

    let head = kui_ui::div(ui)
        .id_u64(head_id)
        .role(kgpui::Role.Button)
        .tab_index(0)
        .min_h(42.0)
        .px_pad(13.0)
        .py_pad(8.0)
        .flex_row()
        .items_center()
        .gap(10.0)
        .cursor_pointer()
        .hover_bg(p.hover)
        .child(
            kui_ui::div(ui)
                .size(16.0).flex_none().flex_row().items_center().justify_center()
                .child(render_tool_lead_icon(ui, tc.app_kind, p))
        )
        .child(
            kui_ui::div(ui)
                .flex_1().min_w_0().flex_row().items_center().gap(8.0).overflow_hidden()
                .child(
                    kui_ui::text_el(ui, tc.name)
                        .flex_none().whitespace_nowrap().font_mono().text_size(11.5).font_medium().text_color(p.strong)
                )
                .child(
                    kui_ui::text_el(ui, tc.summary)
                        .flex_1().min_w_0().truncate().text_size(12.5).text_color(p.text)
                )
        )
        .child(
            kui_ui::div(ui)
                .flex_none().flex_row().items_center().gap(6.0)
                .child(status_mark)
                .child(kui_ui::text_el(ui, tc.duration).whitespace_nowrap().text_size(11.5).text_color(dur_color))
                .child(kui::pro_icon(ui, if is_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 12.0, p.muted))
        );

    var card = kui_ui::div(ui)
        .w_full()
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .overflow_hidden()
        .flex_col()
        .child(head);

    if is_open {
        let code_bg = if p.dark { kui_ui::rgb(0x212123) } else { kui_ui::rgb(0xFAFAFA) };
        let body = kui_ui::div(ui)
            .w_full()
            .px_pad(13.0)
            .pt(10.0)
            .pb(12.0)
            .border_t_1()
            .border_color(p.line)
            .flex_col()
            .gap(10.0)
            .child(
                kui_ui::div(ui)
                    .w_full().flex_col().gap(5.0)
                    .child(
                        kui_ui::div(ui)
                            .h(24.0).flex_row().items_center().justify_between()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "ARGUMENTS", "调用参数")).text_size(10.0).font_medium().text_color(p.muted))
                            .child(copy_args_el)
                    )
                    .child(
                        kui_ui::div(ui)
                            .w_full().p(9.0).rounded(8.0).bg(code_bg).border_1().border_color(p.line)
                            .child(kui_ui::text_el(ui, tc.args).font_mono().text_size(11.5).line_height(17.5).text_color(p.text))
                    )
            )
            .child(
                kui_ui::div(ui)
                    .w_full().flex_col().gap(5.0)
                    .child(
                        kui_ui::div(ui)
                            .h(24.0).flex_row().items_center().justify_between()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "RESULT", "返回结果")).text_size(10.0).font_medium().text_color(p.muted))
                            .child(copy_res_el)
                    )
                    .child(
                        kui_ui::div(ui)
                            .w_full().p(9.0).rounded(8.0).bg(code_bg).border_1().border_color(p.line)
                            .child(kui_ui::text_el(ui, tc.result).font_mono().text_size(11.5).line_height(17.5).text_color(p.text))
                    )
            );
        card = card.child(body);
    }

    card
}

fn render_step_row(
    ui: kui_ui::Ui&,
    label: const u8[:],
    state: ProgressStepState,
    is_last: bool,
    spin_phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let mark = match state {
        Done => kui_ui::div(ui)
            .size(16.0).rounded_full().bg(p.muted).flex_none()
            .flex_row().items_center().justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.Check, 10.0, p.panel)),
        Running => kui::pro_progress_ring(ui, 0.25 + 0.60 * spin_phase, 16.0, p.blue),
        Pending => kui_ui::div(ui)
            .size(16.0).rounded_full().bg(p.panel).border_1().border_color(p.line_strong).flex_none(),
    };

    let txt_col = match state {
        Running => p.ink,
        _ => p.muted,
    };

    var row = kui_ui::div(ui)
        .w_full()
        .relative()
        .pl(24.0)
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
                .bg(p.line_strong)
        );
    }

    row
        .child(kui_ui::div(ui).absolute().top(1.0).left(0.0).child(mark))
        .child(kui_ui::text_el(ui, label).text_size(12.0).line_height(17.0).text_color(txt_col))
}

fn start_replay(st: State&, now_s: f32) {
    st.running = true;
    st.paused = false;
    st.sim_accum_ms = 0.0;
    st.sim_start_s = now_s;
    st.sim_stage = 1;
}

fn stop_progress(st: State&, now_s: f32) {
    if !st.running { return; }
    st.sim_accum_ms = st.sim_accum_ms + (now_s - st.sim_start_s) * 1000.0;
    st.running = false;
    st.paused = true;
}

fn resume_progress(st: State&, now_s: f32) {
    if !st.paused { return; }
    st.running = true;
    st.paused = false;
    st.sim_start_s = now_s;
}

fn render_composer(
    st: State&,
    ui: kui_ui::Ui&,
    base: u64,
    draft_id: u64,
    live_id: u64,
    narrow: bool,
    now_s: f32,
    spin_phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let appr_id = kui_ui::eid_child(base, "ccc-approval");
    let mdl_id = kui_ui::eid_child(base, "ccc-model");
    let send_id = kui_ui::eid_child(base, "ccc-send");
    let stop_id = kui_ui::eid_child(base, "ccc-stop");

    let ph = kui::tr(ui, "Reply…", "回复…");
    let draft_buf = ui.read_text_state(draft_id, "");
    var ed = kui::editor_new(str(st.id_str, "-ed"), kui::InputMode.InlineSingle, ph);
    ed.set_text(draft_buf);
    let ev = ed.handle_input(ui);
    if ev == kui::EditEvent.Changed {
        ui.write_text_state(draft_id, ed.text_value());
    } else if ev == kui::EditEvent.Submitted {
        let txt = ed.text_value();
        if txt.len > 0 {
            ui.write_text_state(live_id, txt);
            ui.write_text_state(draft_id, "");
            st.has_sent_live = true;
            st.open_popover = ComposerPopover.None;
            start_replay(st, now_s);
            ed.set_text("");
        }
    }

    // Handle popover option clicks
    let add_keys: const u8[:][4] = ["@upload ", "@notion ", "@drive ", "@slack "];
    for ai in 0..4 {
        let opt_id = kui_ui::eid_index(kui_ui::eid_child(base, "add-opt"), ai);
        if ui.was_clicked(opt_id) {
            let next_txt = str(ed.text_value(), add_keys[ai]);
            ui.write_text_state(draft_id, next_txt);
            ed.set_text(next_txt);
            st.open_popover = ComposerPopover.None;
        }
    }
    for pi in 0..3 {
        let opt_id = kui_ui::eid_index(kui_ui::eid_child(base, "pol-opt"), pi);
        if ui.was_clicked(opt_id) {
            st.approval_policy = approval_policy_from_idx(pi);
            st.open_popover = ComposerPopover.None;
        }
    }
    for mi in 0..4 {
        let opt_id = kui_ui::eid_index(kui_ui::eid_child(base, "mdl-opt"), mi);
        if ui.was_clicked(opt_id) {
            st.model_idx = mi;
            st.open_popover = ComposerPopover.None;
        }
    }

    let pop_kind = popover_idx(st.open_popover);
    let plus_el, plus_clicked = kui::pro_icon_btn(
        ui,
        str(st.id_str, ":ccc-plus"),
        kui::ProIcon.Plus,
        kui::tr(ui, "Add to the chat", "添加到对话"),
        28.0,
        pop_kind == 1,
    );
    let mic_el, mic_clicked = kui::pro_icon_btn(
        ui,
        str(st.id_str, ":ccc-mic"),
        kui::ProIcon.Mic,
        kui::tr(ui, "Voice dictation", "语音输入"),
        28.0,
        st.voice_recording,
    );

    if plus_clicked {
        st.open_popover = if pop_kind == 1 { ComposerPopover.None } else { ComposerPopover.Add };
    }
    if ui.was_clicked(appr_id) {
        st.open_popover = if pop_kind == 2 { ComposerPopover.None } else { ComposerPopover.Approval };
    }
    if ui.was_clicked(mdl_id) {
        st.open_popover = if pop_kind == 3 { ComposerPopover.None } else { ComposerPopover.Model };
    }
    if mic_clicked {
        st.voice_recording = !st.voice_recording;
        if !st.voice_recording && ed.text_value().len == 0 {
            let sample = "Send the updated Northwind follow-up test to Slack.";
            ui.write_text_state(draft_id, sample);
            ed.set_text(sample);
        }
    }
    if ui.was_clicked(stop_id) {
        stop_progress(st, now_s);
    }

    let cur_draft = ed.text_value();
    let can_send = cur_draft.len > 0;
    if ui.was_clicked(send_id) && can_send {
        ui.write_text_state(live_id, cur_draft);
        ui.write_text_state(draft_id, "");
        st.has_sent_live = true;
        st.open_popover = ComposerPopover.None;
        start_replay(st, now_s);
    }

    let approval_label = match st.approval_policy {
        RequestApproval => kui::tr(ui, "Request approval", "请求审批"),
        AutoSafe => kui::tr(ui, "Auto-approve safe", "安全自动通过"),
        AlwaysAsk => kui::tr(ui, "Always ask", "每次询问"),
    };

    var wrapper = kui_ui::div(ui)
        .w_full()
        .max_w(680.0)
        .relative()
        .flex_col()
        .gap(6.0);

    let pop_now = popover_idx(st.open_popover);
    if pop_now == 1 {
        let add_labels: const u8[:][4] = [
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
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Add to the chat", "添加到对话")).text_size(11.0).text_color(p.faint))
            );
        for ai in 0..4 {
            let opt_id = kui_ui::eid_index(kui_ui::eid_child(base, "add-opt"), ai);
            let icon_el = match ai {
                0 => kui::pro_icon(ui, kui::ProIcon.Paperclip, 14.0, p.muted),
                1 => kui::brand_mark_el(ui, kui::BrandMark.Notion, 14.0, p.ink),
                2 => kui::brand_mark_el(ui, kui::BrandMark.Drive, 14.0, p.green),
                _ => kui::brand_mark_el(ui, kui::BrandMark.Slack, 14.0, p.purple),
            };
            pop = pop.child(
                kui_ui::div(ui)
                    .id_u64(opt_id).role(kgpui::Role.MenuItem).tab_index(0)
                    .h(29.0).px_pad(8.0).rounded(7.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(8.0)
                    .child(icon_el)
                    .child(kui_ui::text_el(ui, add_labels[ai]).text_size(12.0).text_color(p.ink))
            );
        }
        wrapper = wrapper.child(kui_ui::div(ui).w_full().flex_row().justify_start().child(pop));
    } else if pop_now == 2 {
        let pol_titles: const u8[:][3] = [
            kui::tr(ui, "Request approval", "请求审批"),
            kui::tr(ui, "Auto-approve safe", "安全自动通过"),
            kui::tr(ui, "Always ask", "每次询问"),
        ];
        let pol_descs: const u8[:][3] = [
            kui::tr(ui, "Ask before sending emails or editing sheets", "发送邮件或改表前询问"),
            kui::tr(ui, "Run read-only and draft tools automatically", "只读与草稿工具自动执行"),
            kui::tr(ui, "Confirm every external connector call", "每次外部连接器调用均需确认"),
        ];
        var pop = kui_ui::div(ui)
            .w(248.0).p(5.0).rounded(12.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md()
            .flex_col().gap(2.0)
            .child(
                kui_ui::div(ui).px_pad(8.0).py_pad(4.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "How should actions be approved?", "操作审批策略")).text_size(11.0).text_color(p.faint))
            );
        let cur_pol = approval_policy_idx(st.approval_policy);
        for pi in 0..3 {
            let opt_id = kui_ui::eid_index(kui_ui::eid_child(base, "pol-opt"), pi);
            let sel = cur_pol == pi;
            var row = kui_ui::div(ui)
                .id_u64(opt_id).role(kgpui::Role.ListBoxOption).tab_index(0)
                .px_pad(8.0).py_pad(6.0).rounded(7.0).cursor_pointer()
                .bg(if sel { p.chip } else { kgpui::transparent_black() })
                .hover_bg(if sel { p.chip } else { p.hover })
                .flex_row().items_start().justify_between().gap(8.0)
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, pol_titles[pi]).text_size(12.0).font_medium().text_color(p.ink))
                        .child(kui_ui::text_el(ui, pol_descs[pi]).text_size(11.0).text_color(p.muted))
                );
            if sel {
                row = row.child(kui_ui::div(ui).pt(2.0).flex_none().child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)));
            }
            pop = pop.child(row);
        }
        wrapper = wrapper.child(kui_ui::div(ui).w_full().flex_row().justify_start().child(pop));
    } else if pop_now == 3 {
        var pop = kui_ui::div(ui)
            .w(216.0).p(5.0).rounded(12.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md()
            .flex_col().gap(2.0)
            .child(
                kui_ui::div(ui).px_pad(8.0).py_pad(4.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Select a model", "选择模型")).text_size(11.0).text_color(p.faint))
            );
        for mi in 0..4 {
            let opt_id = kui_ui::eid_index(kui_ui::eid_child(base, "mdl-opt"), mi);
            let sel = st.model_idx == mi;
            let brand_el = match mi {
                1 => kui::brand_mark_el(ui, kui::BrandMark.Claude, 14.0, p.ink),
                2 => kui::brand_mark_el(ui, kui::BrandMark.OpenAi, 14.0, p.ink),
                3 => kui::brand_mark_el(ui, kui::BrandMark.Gemini, 14.0, p.blue),
                _ => kui::pro_icon(ui, kui::ProIcon.Sparkles, 14.0, p.muted),
            };
            var row = kui_ui::div(ui)
                .id_u64(opt_id).role(kgpui::Role.ListBoxOption).tab_index(0)
                .h(29.0).px_pad(8.0).rounded(7.0).cursor_pointer()
                .bg(if sel { p.chip } else { kgpui::transparent_black() })
                .hover_bg(if sel { p.chip } else { p.hover })
                .flex_row().items_center().justify_between().gap(8.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(7.0)
                        .child(brand_el)
                        .child(kui_ui::text_el(ui, model_name(mi)).text_size(12.0).text_color(p.ink))
                );
            if sel {
                row = row.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink));
            }
            pop = pop.child(row);
        }
        wrapper = wrapper.child(kui_ui::div(ui).w_full().flex_row().justify_end().child(pop));
    }

    var appr_btn = kui_ui::div(ui)
        .id_u64(appr_id).role(kgpui::Role.Button).tab_index(0)
        .h(28.0).px_pad(8.0).rounded(8.0).cursor_pointer()
        .bg(if pop_now == 2 { p.hover } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .flex_row().items_center().gap(6.0).flex_none()
        .child(kui_ui::svg_el(ui, HAND_APPROVAL_SVG, 15.0, 68.155, p.muted));
    if !narrow {
        appr_btn = appr_btn.child(kui_ui::text_el(ui, approval_label).whitespace_nowrap().text_size(12.5).text_color(p.muted));
    }

    let model_btn = kui_ui::div(ui)
        .id_u64(mdl_id).role(kgpui::Role.Button).tab_index(0)
        .h(28.0).pl(8.0).pr(6.0).rounded(8.0).cursor_pointer()
        .bg(if pop_now == 3 { p.hover } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .flex_row().items_center().gap(4.0).flex_none()
        .child(kui_ui::text_el(ui, model_name(st.model_idx)).whitespace_nowrap().text_size(12.5).text_color(p.ink))
        .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 13.0, p.muted));

    let action_btn = if st.running {
        kui_ui::div(ui)
            .id_u64(stop_id).role(kgpui::Role.Button).tab_index(0)
            .size(28.0).rounded(8.0).bg(p.primary).cursor_pointer().flex_none()
            .flex_row().items_center().justify_center()
            .child(kui_ui::div(ui).size(9.0).rounded(2.0).bg(p.on_primary))
    } else {
        kui_ui::div(ui)
            .id_u64(send_id).role(kgpui::Role.Button).tab_index(0)
            .size(28.0).rounded(8.0).bg(if can_send { p.primary } else { p.chip }).flex_none()
            .cursor_pointer()
            .flex_row().items_center().justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 15.0, if can_send { p.on_primary } else { p.faint }))
    };

    var right_controls = kui_ui::div(ui)
        .flex_row().items_center().gap(4.0).flex_none()
        .child(model_btn);

    if st.voice_recording {
        let rm = kui::disabled_motion();
        var wave_row = kui_ui::div(ui).mr(4.0).flex_row().items_center().gap(3.0);
        for bi in 0..5 {
            let h: f32 = if rm { 8.0 } else { abs(sin(spin_phase * 6.28318 + bi * 0.9)) * 9.0 + 4.0 };
            wave_row = wave_row.child(kui_ui::div(ui).w(2.0).h(h).rounded(1.0).bg(p.blue));
        }
        if !narrow {
            wave_row = wave_row.child(
                kui_ui::text_el(ui, kui::tr(ui, "Listening…", "正在聆听…"))
                    .ml(3.0).whitespace_nowrap().text_size(11.0).text_color(p.blue)
            );
        }
        right_controls = right_controls.child(wave_row);
    }

    right_controls = right_controls
        .child(mic_el)
        .child(action_btn);

    let focused = ui.is_focused(ed.id);
    var ed_box = kui_ui::div(ui)
        .id_u64(ed.id).role(kgpui::Role.TextInput).aria_label(ph).tab_index(0)
        .w_full().min_h(32.0).px_pad(4.0).cursor_text().flex_row().items_center()
        .child(kui_ui::text_el(ui, if cur_draft.len > 0 { cur_draft } else { ph }).text_size(13.0).text_color(if cur_draft.len > 0 { p.ink } else { p.faint }));
    if focused {
        ed_box = ed_box.child(kui_ui::div(ui).w(1.5).h(14.0).ml(1.0).bg(p.primary));
    }

    let card = kui_ui::div(ui)
        .w_full()
        .rounded(16.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .pt(10.0)
        .px_pad(10.0)
        .pb(9.0)
        .flex_col()
        .gap(8.0)
        .child(ed_box)
        .child(
            kui_ui::div(ui)
                .w_full().flex_row().items_center().justify_between().gap(8.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(4.0).min_w_0()
                        .child(plus_el)
                        .child(appr_btn)
                )
                .child(right_controls)
        );

    wrapper = wrapper.child(card);

    kui_ui::div(ui)
        .w_full()
        .px_pad(if narrow { 12.0 } else { 20.0 })
        .pb(if narrow { 10.0 } else { 16.0 })
        .flex_none()
        .flex_col()
        .items_center()
        .child(wrapper)
}

fn render_side_panel(
    st: State&,
    ui: kui_ui::Ui&,
    base: u64,
    panel_w: f32,
    now_s: f32,
    spin_phase: f32,
    step4_state: ProgressStepState,
    step5_state: ProgressStepState,
    step6_state: ProgressStepState,
    progress_ratio: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let sec_prog_id = kui_ui::eid_child(base, "sec-progress-btn");
    let earlier_id = kui_ui::eid_child(base, "earlier-steps-btn");
    let sec_out_id = kui_ui::eid_child(base, "sec-outputs-btn");
    let sec_used_id = kui_ui::eid_child(base, "sec-used-btn");

    if ui.was_clicked(sec_prog_id) { st.sec_progress_open = !st.sec_progress_open; }
    if ui.was_clicked(earlier_id) { st.show_earlier_steps = !st.show_earlier_steps; }
    if ui.was_clicked(sec_out_id) { st.sec_outputs_open = !st.sec_outputs_open; }
    if ui.was_clicked(sec_used_id) { st.sec_used_open = !st.sec_used_open; }

    let ctrl_icon = if st.running {
        kui::ProIcon.Pause
    } else if st.paused {
        kui::ProIcon.Play
    } else {
        kui::ProIcon.Refresh
    };
    let ctrl_aria = if st.running {
        kui::tr(ui, "Pause progress", "暂停进度")
    } else if st.paused {
        kui::tr(ui, "Resume progress", "继续进度")
    } else {
        kui::tr(ui, "Replay progress", "重播进度")
    };
    let ctrl_el, ctrl_clicked = kui::pro_icon_btn(
        ui,
        str(st.id_str, ":prg-ctrl-btn"),
        ctrl_icon,
        ctrl_aria,
        26.0,
        st.running || st.paused,
    );
    let close_el, close_clicked = kui::pro_icon_btn(
        ui,
        str(st.id_str, ":prg-close-btn"),
        kui::ProIcon.Close,
        kui::tr(ui, "Hide progress", "隐藏进度"),
        26.0,
        false,
    );
    if close_clicked { st.panel_open = false; }
    if ctrl_clicked {
        if st.running {
            stop_progress(st, now_s);
        } else if st.paused {
            resume_progress(st, now_s);
        } else {
            start_replay(st, now_s);
        }
    }

    let outputs = default_outputs();
    for oi in 0..4 {
        let row_id = kui_ui::eid_index(kui_ui::eid_child(base, "out-row"), oi);
        if ui.was_clicked(row_id) {
            st.featured_output = oi;
        }
    }

    // Section 1: Progress
    let prog_head = kui_ui::div(ui)
        .w_full().flex_row().items_center().justify_between().gap(4.0)
        .child(
            kui_ui::div(ui)
                .id_u64(sec_prog_id).role(kgpui::Role.Button).tab_index(0)
                .h(26.0).px_pad(6.0).rounded(7.0).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().gap(5.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Progress", "进度")).text_size(13.0).font_medium().text_color(p.ink))
                .child(kui::pro_icon(ui, if st.sec_progress_open { kui::ProIcon.ChevronDown } else { kui::ProIcon.ChevronRight }, 12.0, p.muted))
        )
        .child(
            kui_ui::div(ui)
                .flex_row().items_center().gap(2.0).flex_none()
                .child(ctrl_el)
                .child(close_el)
        );

    var prog_sec = kui_ui::div(ui)
        .w_full().py_pad(10.0).flex_col().gap(6.0)
        .child(prog_head);

    if st.sec_progress_open {
        let earlier_lbl = if st.show_earlier_steps {
            kui::tr(ui, "Hide earlier steps", "收起早期步骤")
        } else {
            kui::tr(ui, "3 earlier steps", "3 个早期步骤")
        };

        var trail = kui_ui::div(ui)
            .w_full().pt(2.0).flex_col()
            .child(
                kui_ui::div(ui).w_full().pb(10.0)
                    .child(kui::pro_spring_bar(ui, progress_ratio, if st.paused { p.amber } else { p.blue }, 3.0))
            )
            .child(
                kui_ui::div(ui)
                    .w_full().relative().pl(24.0).pb(9.0)
                    .child(
                        kui_ui::div(ui)
                            .absolute().left(7.0).top(3.0).bottom(2.0).w(2.0)
                            .flex_col().justify_between()
                            .child(kui_ui::div(ui).w(2.0).h(3.0).rounded(1.0).bg(p.line_strong))
                            .child(kui_ui::div(ui).w(2.0).h(3.0).rounded(1.0).bg(p.line_strong))
                            .child(kui_ui::div(ui).w(2.0).h(3.0).rounded(1.0).bg(p.line_strong))
                    )
                    .child(
                        kui_ui::div(ui)
                            .id_u64(earlier_id).role(kgpui::Role.Button).tab_index(0)
                            .px_pad(5.0).py_pad(2.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                            .flex_row().items_center().gap(4.0)
                            .child(kui_ui::text_el(ui, earlier_lbl).text_size(12.0).text_color(p.muted))
                    )
            );

        if st.show_earlier_steps {
            trail = trail
                .child(render_step_row(ui, "Read last twelve call notes in Notion", ProgressStepState.Done, false, spin_phase, p))
                .child(render_step_row(ui, "Match attendees with Team Directory", ProgressStepState.Done, false, spin_phase, p))
                .child(render_step_row(ui, "Connect Slack approval webhook", ProgressStepState.Done, false, spin_phase, p));
        }

        trail = trail
            .child(render_step_row(ui, "Draft a test email for Northwind", step4_state, false, spin_phase, p))
            .child(render_step_row(ui, "Fix how team and customer are told apart", step5_state, !st.has_sent_live, spin_phase, p));

        if st.has_sent_live {
            trail = trail.child(render_step_row(ui, "Queue updated Northwind draft in Slack", step6_state, true, spin_phase, p));
        }

        prog_sec = prog_sec.child(trail);
    }

    // Section 2: Outputs
    let out_head = kui_ui::div(ui)
        .w_full().flex_row().items_center()
        .child(
            kui_ui::div(ui)
                .id_u64(sec_out_id).role(kgpui::Role.Button).tab_index(0)
                .h(26.0).px_pad(6.0).rounded(7.0).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().gap(5.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Outputs", "产出文件")).text_size(13.0).font_medium().text_color(p.ink))
                .child(kui::pro_icon(ui, if st.sec_outputs_open { kui::ProIcon.ChevronDown } else { kui::ProIcon.ChevronRight }, 12.0, p.muted))
        );

    var out_sec = kui_ui::div(ui)
        .w_full().py_pad(10.0).border_t_1().border_color(p.line).flex_col().gap(6.0)
        .child(out_head);

    if st.sec_outputs_open {
        let fidx = if st.featured_output >= 0 && st.featured_output < 4 { st.featured_output } else { 0 };
        let feat = outputs[fidx];
        let preview_card = kui_ui::div(ui)
            .w_full().flex_col().gap(6.0)
            .child(
                kui_ui::div(ui)
                    .w_full().h(120.0).px_pad(14.0).py_pad(12.0)
                    .rounded(10.0).bg(p.card).border_1().border_color(p.line).overflow_hidden()
                    .flex_col().gap(5.0)
                    .child(kui_ui::text_el(ui, feat.preview_title).text_size(14.0).font_medium().text_color(p.ink))
                    .child(kui_ui::text_el(ui, feat.preview_excerpt).text_size(10.5).line_height(14.5).text_color(p.text))
                    .child(
                        kui_ui::div(ui).pt(3.0).w_full().flex_col().gap(5.0)
                            .child(kui_ui::div(ui).w_full().h(4.5).rounded(2.5).bg(p.chip))
                            .child(kui_ui::div(ui).w(168.0).h(4.5).rounded(2.5).bg(p.chip))
                            .child(kui_ui::div(ui).w(126.0).h(4.5).rounded(2.5).bg(p.chip))
                    )
            )
            .child(
                kui_ui::div(ui)
                    .w_full().flex_row().items_center().gap(9.0).min_w_0()
                    .child(kui_ui::div(ui).size(18.0).flex_none().flex_row().items_center().justify_center().child(render_output_glyph(ui, feat.kind, 17.0, p)))
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col()
                            .child(kui_ui::text_el(ui, feat.name).truncate().text_size(12.0).font_medium().text_color(p.ink))
                            .child(kui_ui::text_el(ui, feat.source).text_size(11.0).text_color(p.muted))
                    )
            );

        var out_list = kui_ui::div(ui).w_full().mt(4.0).flex_col().gap(1.0);
        for oi in 0..4 {
            if oi == fidx { continue; }
            let o = outputs[oi];
            let row_id = kui_ui::eid_index(kui_ui::eid_child(base, "out-row"), oi);
            out_list = out_list.child(
                kui_ui::div(ui)
                    .id_u64(row_id).role(kgpui::Role.Button).tab_index(0)
                    .w_full().h(30.0).px_pad(4.0).rounded(7.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(8.0)
                    .child(kui_ui::div(ui).size(17.0).flex_none().flex_row().items_center().justify_center().child(render_output_glyph(ui, o.kind, 16.0, p)))
                    .child(kui_ui::text_el(ui, o.name).flex_1().min_w_0().truncate().text_size(12.0).text_color(p.text))
                    .child(kui_ui::text_el(ui, o.source).flex_none().whitespace_nowrap().text_size(11.0).text_color(p.muted))
            );
        }

        out_sec = out_sec.child(preview_card).child(out_list);
    }

    // Section 3: Used in this session
    let used_head = kui_ui::div(ui)
        .w_full().flex_row().items_center()
        .child(
            kui_ui::div(ui)
                .id_u64(sec_used_id).role(kgpui::Role.Button).tab_index(0)
                .h(26.0).px_pad(6.0).rounded(7.0).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().gap(5.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Used in this session", "本次会话使用")).text_size(13.0).font_medium().text_color(p.ink))
                .child(kui::pro_icon(ui, if st.sec_used_open { kui::ProIcon.ChevronDown } else { kui::ProIcon.ChevronRight }, 12.0, p.muted))
        );

    var used_sec = kui_ui::div(ui)
        .w_full().py_pad(10.0).border_t_1().border_color(p.line).flex_col().gap(4.0)
        .child(used_head);

    if st.sec_used_open {
        let connectors_logos = kui_ui::div(ui)
            .flex_row().items_center().gap(6.0).flex_none()
            .child(kui::brand_mark_el(ui, kui::BrandMark.Notion, 14.0, p.ink))
            .child(kui::brand_mark_el(ui, kui::BrandMark.Drive, 14.0, p.green))
            .child(kui::brand_mark_el(ui, kui::BrandMark.Slack, 14.0, p.purple));

        used_sec = used_sec
            .child(
                kui_ui::div(ui).w_full().h(30.0).px_pad(4.0).flex_row().items_center().gap(8.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Paperclip, 14.0, p.muted))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Uploads", "上传附件")).flex_1().min_w_0().text_size(12.0).text_color(p.text))
                    .child(kui_ui::text_el(ui, "call-screenshot.png +1").flex_none().whitespace_nowrap().text_size(11.0).text_color(p.muted))
            )
            .child(
                kui_ui::div(ui).w_full().h(30.0).px_pad(4.0).flex_row().items_center().gap(8.0)
                    .child(kui_ui::svg_el(ui, PLUG_CONNECTOR_SVG, 14.0, 24.0, p.muted))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Connectors", "连接器")).flex_1().min_w_0().text_size(12.0).text_color(p.text))
                    .child(connectors_logos)
            )
            .child(
                kui_ui::div(ui).w_full().h(30.0).px_pad(4.0).flex_row().items_center().gap(8.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Globe, 14.0, p.muted))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Web search", "网页搜索")).flex_1().min_w_0().text_size(12.0).text_color(p.text))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "2 pages", "2 个网页")).flex_none().whitespace_nowrap().text_size(11.0).text_color(p.muted))
            )
            .child(
                kui_ui::div(ui).w_full().h(30.0).px_pad(4.0).flex_row().items_center().gap(8.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 14.0, p.muted))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Skills", "技能")).flex_1().min_w_0().text_size(12.0).text_color(p.text))
                    .child(kui_ui::text_el(ui, "sales-follow-up").flex_none().whitespace_nowrap().text_size(11.0).text_color(p.muted))
            );
    }

    kui_ui::div(ui)
        .w(panel_w)
        .h_full()
        .flex_none()
        .border_l_1()
        .border_color(p.line)
        .bg(p.panel)
        .overflow_y_scroll()
        .px_pad(14.0)
        .pb(18.0)
        .flex_col()
        .child(prog_sec)
        .child(out_sec)
        .child(used_sec)
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(st.id_str);
    let draft_id = kui_ui::eid_child(base, "composer-draft");
    let live_id = kui_ui::eid_child(base, "live-prompt");
    let now_s = kui_ui::now_secs() as f32;
    let rm = kui::disabled_motion();

    // Advance live step simulation if running
    let total_non_earlier: i64 = if st.has_sent_live { 3 } else { 2 };
    if st.running {
        if !rm { ui.request_animation_frame(); }
        let elapsed_ms = st.sim_accum_ms + (now_s - st.sim_start_s) * 1000.0;
        let stage = (elapsed_ms / 1300.0) as i64;
        if stage >= total_non_earlier {
            st.running = false;
            st.paused = false;
            st.sim_stage = total_non_earlier + 1;
        } else {
            st.sim_stage = stage + 1;
        }
    }
    if st.voice_recording && !rm {
        ui.request_animation_frame();
    }

    let spin_phase: f32 = if rm { 0.5 } else { now_s * 1.25 - ((now_s * 1.25) as i64) };

    // Derive step states from sim_stage (0 = default: step4 pending, step5 done)
    var step4_state = ProgressStepState.Pending;
    var step5_state = ProgressStepState.Done;
    var step6_state = ProgressStepState.Pending;
    if st.sim_stage > 0 {
        let stage = st.sim_stage - 1;
        step4_state = if stage > 0 { ProgressStepState.Done } else { ProgressStepState.Running };
        step5_state = if stage > 1 { ProgressStepState.Done } else if stage == 1 { ProgressStepState.Running } else { ProgressStepState.Pending };
        step6_state = if stage > 2 { ProgressStepState.Done } else if stage == 2 { ProgressStepState.Running } else { ProgressStepState.Pending };
    }

    var done_steps: i64 = 3; // 3 earlier steps done
    match step4_state { Done => { done_steps += 1; }, _ => {} }
    match step5_state { Done => { done_steps += 1; }, _ => {} }
    if st.has_sent_live {
        match step6_state { Done => { done_steps += 1; }, _ => {} }
    }
    let total_steps: i64 = if st.has_sent_live { 6 } else { 5 };
    let progress_ratio: f32 = (done_steps as f32) / total_steps;

    let open_panel_id = kui_ui::eid_child(base, "prg-open-btn");
    if ui.was_clicked(open_panel_id) {
        st.panel_open = !st.panel_open;
    }

    let sb_w: f32 = if !st.standalone && st.sidebar_open { 212.0 } else { 0.0 };
    let shell_w = ui.viewport_w - sb_w;
    let narrow = shell_w < 540.0;
    let panel_w: f32 = if shell_w >= 800.0 { 296.0 } else { 244.0 };

    // Top bar above chat thread
    var left_bar = kui_ui::div(ui).flex_row().items_center().gap(8.0).min_w_0();
    if st.running || st.paused {
        let toggle_el, toggle_clicked = kui::pro_btn_icon(
            ui,
            str(st.id_str, ":bar-run-toggle"),
            if st.paused { kui::ProIcon.Play } else { kui::ProIcon.Pause },
            if st.paused { kui::tr(ui, "Resume", "继续") } else { kui::tr(ui, "Stop", "停止") },
            kui::ProBtnStyle.Secondary,
            26.0,
        );
        if toggle_clicked {
            if st.paused { resume_progress(st, now_s); } else { stop_progress(st, now_s); }
        }
        left_bar = left_bar
            .child(kui::pro_progress_ring(
                ui,
                if st.running { 0.3 + 0.5 * spin_phase } else { progress_ratio },
                14.0,
                if st.paused { p.amber } else { p.blue },
            ))
            .child(
                kui_ui::text_el(ui, if st.paused { kui::tr(ui, "Paused", "已暂停") } else { kui::tr(ui, "Working…", "执行中…") })
                    .whitespace_nowrap().text_size(12.0).text_color(p.muted)
            )
            .child(toggle_el);
    }

    var right_bar = kui_ui::div(ui).flex_row().items_center().gap(6.0).flex_none();
    if !st.panel_open || narrow {
        right_bar = right_bar.child(
            kui_ui::div(ui)
                .id_u64(open_panel_id).role(kgpui::Role.Button).tab_index(0)
                .h(28.0).px_pad(8.0).rounded(8.0).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().gap(6.0)
                .child(kui::pro_progress_ring(ui, progress_ratio, 13.0, p.blue))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Progress", "进度")).whitespace_nowrap().text_size(12.0).font_medium().text_color(p.text))
                .child(
                    kui_ui::div(ui).px_pad(5.0).h(18.0).rounded_full().bg(p.chip)
                        .flex_row().items_center().justify_center()
                        .child(kui_ui::text_el(ui, "4").text_size(10.5).text_color(p.muted))
                )
        );
    }

    let top_bar = kui_ui::div(ui)
        .w_full().h(42.0).px_pad(16.0).flex_none()
        .flex_row().items_center().justify_between().gap(8.0)
        .child(left_bar)
        .child(right_bar);

    // Conversation thread
    let tc_notion = ChatToolCall {
        id: "tc-notion",
        app_kind: 0,
        name: "notion.search",
        summary: "Searched your call notes in Notion",
        duration: "4.2s",
        status: ToolCallStatus.Success,
        args: "{\n  \"query\": \"Sales call notes\",\n  \"limit\": 12,\n  \"sort\": \"last_edited_time\"\n}",
        result: "{\n  \"pages_matched\": 12,\n  \"structure\": [\"Thank-you\", \"Agreed next step\", \"Offer link\"]\n}",
    };
    let tc_drive = ChatToolCall {
        id: "tc-drive",
        app_kind: 1,
        name: "drive.read_file",
        summary: "Read Team Directory (Meetings)",
        duration: "1.8s",
        status: ToolCallStatus.Success,
        args: "{\n  \"file\": \"Team Directory\",\n  \"tab\": \"Meetings\"\n}",
        result: "{\n  \"rows\": 28,\n  \"internal_domain\": \"acme.com\"\n}",
    };
    let tc_directory = ChatToolCall {
        id: "tc-directory",
        app_kind: 2,
        name: "directory.match_people",
        summary: "Checked the call's people against the team list",
        duration: "2.6s",
        status: ToolCallStatus.Success,
        args: "{\n  \"call\": \"Northwind demo\",\n  \"attendees\": [\"alex@acme.com\", \"jo.lee@gmail.com\", \"maya@northwind.co\"]\n}",
        result: "{\n  \"unmatched_internal\": \"jo.lee@gmail.com\",\n  \"added_alias\": true\n}",
    };

    var thread_col = kui_ui::div(ui)
        .max_w(680.0).w_full().flex_col().gap(12.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().justify_end()
                .child(
                    kui_ui::div(ui).max_w(500.0).px_pad(14.0).py_pad(9.0).rounded(16.0).bg(p.chip)
                        .child(kui_ui::text_el(ui, "Can you automate the follow-up after our sales calls? The notes are in Notion, the team list is in Drive.").text_size(13.5).line_height(20.0).text_color(p.ink))
                )
        )
        .child(render_tool_card(st, ui, base, 0, tc_notion, now_s, spin_phase, p))
        .child(
            kui_ui::text_el(ui, "I read your last twelve call notes. Every follow-up has the same three parts: a thank-you, the next step you agreed on and the offer as a link.")
                .text_size(13.5).line_height(21.0).text_color(p.ink)
        )
        .child(render_tool_card(st, ui, base, 1, tc_drive, now_s, spin_phase, p))
        .child(
            kui_ui::div(ui).w_full().flex_col().gap(5.0)
                .child(kui_ui::text_el(ui, "What happens after each call now:").text_size(13.5).line_height(20.0).font_semibold().text_color(p.ink))
                .child(
                    kui_ui::div(ui).pl(6.0).flex_col().gap(3.0)
                        .child(
                            kui_ui::div(ui).flex_row().items_start().gap(8.0)
                                .child(kui_ui::text_el(ui, "•").text_size(13.5).text_color(p.muted))
                                .child(kui_ui::text_el(ui, "The notes are read as soon as the call ends in Notion").flex_1().min_w_0().text_size(13.5).line_height(20.0).text_color(p.ink))
                        )
                        .child(
                            kui_ui::div(ui).flex_row().items_start().gap(8.0)
                                .child(kui_ui::text_el(ui, "•").text_size(13.5).text_color(p.muted))
                                .child(kui_ui::text_el(ui, "Everyone in the Team Directory counts as your side, the rest as the customer").flex_1().min_w_0().text_size(13.5).line_height(20.0).text_color(p.ink))
                        )
                        .child(
                            kui_ui::div(ui).flex_row().items_start().gap(8.0)
                                .child(kui_ui::text_el(ui, "•").text_size(13.5).text_color(p.muted))
                                .child(kui_ui::text_el(ui, "A follow-up email is drafted from the offer template and waits in Slack for your OK").flex_1().min_w_0().text_size(13.5).line_height(20.0).text_color(p.ink))
                        )
                )
        )
        .child(
            kui_ui::div(ui).w_full().flex_row().justify_end()
                .child(
                    kui_ui::div(ui).max_w(500.0).px_pad(14.0).py_pad(9.0).rounded(16.0).bg(p.chip)
                        .child(kui_ui::text_el(ui, "Why did the first draft treat Jo from our team as the customer?").text_size(13.5).line_height(20.0).text_color(p.ink))
                )
        )
        .child(render_tool_card(st, ui, base, 2, tc_directory, now_s, spin_phase, p))
        .child(
            kui_ui::text_el(ui, "Jo joined the call with a personal Gmail address, and only work addresses were in the Team Directory. I added Jo's Gmail there – the next draft counts Jo as your side. If more of you join from personal addresses, add them to the list the same way.")
                .text_size(13.5).line_height(21.0).text_color(p.ink)
        );

    if st.has_sent_live {
        let lp = ui.read_text_state(live_id, "Send the updated Northwind follow-up test to Slack.");
        let tc_live = ChatToolCall {
            id: "tc-live",
            app_kind: 3,
            name: "slack.post_draft",
            summary: "Prepared updated Northwind follow-up preview",
            duration: if st.running { "0.9s" } else { "1.4s" },
            status: if st.running { ToolCallStatus.Running } else { ToolCallStatus.Success },
            args: "{\n  \"channel\": \"#sales-follow-ups\",\n  \"draft\": \"Northwind – follow-up email\"\n}",
            result: "{\n  \"ok\": true,\n  \"preview_ts\": \"1732350912.0042\"\n}",
        };
        thread_col = thread_col
            .child(
                kui_ui::div(ui).w_full().flex_row().justify_end()
                    .child(
                        kui_ui::div(ui).max_w(500.0).px_pad(14.0).py_pad(9.0).rounded(16.0).bg(p.chip)
                            .child(kui_ui::text_el(ui, lp).text_size(13.5).line_height(20.0).text_color(p.ink))
                    )
            )
            .child(render_tool_card(st, ui, base, 3, tc_live, now_s, spin_phase, p))
            .child(
                kui_ui::text_el(ui, "Updated the Northwind follow-up draft and queued it in Slack for approval.")
                    .text_size(13.5).line_height(21.0).text_color(p.ink)
            );
    }

    let composer_el = render_composer(st, ui, base, draft_id, live_id, narrow, now_s, spin_phase, p);

    let main_col = kui_ui::div(ui)
        .flex_1().min_w_0().min_h_0().h_full().flex_col().overflow_hidden()
        .child(top_bar)
        .child(
            kui_ui::div(ui)
                .flex_1().min_h_0().w_full().overflow_y_scroll()
                .pt(4.0).px_pad(if narrow { 14.0 } else { 20.0 }).pb(16.0)
                .flex_col().items_center()
                .child(thread_col)
        )
        .child(composer_el);

    var page = kui_ui::div(ui)
        .size_full().min_h_0().overflow_hidden().relative().flex_row()
        .child(main_col);

    if st.panel_open {
        let side_el = render_side_panel(st, ui, base, panel_w, now_s, spin_phase, step4_state, step5_state, step6_state, progress_ratio, p);
        if narrow {
            let scrim_id = kui_ui::eid_child(base, "narrow-scrim");
            if ui.was_clicked(scrim_id) { st.panel_open = false; }
            page = page.child(
                kui_ui::div(ui)
                    .absolute().top(0.0).left(0.0).right(0.0).bottom(0.0)
                    .bg(if p.dark { kgpui::hsla(0.0, 0.0, 0.0, 0.36) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.14) })
                    .flex_row().justify_end()
                    .child(kui_ui::div(ui).id_u64(scrim_id).flex_1().h_full())
                    .child(side_el)
            );
        } else {
            page = page.child(side_el);
        }
    }

    if st.standalone {
        return page;
    }

    let nav_items: kui::ShellNavItem[13] = [
        kui::ShellNavItem { id: "new-chat", label: kui::tr(ui, "New chat", "新建对话"), icon: kui::ProIcon.NewChat, badge: "" },
        kui::ShellNavItem { id: "folders", label: kui::tr(ui, "Folders", "文件夹"), icon: kui::ProIcon.Folder, badge: "" },
        kui::ShellNavItem { id: "integrations", label: kui::tr(ui, "Integrations", "集成"), icon: kui::ProIcon.Grid, badge: "" },
        kui::ShellNavItem { id: "q3-launch-msg", label: "Q3 launch messaging", icon: kui::ProIcon.Pin, badge: "" },
        kui::ShellNavItem { id: "q3-campaign", label: "Q3 Campaign", icon: kui::ProIcon.ProjectFolder, badge: "" },
        kui::ShellNavItem { id: "follow-up-sales", label: "Follow-up after sales calls", icon: kui::ProIcon.Thread, badge: "" },
        kui::ShellNavItem { id: "ad-hooks-linen", label: "Ad hooks for the linen overshirt", icon: kui::ProIcon.Thread, badge: "1" },
        kui::ShellNavItem { id: "q3-budget-split", label: "Q3 budget split by channel", icon: kui::ProIcon.Thread, badge: "" },
        kui::ShellNavItem { id: "brand-assets", label: "Brand assets", icon: kui::ProIcon.Folder, badge: "" },
        kui::ShellNavItem { id: "hiring", label: "Hiring", icon: kui::ProIcon.Folder, badge: "" },
        kui::ShellNavItem { id: "research", label: "Research", icon: kui::ProIcon.Folder, badge: "" },
        kui::ShellNavItem { id: "onboarding-email", label: "Onboarding email draft", icon: kui::ProIcon.Thread, badge: "" },
        kui::ShellNavItem { id: "august-calendar", label: "August content calendar", icon: kui::ProIcon.Thread, badge: "" },
    ];
    let shell_el, _ = kui::render_app_shell(
        ui,
        str(st.id_str, "-shell"),
        "Acme",
        nav_items,
        st.active_nav,
        st.sidebar_open,
        page,
        true,
    );
    shell_el
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let s1 = kui_ui::eid_hash("demo:agent-chat-progress:s1");
    let s2 = kui_ui::eid_hash("demo:agent-chat-progress:s2");
    let s3 = kui_ui::eid_hash("demo:agent-chat-progress:s3");
    var st = new("agent-chat-progress");

    {
        let r1 .= ui.state_of(s1);
        if r1.initialized {
            let v1 = r1.int_val;
            st.active_nav = v1 & 31;
            st.featured_output = (v1 >> 5) & 7;
            st.expanded_mask = (v1 >> 8) & 31;
            st.approval_policy = approval_policy_from_idx((v1 >> 13) & 3);
            st.model_idx = (v1 >> 15) & 3;
            st.open_popover = popover_from_idx((v1 >> 17) & 3);
            st.panel_open = !r1.bool_val;
            st.sim_start_s = r1.float_val;
            st.sim_accum_ms = r1.float_val2;
        }
    }
    {
        let r2 .= ui.state_of(s2);
        if r2.initialized {
            let f = r2.int_val;
            st.sec_progress_open = (f & 1) == 1;
            st.sec_outputs_open = ((f >> 1) & 1) == 1;
            st.sec_used_open = ((f >> 2) & 1) == 1;
            st.show_earlier_steps = ((f >> 3) & 1) == 1;
            st.sidebar_open = ((f >> 4) & 1) == 1;
            st.running = ((f >> 5) & 1) == 1;
            st.paused = ((f >> 6) & 1) == 1;
            st.voice_recording = ((f >> 7) & 1) == 1;
            st.has_sent_live = ((f >> 8) & 1) == 1;
            st.sim_stage = (f >> 9) & 7;
            st.copied_slot = (f >> 12) & 15;
            st.copied_until = r2.float_val;
        }
    }
    {
        let _r3 .= ui.state_of(s3);
    }

    let out = render(st, ui);

    {
        let w1 .= ui.state_of(s1);
        w1.initialized = true;
        w1.int_val = (st.active_nav & 31)
            | ((st.featured_output & 7) << 5)
            | ((st.expanded_mask & 31) << 8)
            | ((approval_policy_idx(st.approval_policy) & 3) << 13)
            | ((st.model_idx & 3) << 15)
            | ((popover_idx(st.open_popover) & 3) << 17);
        w1.bool_val = !st.panel_open;
        w1.float_val = st.sim_start_s;
        w1.float_val2 = st.sim_accum_ms;
    }
    {
        let w2 .= ui.state_of(s2);
        w2.initialized = true;
        var f: i64 = 0;
        if st.sec_progress_open { f = f | 1; }
        if st.sec_outputs_open { f = f | 2; }
        if st.sec_used_open { f = f | 4; }
        if st.show_earlier_steps { f = f | 8; }
        if st.sidebar_open { f = f | 16; }
        if st.running { f = f | 32; }
        if st.paused { f = f | 64; }
        if st.voice_recording { f = f | 128; }
        if st.has_sent_live { f = f | 256; }
        w2.int_val = f | ((st.sim_stage & 7) << 9) | ((st.copied_slot & 15) << 12);
        w2.float_val = st.copied_until;
    }

    out
}
