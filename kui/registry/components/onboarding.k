// OnboardingScreen — Guided workspace onboarding screen with setup checklist,
// workspace configuration, tool connections, team invites, and starter agents.
// Faithful pure-K source-to-source port of KUI registry/src/components/onboarding.rs.

namespace kui_onboarding;

import std;
import math;
import engine.color;
import engine.geom;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.editor;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;
import components.app_shell;

let NOTION_SVG: const u8[:] = "<path d=\"M4.459 4.208c.746.606 1.026.56 2.428.466l13.215-.793c.28 0 .047-.28-.046-.326L17.86 1.968c-.42-.326-.981-.7-2.055-.607L3.01 2.295c-.466.046-.56.28-.374.466zm.793 3.08v13.904c0 .747.373 1.027 1.214.98l14.523-.84c.841-.046.935-.56.935-1.167V6.354c0-.606-.233-.933-.748-.887l-15.177.887c-.56.047-.747.327-.747.933zm14.337.745c.093.42 0 .84-.42.888l-.7.14v10.264c-.608.327-1.168.514-1.635.514-.748 0-.935-.234-1.495-.933l-4.577-7.186v6.952L12.21 19s0 .84-1.168.84l-3.222.186c-.093-.186 0-.653.327-.746l.84-.233V9.854L7.822 9.76c-.094-.42.14-1.026.793-1.073l3.456-.233 4.764 7.279v-6.44l-1.215-.139c-.093-.514.28-.887.747-.933zM1.936 1.035l13.31-.98c1.634-.14 2.055-.047 3.082.7l4.249 2.986c.7.513.934.653.934 1.213v16.378c0 1.026-.373 1.634-1.68 1.726l-15.458.934c-.98.047-1.448-.093-1.962-.747l-3.129-4.06c-.56-.747-.793-1.306-.793-1.96V2.667c0-.839.374-1.54 1.447-1.632z\" fill=\"currentColor\"></path>";
let LINEAR_SVG: const u8[:] = "<path d=\"M2.886 4.18A11.982 11.982 0 0 1 11.99 0C18.624 0 24 5.376 24 12.009c0 3.64-1.62 6.903-4.18 9.105L2.887 4.18ZM1.817 5.626l16.556 16.556c-.524.33-1.075.62-1.65.866L.951 7.277c.247-.575.537-1.126.866-1.65ZM.322 9.163l14.515 14.515c-.71.172-1.443.282-2.195.322L0 11.358a12 12 0 0 1 .322-2.195Zm-.17 4.862 9.823 9.824a12.02 12.02 0 0 1-9.824-9.824Z\" fill=\"currentColor\"></path>";
let HEADSET_SVG: const u8[:] = "<path d=\"M17 10.8045C17 10.4588 17 10.286 17.052 10.132C17.2032 9.68444 17.6018 9.51076 18.0011 9.32888C18.45 9.12442 18.6744 9.02219 18.8968 9.0042C19.1493 8.98378 19.4022 9.03818 19.618 9.15929C19.9041 9.31984 20.1036 9.62493 20.3079 9.87302C21.2513 11.0188 21.7229 11.5918 21.8955 12.2236C22.0348 12.7334 22.0348 13.2666 21.8955 13.7764C21.6438 14.6979 20.8485 15.4704 20.2598 16.1854C19.9587 16.5511 19.8081 16.734 19.618 16.8407C19.4022 16.9618 19.1493 17.0162 18.8968 16.9958C18.6744 16.9778 18.45 16.8756 18.0011 16.6711C17.6018 16.4892 17.2032 16.3156 17.052 15.868C17 15.714 17 15.5412 17 15.1955V10.8045Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M7 10.8046C7 10.3694 6.98778 9.97821 6.63591 9.6722C6.50793 9.5609 6.33825 9.48361 5.99891 9.32905C5.55001 9.12458 5.32556 9.02235 5.10316 9.00436C4.43591 8.9504 4.07692 9.40581 3.69213 9.87318C2.74875 11.019 2.27706 11.5919 2.10446 12.2237C1.96518 12.7336 1.96518 13.2668 2.10446 13.7766C2.3562 14.6981 3.15152 15.4705 3.74021 16.1856C4.11129 16.6363 4.46577 17.0475 5.10316 16.996C5.32556 16.978 5.55001 16.8757 5.99891 16.6713C6.33825 16.5167 6.50793 16.4394 6.63591 16.3281C6.98778 16.0221 7 15.631 7 15.1957V10.8046Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M5 9C5 5.68629 8.13401 3 12 3C15.866 3 19 5.68629 19 9\" stroke=\"currentColor\" stroke-linecap=\"square\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M19 17V17.8C19 19.5673 17.2091 21 15 21H13\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let BOLD_CHECK_SVG: const u8[:] = "<path d=\"M5 14L8.5 17.5L19 6.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"2.6\"></path>";

enum OnboardingStep {
    Workspace,
    Tools,
    InviteTeam,
    FirstAgent,
}

enum OnboardingStepState {
    Todo,
    Current,
    Done,
    Skipped,
}

enum TeamSize {
    Solo,
    Small,
    Medium,
    Large,
}

enum InviteRole {
    Member,
    Admin,
    Viewer,
}

struct ToolSpec {
    id: const u8[:],
    name: const u8[:],
    desc_en: const u8[:],
    desc_zh: const u8[:],
}

struct AgentTemplateSpec {
    id: const u8[:],
    name_en: const u8[:],
    name_zh: const u8[:],
    desc_en: const u8[:],
    desc_zh: const u8[:],
    meta_en: const u8[:],
    meta_zh: const u8[:],
    icon: kui::ProIcon,
}

struct State {
    id_str: const u8[:],
    active_nav: i64 = 0,
    sidebar_open: bool = true,
    empty: bool = false,
    step_idx: i64 = 1,          // 0=Workspace, 1=Tools (default), 2=InviteTeam, 3=FirstAgent
    s0: i64 = 2,                // 0=Todo, 1=Current, 2=Done, 3=Skipped
    s1: i64 = 1,
    s2: i64 = 0,
    s3: i64 = 0,
    completed: bool = false,
    team_size: i64 = 1,         // 0=Solo, 1=Small, 2=Medium, 3=Large
    tools_mask: i64 = 1,        // bit 0..5 (Slack starts connected)
    invite_role: i64 = 0,       // 0=Member, 1=Admin, 2=Viewer
    role_menu_open: bool = false,
    invite_count: i64 = 1,      // 0..6
    invite_err: bool = false,
    slug_customized: bool = false,
    selected_template: i64 = 0, // 0=support-triage, 1=research-brief, 2=meeting-prep
    toast_kind: i64 = 0,        // 0=none, 1=copied link, 2=booked call, 3=navigated
    toast_ts: f32 = 0.0,
}

fn new(id_name: const u8[:] = "onboarding") -> State {
    State {
        id_str: id_name,
        active_nav: 0,
        sidebar_open: true,
        empty: false,
        step_idx: 1,
        s0: 2,
        s1: 1,
        s2: 0,
        s3: 0,
        completed: false,
        team_size: 1,
        tools_mask: 1,
        invite_role: 0,
        role_menu_open: false,
        invite_count: 1,
        invite_err: false,
        slug_customized: false,
        selected_template: 0,
        toast_kind: 0,
        toast_ts: 0.0,
    }
}

fn tool_at(idx: i64) -> ToolSpec {
    if idx == 0 {
        return ToolSpec {
            id: "slack",
            name: "Slack",
            desc_en: "Ask your agents from any channel and get their reports there.",
            desc_zh: "在任意频道向智能体提问并直接接收汇报。",
        };
    }
    if idx == 1 {
        return ToolSpec {
            id: "notion",
            name: "Notion",
            desc_en: "Search pages while you chat and save answers as docs.",
            desc_zh: "对话时检索页面并将回答保存为文档。",
        };
    }
    if idx == 2 {
        return ToolSpec {
            id: "google-drive",
            name: "Google Drive",
            desc_en: "Pick files from Drive and let agents read them for context.",
            desc_zh: "从云端硬盘选择文件，供智能体读取上下文。",
        };
    }
    if idx == 3 {
        return ToolSpec {
            id: "hubspot",
            name: "HubSpot",
            desc_en: "Look up contacts and deals, and log what agents find.",
            desc_zh: "查询联系人与商机，并自动记录跟进结果。",
        };
    }
    if idx == 4 {
        return ToolSpec {
            id: "linear",
            name: "Linear",
            desc_en: "Turn requests from chat into issues and follow them to release.",
            desc_zh: "将对话需求转为工单并持续追踪至发布。",
        };
    }
    ToolSpec {
        id: "google-calendar",
        name: "Google Calendar",
        desc_en: "Schedule agent runs and prepare briefs before meetings.",
        desc_zh: "按日程触发智能体并在会前准备简报。",
    }
}

