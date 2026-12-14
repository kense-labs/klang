// Rich AI prompt composer with model picker, voice waveform, app toggles, and tool approval.
// Pure-K port of KUI registry/src/components/chat_composer.rs.

namespace kui_chat_composer;

import std;
import math;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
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

let SVG_HAND_PALM: const u8[:] = "<path d=\"M18 11V6a2 2 0 0 0-2-2 2 2 0 0 0-2 2M14 10V4a2 2 0 0 0-2-2 2 2 0 0 0-2 2v6M10 10.5V6a2 2 0 0 0-2-2 2 2 0 0 0-2 2v8\" stroke=\"currentColor\" stroke-width=\"1.85\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M18 8a2 2 0 1 1 4 0v6a8 8 0 0 1-8 8h-2c-2.8 0-4.5-.86-5.99-2.34l-3.6-3.6a2 2 0 0 1 2.83-2.82L7 15\" stroke=\"currentColor\" stroke-width=\"1.85\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
let SVG_BLUE_FOLDER: const u8[:] = "<path d=\"M1.4 3.1c0-.72.58-1.3 1.3-1.3h1.72c.38 0 .73.19.94.5l.6.9h3.34c.72 0 1.3.58 1.3 1.3V6H1.4Z\" fill=\"currentColor\"></path><path d=\"M1 6.95C.86 6.3 1.36 5.7 2.02 5.7h7.96c.66 0 1.16.6 1.02 1.25l-.5 2.4a1.3 1.3 0 0 1-1.27 1.05H2.77A1.3 1.3 0 0 1 1.5 9.35Z\" fill=\"currentColor\" opacity=\"0.48\"></path>";
let DICTATION_SCRIPT: const u8[:] = "Summarize the open PRs in GitHub, cross-check Linear blockers, and post the release checklist to Slack.";

enum ComposerApprovalMode {
    RequestApproval,
    ApproveEdits,
    Unrestricted,
}

enum OpenMenu {
    None,
    Model,
    Approval,
    Folder,
    Apps,
}

struct ChatModelOption {
    id: u8[..24] = [],
    name: u8[..32] = [],
    provider: u8[..16] = [],
    description: u8[..48] = [],
}

struct ComposerApp {
    id: u8[..16] = [],
    name: u8[..24] = [],
}

struct ComposerAttachment {
    name: u8[..32] = [],
    size_label: u8[..16] = [],
}

struct PendingToolApproval {
    app: u8[..16] = [],
    summary: u8[..96] = [],
    payload: u8[..128] = [],
}

struct ChatComposer {
    initialized: bool = false,
    editor: kui::Editor = kui::Editor { id: 0, .. },
    active_model_idx: i64 = 4, // Auto
    appr_mode: ComposerApprovalMode = ComposerApprovalMode.RequestApproval,
    appr_req_since: f64 = -1.0,
    pending_banner: bool = false,
    inspect_open: bool = false,
    attach_mask: i64 = 0,
    attach_seq: i64 = 0,
    active_folder_idx: i64 = -1,
    apps_mask: i64 = 7, // gmail, slack, linear
    recording_since: f64 = -1.0,
    open_menu: OpenMenu = OpenMenu.None,
    toast_at: f64 = -10.0,
    toast_msg: u8[..128] = [],
}

var preview_states: ChatComposer[24] = [ChatComposer {}; 24];

fn cpy16(dst: u8[..16]&, s: const u8[:]) { dst.clear(); for b in s { if dst.len < 16 { dst.push(b); } } }
fn cpy24(dst: u8[..24]&, s: const u8[:]) { dst.clear(); for b in s { if dst.len < 24 { dst.push(b); } } }
fn cpy32(dst: u8[..32]&, s: const u8[:]) { dst.clear(); for b in s { if dst.len < 32 { dst.push(b); } } }
fn cpy48(dst: u8[..48]&, s: const u8[:]) { dst.clear(); for b in s { if dst.len < 48 { dst.push(b); } } }
fn cpy96(dst: u8[..96]&, s: const u8[:]) { dst.clear(); for b in s { if dst.len < 96 { dst.push(b); } } }
fn cpy128(dst: u8[..128]&, s: const u8[:]) { dst.clear(); for b in s { if dst.len < 128 { dst.push(b); } } }
fn append128(dst: u8[..128]&, s: const u8[:]) { for b in s { if dst.len < 128 { dst.push(b); } } }

fn approval_label(ui: kui_ui::Ui&, m: ComposerApprovalMode) -> const u8[:] {
    match m {
        .RequestApproval => kui::tr(ui, "Request approval", "每次请求审批"),
        .ApproveEdits => kui::tr(ui, "Approve edits", "自动批准编辑"),
        .Unrestricted => kui::tr(ui, "Unrestricted access", "无限制自主执行"),
    }
}