fn template_at(idx: i64) -> AgentTemplateSpec {
    if idx == 0 {
        return AgentTemplateSpec {
            id: "support-triage",
            name_en: "Support triage",
            name_zh: "工单分诊助手",
            desc_en: "Drafts replies, tags urgency, and routes billing questions.",
            desc_zh: "起草回复、标记紧急度并路由账单咨询。",
            meta_en: "Uses Slack · Notion",
            meta_zh: "使用 Slack · Notion",
            icon: kui::ProIcon.Inbox,
        };
    }
    if idx == 1 {
        return AgentTemplateSpec {
            id: "research-brief",
            name_en: "Research brief",
            name_zh: "研究简报助手",
            desc_en: "Summarizes company news, docs, and competitor changes.",
            desc_zh: "汇总行业动态、内部文档与同行变化。",
            meta_en: "Uses Drive · Notion",
            meta_zh: "使用 Drive · Notion",
            icon: kui::ProIcon.Globe,
        };
    }
    AgentTemplateSpec {
        id: "meeting-prep",
        name_en: "Meeting prep",
        name_zh: "会前准备助手",
        desc_en: "Sends attendee context and open action items before calls.",
        desc_zh: "通话前自动推送参会背景与待办事项。",
        meta_en: "Uses Calendar · HubSpot",
        meta_zh: "使用 Calendar · HubSpot",
        icon: kui::ProIcon.Calendar,
    }
}

fn team_size_label(ui: kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "Just me", "仅自己"); }
    if idx == 1 { return kui::tr(ui, "2–10 people", "2–10 人"); }
    if idx == 2 { return kui::tr(ui, "11–50 people", "11–50 人"); }
    kui::tr(ui, "50+ people", "50 人以上")
}

fn invite_role_label(ui: kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "Member", "成员"); }
    if idx == 1 { return kui::tr(ui, "Admin", "管理员"); }
    kui::tr(ui, "Viewer", "访客")
}

fn is_ascii_alnum(b: u8) -> bool {
    (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9')
}

fn to_ascii_lower(b: u8) -> u8 {
    if b >= 'A' && b <= 'Z' { return b + 32; }
    b
}

fn workspace_slug_buf(raw: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    var prev_dash = false;
    for i in 0..raw.len {
        let ch = raw[i];
        if is_ascii_alnum(ch) {
            if out.len < 64 { out.push(to_ascii_lower(ch)); }
            prev_dash = false;
        } else if (ch == ' ' || ch == '\t' || ch == '-' || ch == '_') && out.len > 0 && !prev_dash {
            if out.len < 64 { out.push('-'); }
            prev_dash = true;
        }
    }
    while out.len > 0 && out[out.len - 1] == '-' {
        out.resize(out.len - 1);
    }
    if out.len == 0 {
        out.append("workspace");
    }
    out
}

fn is_valid_email(raw: const u8[:]) -> bool {
    var s_lo: i64 = 0;
    var s_hi: i64 = raw.len;
    while s_lo < s_hi && (raw[s_lo] == ' ' || raw[s_lo] == ',' || raw[s_lo] == ';') { s_lo += 1; }
    while s_hi > s_lo && (raw[s_hi - 1] == ' ' || raw[s_hi - 1] == ',' || raw[s_hi - 1] == ';') { s_hi -= 1; }
    if s_hi - s_lo < 5 { return false; }
    var at_pos: i64 = -1;
    for i in s_lo..s_hi {
        let c = raw[i];
        if c == ' ' || c == '\t' || c == '\n' { return false; }
        if c == '@' {
            if at_pos >= 0 { return false; }
            at_pos = i;
        }
    }
    if at_pos <= s_lo || at_pos >= s_hi - 3 { return false; }
    let d_lo = at_pos + 1;
    if raw[d_lo] == '.' || raw[s_hi - 1] == '.' { return false; }
    var has_dot = false;
    for i in d_lo..s_hi {
        if raw[i] == '.' { has_dot = true; }
    }
    has_dot
}

fn clean_email_buf(raw: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    var s_lo: i64 = 0;
    var s_hi: i64 = raw.len;
    while s_lo < s_hi && (raw[s_lo] == ' ' || raw[s_lo] == ',' || raw[s_lo] == ';') { s_lo += 1; }
    while s_hi > s_lo && (raw[s_hi - 1] == ' ' || raw[s_hi - 1] == ',' || raw[s_hi - 1] == ';') { s_hi -= 1; }
    for i in s_lo..s_hi {
        if out.len < 128 { out.push(to_ascii_lower(raw[i])); }
    }
    out
}

fn get_step_state(st: const State&, idx: i64) -> i64 {
    if !st.completed && st.step_idx == idx { return 1; }
    if idx == 0 { return st.s0; }
    if idx == 1 { return st.s1; }
    if idx == 2 { return st.s2; }
    st.s3
}

fn set_step_state(st: State&, idx: i64, val: i64) {
    if idx == 0 { st.s0 = val; }
    else if idx == 1 { st.s1 = val; }
    else if idx == 2 { st.s2 = val; }
    else { st.s3 = val; }
}

fn done_count(st: const State&) -> i64 {
    var c: i64 = 0;
    if st.s0 == 2 { c += 1; }
    if st.s1 == 2 { c += 1; }
    if st.s2 == 2 { c += 1; }
    if st.s3 == 2 { c += 1; }
    c
}

fn connected_tool_count(mask: i64) -> i64 {
    var c: i64 = 0;
    for i in 0..6 {
        if ((mask >> (i as u32)) & 1) != 0 { c += 1; }
    }
    c
}

fn jump_to_step(st: State&, next_idx: i64) {
    if !st.completed && st.step_idx == next_idx { return; }
    if !st.completed && get_step_state(st, st.step_idx) == 1 {
        set_step_state(st, st.step_idx, 0);
    }
    st.completed = false;
    st.role_menu_open = false;
    st.step_idx = next_idx;
    if get_step_state(st, next_idx) != 2 {
        set_step_state(st, next_idx, 1);
    }
}

fn advance_step(st: State&) {
    if st.completed { return; }
    let idx = st.step_idx;
    set_step_state(st, idx, 2);
    st.role_menu_open = false;
    if idx + 1 < 4 {
        st.step_idx = idx + 1;
        if get_step_state(st, idx + 1) != 2 {
            set_step_state(st, idx + 1, 1);
        }
    } else {
        st.completed = true;
    }
}

fn skip_current_step(st: State&) {
    if st.completed { return; }
    let idx = st.step_idx;
    if get_step_state(st, idx) != 2 {
        set_step_state(st, idx, 3);
    }
    st.role_menu_open = false;
    if idx + 1 < 4 {
        st.step_idx = idx + 1;
        if get_step_state(st, idx + 1) != 2 {
            set_step_state(st, idx + 1, 1);
        }
    } else {
        st.completed = true;
    }
}

fn previous_step(st: State&) {
    if st.completed {
        st.completed = false;
        st.step_idx = 3;
        return;
    }
    let idx = st.step_idx;
    if idx == 0 { return; }
    if get_step_state(st, idx) == 1 {
        set_step_state(st, idx, 0);
    }
    st.step_idx = idx - 1;
    st.role_menu_open = false;
}

fn render_tool_logo(ui: kui_ui::Ui&, tool_name: const u8[:], p: kui::ProPalette) -> kui_ui::El {
    let mono_ink = if p.dark { p.ink } else { kui_ui::rgb(0x171717) };
    let inner = if tool_name == "Notion" {
        kui::pro_svg(ui, NOTION_SVG, 15.0, 24.0, mono_ink)
    } else if tool_name == "Linear" {
        kui::pro_svg(ui, LINEAR_SVG, 15.0, 24.0, kui_ui::rgb(0x5e6ad2))
    } else {
        return kui::pro_app_tile(ui, tool_name, 28.0);
    };
    let border_c = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.10) };
    kui_ui::div(ui)
        .w(28.0).h(28.0).flex_none().rounded(8.0)
        .bg(p.logo_tile).border_1().border_color(border_c)
        .flex_row().items_center().justify_center()
        .child(inner)
}

fn render_inline_editor(ed: const kui::Editor&, ui: kui_ui::Ui&, p: kui::ProPalette, text_c: kgpui::Hsla) -> kui_ui::El {
    let focused = ui.is_focused(ed.id);
    let val = ed.text_value();
    let empty = val.len == 0;
    let shown = if empty { ed.placeholder } else { val };
    var box = kui_ui::div(ui)
        .id_u64(ed.id)
        .role(kgpui::Role.TextInput)
        .tab_index(0)
        .w_full().h_full().cursor_text()
        .flex_row().items_center().overflow_hidden()
        .child(kui_ui::text_el(ui, shown).text_size(13.0).text_color(if empty { p.faint } else { text_c }).whitespace_nowrap());
    if focused {
        box = box.child(kui_ui::div(ui).w(1.5).h(15.0).ml(1.0).flex_none().bg(p.ink));
    }
    box
}

fn render_step_head(ui: kui_ui::Ui&, step_num: i64, title: const u8[:], subtitle: const u8[:], mobile: bool, p: kui::ProPalette) -> kui_ui::El {
    let is_zh = kui::tr(ui, "en", "zh") == "zh";
    let kicker = if is_zh {
        if step_num == 1 { "第 1 步，共 4 步" } else if step_num == 2 { "第 2 步，共 4 步" } else if step_num == 3 { "第 3 步，共 4 步" } else { "第 4 步，共 4 步" }
    } else {
        if step_num == 1 { "Step 1 of 4" } else if step_num == 2 { "Step 2 of 4" } else if step_num == 3 { "Step 3 of 4" } else { "Step 4 of 4" }
    };
    kui_ui::div(ui)
        .mb(20.0).flex_col()
        .child(kui_ui::text_el(ui, kicker).text_size(12.0).line_height(16.0).font_medium().text_color(p.muted))
        .child(
            kui_ui::div(ui).mt(6.0)
                .child(kui_ui::text_el(ui, title).text_size(if mobile { 20.0 } else { 22.0 }).line_height(if mobile { 26.0 } else { 30.0 }).font_medium().text_color(p.strong))
        )
        .child(
            kui_ui::div(ui).mt(4.0)
                .child(kui_ui::text_el(ui, subtitle).text_size(13.0).line_height(20.0).text_color(p.muted))
        )
}