fn default_models() -> ChatModelOption[..6] {
    var out: ChatModelOption[..6] = [];
    let ids: (const u8[:])[5] = ["claude-sonnet", "gpt-5", "gemini-2.5-pro", "deepseek-r1", "auto"];
    let names: (const u8[:])[5] = ["Claude Sonnet 4.5", "GPT-5", "Gemini 2.5 Pro", "DeepSeek R1", "Auto"];
    let provs: (const u8[:])[5] = ["claude", "openai", "gemini", "deepseek", "auto"];
    let descs: (const u8[:])[5] = [
        "Fast coding & tool use",
        "Deep synthesis & planning",
        "2M token repository context",
        "Open-weight reasoning",
        "Picks the best model per message",
    ];
    for i in 0..5 {
        var opt = ChatModelOption {};
        cpy24(opt.id, ids[i]);
        cpy32(opt.name, names[i]);
        cpy16(opt.provider, provs[i]);
        cpy48(opt.description, descs[i]);
        out.push(opt);
    }
    out
}

fn default_apps() -> ComposerApp[..6] {
    var out: ComposerApp[..6] = [];
    let ids: (const u8[:])[5] = ["gmail", "slack", "linear", "github", "notion"];
    let names: (const u8[:])[5] = ["Gmail", "Slack", "Linear", "GitHub", "Notion"];
    for i in 0..5 {
        var a = ComposerApp {};
        cpy16(a.id, ids[i]);
        cpy24(a.name, names[i]);
        out.push(a);
    }
    out
}

fn sample_attachment(idx: i64) -> ComposerAttachment {
    let names: (const u8[:])[4] = ["q4-metrics.json", "schema-migration.sql", "design-tokens.json", "onboarding-flow.md"];
    let sizes: (const u8[:])[4] = ["12 KB", "6.4 KB", "9.1 KB", "3.8 KB"];
    let k = idx % 4;
    var a = ComposerAttachment {};
    cpy32(a.name, names[k]);
    cpy16(a.size_label, sizes[k]);
    a
}

fn default_folder(idx: i64) -> const u8[:] {
    match idx {
        0 => "kense-ui/registry",
        1 => "apps/web",
        _ => "docs/architecture",
    }
}

fn default_tool_approval() -> PendingToolApproval {
    var req = PendingToolApproval {};
    cpy16(req.app, "linear");
    cpy96(req.summary, "Linear MCP wants to create 3 blockers in Q4 Launch");
    cpy128(req.payload, "linear.create_issues({ team: \"KUI\", labels: [\"launch\", \"p1\"], count: 3 })");
    req
}

fn render_model_artwork(ui: kui_ui::Ui&, provider: const u8[:], side: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let bm, ok = kui::infer_app_brand(provider);
    if ok { return kui::brand_mark_el(ui, bm, side, p.ink); }
    kui::pro_icon(ui, kui::ProIcon.Sparkles, side, p.strong)
}

fn split_dictation(elapsed_secs: f32) -> u8[..128], u8[..128] {
    var confirmed: u8[..128] = [];
    var trailing: u8[..128] = [];
    var w_starts: i64[24] = [0; 24];
    var w_ends: i64[24] = [0; 24];
    var w_count: i64 = 0;
    var i: i64 = 0;
    while i < DICTATION_SCRIPT.len && w_count < 24 {
        while i < DICTATION_SCRIPT.len && DICTATION_SCRIPT[i] == ' ' { i += 1; }
        if i >= DICTATION_SCRIPT.len { break; }
        let ws = i;
        while i < DICTATION_SCRIPT.len && DICTATION_SCRIPT[i] != ' ' { i += 1; }
        w_starts[w_count] = ws;
        w_ends[w_count] = i;
        w_count += 1;
    }
    if w_count == 0 { return confirmed, trailing; }
    var revealed = ((elapsed_secs * 5.2) as i64) + 2;
    if revealed > w_count { revealed = w_count; }
    let confirmed_n: i64 = if revealed >= w_count && elapsed_secs > (w_count / 5.2 + 0.35) {
        w_count
    } else if revealed > 2 {
        revealed - 2
    } else {
        0
    };
    for wi in 0..confirmed_n {
        if wi > 0 && confirmed.len < 128 { confirmed.push(' '); }
        for k in w_starts[wi]..w_ends[wi] {
            if confirmed.len < 128 { confirmed.push(DICTATION_SCRIPT[k]); }
        }
    }
    for wi in confirmed_n..revealed {
        if wi > confirmed_n && trailing.len < 128 { trailing.push(' '); }
        for k in w_starts[wi]..w_ends[wi] {
            if trailing.len < 128 { trailing.push(DICTATION_SCRIPT[k]); }
        }
    }
    return confirmed, trailing;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let g_composer .= preview_states[ui.preview_slot];
    if kui_ui::begin_demo(ui, "demo:chat_composer:session") {
        g_composer = ChatComposer {};
    }
    let p = kui::pro_palette();
    let now = kui_ui::now_secs();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let compact = ui.viewport_w < 500.0;
    let models = default_models();
    let apps = default_apps();
    let req_approval = default_tool_approval();

    let base_eid = kui_ui::eid_hash("chat_composer_root");
    let attach_eid = kui_ui::eid_child(base_eid, "attach");
    let appr_eid = kui_ui::eid_child(base_eid, "appr");
    let model_eid = kui_ui::eid_child(base_eid, "model");
    let voice_eid = kui_ui::eid_child(base_eid, "voice");
    let send_eid = kui_ui::eid_child(base_eid, "send");
    let v_discard_eid = kui_ui::eid_child(base_eid, "v_disc");
    let v_commit_eid = kui_ui::eid_child(base_eid, "v_comm");
    let folder_eid = kui_ui::eid_child(base_eid, "folder");
    let apps_eid = kui_ui::eid_child(base_eid, "apps");
    let inspect_eid = kui_ui::eid_child(base_eid, "inspect");
    let deny_eid = kui_ui::eid_child(base_eid, "deny");
    let allow_eid = kui_ui::eid_child(base_eid, "allow");
    let sim_tool_eid = kui_ui::eid_child(base_eid, "sim_tool");

    let rm_base_eid = kui_ui::eid_child(base_eid, "rm_att");
    let opt_model_base = kui_ui::eid_child(base_eid, "opt_m");
    let opt_appr_base = kui_ui::eid_child(base_eid, "opt_ap");
    let opt_folder_base = kui_ui::eid_child(base_eid, "opt_f");
    let opt_app_base = kui_ui::eid_child(base_eid, "opt_app");

    if !g_composer.initialized {
        g_composer.initialized = true;
        g_composer.editor = kui::editor_new("chat_composer_editor", kui::InputMode.InlineMulti, "Start by typing…");
    }
    g_composer.editor.placeholder = kui::tr(ui, "Start by typing…", "开始输入…");

    // 1. Render Editor.
    let ed_el, ed_ev = kui::render_editor(g_composer.editor, ui);
    let draft_now = kui::text_value(g_composer.editor);
    var draft_non_empty = false;
    for b in draft_now {
        if b != ' ' && b != '\t' && b != '\n' { draft_non_empty = true; break; }
    }
    if g_composer.attach_mask != 0 { draft_non_empty = true; }

    // 2. Handle interactions.
    if ui.was_clicked(attach_eid) {
        let slot = g_composer.attach_seq % 4;
        g_composer.attach_mask = g_composer.attach_mask | (1 << slot);
        g_composer.attach_seq += 1;
        draft_non_empty = true;
    }
    for ai in 0..4 {
        if ui.was_clicked(kui_ui::eid_index(rm_base_eid, ai)) {
            g_composer.attach_mask = g_composer.attach_mask & (~(1 << ai));
        }
    }
    if ui.was_clicked(appr_eid) {
        g_composer.open_menu = if g_composer.open_menu == OpenMenu.Approval { OpenMenu.None } else { OpenMenu.Approval };
    }
    if ui.was_clicked(model_eid) {
        g_composer.open_menu = if g_composer.open_menu == OpenMenu.Model { OpenMenu.None } else { OpenMenu.Model };
    }
    if ui.was_clicked(folder_eid) {
        g_composer.open_menu = if g_composer.open_menu == OpenMenu.Folder { OpenMenu.None } else { OpenMenu.Folder };
    }
    if ui.was_clicked(apps_eid) {
        g_composer.open_menu = if g_composer.open_menu == OpenMenu.Apps { OpenMenu.None } else { OpenMenu.Apps };
    }
    if ui.was_clicked(voice_eid) {
        g_composer.open_menu = OpenMenu.None;
        g_composer.recording_since = now;
    }
    if ui.was_clicked(v_discard_eid) {
        g_composer.recording_since = -1.0;
    }
    if ui.was_clicked(v_commit_eid) && g_composer.recording_since >= 0.0 {
        let elapsed = if rm { 99.0 } else { (now - g_composer.recording_since) as f32 };
        let conf, trail = split_dictation(elapsed);
        var combined: u8[..256] = [];
        for b in draft_now { if combined.len < 256 { combined.push(b); } }
        if combined.len > 0 && combined.len < 256 { combined.push(' '); }
        for b in conf { if combined.len < 256 { combined.push(b); } }
        if conf.len > 0 && trail.len > 0 && combined.len < 256 { combined.push(' '); }
        for b in trail { if combined.len < 256 { combined.push(b); } }
        kui::set_text(g_composer.editor, combined);
        g_composer.recording_since = -1.0;
        draft_non_empty = true;
    }
    if ui.was_clicked(inspect_eid) {
        g_composer.inspect_open = !g_composer.inspect_open;
    }
    if ui.was_clicked(allow_eid) && g_composer.pending_banner {
        g_composer.pending_banner = false;
        g_composer.inspect_open = false;
        cpy128(g_composer.toast_msg, kui::tr(ui, "Approved tool execution", "已批准执行工具调用"));
        g_composer.toast_at = now;
    }
    if ui.was_clicked(deny_eid) && g_composer.pending_banner {
        g_composer.pending_banner = false;
        g_composer.inspect_open = false;
        cpy128(g_composer.toast_msg, kui::tr(ui, "Denied tool execution", "已拒绝工具调用"));
        g_composer.toast_at = now;
    }
    if ui.was_clicked(sim_tool_eid) {
        g_composer.pending_banner = true;
        g_composer.inspect_open = false;
        g_composer.open_menu = OpenMenu.None;
    }

    // Popover option clicks.
    if g_composer.open_menu == OpenMenu.Model {
        for mi in 0..models.len {
            if ui.was_clicked(kui_ui::eid_index(opt_model_base, mi)) {
                g_composer.active_model_idx = mi;
                g_composer.open_menu = OpenMenu.None;
            }
        }
    } else if g_composer.open_menu == OpenMenu.Approval {
        for ai in 0..3 {
            if ui.was_clicked(kui_ui::eid_index(opt_appr_base, ai)) {
                g_composer.open_menu = OpenMenu.None;
                if ai == 2 && g_composer.appr_mode != ComposerApprovalMode.Unrestricted {
                    g_composer.appr_req_since = now;
                } else {
                    g_composer.appr_mode = match ai {
                        1 => ComposerApprovalMode.ApproveEdits,
                        2 => ComposerApprovalMode.Unrestricted,
                        _ => ComposerApprovalMode.RequestApproval,
                    };
                }
            }
        }
    } else if g_composer.open_menu == OpenMenu.Folder {
        for fi in 0..3 {
            if ui.was_clicked(kui_ui::eid_index(opt_folder_base, fi)) {
                g_composer.active_folder_idx = if g_composer.active_folder_idx == fi { -1 } else { fi };
                g_composer.open_menu = OpenMenu.None;
            }
        }
    } else if g_composer.open_menu == OpenMenu.Apps {
        for ai in 0..apps.len {
            if ui.was_clicked(kui_ui::eid_index(opt_app_base, ai)) {
                g_composer.apps_mask = g_composer.apps_mask ^ (1 << ai);
            }
        }
    }

    // Send prompt.
    if (ui.was_clicked(send_eid) || ed_ev == kui::EditEvent.Submitted) && draft_non_empty {
        kui::set_text(g_composer.editor, "");
        g_composer.attach_mask = 0;
        g_composer.open_menu = OpenMenu.None;
        let m_id: const u8[:] = if g_composer.active_model_idx >= 0 && g_composer.active_model_idx < models.len {
            models[g_composer.active_model_idx].id
        } else {
            "claude-sonnet"
        };
        g_composer.toast_msg.clear();
        append128(g_composer.toast_msg, kui::tr(ui, "Sent prompt", "已发送指令"));
        append128(g_composer.toast_msg, " · ");
        append128(g_composer.toast_msg, m_id);
        g_composer.toast_at = now;
        draft_non_empty = false;
    }

    // Settle simulated Unrestricted elevation handshake (1.1s).
    var requesting_access = false;
    if g_composer.appr_req_since >= 0.0 {
        if rm || (now - g_composer.appr_req_since) >= 1.1 {
            g_composer.appr_req_since = -1.0;
            g_composer.appr_mode = ComposerApprovalMode.Unrestricted;
        } else {
            requesting_access = true;
            ui.request_animation_frame();
        }
    }

    let recording = g_composer.recording_since >= 0.0;
    if recording && !rm { ui.request_animation_frame(); }
    let show_toast = (now - g_composer.toast_at) < 2.4 && g_composer.toast_at > 0.0 && g_composer.toast_msg.len > 0;
    if show_toast && !rm { ui.request_animation_frame(); }

    // 3. Build optional Popover above tray.
    let has_popover = g_composer.open_menu != OpenMenu.None;
    var popover_row = kui_ui::div(ui).w_full().mb(8.0).flex_row();
    if g_composer.open_menu == OpenMenu.Model || g_composer.open_menu == OpenMenu.Apps {
        popover_row = popover_row.justify_end();
    }
    if has_popover {
        var panel = kui_ui::div(ui)
            .w(276.0)
            .p(5.0)
            .rounded(11.0)
            .bg(if p.dark { kui_ui::rgb(0x202024) } else { kui_ui::rgb(0xffffff) })
            .border_1()
            .border_color(p.line_strong)
            .shadow_lg()
            .flex_col()
            .gap(2.0);

        match g_composer.open_menu {
            .Model => {
                panel = panel.child(
                    kui_ui::text_el(ui, kui::tr(ui, "SELECT MODEL", "选择模型"))
                        .px_pad(8.0).py_pad(4.0).text_size(11.0).font_semibold().text_color(p.muted)
                );
                for mi in 0..models.len {
                    let m = models[mi];
                    let sel = mi == g_composer.active_model_idx;
                    let meid = kui_ui::eid_index(opt_model_base, mi);
                    var row = kui_ui::div(ui)
                        .id_u64(meid)
                        .role(kgpui::Role.ListBoxOption)
                        .aria_label(m.name)
                        .tab_index(0)
                        .px_pad(8.0).py_pad(6.0).rounded(7.0)
                        .bg(if sel { p.select } else { kgpui::transparent_black() })
                        .hover_bg(p.hover).cursor_pointer()
                        .flex_row().items_center().gap(9.0)
                        .child(render_model_artwork(ui, m.provider, 16.0))
                        .child(
                            kui_ui::div(ui).flex_1().min_w(0.0).flex_col()
                                .child(kui_ui::text_el(ui, m.name).text_size(12.5).font_medium().text_color(p.strong))
                                .child(kui_ui::text_el(ui, m.description).text_size(11.5).text_color(p.muted).truncate())
                        );
                    if sel { row = row.child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.blue)); }
                    panel = panel.child(row);
                }
            },
            .Approval => {
                let descs: (const u8[:])[3] = [
                    kui::tr(ui, "Ask before running external tools", "执行外部工具前确认"),
                    kui::tr(ui, "Auto-apply file edits, ask on network", "自动写入代码，联网前询问"),
                    kui::tr(ui, "Run commands & tools without prompts", "无需确认直接自主执行"),
                ];
                let modes: ComposerApprovalMode[3] = [
                    ComposerApprovalMode.RequestApproval,
                    ComposerApprovalMode.ApproveEdits,
                    ComposerApprovalMode.Unrestricted,
                ];
                for ai in 0..3 {
                    let sel = modes[ai] == g_composer.appr_mode;
                    let aeid = kui_ui::eid_index(opt_appr_base, ai);
                    var row = kui_ui::div(ui)
                        .id_u64(aeid)
                        .role(kgpui::Role.ListBoxOption)
                        .aria_label(approval_label(ui, modes[ai]))
                        .tab_index(0)
                        .px_pad(8.0).py_pad(6.0).rounded(7.0)
                        .bg(if sel { p.select } else { kgpui::transparent_black() })
                        .hover_bg(p.hover).cursor_pointer()
                        .flex_row().items_center().justify_between().gap(8.0)
                        .child(
                            kui_ui::div(ui).flex_1().min_w(0.0).flex_col()
                                .child(
                                    kui_ui::text_el(ui, approval_label(ui, modes[ai]))
                                        .text_size(12.5).font_medium()
                                        .text_color(if ai == 2 { p.red_ink } else { p.strong })
                                )
                                .child(kui_ui::text_el(ui, descs[ai]).text_size(11.5).text_color(p.muted))
                        );
                    if sel { row = row.child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.blue)); }
                    panel = panel.child(row);
                }
                if !g_composer.pending_banner {
                    panel = panel.child(
                        kui_ui::div(ui).mt(3.0).pt(3.0).border_t_1().border_color(p.line)
                            .child(
                                kui_ui::div(ui)
                                    .id_u64(sim_tool_eid).role(kgpui::Role.Button)
                                    .aria_label(kui::tr(ui, "Simulate tool approval request", "模拟工具权限请求")).tab_index(0)
                                    .h(28.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                                    .flex_row().items_center().gap(6.0)
                                    .child(kui::pro_icon(ui, kui::ProIcon.Shield, 13.5, p.text))
                                    .child(
                                        kui_ui::text_el(ui, kui::tr(ui, "Simulate tool approval request", "模拟工具权限请求"))
                                            .text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap()
                                    )
                            )
                    );
                }
            },
            .Folder => {
                panel = panel.child(
                    kui_ui::text_el(ui, kui::tr(ui, "WORKSPACE FOLDER", "工作区目录"))
                        .px_pad(8.0).py_pad(4.0).text_size(11.0).font_semibold().text_color(p.muted)
                );
                for fi in 0..3 {
                    let sel = g_composer.active_folder_idx == fi;
                    let feid = kui_ui::eid_index(opt_folder_base, fi);
                    var row = kui_ui::div(ui)
                        .id_u64(feid).role(kgpui::Role.ListBoxOption).aria_label(default_folder(fi)).tab_index(0)
                        .h(30.0).px_pad(8.0).rounded(7.0)
                        .bg(if sel { p.select } else { kgpui::transparent_black() })
                        .hover_bg(p.hover).cursor_pointer()
                        .flex_row().items_center().gap(8.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Folder, 14.0, p.blue))
                        .child(kui_ui::text_el(ui, default_folder(fi)).flex_1().truncate().text_size(12.5).text_color(p.strong));
                    if sel { row = row.child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.blue)); }
                    panel = panel.child(row);
                }
            },
            .Apps => {
                panel = panel.child(
                    kui_ui::text_el(ui, kui::tr(ui, "CONNECTED APPS", "已连接的工具应用"))
                        .px_pad(8.0).py_pad(4.0).text_size(11.0).font_semibold().text_color(p.muted)
                );
                let sw_names: (const u8[:])[5] = ["cc_sw_0", "cc_sw_1", "cc_sw_2", "cc_sw_3", "cc_sw_4"];
                for ai in 0..apps.len {
                    let row_eid = kui_ui::eid_index(opt_app_base, ai);
                    var connected = ((g_composer.apps_mask >> ai) & 1) != 0;
                    let sw_el, sw_chg = kui::pro_switch(ui, sw_names[ai], connected);
                    if sw_chg {
                        g_composer.apps_mask = g_composer.apps_mask ^ (1 << ai);
                    }
                    panel = panel.child(
                        kui_ui::div(ui)
                            .id_u64(row_eid)
                            .h(34.0).px_pad(8.0).rounded(7.0).hover_bg(p.hover).cursor_pointer()
                            .flex_row().items_center().justify_between().gap(8.0)
                            .child(
                                kui_ui::div(ui).flex_row().items_center().gap(8.0)
                                    .child(kui::pro_app_tile(ui, apps[ai].id, 18.0))
                                    .child(kui_ui::text_el(ui, apps[ai].name).text_size(12.5).font_medium().text_color(p.strong))
                            )
                            .child(sw_el)
                    );
                }
            },
            .None => {},
        }
        popover_row = popover_row.child(panel);
    }

    // 4. Optional inline Tool Approval Banner.
    var approval_banner = kui_ui::div(ui).w_full().px_pad(10.0).pt(8.0).pb(6.0).flex_col().gap(5.0);
    if g_composer.pending_banner {
        approval_banner = approval_banner.child(
            kui_ui::div(ui)
                .flex_row().flex_wrap().items_center().justify_between().gap(8.0)
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(8.0)
                        .child(kui::pro_app_tile(ui, req_approval.app, 18.0))
                        .child(kui_ui::text_el(ui, req_approval.summary).flex_1().min_w(0.0).truncate().text_size(12.0).font_medium().text_color(p.ink))
                )
                .child(
                    kui_ui::div(ui).flex_none().flex_row().items_center().gap(5.0)
                        .child(
                            kui_ui::div(ui)
                                .id_u64(inspect_eid).role(kgpui::Role.Button).tab_index(0)
                                .h(26.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                                .flex_row().items_center()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Inspect", "查看参数")).text_size(12.0).font_medium().text_color(p.text).whitespace_nowrap())
                        )
                        .child(
                            kui_ui::div(ui)
                                .id_u64(deny_eid).role(kgpui::Role.Button).tab_index(0)
                                .h(26.0).px_pad(9.0).rounded(6.0).bg(p.card).hover_bg(p.hover).border_1().border_color(p.line_strong).cursor_pointer()
                                .flex_row().items_center()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Deny", "拒绝")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                        )
                        .child(
                            kui_ui::div(ui)
                                .id_u64(allow_eid).role(kgpui::Role.Button).tab_index(0)
                                .h(26.0).px_pad(9.0).rounded(6.0).bg(p.primary).cursor_pointer()
                                .flex_row().items_center().gap(4.0)
                                .child(kui::pro_icon(ui, kui::ProIcon.Check, 12.0, p.on_primary))
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Allow", "允许执行")).text_size(12.0).font_medium().text_color(p.on_primary).whitespace_nowrap())
                        )
                )
        );
        if g_composer.inspect_open {
            approval_banner = approval_banner.child(
                kui_ui::div(ui)
                    .px_pad(8.0).py_pad(5.0).rounded(6.0).bg(p.card).border_1().border_color(p.line)
                    .child(kui_ui::text_el(ui, req_approval.payload).text_size(11.0).font_mono().text_color(p.text))
            );
        }
    }

    // 5. Write card.
    var write_card = kui_ui::div(ui)
        .w_full().p(14.0).pb(10.0).rounded(15.0).bg(p.card).border_1().border_color(p.line).shadow_sm().flex_col();

    if g_composer.attach_mask != 0 {
        var chips = kui_ui::div(ui).pb(8.0).flex_row().flex_wrap().items_center().gap(6.0);
        for ai in 0..4 {
            if ((g_composer.attach_mask >> ai) & 1) != 0 {
                let att = sample_attachment(ai);
                let rmeid = kui_ui::eid_index(rm_base_eid, ai);
                chips = chips.child(
                    kui_ui::div(ui)
                        .h(26.0).pl(7.0).pr(5.0).flex_none().rounded(7.0).bg(p.subtle).border_1().border_color(p.line)
                        .flex_row().items_center().gap(5.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.PageDoc, 13.0, p.blue))
                        .child(kui_ui::text_el(ui, att.name).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, att.size_label).text_size(11.0).text_color(p.faint).whitespace_nowrap())
                        .child(
                            kui_ui::div(ui)
                                .id_u64(rmeid).role(kgpui::Role.Button).aria_label("Remove attachment").tab_index(0)
                                .size(18.0).rounded(4.0).hover_bg(p.hover).cursor_pointer()
                                .flex_row().items_center().justify_center()
                                .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.muted))
                        )
                );
            }
        }
        write_card = write_card.child(chips);
    }

    if recording {
        let elapsed = if rm { 99.0 } else { (now - g_composer.recording_since) as f32 };
        let conf, trail = split_dictation(elapsed);
        var dict_area = kui_ui::div(ui).min_h(44.0).px_pad(4.0).flex_row().flex_wrap().items_start().gap_x(4.0);
        if conf.len > 0 { dict_area = dict_area.child(kui_ui::text_el(ui, conf).text_size(13.0).line_height(20.0).text_color(p.strong)); }
        if trail.len > 0 { dict_area = dict_area.child(kui_ui::text_el(ui, trail).text_size(13.0).line_height(20.0).text_color(p.muted)); }
        write_card = write_card.child(dict_area);
    } else {
        write_card = write_card.child(kui_ui::div(ui).min_h(44.0).px_pad(4.0).w_full().child(ed_el));
    }

    let is_unrestricted = g_composer.appr_mode == ComposerApprovalMode.Unrestricted;
    let appr_fg = if is_unrestricted { p.red_ink } else { p.text };
    let appr_open = g_composer.open_menu == OpenMenu.Approval;
    var appr_btn = kui_ui::div(ui)
        .id_u64(appr_eid).role(kgpui::Role.Button).aria_label(approval_label(ui, g_composer.appr_mode)).tab_index(0)
        .h(28.0).px_pad(8.0).flex_none().rounded(8.0)
        .bg(if appr_open { if is_unrestricted { p.red_soft } else { p.hover } } else { kgpui::transparent_black() })
        .hover_bg(if is_unrestricted { p.red_soft } else { p.hover })
        .cursor_pointer().focus_ring(p.focus)
        .flex_row().items_center().gap(6.0)
        .child(kui::pro_svg(ui, SVG_HAND_PALM, 14.0, 24.0, appr_fg));
    if !compact {
        let lbl: const u8[:] = if requesting_access {
            kui::tr(ui, "Requesting access…", "正在请求权限…")
        } else {
            approval_label(ui, g_composer.appr_mode)
        };
        appr_btn = appr_btn.child(
            kui_ui::text_el(ui, lbl)
                .text_size(12.5)
                .text_color(if requesting_access { p.strong } else { appr_fg })
                .whitespace_nowrap()
        );
    }

    let left_tools = kui_ui::div(ui)
        .flex_row().items_center().gap(4.0).min_w(0.0)
        .child(
            kui_ui::div(ui)
                .id_u64(attach_eid).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Add attachment", "添加附件")).tab_index(0)
                .size(28.0).flex_none().rounded(7.0).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.Plus, 14.5, p.muted))
        )
        .child(appr_btn);

    let right_tools = if recording {
        let t = (now - g_composer.recording_since) as f32;
        var waveform = kui_ui::div(ui).mr(4.0).h(22.0).flex_row().items_center().gap(3.0);
        for wi in 0..14 {
            let bar_h: f32 = if rm {
                6.0 + ((wi * 5) % 10)
            } else {
                let wave = sin(t * 6.8 + wi * 0.62) * 0.5 + 0.5;
                let env = sin((wi / 13.0) * 3.14159265);
                (4.0 + 13.0 * wave * (0.35 + 0.65 * env)) as f32
            };
            waveform = waveform.child(kui_ui::div(ui).w(2.5).h(bar_h).rounded(1.25).bg(p.blue));
        }
        kui_ui::div(ui)
            .flex_none().flex_row().items_center().gap(6.0)
            .child(waveform)
            .child(
                kui_ui::div(ui)
                    .id_u64(v_discard_eid).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Discard recording", "放弃录音")).tab_index(0)
                    .size(28.0).flex_none().rounded(7.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Close, 14.0, p.muted))
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(v_commit_eid).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Use recording", "使用语音转写")).tab_index(0)
                    .size(28.0).flex_none().rounded(8.0).bg(p.primary).cursor_pointer()
                    .flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 15.0, p.on_primary))
            )
    } else {
        let cur_m = models[g_composer.active_model_idx % models.len];
        let is_auto = g_composer.active_model_idx == 4;
        let model_open = g_composer.open_menu == OpenMenu.Model;
        var m_btn = kui_ui::div(ui)
            .id_u64(model_eid).role(kgpui::Role.Button).aria_label(cur_m.name).tab_index(0)
            .h(28.0).pl(8.0).pr(6.0).flex_none().rounded(8.0)
            .bg(if model_open { p.hover } else { kgpui::transparent_black() })
            .hover_bg(p.hover).cursor_pointer().focus_ring(p.focus)
            .flex_row().items_center().gap(5.0);
        if !is_auto { m_btn = m_btn.child(render_model_artwork(ui, cur_m.provider, 14.0)); }
        m_btn = m_btn
            .child(kui_ui::text_el(ui, cur_m.name).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
            .child(kui::pro_icon(ui, if model_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 13.0, p.muted));

        let send_rest_bg = if p.dark { kui_ui::rgb(0x27272b) } else { kui_ui::rgb(0xf2f2f4) };
        let send_bg = if draft_non_empty { p.primary } else { send_rest_bg };
        let send_fg = if draft_non_empty { p.on_primary } else { p.muted };

        kui_ui::div(ui)
            .flex_none().flex_row().items_center().gap(4.0)
            .child(m_btn)
            .child(
                kui_ui::div(ui)
                    .id_u64(voice_eid).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Voice input", "语音输入")).tab_index(0)
                    .size(28.0).flex_none().rounded(7.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Mic, 14.5, p.muted))
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(send_eid).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Send message", "发送消息")).tab_index(0)
                    .ml(2.0).size(28.0).flex_none().rounded(8.0)
                    .bg(send_bg)
                    .border_1().border_color(if draft_non_empty { kgpui::transparent_black() } else { p.line })
                    .cursor_pointer().focus_ring(p.focus)
                    .flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 15.0, send_fg))
            )
    };

    write_card = write_card.child(
        kui_ui::div(ui).mt(12.0).flex_row().items_center().justify_between().gap(8.0)
            .child(left_tools)
            .child(right_tools)
    );

    // 6. Bottom Tray Footer.
    let folder_lbl: const u8[:] = if g_composer.active_folder_idx >= 0 && g_composer.active_folder_idx < 3 {
        default_folder(g_composer.active_folder_idx)
    } else {
        kui::tr(ui, "Work in a folder", "选择工作目录")
    };
    var app_marks = kui_ui::div(ui).flex_row().items_center().gap(5.0);
    var shown_apps: i64 = 0;
    for ai in 0..apps.len {
        if ((g_composer.apps_mask >> ai) & 1) != 0 && shown_apps < 4 {
            let bm, ok = kui::infer_app_brand(apps[ai].id);
            if ok {
                app_marks = app_marks.child(kui::brand_mark_el(ui, bm, 13.5, p.ink));
            } else {
                app_marks = app_marks.child(kui::pro_app_tile(ui, apps[ai].id, 14.0));
            }
            shown_apps += 1;
        }
    }

    var apps_btn = kui_ui::div(ui)
        .id_u64(apps_eid).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Connect apps", "连接应用")).tab_index(0)
        .h(26.0).px_pad(8.0).flex_none().rounded(8.0)
        .bg(if g_composer.open_menu == OpenMenu.Apps { p.hover } else { kgpui::transparent_black() })
        .hover_bg(p.hover).cursor_pointer().focus_ring(p.focus)
        .flex_row().items_center().gap(7.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Connect apps", "连接应用")).text_size(12.5).text_color(p.muted).whitespace_nowrap());
    if shown_apps > 0 { apps_btn = apps_btn.child(app_marks); }

    let tray_footer = kui_ui::div(ui)
        .h(34.0).px_pad(8.0).flex_row().items_center().justify_between().gap(8.0)
        .child(
            kui_ui::div(ui)
                .id_u64(folder_eid).role(kgpui::Role.Button).aria_label(folder_lbl).tab_index(0)
                .h(26.0).px_pad(8.0).min_w(0.0).rounded(8.0)
                .bg(if g_composer.open_menu == OpenMenu.Folder { p.hover } else { kgpui::transparent_black() })
                .hover_bg(p.hover).cursor_pointer().focus_ring(p.focus)
                .flex_row().items_center().gap(6.0)
                .child(kui::pro_svg(ui, SVG_BLUE_FOLDER, 14.0, 12.0, kui_ui::rgb(0x0099ff)))
                .child(
                    kui_ui::text_el(ui, folder_lbl)
                        .truncate().text_size(12.5)
                        .text_color(if g_composer.active_folder_idx >= 0 { p.ink } else { p.muted })
                        .whitespace_nowrap()
                )
        )
        .child(apps_btn);

    let outer_tray_bg = if p.dark { kui_ui::rgb(0x161618) } else { kui_ui::rgb(0xf4f4f5) };
    var outer_tray = kui_ui::div(ui)
        .w_full().p(3.0).rounded(18.0).bg(outer_tray_bg).border_1().border_color(p.line).shadow_md().flex_col();
    if g_composer.pending_banner { outer_tray = outer_tray.child(approval_banner); }
    outer_tray = outer_tray.child(write_card).child(tray_footer);

    var container = kui_ui::div(ui).w_full().max_w(620.0).flex_col();
    if has_popover { container = container.child(popover_row); }
    container = container.child(outer_tray);

    var root = kui_ui::div(ui)
        .id_u64(base_eid)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Message composer", "消息输入框"))
        .w_full().min_w(0.0).p(if compact { 12.0 } else { 16.0 })
        .flex_col().items_center().gap(10.0)
        .child(container);

    if show_toast { root = root.child(kui::pro_toast_banner(ui, g_composer.toast_msg, p.blue)); }
    root
}