fn render_step_footer(st: State&, ui: kui_ui::Ui&, can_back: bool, primary_label: const u8[:], p: kui::ProPalette) -> kui_ui::El {
    let skip_id = kui_ui::eid_hash(str(st.id_str, "-skip-step"));
    let skip_hov = ui.is_hovered(skip_id);
    if ui.was_clicked(skip_id) {
        skip_current_step(st);
    }
    let skip_btn = kui_ui::div(ui)
        .id_u64(skip_id).py_pad(4.0).rounded(6.0).cursor_pointer().whitespace_nowrap()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Skip for now", "暂时跳过")).text_size(13.0).text_color(if skip_hov { p.ink } else { p.muted }));

    var right_row = kui_ui::div(ui).flex_row().items_center().gap(8.0);
    if can_back {
        let back_id = kui_ui::eid_hash(str(st.id_str, "-step-back"));
        let back_hov = ui.is_hovered(back_id);
        if ui.was_clicked(back_id) {
            previous_step(st);
        }
        right_row = right_row.child(
            kui_ui::div(ui)
                .id_u64(back_id).h(28.0).pl(8.0).pr(10.0).rounded(6.0)
                .bg(if back_hov { p.hover } else { p.card })
                .border_1().border_color(if back_hov { p.line_strong } else { p.line })
                .cursor_pointer().flex_row().items_center().gap(5.0).whitespace_nowrap()
                .child(kui::pro_icon(ui, kui::ProIcon.ChevronLeft, 14.0, p.muted))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Back", "上一步")).text_size(13.0).font_medium().text_color(p.ink))
        );
    }

    let next_id = kui_ui::eid_hash(str(st.id_str, "-step-continue"));
    let next_hov = ui.is_hovered(next_id);
    if ui.was_clicked(next_id) {
        advance_step(st);
    }
    right_row = right_row.child(
        kui_ui::div(ui)
            .id_u64(next_id).h(28.0).pl(10.0).pr(8.0).rounded(6.0)
            .bg(if next_hov { p.primary.opacity(0.88) } else { p.primary })
            .cursor_pointer().flex_row().items_center().gap(5.0).whitespace_nowrap()
            .child(kui_ui::text_el(ui, primary_label).text_size(13.0).font_medium().text_color(p.on_primary))
            .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 14.0, p.on_primary))
    );

    kui_ui::div(ui)
        .w_full().mt(24.0).flex_row().items_center().justify_between().gap(12.0)
        .child(skip_btn)
        .child(right_row)
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let now_s = kui_ui::now_secs() as f32;
    let is_zh = kui::tr(ui, "en", "zh") == "zh";

    let ws_text_id = kui_ui::eid_hash(str(st.id_str, "-ws-text"));
    let slug_text_id = kui_ui::eid_hash(str(st.id_str, "-slug-text"));
    let inv_draft_id = kui_ui::eid_hash(str(st.id_str, "-inv-draft"));

    let ws_raw = ui.read_text_state(ws_text_id, "Acme");
    let ws_display: const u8[:] = if ws_raw.len > 0 { ws_raw } else { "Acme" };
    let slug_raw = ui.read_text_state(slug_text_id, "acme");
    let slug_display: const u8[:] = if slug_raw.len > 0 { slug_raw } else { "acme" };

    // Up to 6 stored invites (slot 0 defaults to "jamie@acme.com")
    let inv0_id = kui_ui::eid_hash(str(st.id_str, "-inv-0"));
    let inv1_id = kui_ui::eid_hash(str(st.id_str, "-inv-1"));
    let inv2_id = kui_ui::eid_hash(str(st.id_str, "-inv-2"));
    let inv3_id = kui_ui::eid_hash(str(st.id_str, "-inv-3"));
    let inv4_id = kui_ui::eid_hash(str(st.id_str, "-inv-4"));
    let inv5_id = kui_ui::eid_hash(str(st.id_str, "-inv-5"));
    let inv_ids: u64[6] = [inv0_id, inv1_id, inv2_id, inv3_id, inv4_id, inv5_id];
    let inv0_val = ui.read_text_state(inv0_id, "jamie@acme.com");
    let inv1_val = ui.read_text_state(inv1_id, "");
    let inv2_val = ui.read_text_state(inv2_id, "");
    let inv3_val = ui.read_text_state(inv3_id, "");
    let inv4_val = ui.read_text_state(inv4_id, "");
    let inv5_val = ui.read_text_state(inv5_id, "");
    let inv_vals: const u8[:][6] = [inv0_val, inv1_val, inv2_val, inv3_val, inv4_val, inv5_val];

    let win_w = ui.viewport_w;
    let main_w = win_w - (if st.sidebar_open { 224.0 } else { 0.0 });
    let stacked = main_w < 760.0;
    let mobile = main_w < 560.0;

    // Top sticky breadcrumb bar (`Home / Getting started`)
    let crumb_home_id = kui_ui::eid_hash(str(st.id_str, "-crumb-home"));
    let crumb_hov = ui.is_hovered(crumb_home_id);
    if ui.was_clicked(crumb_home_id) {
        st.active_nav = 0;
        st.toast_kind = 3;
        st.toast_ts = now_s;
    }

    var top_bar = kui_ui::div(ui)
        .w_full().h(48.0).flex_none().px_pad(20.0).bg(p.panel)
        .border_b_1().border_color(p.line_soft)
        .flex_row().items_center().justify_between()
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(8.0).whitespace_nowrap()
                .child(
                    kui_ui::div(ui).id_u64(crumb_home_id).rounded(4.0).cursor_pointer()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Home", "首页")).text_size(13.0).text_color(if crumb_hov { p.ink } else { p.muted }))
                )
                .child(kui_ui::text_el(ui, "/").text_size(13.0).text_color(p.faint))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Getting started", "快速开始")).text_size(13.0).font_medium().text_color(p.ink))
        );

    if !st.empty {
        let dismiss_id = kui_ui::eid_hash(str(st.id_str, "-dismiss-setup"));
        let dis_hov = ui.is_hovered(dismiss_id);
        if ui.was_clicked(dismiss_id) {
            st.empty = true;
        }
        top_bar = top_bar.child(
            kui_ui::div(ui)
                .id_u64(dismiss_id).px_pad(8.0).h(26.0).rounded(6.0)
                .bg(if dis_hov { p.hover } else { kgpui::transparent_black() })
                .cursor_pointer().flex_row().items_center().whitespace_nowrap()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Dismiss", "关闭向导")).text_size(12.0).text_color(if dis_hov { p.ink } else { p.faint }))
        );
    }

    var body = kui_ui::div(ui).w_full().flex_col();

    if st.empty {
        let resume_id = kui_ui::eid_hash(str(st.id_str, "-restart-onboarding"));
        let resume_el, resume_clicked = kui::pro_btn(ui, str(st.id_str, "-resume-btn"), kui::tr(ui, "Resume setup", "继续配置"), kui::ProBtnStyle.Primary, 32.0);
        if resume_clicked || ui.was_clicked(resume_id) {
            st.empty = false;
        }
        body = body.pt(48.0).items_center().gap(16.0)
            .child(kui::pro_empty_state(
                ui,
                kui::ProIcon.Sparkles,
                kui::tr(ui, "Workspace setup dismissed", "工作区向导已收起"),
                kui::tr(ui, "You can resume connecting tools, inviting teammates, or creating starter agents anytime.", "随时可重新打开向导，继续连接工具、邀请成员或创建智能体。")
            ))
            .child(kui_ui::div(ui).id_u64(resume_id).child(resume_el));
    } else {
        // ---- Left Checklist Aside ----
        let done_n = done_count(st);
        let progress = done_n / 4.0;
        let pct_i: i64 = done_n * 25;
        let conn_n = connected_tool_count(st.tools_mask);
        let tpl_sel = template_at(st.selected_template);

        var step_list = kui_ui::div(ui).w_full().flex_col().gap(2.0);
        if stacked && !mobile {
            step_list = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(6.0);
        }

        for s_i in 0..4 {
            let s_state = get_step_state(st, s_i);
            let is_curr = s_state == 1;
            let step_btn_id = kui_ui::eid_hash(str(st.id_str, "-check-step-", s_i));
            let step_hov = ui.is_hovered(step_btn_id);
            if ui.was_clicked(step_btn_id) {
                jump_to_step(st, s_i);
            }

            let step_lbl = if s_i == 0 {
                kui::tr(ui, "Workspace", "工作区设置")
            } else if s_i == 1 {
                kui::tr(ui, "Connect your tools", "连接常用工具")
            } else if s_i == 2 {
                kui::tr(ui, "Invite your team", "邀请团队成员")
            } else {
                kui::tr(ui, "Your first agent", "创建首个智能体")
            };

            let mark = if s_state == 2 {
                kui_ui::div(ui)
                    .w(16.0).h(16.0).mt(1.0).flex_none().rounded_full()
                    .bg(p.ink.opacity(0.09))
                    .flex_row().items_center().justify_center()
                    .child(kui::pro_svg(ui, BOLD_CHECK_SVG, 11.0, 24.0, p.ink))
            } else if s_state == 1 {
                kui_ui::div(ui)
                    .w(16.0).h(16.0).mt(1.0).flex_none().rounded_full()
                    .border_2().border_color(p.ink)
            } else if s_state == 3 {
                kui_ui::div(ui)
                    .w(16.0).h(16.0).mt(1.0).flex_none().rounded_full()
                    .border_1().border_color(p.line_strong)
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::div(ui).w(6.0).h(1.5).rounded(1.0).bg(p.faint))
            } else {
                kui_ui::div(ui)
                    .w(16.0).h(16.0).mt(1.0).flex_none().rounded_full()
                    .border_1().border_color(p.line_strong)
            };

            let lbl_c = if s_state == 1 { p.ink } else if s_state == 2 { p.muted } else { p.text };
            let sub_c = if s_state == 0 { p.faint } else { p.muted };

            var sub_el = kui_ui::text_el(ui, "").text_size(12.0).line_height(16.0).text_color(sub_c);
            if s_state == 1 {
                sub_el = kui_ui::text_el(ui, kui::tr(ui, "In progress", "进行中")).text_size(12.0).line_height(16.0).text_color(sub_c);
            } else if s_state == 3 {
                sub_el = kui_ui::text_el(ui, kui::tr(ui, "Skipped", "已跳过")).text_size(12.0).line_height(16.0).text_color(sub_c);
            } else if s_state == 0 {
                let todo_sub = if s_i == 0 { kui::tr(ui, "About 30 sec", "约 30 秒") }
                    else if s_i == 1 { kui::tr(ui, "Under a minute", "不到 1 分钟") }
                    else if s_i == 2 { kui::tr(ui, "Under a minute", "不到 1 分钟") }
                    else { kui::tr(ui, "About 1 min", "约 1 分钟") };
                sub_el = kui_ui::text_el(ui, todo_sub).text_size(12.0).line_height(16.0).text_color(sub_c);
            } else {
                if s_i == 0 {
                    sub_el = kui_ui::text_el(ui, str(ws_display, " · ", team_size_label(ui, st.team_size))).text_size(12.0).line_height(16.0).text_color(sub_c);
                } else if s_i == 1 {
                    if conn_n == 0 {
                        sub_el = kui_ui::text_el(ui, kui::tr(ui, "No tools yet", "暂未连接")).text_size(12.0).line_height(16.0).text_color(sub_c);
                    } else {
                        sub_el = kui_ui::text_el(ui, str(conn_n, " ", kui::tr(ui, "connected", "项已连接"))).text_size(12.0).line_height(16.0).text_color(sub_c);
                    }
                } else if s_i == 2 {
                    if st.invite_count == 0 {
                        sub_el = kui_ui::text_el(ui, kui::tr(ui, "Link ready", "链接已就绪")).text_size(12.0).line_height(16.0).text_color(sub_c);
                    } else {
                        sub_el = kui_ui::text_el(ui, str(st.invite_count, " ", kui::tr(ui, "invited", "人已邀请"))).text_size(12.0).line_height(16.0).text_color(sub_c);
                    }
                } else {
                    sub_el = kui_ui::text_el(ui, if is_zh { tpl_sel.name_zh } else { tpl_sel.name_en }).text_size(12.0).line_height(16.0).text_color(sub_c);
                }
            }

            var lbl_tx = kui_ui::text_el(ui, step_lbl).text_size(13.0).line_height(18.0).text_color(lbl_c);
            if s_state == 1 || s_state == 2 { lbl_tx = lbl_tx.font_medium(); }

            var row_btn = kui_ui::div(ui)
                .id_u64(step_btn_id).p(8.0).rounded(9.0)
                .bg(if is_curr { p.hover } else if step_hov { p.hover.opacity(0.65) } else { kgpui::transparent_black() })
                .cursor_pointer().flex_row().items_start().gap(10.0)
                .child(mark)
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(1.0)
                        .child(lbl_tx)
                        .child(sub_el)
                );
            if stacked && !mobile {
                row_btn = row_btn.w(240.0);
            } else {
                row_btn = row_btn.w_full();
            }
            step_list = step_list.child(row_btn);
        }

        let welcome_el = if is_zh {
            kui_ui::text_el(ui, str("欢迎来到 ", ws_display, "，Alex")).text_size(20.0).line_height(26.0).font_medium().text_color(p.ink)
        } else {
            kui_ui::text_el(ui, str("Welcome to ", ws_display, ", Alex")).text_size(20.0).line_height(26.0).font_medium().text_color(p.ink)
        };

        var aside = kui_ui::div(ui).flex_col().gap(20.0);
        if stacked {
            aside = aside.w_full().max_w(600.0);
        } else {
            aside = aside.w(232.0).flex_none().pt(8.0);
        }

        aside = aside
            .child(
                kui_ui::div(ui).flex_col()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Getting started", "快速开始")).text_size(12.0).line_height(16.0).font_medium().text_color(p.muted))
                    .child(kui_ui::div(ui).mt(6.0).child(welcome_el))
                    .child(kui_ui::div(ui).mt(4.0).child(kui_ui::text_el(ui, kui::tr(ui, "A few quick steps – about two minutes.", "只需几个简单步骤，约两分钟完成。")).text_size(13.0).line_height(19.0).text_color(p.muted)))
            )
            .child(
                kui_ui::div(ui).w_full().flex_col().gap(10.0)
                    .child(
                        kui_ui::div(ui).w_full().px_pad(8.0).flex_col().gap(6.0)
                            .child(kui::pro_spring_bar(ui, progress, p.ink, 3.0))
                            .child(
                                kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                                    .child(
                                        kui_ui::div(ui).flex_row().items_center().gap(3.0).whitespace_nowrap()
                                            .child(kui_ui::text_el(ui, str(done_n)).text_size(12.0).font_medium().text_color(p.ink))
                                            .child(kui_ui::text_el(ui, kui::tr(ui, "of 4 done", "/ 4 已完成")).text_size(12.0).text_color(p.muted))
                                            .child(kui_ui::text_el(ui, str("· ", pct_i, "%")).text_size(12.0).text_color(p.faint))
                                    )
                                    .child(kui::pro_progress_ring(ui, progress, 16.0, p.ink))
                            )
                    )
                    .child(step_list)
            );

        if !stacked {
            let book_id = kui_ui::eid_hash(str(st.id_str, "-book-call"));
            let book_hov = ui.is_hovered(book_id);
            if ui.was_clicked(book_id) {
                st.toast_kind = 2;
                st.toast_ts = now_s;
            }
            aside = aside.child(
                kui_ui::div(ui)
                    .id_u64(book_id).w_full().p(8.0).rounded(12.0)
                    .bg(if book_hov { p.hover } else { kgpui::transparent_black() })
                    .cursor_pointer().flex_row().items_center().gap(10.0)
                    .child(
                        kui_ui::div(ui).w(28.0).h(28.0).flex_none().rounded(8.0).bg(p.chip)
                            .flex_row().items_center().justify_center()
                            .child(kui::pro_svg(ui, HEADSET_SVG, 15.0, 24.0, p.text))
                    )
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(1.0)
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Need a hand?", "需要帮助？")).text_size(13.0).font_medium().text_color(p.ink))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Book a free 15-minute setup call", "预约 15 分钟免费配置指导")).text_size(12.0).text_color(p.muted))
                    )
            );
        }

        // ---- Right Active Step Content ----
        var step_el = kui_ui::div(ui).w_full().flex_col();

        if st.completed {
            let heading_el = if is_zh {
                kui_ui::text_el(ui, "一切就绪，Alex").text_size(22.0).line_height(30.0).font_medium().text_color(p.strong)
            } else {
                kui_ui::text_el(ui, "You're all set, Alex").text_size(22.0).line_height(30.0).font_medium().text_color(p.strong)
            };
            let sub_el = if is_zh {
                kui_ui::text_el(ui, str(ws_display, " 已配置完成，选择下一步开始使用。")).text_size(13.0).line_height(20.0).text_color(p.muted)
            } else {
                kui_ui::text_el(ui, str(ws_display, " is ready. Pick where you'd like to start.")).text_size(13.0).line_height(20.0).text_color(p.muted)
            };

            let next_ids: const u8[:][3] = ["-next-chat", "-next-integrations", "-next-analytics"];
            let next_navs: i64[3] = [1, 3, 2];
            let next_icons: kui::ProIcon[3] = [kui::ProIcon.Thread, kui::ProIcon.Grid, kui::ProIcon.UsageChart];

            var next_card = kui_ui::div(ui)
                .w_full().mt(20.0).py_pad(4.0).rounded(12.0)
                .bg(p.card).border_1().border_color(p.line).flex_col();

            for ni in 0..3 {
                let row_id = kui_ui::eid_hash(str(st.id_str, next_ids[ni]));
                let row_hov = ui.is_hovered(row_id);
                if ui.was_clicked(row_id) {
                    st.active_nav = next_navs[ni];
                    st.toast_kind = 3;
                    st.toast_ts = now_s;
                }
                let n_title = if ni == 0 {
                    kui::tr(ui, "Open Chat", "打开对话")
                } else if ni == 1 {
                    kui::tr(ui, "Browse Integrations", "浏览集成")
                } else {
                    kui::tr(ui, "View Analytics", "查看分析")
                };
                let n_desc = if ni == 0 {
                    kui::tr(ui, "Ask your new agent its first question in the workspace.", "在工作区向新智能体提出第一个问题。")
                } else if ni == 1 {
                    kui::tr(ui, "Connect more data sources and configure tool permissions.", "连接更多数据源并配置工具权限策略。")
                } else {
                    kui::tr(ui, "Monitor agent runs, response quality, and team usage.", "追踪智能体运行情况、响应质量与团队用量。")
                };

                var row_el = kui_ui::div(ui)
                    .id_u64(row_id).w_full().min_h(56.0).px_pad(14.0).py_pad(8.0)
                    .bg(if row_hov { p.hover } else { kgpui::transparent_black() })
                    .cursor_pointer().flex_row().items_center().gap(12.0)
                    .child(
                        kui_ui::div(ui).w(28.0).h(28.0).flex_none().rounded(8.0).bg(p.chip)
                            .flex_row().items_center().justify_center()
                            .child(kui::pro_icon(ui, next_icons[ni], 15.0, p.ink))
                    )
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(1.0)
                            .child(kui_ui::text_el(ui, n_title).text_size(13.0).line_height(18.0).font_medium().text_color(p.ink))
                            .child(kui_ui::text_el(ui, n_desc).text_size(12.5).line_height(18.0).text_color(p.muted))
                    )
                    .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 15.0, p.faint));
                if ni > 0 { row_el = row_el.border_t_1().border_color(p.line_soft); }
                next_card = next_card.child(row_el);
            }

            step_el = step_el
                .child(
                    kui_ui::div(ui).w(36.0).h(36.0).mb(16.0).rounded_full().bg(kui_ui::rgb(0x1e8a4f))
                        .flex_row().items_center().justify_center()
                        .child(kui::pro_svg(ui, BOLD_CHECK_SVG, 18.0, 24.0, kui_ui::rgb(0xffffff)))
                )
                .child(heading_el)
                .child(kui_ui::div(ui).mt(4.0).child(sub_el))
                .child(next_card);
        } else if st.step_idx == 0 {
            // ---- Step 1: Name your workspace ----
            var ws_ed = kui::editor_new(str(st.id_str, "-ws-ed"), kui::InputMode.InlineSingle, "Acme");
            ws_ed.set_text(ws_raw);
            let ws_ev = ws_ed.handle_input(ui);
            if ws_ev == kui::EditEvent.Changed {
                let next_ws = ws_ed.text_value();
                ui.write_text_state(ws_text_id, next_ws);
                if !st.slug_customized {
                    let sbuf = workspace_slug_buf(next_ws);
                    ui.write_text_state(slug_text_id, sbuf);
                }
            } else if ws_ev == kui::EditEvent.Submitted {
                advance_step(st);
            }

            var slug_ed = kui::editor_new(str(st.id_str, "-slug-ed"), kui::InputMode.InlineSingle, "acme");
            slug_ed.set_text(slug_raw);
            let slug_ev = slug_ed.handle_input(ui);
            if slug_ev == kui::EditEvent.Changed {
                let next_sl = slug_ed.text_value();
                if next_sl.len > 0 {
                    st.slug_customized = true;
                    let sbuf = workspace_slug_buf(next_sl);
                    ui.write_text_state(slug_text_id, sbuf);
                } else {
                    ui.write_text_state(slug_text_id, "");
                }
            } else if slug_ev == kui::EditEvent.Submitted {
                advance_step(st);
            }

            var size_pills = kui_ui::div(ui)
                .p(3.0).rounded(10.0).bg(p.chip).border_1().border_color(p.line)
                .flex_row().flex_wrap().gap(4.0);
            for sz_i in 0..4 {
                let sz_id = kui_ui::eid_hash(str(st.id_str, "-team-sz-", sz_i));
                let sel = st.team_size == sz_i;
                let hov = ui.is_hovered(sz_id);
                if ui.was_clicked(sz_id) {
                    st.team_size = sz_i;
                }
                var pill = kui_ui::div(ui)
                    .id_u64(sz_id).h(30.0).px_pad(12.0).rounded(7.0).cursor_pointer()
                    .flex_row().items_center().whitespace_nowrap()
                    .child(kui_ui::text_el(ui, team_size_label(ui, sz_i)).text_size(13.0).text_color(if sel || hov { p.ink } else { p.text }));
                if sel {
                    pill = pill.bg(p.card).border_1().border_color(p.ink);
                }
                size_pills = size_pills.child(pill);
            }

            let team_note = if st.team_size == 0 {
                kui::tr(ui, "Private workspace defaults; invite collaborators anytime later.", "默认开启私有工作区，随时可邀请成员加入。")
            } else if st.team_size == 1 {
                kui::tr(ui, "Shared folders and member-level tool permissions enabled for 2–10 seats.", "已为 2–10 人团队启用共享文件夹与成员工具权限。")
            } else if st.team_size == 2 {
                kui::tr(ui, "Role-based access and workspace audit logs ready for 11–50 teammates.", "已为 11–50 人团队准备角色权限控制与工作区审计日志。")
            } else {
                kui::tr(ui, "SSO-ready permissions and departmental folder controls enabled for 50+ seats.", "已为 50 人以上团队启用部门级目录与权限管控。")
            };

            var size_sec = kui_ui::div(ui).w_full().flex_col().gap(7.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "How many people on your team?", "团队规模")).text_size(13.0).font_medium().text_color(p.ink))
                .child(size_pills);
            if st.team_size != 0 {
                size_sec = size_sec.child(
                    kui_ui::div(ui).w_full().px_pad(12.0).py_pad(9.0).rounded(9.0)
                        .bg(p.subtle).border_1().border_color(p.line)
                        .flex_row().items_center().gap(8.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 13.0, p.blue))
                        .child(kui_ui::div(ui).flex_1().min_w_0().child(kui_ui::text_el(ui, team_note).text_size(12.5).line_height(18.0).text_color(p.muted)))
                );
            }

            step_el = step_el
                .child(render_step_head(
                    ui, 1,
                    kui::tr(ui, "Name your workspace", "设置工作区名称"),
                    kui::tr(ui, "This appears in your sidebar, shared artifacts, and teammate invites.", "该名称将显示在侧边栏、共享产物及成员邀请中。"),
                    mobile, p
                ))
                .child(
                    kui_ui::div(ui).w_full().flex_col().gap(20.0)
                        .child(
                            kui_ui::div(ui).w_full().flex_col().gap(7.0)
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Workspace name", "工作区名称")).text_size(13.0).font_medium().text_color(p.ink))
                                .child(
                                    kui_ui::div(ui).w_full().h(36.0).px_pad(11.0).rounded(9.0)
                                        .bg(p.card).border_1().border_color(p.line_strong)
                                        .flex_row().items_center()
                                        .child(kui_ui::div(ui).flex_1().min_w_0().h_full().child(render_inline_editor(ws_ed, ui, p, p.ink)))
                                )
                        )
                        .child(
                            kui_ui::div(ui).w_full().flex_col().gap(7.0)
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Workspace URL", "工作区地址")).text_size(13.0).font_medium().text_color(p.ink))
                                .child(
                                    kui_ui::div(ui).w_full().h(36.0).px_pad(11.0).rounded(9.0)
                                        .bg(p.card).border_1().border_color(p.line_strong)
                                        .flex_row().items_center().gap(2.0)
                                        .child(kui_ui::text_el(ui, "app.kui.dev/").text_size(13.0).text_color(p.muted).whitespace_nowrap())
                                        .child(kui_ui::div(ui).flex_1().min_w_0().h_full().child(render_inline_editor(slug_ed, ui, p, p.ink)))
                                )
                                .child(
                                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                                        .child(kui_ui::text_el(ui, kui::tr(ui, "Used in shared links and agent webhooks.", "用于共享链接与智能体回调地址。")).text_size(12.5).text_color(p.muted))
                                        .child(
                                            kui_ui::div(ui).flex_none().px_pad(6.0).py_pad(2.0).rounded(5.0).bg(p.chip).whitespace_nowrap()
                                                .child(kui_ui::text_el(ui, str("https://app.kui.dev/", slug_display)).text_size(11.5).text_color(p.text))
                                        )
                                )
                        )
                        .child(size_sec)
                )
                .child(render_step_footer(st, ui, false, kui::tr(ui, "Continue", "继续"), p));
        } else if st.step_idx == 1 {
            // ---- Step 2: Connect your tools ----
            var tools_card = kui_ui::div(ui)
                .w_full().py_pad(4.0).rounded(12.0)
                .bg(p.card).border_1().border_color(p.line).flex_col();

            var conn_summary: u8[..256] = [];
            var conn_seen: i64 = 0;

            for ti in 0..6 {
                let spec = tool_at(ti);
                let bit: i64 = 1 << (ti as u32);
                var is_conn = (st.tools_mask & bit) != 0;
                let sw_el, sw_toggled = kui::pro_switch(ui, str(st.id_str, "-swc-", spec.id), is_conn);
                if sw_toggled {
                    if is_conn { st.tools_mask = st.tools_mask | bit; }
                    else { st.tools_mask = st.tools_mask & (~bit); }
                }
                if is_conn {
                    if conn_seen > 0 { conn_summary.append(" · "); }
                    conn_summary.append(spec.name);
                    conn_seen += 1;
                }

                var title_row = kui_ui::div(ui).flex_row().items_center().gap(8.0)
                    .child(kui_ui::text_el(ui, spec.name).text_size(13.0).line_height(18.0).font_medium().text_color(p.ink));
                if is_conn {
                    title_row = title_row.child(
                        kui_ui::div(ui).px_pad(7.0).py_pad(1.0).rounded(6.0).bg(p.green_soft).whitespace_nowrap()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Connected", "已连接")).text_size(11.5).line_height(16.0).font_medium().text_color(p.green_ink))
                    );
                }

                var row = kui_ui::div(ui)
                    .w_full().min_h(56.0).px_pad(14.0).py_pad(8.0)
                    .flex_row().items_center().gap(12.0)
                    .child(render_tool_logo(ui, spec.name, p))
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0)
                            .child(title_row)
                            .child(kui_ui::text_el(ui, if is_zh { spec.desc_zh } else { spec.desc_en }).text_size(12.5).line_height(18.0).text_color(p.muted))
                    )
                    .child(kui_ui::div(ui).flex_none().child(sw_el));
                if ti > 0 { row = row.border_t_1().border_color(p.line_soft); }
                tools_card = tools_card.child(row);
            }

            step_el = step_el
                .child(render_step_head(
                    ui, 2,
                    kui::tr(ui, "Connect your tools", "连接常用工具"),
                    kui::tr(ui, "Your agents can read from and act in the apps you connect. Change this anytime.", "智能体可在已连接的应用中读取上下文并执行操作，随时可更改。"),
                    mobile, p
                ))
                .child(tools_card);

            if conn_seen > 0 {
                let sum_text_el = if is_zh {
                    kui_ui::text_el(ui, str("已就绪 ", conn_seen, " 项集成：", conn_summary)).text_size(12.5).text_color(p.muted)
                } else {
                    kui_ui::text_el(ui, str(conn_seen, if conn_seen == 1 { " app ready for agents: " } else { " apps ready for agents: " }, conn_summary)).text_size(12.5).text_color(p.muted)
                };
                step_el = step_el.child(
                    kui_ui::div(ui).w_full().mt(10.0).px_pad(12.0).py_pad(8.0).rounded(9.0)
                        .bg(p.subtle).border_1().border_color(p.line)
                        .flex_row().items_center().gap(8.0)
                        .child(kui_ui::div(ui).w(6.0).h(6.0).flex_none().rounded_full().bg(p.green))
                        .child(kui_ui::div(ui).flex_1().min_w_0().child(sum_text_el))
                );
            }
            step_el = step_el.child(render_step_footer(st, ui, true, kui::tr(ui, "Continue", "继续"), p));
        } else if st.step_idx == 2 {
            // ---- Step 3: Invite your team ----
            let draft_buf = ui.read_text_state(inv_draft_id, "");
            var inv_ed = kui::editor_new(str(st.id_str, "-inv-ed"), kui::InputMode.InlineSingle, "colleague@acme.com");
            inv_ed.set_text(draft_buf);
            let inv_ev = inv_ed.handle_input(ui);
            if inv_ev == kui::EditEvent.Changed {
                let v = inv_ed.text_value();
                if v.len > 0 && (v[v.len - 1] == ',' || v[v.len - 1] == ' ') {
                    if is_valid_email(v) {
                        if st.invite_count < 6 {
                            let cleaned = clean_email_buf(v);
                            ui.write_text_state(inv_ids[st.invite_count], cleaned);
                            st.invite_count += 1;
                        }
                        st.invite_err = false;
                        ui.write_text_state(inv_draft_id, "");
                    } else {
                        st.invite_err = true;
                        ui.write_text_state(inv_draft_id, v);
                    }
                } else {
                    st.invite_err = false;
                    ui.write_text_state(inv_draft_id, v);
                }
            } else if inv_ev == kui::EditEvent.Submitted {
                let v = inv_ed.text_value();
                if v.len == 0 {
                    advance_step(st);
                } else if is_valid_email(v) {
                    if st.invite_count < 6 {
                        let cleaned = clean_email_buf(v);
                        ui.write_text_state(inv_ids[st.invite_count], cleaned);
                        st.invite_count += 1;
                    }
                    st.invite_err = false;
                    ui.write_text_state(inv_draft_id, "");
                } else {
                    st.invite_err = true;
                }
            }

            var chips_wrap = kui_ui::div(ui)
                .flex_1().min_w_0().min_h(36.0).px_pad(8.0).py_pad(5.0).rounded(10.0)
                .bg(p.card).border_1().border_color(if st.invite_err { p.red } else { p.line_strong })
                .flex_row().flex_wrap().items_center().gap(6.0);

            var rm_idx: i64 = -1;
            for ci in 0..st.invite_count {
                let rm_id = kui_ui::eid_hash(str(st.id_str, "-rm-inv-", ci));
                let rm_hov = ui.is_hovered(rm_id);
                if ui.was_clicked(rm_id) {
                    rm_idx = ci;
                }
                chips_wrap = chips_wrap.child(
                    kui_ui::div(ui)
                        .h(24.0).pl(8.0).pr(4.0).rounded(6.0).bg(p.chip)
                        .flex_row().items_center().gap(4.0).whitespace_nowrap()
                        .child(kui_ui::text_el(ui, inv_vals[ci]).text_size(12.5).font_medium().text_color(p.ink))
                        .child(
                            kui_ui::div(ui).id_u64(rm_id).w(18.0).h(18.0).rounded(4.0)
                                .bg(if rm_hov { p.hover } else { kgpui::transparent_black() })
                                .cursor_pointer().flex_row().items_center().justify_center()
                                .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.muted))
                        )
                );
            }
            if rm_idx >= 0 && rm_idx < st.invite_count {
                for sh in rm_idx..(st.invite_count - 1) {
                    ui.write_text_state(inv_ids[sh], inv_vals[sh + 1]);
                }
                st.invite_count -= 1;
                ui.write_text_state(inv_ids[st.invite_count], "");
                st.invite_err = false;
            }

            chips_wrap = chips_wrap.child(
                kui_ui::div(ui).flex_1().min_w(130.0).h(24.0).flex_row().items_center()
                    .child(kui_ui::div(ui).w_full().h_full().child(render_inline_editor(inv_ed, ui, p, if st.invite_err { p.red } else { p.ink })))
            );

            // Role trigger + popover
            let role_btn_id = kui_ui::eid_hash(str(st.id_str, "-role-trigger"));
            let role_hov = ui.is_hovered(role_btn_id);
            if ui.was_clicked(role_btn_id) {
                st.role_menu_open = !st.role_menu_open;
            }
            var role_trigger = kui_ui::div(ui)
                .id_u64(role_btn_id).h(36.0).px_pad(10.0).rounded(10.0)
                .bg(if role_hov { p.hover } else { p.card }).border_1().border_color(p.line_strong)
                .cursor_pointer().flex_row().items_center().justify_between().gap(6.0).whitespace_nowrap()
                .child(kui_ui::text_el(ui, invite_role_label(ui, st.invite_role)).text_size(13.0).font_medium().text_color(p.ink))
                .child(kui::pro_icon(ui, if st.role_menu_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 13.0, p.faint));
            if mobile { role_trigger = role_trigger.w_full(); }
            else { role_trigger = role_trigger.min_w(104.0).flex_none(); }

            var input_row = kui_ui::div(ui).w_full().gap(8.0);
            if mobile {
                input_row = input_row.flex_col().items_stretch();
            } else {
                input_row = input_row.flex_row().items_start();
            }
            input_row = input_row.child(chips_wrap).child(role_trigger);

            var email_sec = kui_ui::div(ui).w_full().relative().flex_col().gap(7.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Email addresses", "成员邮箱")).text_size(13.0).font_medium().text_color(p.ink))
                .child(input_row);

            if st.invite_err {
                email_sec = email_sec.child(
                    kui_ui::text_el(ui, kui::tr(ui, "Enter a valid email like teammate@acme.com", "请输入有效邮箱，例如 teammate@acme.com")).text_size(12.0).text_color(p.red)
                );
            } else {
                email_sec = email_sec.child(
                    kui_ui::text_el(ui, kui::tr(ui, "Press Enter or comma to add multiple addresses.", "按回车或空格可连续添加多个邮箱。")).text_size(12.5).text_color(p.muted)
                );
            }

            if st.role_menu_open {
                var role_menu = kui_ui::div(ui)
                    .absolute().top(64.0).right(0.0).w(148.0).p(4.0).rounded(10.0)
                    .bg(p.card).border_1().border_color(p.line_strong).flex_col().gap(1.0);
                for ri in 0..3 {
                    let opt_id = kui_ui::eid_hash(str(st.id_str, "-role-opt-", ri));
                    let active_r = st.invite_role == ri;
                    let opt_hov = ui.is_hovered(opt_id);
                    if ui.was_clicked(opt_id) {
                        st.invite_role = ri;
                        st.role_menu_open = false;
                    }
                    var opt = kui_ui::div(ui)
                        .id_u64(opt_id).w_full().h(30.0).px_pad(10.0).rounded(7.0)
                        .bg(if active_r { p.hover } else if opt_hov { p.hover.opacity(0.6) } else { kgpui::transparent_black() })
                        .cursor_pointer().flex_row().items_center().justify_between()
                        .child(kui_ui::text_el(ui, invite_role_label(ui, ri)).text_size(13.0).text_color(if active_r { p.ink } else { p.text }));
                    if active_r {
                        opt = opt.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink));
                    }
                    role_menu = role_menu.child(opt);
                }
                email_sec = email_sec.child(role_menu);
            }

            let copied_recent = st.toast_kind == 1 && (now_s - st.toast_ts) < 2.2;
            let copy_el, copy_clicked = kui::pro_btn_icon(
                ui,
                str(st.id_str, "-copy-join-link"),
                if copied_recent { kui::ProIcon.Check } else { kui::ProIcon.Copy },
                if copied_recent { kui::tr(ui, "Copied", "已复制") } else { kui::tr(ui, "Copy link", "复制链接") },
                kui::ProBtnStyle.Secondary,
                28.0
            );
            if copy_clicked {
                st.toast_kind = 1;
                st.toast_ts = now_s;
            }

            let link_card = kui_ui::div(ui)
                .w_full().p(12.0).pl(14.0).rounded(12.0).bg(p.card).border_1().border_color(p.line)
                .flex_row().items_center().gap(12.0)
                .child(
                    kui_ui::div(ui).w(28.0).h(28.0).flex_none().rounded(8.0).bg(p.chip)
                        .flex_row().items_center().justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.Link, 15.0, p.text))
                )
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Invite link", "邀请链接")).text_size(13.0).font_medium().text_color(p.ink))
                        .child(kui_ui::text_el(ui, str("https://app.kui.dev/join/", slug_display)).text_size(12.5).text_color(p.muted))
                )
                .child(kui_ui::div(ui).flex_none().child(copy_el));

            var inv_body = kui_ui::div(ui).w_full().flex_col().gap(16.0).child(email_sec);
            if st.invite_count > 0 {
                let q_el = if is_zh {
                    kui_ui::text_el(ui, str("待发送 ", st.invite_count, " 封邀请 · 默认角色：", invite_role_label(ui, st.invite_role))).text_size(12.5).text_color(p.muted)
                } else {
                    kui_ui::text_el(ui, str(st.invite_count, if st.invite_count == 1 { " teammate queued · " } else { " teammates queued · " }, invite_role_label(ui, st.invite_role), " access")).text_size(12.5).text_color(p.muted)
                };
                inv_body = inv_body.child(
                    kui_ui::div(ui).w_full().px_pad(12.0).py_pad(8.0).rounded(9.0)
                        .bg(p.subtle).border_1().border_color(p.line)
                        .flex_row().items_center().gap(8.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.green_ink))
                        .child(q_el)
                );
            }
            inv_body = inv_body.child(link_card);

            step_el = step_el
                .child(render_step_head(
                    ui, 3,
                    kui::tr(ui, "Invite your team", "邀请团队成员"),
                    kui::tr(ui, "Share agents, folders, and connected tools with your teammates.", "与团队成员共享智能体、文件夹及已连接的工具。"),
                    mobile, p
                ))
                .child(inv_body)
                .child(render_step_footer(st, ui, true, kui::tr(ui, "Continue", "继续"), p));
        } else {
            // ---- Step 4: Create your first agent ----
            var grid = kui_ui::div(ui).w_full().gap(12.0);
            if mobile { grid = grid.flex_col(); }
            else { grid = grid.flex_row(); }

            for ti in 0..3 {
                let tpl = template_at(ti);
                let tid = kui_ui::eid_hash(str(st.id_str, "-tpl-", tpl.id));
                let checked = st.selected_template == ti;
                let hov = ui.is_hovered(tid);
                if ui.was_clicked(tid) {
                    st.selected_template = ti;
                }
                let check_dot = if checked {
                    kui_ui::div(ui).w(16.0).h(16.0).rounded_full().bg(p.ink)
                        .flex_row().items_center().justify_center()
                        .child(kui::pro_svg(ui, BOLD_CHECK_SVG, 10.0, 24.0, p.on_primary))
                } else {
                    kui_ui::div(ui).w(16.0).h(16.0).rounded_full().border_1().border_color(p.line_strong)
                };

                var card = kui_ui::div(ui)
                    .id_u64(tid).flex_1().min_w_0().p(14.0).pb(13.0).rounded(12.0)
                    .bg(if checked { p.card } else if hov { p.hover } else { p.subtle })
                    .border_1().border_color(if checked { p.line_strong } else { p.line_soft })
                    .cursor_pointer().flex_col().items_start().gap(4.0)
                    .child(
                        kui_ui::div(ui).w_full().mb(10.0).flex_row().items_start().justify_between()
                            .child(
                                kui_ui::div(ui).w(28.0).h(28.0).rounded(8.0)
                                    .bg(if checked { p.chip } else { p.card })
                                    .border_1().border_color(if checked { kgpui::transparent_black() } else { p.line })
                                    .flex_row().items_center().justify_center()
                                    .child(kui::pro_icon(ui, tpl.icon, 15.0, p.ink))
                            )
                            .child(check_dot)
                    )
                    .child(kui_ui::text_el(ui, if is_zh { tpl.name_zh } else { tpl.name_en }).text_size(13.0).line_height(18.0).font_medium().text_color(p.ink))
                    .child(kui_ui::text_el(ui, if is_zh { tpl.desc_zh } else { tpl.desc_en }).text_size(12.5).line_height(18.0).text_color(p.muted))
                    .child(
                        kui_ui::div(ui).pt(if mobile { 6.0 } else { 10.0 })
                            .child(kui_ui::text_el(ui, if is_zh { tpl.meta_zh } else { tpl.meta_en }).text_size(12.0).line_height(16.0).text_color(p.faint))
                    );
                grid = grid.child(card);
            }

            let cur_tpl = template_at(st.selected_template);
            let tpl_preview = kui_ui::div(ui)
                .w_full().mt(12.0).px_pad(14.0).py_pad(10.0).rounded(10.0)
                .bg(p.subtle).border_1().border_color(p.line)
                .flex_row().items_center().justify_between().gap(10.0)
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(8.0)
                        .child(kui::pro_icon(ui, cur_tpl.icon, 14.0, p.blue))
                        .child(kui_ui::text_el(ui, if is_zh { cur_tpl.name_zh } else { cur_tpl.name_en }).text_size(12.5).font_medium().text_color(p.ink))
                        .child(kui_ui::text_el(ui, str("· ", if is_zh { cur_tpl.meta_zh } else { cur_tpl.meta_en })).text_size(12.0).text_color(p.muted))
                )
                .child(
                    kui_ui::div(ui).flex_none().px_pad(7.0).py_pad(2.0).rounded(5.0).bg(p.green_soft).whitespace_nowrap()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Starter ready", "模板就绪")).text_size(11.0).font_medium().text_color(p.green_ink))
                );

            step_el = step_el
                .child(render_step_head(
                    ui, 4,
                    kui::tr(ui, "Create your first agent", "创建首个智能体"),
                    kui::tr(ui, "Pick a starter workflow. You can edit its prompt, triggers, and tools right after.", "选择一个起始工作流，稍后即可自由调整提示词、触发器与工具。"),
                    mobile, p
                ))
                .child(grid)
                .child(tpl_preview)
                .child(render_step_footer(st, ui, true, kui::tr(ui, "Create agent", "创建智能体"), p));
        }

        let card_wrap = kui_ui::div(ui).flex_1().w_full().max_w(600.0).min_w_0().child(step_el);

        if stacked {
            body = body.items_center().gap(24.0).pt(12.0).px_pad(if mobile { 16.0 } else { 28.0 }).pb(40.0)
                .child(aside)
                .child(card_wrap);
        } else {
            body = body.flex_row().justify_center().items_start().gap(44.0).pt(16.0).px_pad(32.0).pb(48.0)
                .child(aside)
                .child(card_wrap);
        }
    }

    var page = kui_ui::div(ui)
        .w_full().h_full().relative().bg(p.panel).flex_col().overflow_hidden()
        .child(top_bar)
        .child(
            kui_ui::div(ui).id_u64(kui_ui::eid_hash(str(st.id_str, "-scroll")))
                .flex_1().min_h(0.0).overflow_y_scroll().child(body)
        );

    if st.toast_kind != 0 && (now_s - st.toast_ts) < 2.6 {
        let toast_msg = if st.toast_kind == 1 {
            kui::tr(ui, "Invite link copied to clipboard", "邀请链接已复制到剪贴板")
        } else if st.toast_kind == 2 {
            kui::tr(ui, "Setup call booking opened (15 min)", "已打开 15 分钟免费配置指导预约")
        } else {
            kui::tr(ui, "Navigated in workspace", "已切换工作区页面")
        };
        page = page.child(
            kui_ui::div(ui).absolute().bottom(18.0).right(20.0)
                .child(kui::pro_toast_banner(ui, toast_msg, p.green))
        );
    }

    let nav_items: kui::ShellNavItem[8] = [
        kui::ShellNavItem { id: "home", label: kui::tr(ui, "Home", "首页"), icon: kui::ProIcon.Home, badge: "" },
        kui::ShellNavItem { id: "chat", label: kui::tr(ui, "Chat", "对话"), icon: kui::ProIcon.Thread, badge: "" },
        kui::ShellNavItem { id: "analytics", label: kui::tr(ui, "Analytics", "分析"), icon: kui::ProIcon.UsageChart, badge: "" },
        kui::ShellNavItem { id: "integrations", label: kui::tr(ui, "Integrations", "集成"), icon: kui::ProIcon.Grid, badge: "" },
        kui::ShellNavItem { id: "q3", label: kui::tr(ui, "Q3 Campaign", "Q3 推广活动"), icon: kui::ProIcon.ProjectFolder, badge: "" },
        kui::ShellNavItem { id: "brand", label: kui::tr(ui, "Brand assets", "品牌资产"), icon: kui::ProIcon.ProjectFolder, badge: "" },
        kui::ShellNavItem { id: "hiring", label: kui::tr(ui, "Hiring", "团队招新"), icon: kui::ProIcon.ProjectFolder, badge: "" },
        kui::ShellNavItem { id: "research", label: kui::tr(ui, "Research", "研究"), icon: kui::ProIcon.ProjectFolder, badge: "" },
    ];
    let shell_el, _ = kui::render_app_shell(ui, str(st.id_str, "-shell"), ws_display, nav_items, st.active_nav, st.sidebar_open, page, false);
    shell_el
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid0 = kui_ui::eid_hash("onboarding-demo-s0");
    let sid1 = kui_ui::eid_hash("onboarding-demo-s1");
    let sid2 = kui_ui::eid_hash("onboarding-demo-s2");
    var st = new("onboarding-demo");
    {
        let r0 .= ui.state_of(sid0);
        if r0.initialized {
            let p0 = r0.int_val;
            st.step_idx = p0 & 3;
            st.s0 = (p0 >> 2) & 3;
            st.s1 = (p0 >> 4) & 3;
            st.s2 = (p0 >> 6) & 3;
            st.s3 = (p0 >> 8) & 3;
            st.completed = ((p0 >> 10) & 1) != 0;
            st.team_size = (p0 >> 11) & 3;
            st.tools_mask = (p0 >> 13) & 63;
            st.invite_role = (p0 >> 19) & 3;
            st.role_menu_open = ((p0 >> 21) & 1) != 0;
            st.invite_count = (p0 >> 22) & 7;
            st.invite_err = ((p0 >> 25) & 1) != 0;
            st.slug_customized = ((p0 >> 26) & 1) != 0;
            st.selected_template = (p0 >> 27) & 3;
            st.empty = r0.bool_val;
            st.toast_ts = r0.float_val;
        }
    }
    {
        let r1 .= ui.state_of(sid1);
        if r1.initialized {
            st.sidebar_open = r1.bool_val;
            st.toast_kind = r1.int_val & 7;
        }
    }
    {
        let r2 .= ui.state_of(sid2);
        if r2.initialized {
            st.active_nav = r2.int_val;
        }
    }

    let out = render(st, ui);

    {
        let w0 .= ui.state_of(sid0);
        w0.initialized = true;
        w0.int_val = (st.step_idx & 3)
            | ((st.s0 & 3) << 2)
            | ((st.s1 & 3) << 4)
            | ((st.s2 & 3) << 6)
            | ((st.s3 & 3) << 8)
            | ((if st.completed { 1 } else { 0 }) << 10)
            | ((st.team_size & 3) << 11)
            | ((st.tools_mask & 63) << 13)
            | ((st.invite_role & 3) << 19)
            | ((if st.role_menu_open { 1 } else { 0 }) << 21)
            | ((st.invite_count & 7) << 22)
            | ((if st.invite_err { 1 } else { 0 }) << 25)
            | ((if st.slug_customized { 1 } else { 0 }) << 26)
            | ((st.selected_template & 3) << 27);
        w0.bool_val = st.empty;
        w0.float_val = st.toast_ts;
    }
    {
        let w1 .= ui.state_of(sid1);
        w1.initialized = true;
        w1.bool_val = st.sidebar_open;
        w1.int_val = st.toast_kind & 7;
    }
    {
        let w2 .= ui.state_of(sid2);
        w2.initialized = true;
        w2.int_val = st.active_nav;
    }
    out
}
