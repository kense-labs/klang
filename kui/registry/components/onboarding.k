// OnboardingScreen — Guided workspace onboarding screen with setup checklist,
// workspace configuration, tool connections, team invites, and starter agents.
// Source-accurate pure-K port of KUI registry/src/components/onboarding.rs.

namespace kui_onboarding;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.draw;
import engine.path;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.editor;
import primitives.clipboard;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;
import components.app_shell;

const NOTION_SVG: const u8[:] = "<path d=\"M4.459 4.208c.746.606 1.026.56 2.428.466l13.215-.793c.28 0 .047-.28-.046-.326L17.86 1.968c-.42-.326-.981-.7-2.055-.607L3.01 2.295c-.466.046-.56.28-.374.466zm.793 3.08v13.904c0 .747.373 1.027 1.214.98l14.523-.84c.841-.046.935-.56.935-1.167V6.354c0-.606-.233-.933-.748-.887l-15.177.887c-.56.047-.747.327-.747.933zm14.337.745c.093.42 0 .84-.42.888l-.7.14v10.264c-.608.327-1.168.514-1.635.514-.748 0-.935-.234-1.495-.933l-4.577-7.186v6.952L12.21 19s0 .84-1.168.84l-3.222.186c-.093-.186 0-.653.327-.746l.84-.233V9.854L7.822 9.76c-.094-.42.14-1.026.793-1.073l3.456-.233 4.764 7.279v-6.44l-1.215-.139c-.093-.514.28-.887.747-.933zM1.936 1.035l13.31-.98c1.634-.14 2.055-.047 3.082.7l4.249 2.986c.7.513.934.653.934 1.213v16.378c0 1.026-.373 1.634-1.68 1.726l-15.458.934c-.98.047-1.448-.093-1.962-.747l-3.129-4.06c-.56-.747-.793-1.306-.793-1.96V2.667c0-.839.374-1.54 1.447-1.632z\" fill=\"currentColor\"></path>";

const LINEAR_SVG: const u8[:] = "<path d=\"M2.886 4.18A11.982 11.982 0 0 1 11.99 0C18.624 0 24 5.376 24 12.009c0 3.64-1.62 6.903-4.18 9.105L2.887 4.18ZM1.817 5.626l16.556 16.556c-.524.33-1.075.62-1.65.866L.951 7.277c.247-.575.537-1.126.866-1.65ZM.322 9.163l14.515 14.515c-.71.172-1.443.282-2.195.322L0 11.358a12 12 0 0 1 .322-2.195Zm-.17 4.862 9.823 9.824a12.02 12.02 0 0 1-9.824-9.824Z\" fill=\"currentColor\"></path>";

const HEADSET_SVG: const u8[:] = "<path d=\"M17 10.8045C17 10.4588 17 10.286 17.052 10.132C17.2032 9.68444 17.6018 9.51076 18.0011 9.32888C18.45 9.12442 18.6744 9.02219 18.8968 9.0042C19.1493 8.98378 19.4022 9.03818 19.618 9.15929C19.9041 9.31984 20.1036 9.62493 20.3079 9.87302C21.2513 11.0188 21.7229 11.5918 21.8955 12.2236C22.0348 12.7334 22.0348 13.2666 21.8955 13.7764C21.6438 14.6979 20.8485 15.4704 20.2598 16.1854C19.9587 16.5511 19.8081 16.734 19.618 16.8407C19.4022 16.9618 19.1493 17.0162 18.8968 16.9958C18.6744 16.9778 18.45 16.8756 18.0011 16.6711C17.6018 16.4892 17.2032 16.3156 17.052 15.868C17 15.714 17 15.5412 17 15.1955V10.8045Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M7 10.8046C7 10.3694 6.98778 9.97821 6.63591 9.6722C6.50793 9.5609 6.33825 9.48361 5.99891 9.32905C5.55001 9.12458 5.32556 9.02235 5.10316 9.00436C4.43591 8.9504 4.07692 9.40581 3.69213 9.87318C2.74875 11.019 2.27706 11.5919 2.10446 12.2237C1.96518 12.7336 1.96518 13.2668 2.10446 13.7766C2.3562 14.6981 3.15152 15.4705 3.74021 16.1856C4.11129 16.6363 4.46577 17.0475 5.10316 16.996C5.32556 16.978 5.55001 16.8757 5.99891 16.6713C6.33825 16.5167 6.50793 16.4394 6.63591 16.3281C6.98778 16.0221 7 15.631 7 15.1957V10.8046Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M5 9C5 5.68629 8.13401 3 12 3C15.866 3 19 5.68629 19 9\" stroke=\"currentColor\" stroke-linecap=\"square\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M19 17V17.8C19 19.5673 17.2091 21 15 21H13\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

const BOLD_CHECK_SVG: const u8[:] = "<path d=\"M5 14L8.5 17.5L19 6.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"2.6\"></path>";

// --- Public Data Types, Enums & Events (1:1 Rust Parity) ---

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

struct OnboardingTool {
    id: u8[..32] = [],
    name: u8[..48] = [],
    description: u8[..128] = [],
    description_zh: u8[..128] = [],
    connected: bool = false,
}

struct AgentTemplate {
    id: u8[..32] = [],
    name: u8[..48] = [],
    name_zh: u8[..48] = [],
    description: u8[..128] = [],
    description_zh: u8[..128] = [],
    meta: u8[..64] = [],
    meta_zh: u8[..64] = [],
    icon: kui::ProIcon = kui::ProIcon.Inbox,
}

struct OnboardingValues {
    workspace: u8[..64] = [],
    slug: u8[..64] = [],
    team_size: TeamSize = TeamSize.Small,
    connected_tools: u8[..32][..16] = [],
    invites: u8[..80][..24] = [],
    role: InviteRole = InviteRole.Member,
    template: u8[..32] = [],
}

enum OnboardingEvent {
    StepChanged { step: OnboardingStep },
    ToolToggled { id: u8[..32], connected: bool },
    InviteAdded { email: u8[..80] },
    InviteRemoved { email: u8[..80] },
    RoleChanged { role: InviteRole },
    TemplateSelected { id: u8[..32] },
    Complete { values: OnboardingValues },
    SkipStep { step: OnboardingStep },
    Dismissed,
    BookCall,
    Navigate { target: u8[..48] },
}

struct OnboardingScreen {
    id_str: const u8[:] = "onboarding",
    shell: kui::AppShell = kui::AppShell {
        id_str: "onboarding-shell",
        preset: kui::AppShellPreset.Chat,
        active_nav: 0,
        side_cards: true,
        has_work_area: false,
        panel_open: false,
        ..
    },
    standalone: bool = false,
    loading: bool = false,
    empty: bool = false,
    workspace: u8[..64] = [],
    slug: u8[..64] = [],
    slug_customized: bool = false,
    user_name: u8[..64] = [],
    user_email: u8[..80] = [],
    team_size: TeamSize = TeamSize.Small,
    current_step: OnboardingStep = OnboardingStep.Tools,
    step_states: OnboardingStepState[4] = [
        OnboardingStepState.Done,
        OnboardingStepState.Current,
        OnboardingStepState.Todo,
        OnboardingStepState.Todo,
    ],
    completed: bool = false,
    tools: OnboardingTool[..16] = [],
    invites: u8[..80][..24] = [],
    has_invite_error: bool = false,
    invite_error: u8[..96] = [],
    last_invite_error: u8[..96] = [],
    role: InviteRole = InviteRole.Member,
    role_menu_open: bool = false,
    link_copied: bool = false,
    link_copied_at: f64 = -10.0,
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    templates: AgentTemplate[..8] = [],
    selected_template: u8[..32] = [],
    workspace_editor: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Single, .. },
    slug_editor: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Single, .. },
    invite_editor: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Single, .. },
    started_at: f64 = -1.0,
    events: OnboardingEvent[..8] = [],
}

// --- Fixed Buffer, String & ElementId Helpers ---

fn utf8_clip(s: const u8[:], cap: i64) -> i64 {
    var n = min(s.len, cap);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    n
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

fn buf80(s: const u8[:]) -> u8[..80] {
    var b: u8[..80] = [];
    let n = utf8_clip(s, 80);
    if n > 0 { b.append(s[0..n]); }
    b
}

fn buf96(s: const u8[:]) -> u8[..96] {
    var b: u8[..96] = [];
    let n = utf8_clip(s, 96);
    if n > 0 { b.append(s[0..n]); }
    b
}

fn buf128(s: const u8[:]) -> u8[..128] {
    var b: u8[..128] = [];
    let n = utf8_clip(s, 128);
    if n > 0 { b.append(s[0..n]); }
    b
}

fn is_ascii_ws(ch: u8) -> bool {
    ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n'
}

fn is_ascii_alnum(ch: u8) -> bool {
    (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') || (ch >= '0' && ch <= '9')
}

fn to_ascii_lower(ch: u8) -> u8 {
    if ch >= 'A' && ch <= 'Z' { return ch + 32; }
    ch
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
    for i in 0..a.len {
        if to_ascii_lower(a[i]) != to_ascii_lower(b[i]) { return false; }
    }
    true
}

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn step_item_eid(base: u64, step: OnboardingStep) -> u64 {
    kui_ui::eid_index(key(base, "check-step"), step.number())
}

fn team_size_eid(base: u64, sz: TeamSize) -> u64 {
    kui_ui::eid_index(key(base, "team-sz"), team_size_index(sz))
}

fn remove_invite_eid(base: u64, idx: i64) -> u64 {
    kui_ui::eid_index(key(base, "rm-invite"), idx)
}

fn role_opt_eid(base: u64, role: InviteRole) -> u64 {
    kui_ui::eid_index(key(base, "role-opt"), invite_role_index(role))
}

fn template_eid(base: u64, tpl_id: const u8[:]) -> u64 {
    kui_ui::eid_child(key(base, "tpl"), tpl_id)
}

fn next_action_eid(base: u64, idx: i64) -> u64 {
    kui_ui::eid_index(key(base, "next-act"), idx)
}

fn tool_switch_eid(id_str: const u8[:], tool_id: const u8[:]) -> u64 {
    kui_ui::eid_hash(str(id_str, "-swc-", tool_id))
}

fn copy_link_eid(id_str: const u8[:]) -> u64 {
    kui_ui::eid_hash(str(id_str, "-copy-join-link"))
}

fn restart_btn_eid(id_str: const u8[:]) -> u64 {
    kui_ui::eid_hash(str(id_str, "-restart-onboarding"))
}

// --- Enum Methods & Helpers ---

fn step_all() -> OnboardingStep[4] {
    [
        OnboardingStep.Workspace,
        OnboardingStep.Tools,
        OnboardingStep.InviteTeam,
        OnboardingStep.FirstAgent,
    ]
}

fn number(step: OnboardingStep) -> i64 {
    match step {
        Workspace => 1,
        Tools => 2,
        InviteTeam => 3,
        FirstAgent => 4,
    }
}

fn step_from_number(step: i64) -> OnboardingStep {
    if step <= 1 { return OnboardingStep.Workspace; }
    if step == 2 { return OnboardingStep.Tools; }
    if step == 3 { return OnboardingStep.InviteTeam; }
    OnboardingStep.FirstAgent
}

fn index(step: OnboardingStep) -> i64 {
    step.number() - 1
}

fn step_from_index(idx: i64) -> OnboardingStep {
    if idx == 0 { return OnboardingStep.Workspace; }
    if idx == 1 { return OnboardingStep.Tools; }
    if idx == 2 { return OnboardingStep.InviteTeam; }
    OnboardingStep.FirstAgent
}

fn team_size_all() -> TeamSize[4] {
    [TeamSize.Solo, TeamSize.Small, TeamSize.Medium, TeamSize.Large]
}

fn team_size_index(sz: TeamSize) -> i64 {
    match sz {
        Solo => 0,
        Small => 1,
        Medium => 2,
        Large => 3,
    }
}

fn team_size_from_index(idx: i64) -> TeamSize {
    if idx == 0 { return TeamSize.Solo; }
    if idx == 1 { return TeamSize.Small; }
    if idx == 2 { return TeamSize.Medium; }
    TeamSize.Large
}

fn team_size_label(ui: const kui_ui::Ui&, sz: TeamSize) -> const u8[:] {
    match sz {
        Solo => kui::tr(ui, "Just me", "仅自己"),
        Small => kui::tr(ui, "2–10 people", "2–10 人"),
        Medium => kui::tr(ui, "11–50 people", "11–50 人"),
        Large => kui::tr(ui, "50+ people", "50 人以上"),
    }
}

fn invite_role_all() -> InviteRole[3] {
    [InviteRole.Member, InviteRole.Admin, InviteRole.Viewer]
}

fn invite_role_index(role: InviteRole) -> i64 {
    match role {
        Member => 0,
        Admin => 1,
        Viewer => 2,
    }
}

fn invite_role_from_index(idx: i64) -> InviteRole {
    if idx == 0 { return InviteRole.Member; }
    if idx == 1 { return InviteRole.Admin; }
    InviteRole.Viewer
}

fn invite_role_label(ui: const kui_ui::Ui&, role: InviteRole) -> const u8[:] {
    match role {
        Member => kui::tr(ui, "Member", "成员"),
        Admin => kui::tr(ui, "Admin", "管理员"),
        Viewer => kui::tr(ui, "Viewer", "访客"),
    }
}

// --- Slug, Email & Name Helpers (1:1 Rust Parity) ---

fn workspace_slug(name: const u8[:]) -> u8[..64] {
    let trimmed = trim_ws(name);
    var out: u8[..64] = [];
    var prev_dash = false;
    for i in 0..trimmed.len {
        let ch = trimmed[i];
        if is_ascii_alnum(ch) {
            if out.len < 64 { out.push(to_ascii_lower(ch)); }
            prev_dash = false;
        } else if (is_ascii_ws(ch) || ch == '-' || ch == '_') && out.len > 0 && !prev_dash {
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
    let trimmed = trim_ws(raw);
    if trimmed.len < 5 { return false; }
    var at_pos: i64 = -1;
    for i in 0..trimmed.len {
        let c = trimmed[i];
        if is_ascii_ws(c) { return false; }
        if c == '@' {
            if at_pos >= 0 { return false; }
            at_pos = i;
        }
    }
    if at_pos <= 0 || at_pos >= trimmed.len - 3 { return false; }
    let d_lo = at_pos + 1;
    if trimmed[d_lo] == '.' || trimmed[trimmed.len - 1] == '.' { return false; }
    var has_dot = false;
    for i in d_lo..trimmed.len {
        if trimmed[i] == '.' { has_dot = true; }
    }
    has_dot
}

fn first_name_of(full_name: const u8[:]) -> const u8[:] {
    let trimmed = trim_ws(full_name);
    if trimmed.len == 0 { return "Alex"; }
    var end: i64 = 0;
    while end < trimmed.len && !is_ascii_ws(trimmed[end]) {
        end += 1;
    }
    if end == 0 { return "Alex"; }
    trimmed[0..end]
}

// --- Tool & Template Constructors and Defaults ---

fn tool_new(id: const u8[:], name: const u8[:], description: const u8[:]) -> OnboardingTool {
    OnboardingTool {
        id: buf32(id),
        name: buf48(name),
        description: buf128(description),
        description_zh: [],
        connected: false,
    }
}

fn tool_localized(id: const u8[:], name: const u8[:], desc_en: const u8[:], desc_zh: const u8[:], connected: bool = false) -> OnboardingTool {
    OnboardingTool {
        id: buf32(id),
        name: buf48(name),
        description: buf128(desc_en),
        description_zh: buf128(desc_zh),
        connected: connected,
    }
}

fn with_connected(tool: OnboardingTool, connected: bool) -> OnboardingTool {
    var out = tool;
    out.connected = connected;
    out
}

fn default_tools() -> OnboardingTool[..16] {
    var out: OnboardingTool[..16] = [];
    out.push(tool_localized(
        "slack",
        "Slack",
        "Ask your agents from any channel and get their reports there.",
        "在任意频道向智能体提问并直接接收汇报。",
        true,
    ));
    out.push(tool_localized(
        "notion",
        "Notion",
        "Search pages while you chat and save answers as docs.",
        "对话时检索页面并将回答保存为文档。",
        false,
    ));
    out.push(tool_localized(
        "google-drive",
        "Google Drive",
        "Pick files from Drive and let agents read them for context.",
        "从云端硬盘选择文件，供智能体读取上下文。",
        false,
    ));
    out.push(tool_localized(
        "hubspot",
        "HubSpot",
        "Look up contacts and deals, and log what agents find.",
        "查询联系人与商机，并自动记录跟进结果。",
        false,
    ));
    out.push(tool_localized(
        "linear",
        "Linear",
        "Turn requests from chat into issues and follow them to release.",
        "将对话需求转为工单并持续追踪至发布。",
        false,
    ));
    out.push(tool_localized(
        "google-calendar",
        "Google Calendar",
        "Schedule agent runs and prepare briefs before meetings.",
        "按日程触发智能体并在会前准备简报。",
        false,
    ));
    out
}

fn template_new(
    id: const u8[:],
    name: const u8[:],
    description: const u8[:],
    meta: const u8[:],
    icon: kui::ProIcon,
) -> AgentTemplate {
    AgentTemplate {
        id: buf32(id),
        name: buf48(name),
        name_zh: [],
        description: buf128(description),
        description_zh: [],
        meta: buf64(meta),
        meta_zh: [],
        icon: icon,
    }
}

fn template_localized(
    id: const u8[:],
    name_en: const u8[:],
    name_zh: const u8[:],
    desc_en: const u8[:],
    desc_zh: const u8[:],
    meta_en: const u8[:],
    meta_zh: const u8[:],
    icon: kui::ProIcon,
) -> AgentTemplate {
    AgentTemplate {
        id: buf32(id),
        name: buf48(name_en),
        name_zh: buf48(name_zh),
        description: buf128(desc_en),
        description_zh: buf128(desc_zh),
        meta: buf64(meta_en),
        meta_zh: buf64(meta_zh),
        icon: icon,
    }
}

fn default_templates() -> AgentTemplate[..8] {
    var out: AgentTemplate[..8] = [];
    out.push(template_localized(
        "support-triage",
        "Support triage",
        "工单分诊助手",
        "Drafts replies, tags urgency, and routes billing questions.",
        "起草回复、标记紧急度并路由账单咨询。",
        "Uses Slack · Notion",
        "使用 Slack · Notion",
        kui::ProIcon.Inbox,
    ));
    out.push(template_localized(
        "research-brief",
        "Research brief",
        "研究简报助手",
        "Summarizes company news, docs, and competitor changes.",
        "汇总行业动态、内部文档与同行变化。",
        "Uses Drive · Notion",
        "使用 Drive · Notion",
        kui::ProIcon.Globe,
    ));
    out.push(template_localized(
        "meeting-prep",
        "Meeting prep",
        "会前准备助手",
        "Sends attendee context and open action items before calls.",
        "通话前自动推送参会背景与待办事项。",
        "Uses Calendar · HubSpot",
        "使用 Calendar · HubSpot",
        kui::ProIcon.Calendar,
    ));
    out
}

fn tool_desc_text(tool: const OnboardingTool&, is_zh: bool) -> const u8[:] {
    if is_zh && tool.description_zh.len > 0 { return tool.description_zh; }
    tool.description
}

fn tpl_name_text(tpl: const AgentTemplate&, is_zh: bool) -> const u8[:] {
    if is_zh && tpl.name_zh.len > 0 { return tpl.name_zh; }
    tpl.name
}

fn tpl_desc_text(tpl: const AgentTemplate&, is_zh: bool) -> const u8[:] {
    if is_zh && tpl.description_zh.len > 0 { return tpl.description_zh; }
    tpl.description
}

fn tpl_meta_text(tpl: const AgentTemplate&, is_zh: bool) -> const u8[:] {
    if is_zh && tpl.meta_zh.len > 0 { return tpl.meta_zh; }
    tpl.meta
}

// --- Screen Constructor, Builders & Runtime Methods ---

fn apply_initial_step(s: OnboardingScreen&, step: OnboardingStep) {
    s.current_step = step;
    s.completed = false;
    let target = step.index();
    for idx in 0..4 {
        if idx < target {
            s.step_states[idx] = OnboardingStepState.Done;
        } else if idx == target {
            s.step_states[idx] = OnboardingStepState.Current;
        } else {
            s.step_states[idx] = OnboardingStepState.Todo;
        }
    }
}

fn new(id_name: const u8[:] = "onboarding") -> OnboardingScreen {
    let base = kui_ui::eid_hash(id_name);
    var sh = kui::app_shell_new(id_name, kui::AppShellLayout.Inset);
    sh = kui::app_shell_with_side_cards(sh, true);
    sh = kui::app_shell_with_work_area(sh, false, false);
    sh = kui::app_shell_with_active(sh, 0);

    var invites: u8[..80][..24] = [];
    invites.push(buf80("jamie@acme.com"));

    let tpls = default_templates();
    let sel_tpl = if tpls.len > 0 { tpls[0].id } else { buf32("support-triage") };

    var ws_ed = kui::Editor { id: key(base, "ws-ed"), mode: kui::InputMode.Single, placeholder: "Acme", .. };
    ws_ed.set_text("Acme");
    var slug_ed = kui::Editor { id: key(base, "slug-ed"), mode: kui::InputMode.Single, placeholder: "acme", .. };
    slug_ed.set_text("acme");
    let inv_ed = kui::Editor { id: key(base, "inv-ed"), mode: kui::InputMode.Single, placeholder: "colleague@acme.com", .. };

    var screen = OnboardingScreen {
        id_str: id_name,
        shell: sh,
        standalone: false,
        loading: false,
        empty: false,
        workspace: buf64("Acme"),
        slug: buf64("acme"),
        slug_customized: false,
        user_name: buf64("Alex Morgan"),
        user_email: buf80("alex@acme.ai"),
        team_size: TeamSize.Small,
        current_step: OnboardingStep.Tools,
        step_states: [
            OnboardingStepState.Done,
            OnboardingStepState.Current,
            OnboardingStepState.Todo,
            OnboardingStepState.Todo,
        ],
        completed: false,
        tools: default_tools(),
        invites: invites,
        has_invite_error: false,
        invite_error: [],
        last_invite_error: [],
        role: InviteRole.Member,
        role_menu_open: false,
        link_copied: false,
        link_copied_at: -10.0,
        toast_timer: kui::ProToastTimer {},
        templates: tpls,
        selected_template: sel_tpl,
        workspace_editor: ws_ed,
        slug_editor: slug_ed,
        invite_editor: inv_ed,
        started_at: -1.0,
        events: [],
    };
    apply_initial_step(screen, OnboardingStep.Tools);
    screen
}

fn with_standalone(s: OnboardingScreen, standalone: bool) -> OnboardingScreen {
    var out = s;
    out.standalone = standalone;
    out
}

fn with_layout(s: OnboardingScreen, layout: kui::AppShellLayout) -> OnboardingScreen {
    var out = s;
    out.shell = kui::app_shell_with_layout(out.shell, layout);
    out
}

fn with_workspace(s: OnboardingScreen, workspace: const u8[:]) -> OnboardingScreen {
    var out = s;
    let ws = buf64(workspace);
    let sl = workspace_slug(ws);
    out.workspace = ws;
    out.slug = sl;
    out.slug_customized = false;
    out.shell.workspace_idx = 0;
    out.shell.custom_workspace = "";
    out.workspace_editor.set_text(out.workspace);
    out.slug_editor.set_text(out.slug);
    out
}

fn with_user(s: OnboardingScreen, name: const u8[:], email: const u8[:]) -> OnboardingScreen {
    var out = s;
    out.user_name = buf64(name);
    out.user_email = buf80(email);
    out
}

fn with_default_step(s: OnboardingScreen, step: OnboardingStep) -> OnboardingScreen {
    var out = s;
    apply_initial_step(out, step);
    out
}

fn with_default_invites(s: OnboardingScreen, list: const (const u8[:])[:]) -> OnboardingScreen {
    var out = s;
    out.invites.resize(0);
    let n = min(list.len, 24);
    for i in 0..n {
        out.invites.push(buf80(list[i]));
    }
    out
}

fn with_tools(s: OnboardingScreen, list: const OnboardingTool[:]) -> OnboardingScreen {
    var out = s;
    out.tools.resize(0);
    let n = min(list.len, 16);
    for i in 0..n {
        out.tools.push(list[i]);
    }
    out
}

fn with_templates(s: OnboardingScreen, list: const AgentTemplate[:]) -> OnboardingScreen {
    var out = s;
    out.templates.resize(0);
    let n = min(list.len, 8);
    for i in 0..n {
        out.templates.push(list[i]);
    }
    if out.templates.len > 0 {
        out.selected_template = out.templates[0].id;
    }
    out
}

fn with_loading(s: OnboardingScreen, loading: bool) -> OnboardingScreen {
    var out = s;
    out.loading = loading;
    out
}

fn with_empty(s: OnboardingScreen, empty: bool) -> OnboardingScreen {
    var out = s;
    out.empty = empty;
    out
}

fn set_loading(s: OnboardingScreen&, loading: bool) {
    s.loading = loading;
}

fn is_loading(s: const OnboardingScreen&) -> bool {
    s.loading
}

fn set_empty(s: OnboardingScreen&, empty: bool) {
    s.empty = empty;
}

fn is_empty(s: const OnboardingScreen&) -> bool {
    s.empty
}

fn current_step(s: const OnboardingScreen&) -> OnboardingStep {
    s.current_step
}

fn is_completed(s: const OnboardingScreen&) -> bool {
    s.completed
}

fn done_count(s: const OnboardingScreen&) -> i64 {
    var count: i64 = 0;
    for i in 0..4 {
        if s.step_states[i] == OnboardingStepState.Done { count += 1; }
    }
    count
}

fn shell(s: const OnboardingScreen&) -> const kui::AppShell& {
    s.shell
}

fn emit(s: OnboardingScreen&, ev: OnboardingEvent) {
    if s.events.len >= 8 {
        var next: OnboardingEvent[..8] = [];
        for i in 1..s.events.len { next.push(s.events[i]); }
        s.events = next;
    }
    s.events.push(ev);
}

fn clear_events(s: OnboardingScreen&) {
    s.events.resize(0);
}

fn values(s: const OnboardingScreen&) -> OnboardingValues {
    var conn: u8[..32][..16] = [];
    for i in 0..s.tools.len {
        if s.tools[i].connected && conn.len < 16 {
            conn.push(s.tools[i].id);
        }
    }
    OnboardingValues {
        workspace: s.workspace,
        slug: s.slug,
        team_size: s.team_size,
        connected_tools: conn,
        invites: s.invites,
        role: s.role,
        template: s.selected_template,
    }
}

fn jump_to_step(s: OnboardingScreen&, step: OnboardingStep) {
    let prev_idx = s.current_step.index();
    let next_idx = step.index();
    if !s.completed && prev_idx == next_idx { return; }
    if !s.completed && s.step_states[prev_idx] == OnboardingStepState.Current {
        s.step_states[prev_idx] = OnboardingStepState.Todo;
    }
    s.completed = false;
    s.role_menu_open = false;
    s.current_step = step;
    if s.step_states[next_idx] != OnboardingStepState.Done {
        s.step_states[next_idx] = OnboardingStepState.Current;
    }
    s.emit(OnboardingEvent.StepChanged { step: step });
}

fn toggle_tool(s: OnboardingScreen&, id: const u8[:]) -> bool, bool {
    for i in 0..s.tools.len {
        if s.tools[i].id == id {
            let next_conn = !s.tools[i].connected;
            s.tools[i].connected = next_conn;
            let tool_id = s.tools[i].id;
            s.emit(OnboardingEvent.ToolToggled { id: tool_id, connected: next_conn });
            return next_conn, true;
        }
    }
    return false, false;
}

fn try_add_invite(s: OnboardingScreen&, raw: const u8[:], chinese: bool = false) -> bool {
    let ws_trimmed = trim_ws(raw);
    var lo: i64 = 0;
    var hi: i64 = ws_trimmed.len;
    while lo < hi && (ws_trimmed[lo] == ',' || ws_trimmed[lo] == ';') { lo += 1; }
    while hi > lo && (ws_trimmed[hi - 1] == ',' || ws_trimmed[hi - 1] == ';') { hi -= 1; }
    var cleaned: u8[..80] = [];
    for i in lo..hi {
        if cleaned.len < 80 { cleaned.push(to_ascii_lower(ws_trimmed[i])); }
    }
    if cleaned.len == 0 {
        return false;
    }
    if !is_valid_email(cleaned) {
        let msg = if chinese {
            buf96("请输入有效邮箱，例如 teammate@acme.com")
        } else {
            buf96("Enter a valid email like teammate@acme.com")
        };
        s.last_invite_error = msg;
        s.invite_error = msg;
        s.has_invite_error = true;
        return false;
    }
    s.has_invite_error = false;
    s.invite_error.resize(0);
    for i in 0..s.invites.len {
        if eq_ascii_ci(s.invites[i], cleaned) {
            return true;
        }
    }
    if s.invites.len >= 24 {
        return false;
    }
    s.invites.push(cleaned);
    s.emit(OnboardingEvent.InviteAdded { email: cleaned });
    true
}

fn remove_invite(s: OnboardingScreen&, idx: i64) -> bool {
    if idx < 0 || idx >= s.invites.len { return false; }
    let removed = s.invites[idx];
    var next: u8[..80][..24] = [];
    for i in 0..s.invites.len {
        if i != idx { next.push(s.invites[i]); }
    }
    s.invites = next;
    s.has_invite_error = false;
    s.invite_error.resize(0);
    s.emit(OnboardingEvent.InviteRemoved { email: removed });
    true
}

fn select_role(s: OnboardingScreen&, role: InviteRole) {
    s.role = role;
    s.role_menu_open = false;
    s.emit(OnboardingEvent.RoleChanged { role: role });
}

fn select_template(s: OnboardingScreen&, id: const u8[:]) {
    let tid = buf32(id);
    s.selected_template = tid;
    s.emit(OnboardingEvent.TemplateSelected { id: tid });
}

fn advance_step(s: OnboardingScreen&) {
    if s.completed { return; }
    let idx = s.current_step.index();
    s.step_states[idx] = OnboardingStepState.Done;
    s.role_menu_open = false;
    if idx + 1 < 4 {
        let next = step_from_index(idx + 1);
        s.current_step = next;
        if s.step_states[idx + 1] != OnboardingStepState.Done {
            s.step_states[idx + 1] = OnboardingStepState.Current;
        }
        s.emit(OnboardingEvent.StepChanged { step: next });
    } else {
        s.completed = true;
        s.emit(OnboardingEvent.Complete { values: s.values() });
    }
}

fn skip_current_step(s: OnboardingScreen&) {
    if s.completed { return; }
    let step = s.current_step;
    let idx = step.index();
    if s.step_states[idx] != OnboardingStepState.Done {
        s.step_states[idx] = OnboardingStepState.Skipped;
    }
    s.role_menu_open = false;
    s.emit(OnboardingEvent.SkipStep { step: step });
    if idx + 1 < 4 {
        let next = step_from_index(idx + 1);
        s.current_step = next;
        if s.step_states[idx + 1] != OnboardingStepState.Done {
            s.step_states[idx + 1] = OnboardingStepState.Current;
        }
        s.emit(OnboardingEvent.StepChanged { step: next });
    } else {
        s.completed = true;
        s.emit(OnboardingEvent.Complete { values: s.values() });
    }
}

fn previous_step(s: OnboardingScreen&) {
    if s.completed {
        s.completed = false;
        s.current_step = OnboardingStep.FirstAgent;
        s.emit(OnboardingEvent.StepChanged { step: OnboardingStep.FirstAgent });
        return;
    }
    let idx = s.current_step.index();
    if idx == 0 { return; }
    if s.step_states[idx] == OnboardingStepState.Current {
        s.step_states[idx] = OnboardingStepState.Todo;
    }
    let prev = step_from_index(idx - 1);
    s.current_step = prev;
    s.role_menu_open = false;
    s.emit(OnboardingEvent.StepChanged { step: prev });
}

fn step_display_state(s: const OnboardingScreen&, step: OnboardingStep) -> OnboardingStepState {
    let idx = step.index();
    if !s.completed && s.current_step == step {
        return OnboardingStepState.Current;
    }
    s.step_states[idx]
}

fn connected_tool_count(s: const OnboardingScreen&) -> i64 {
    var count: i64 = 0;
    for i in 0..s.tools.len {
        if s.tools[i].connected { count += 1; }
    }
    count
}

fn active_template_idx(s: const OnboardingScreen&) -> i64 {
    for i in 0..s.templates.len {
        if s.templates[i].id == s.selected_template { return i; }
    }
    if s.templates.len > 0 { return 0; }
    -1
}

// --- Frame Input & Event Processing ---

fn clear_stale_editor_focus(s: const OnboardingScreen&, ui: kui_ui::Ui&) {
    let on_ws = !s.loading && !s.empty && !s.completed && s.current_step == OnboardingStep.Workspace;
    let on_inv = !s.loading && !s.empty && !s.completed && s.current_step == OnboardingStep.InviteTeam;
    if !on_ws && (ui.is_focused(s.workspace_editor.id) || ui.is_focused(s.slug_editor.id)) {
        ui.clear_focus();
    }
    if !on_inv && ui.is_focused(s.invite_editor.id) {
        ui.clear_focus();
    }
}

fn update(s: OnboardingScreen&, ui: kui_ui::Ui&, base: u64) {
    let now = kui_ui::now_secs();
    if s.started_at < 0.0 { s.started_at = now; }
    let is_zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;

    // Keep persistent editor ElementIds anchored to `base`
    let ws_eid = key(base, "ws-ed");
    if s.workspace_editor.id != ws_eid {
        s.workspace_editor.id = ws_eid;
        s.workspace_editor.mode = kui::InputMode.Single;
    }
    let slug_eid = key(base, "slug-ed");
    if s.slug_editor.id != slug_eid {
        s.slug_editor.id = slug_eid;
        s.slug_editor.mode = kui::InputMode.Single;
    }
    let inv_eid = key(base, "inv-ed");
    if s.invite_editor.id != inv_eid {
        s.invite_editor.id = inv_eid;
        s.invite_editor.mode = kui::InputMode.Single;
    }

    // Track whether an editor was focused before any step transition this frame
    let any_editor_focused = ui.is_focused(s.workspace_editor.id)
        || ui.is_focused(s.slug_editor.id)
        || ui.is_focused(s.invite_editor.id);

    // Top bar clicks
    if ui.was_clicked(key(base, "crumb-home")) {
        s.shell.active_nav = 0;
        s.emit(OnboardingEvent.Navigate { target: buf48("Home") });
    }
    if !s.empty && !s.loading && ui.was_clicked(key(base, "dismiss-setup")) {
        s.empty = true;
        s.role_menu_open = false;
        s.emit(OnboardingEvent.Dismissed);
        clear_stale_editor_focus(s, ui);
        return;
    }
    if s.empty && !s.loading && ui.was_clicked(restart_btn_eid(s.id_str)) {
        s.empty = false;
        return;
    }
    if s.loading || s.empty {
        clear_stale_editor_focus(s, ui);
        return;
    }

    // Checklist aside clicks
    if ui.was_clicked(key(base, "book-call")) {
        s.emit(OnboardingEvent.BookCall);
    }
    let steps = step_all();
    for si in 0..4 {
        if ui.was_clicked(step_item_eid(base, steps[si])) {
            s.jump_to_step(steps[si]);
        }
    }

    // Step footer clicks
    if !s.completed {
        if ui.was_clicked(key(base, "skip-step")) {
            s.skip_current_step();
        } else if ui.was_clicked(key(base, "step-back")) {
            s.previous_step();
        } else if ui.was_clicked(key(base, "step-continue")) {
            s.advance_step();
        }
    }

    // Step-specific interactions
    if s.completed {
        if ui.was_clicked(next_action_eid(base, 0)) {
            s.shell.active_nav = 1;
            s.emit(OnboardingEvent.Navigate { target: buf48("Chat") });
        } else if ui.was_clicked(next_action_eid(base, 1)) {
            s.shell.active_nav = 3;
            s.emit(OnboardingEvent.Navigate { target: buf48("Integrations") });
        } else if ui.was_clicked(next_action_eid(base, 2)) {
            s.shell.active_nav = 2;
            s.emit(OnboardingEvent.Navigate { target: buf48("Analytics") });
        }
    } else if s.current_step == OnboardingStep.Workspace {
        let ws_ev = kui::edit_input(s.workspace_editor, ui);
        if ws_ev == kui::EditEvent.Changed {
            let raw = trim_ws(s.workspace_editor.value);
            s.workspace = if raw.len == 0 { buf64("Acme") } else { buf64(raw) };
            s.shell.custom_workspace = "";
            if !s.slug_customized {
                let next_slug = workspace_slug(s.workspace);
                s.slug = next_slug;
                s.slug_editor.set_text(s.slug);
            }
        } else if ws_ev == kui::EditEvent.Submitted {
            s.advance_step();
        }

        let slug_ev = kui::edit_input(s.slug_editor, ui);
        if slug_ev == kui::EditEvent.Changed {
            let sv = trim_ws(s.slug_editor.value);
            if sv.len > 0 {
                s.slug_customized = true;
                s.slug = workspace_slug(sv);
            }
        } else if slug_ev == kui::EditEvent.Submitted {
            s.advance_step();
        }

        let sizes = team_size_all();
        for szi in 0..4 {
            if ui.was_clicked(team_size_eid(base, sizes[szi])) {
                s.team_size = sizes[szi];
            }
        }
    } else if s.current_step == OnboardingStep.InviteTeam {
        // Backspace on empty focused invite input pops last invite chip (onboarding.rs:2326-2339)
        if ui.is_focused(s.invite_editor.id) && s.invite_editor.value.len == 0 && s.invites.len > 0 {
            var bs_pop = false;
            for ev in ui.events {
                if ev.kind == kui_ui::UiEventKind.KeyDown && ui.event_key_name(ev) == "Backspace" {
                    bs_pop = true;
                    break;
                }
            }
            if bs_pop {
                s.remove_invite(s.invites.len - 1);
            }
        }

        let inv_ev = kui::edit_input(s.invite_editor, ui);
        if inv_ev == kui::EditEvent.Changed {
            let draft_copy = buf96(s.invite_editor.value);
            if draft_copy.len > 0 && (draft_copy[draft_copy.len - 1] == ',' || draft_copy[draft_copy.len - 1] == ' ') {
                var end_i = draft_copy.len;
                while end_i > 0 && (draft_copy[end_i - 1] == ',' || draft_copy[end_i - 1] == ' ') {
                    end_i -= 1;
                }
                let cand_slice = trim_ws(draft_copy[0..end_i]);
                let candidate = buf96(cand_slice);
                if candidate.len == 0 {
                    s.invite_editor.set_text("");
                } else if s.try_add_invite(candidate, is_zh) {
                    s.invite_editor.set_text("");
                } else {
                    // Strip trailing delimiter so user can fix email directly
                    s.invite_editor.set_text(candidate);
                }
            } else if s.has_invite_error {
                s.has_invite_error = false;
                s.invite_error.resize(0);
            }
        } else if inv_ev == kui::EditEvent.Submitted {
            let draft_copy = buf96(s.invite_editor.value);
            let cand_slice = trim_ws(draft_copy);
            if cand_slice.len == 0 {
                s.advance_step();
            } else if s.try_add_invite(cand_slice, is_zh) {
                s.invite_editor.set_text("");
            }
        }

        // Remove invite chip clicks
        for ci in 0..s.invites.len {
            if ui.was_clicked(remove_invite_eid(base, ci)) {
                s.remove_invite(ci);
                break;
            }
        }

        // Role trigger, popover scrim, and menu option clicks
        if s.role_menu_open {
            var picked_role = false;
            let roles = invite_role_all();
            for ri in 0..3 {
                if ui.was_clicked(role_opt_eid(base, roles[ri])) {
                    s.select_role(roles[ri]);
                    picked_role = true;
                    break;
                }
            }
            if !picked_role && (ui.was_clicked(key(base, "role-scrim")) || ui.was_clicked(key(base, "role-trigger"))) {
                s.role_menu_open = false;
            }
        } else if ui.was_clicked(key(base, "role-trigger")) {
            s.role_menu_open = true;
        }

        // Copy join link -> real clipboard write + animated hover-pausable toast
        if ui.was_clicked(copy_link_eid(s.id_str)) {
            let sl_disp: const u8[:] = if s.slug.len > 0 { s.slug } else { "acme" };
            let join_url = str("https://app.kui.dev/join/", sl_disp);
            kui::clipboard_write(ui, join_url);
            s.link_copied = true;
            s.link_copied_at = now;
            s.toast_timer = kui::ProToastTimer { started: now, paused: 0.0, hover_start: -1.0 };
        }
    } else if s.current_step == OnboardingStep.FirstAgent {
        for ti in 0..s.templates.len {
            let tid_copy = s.templates[ti].id;
            if ui.was_clicked(template_eid(base, tid_copy)) {
                s.select_template(tid_copy);
                break;
            }
        }
    }

    // Root keyboard shortcuts when no editor & no shell command palette is open (onboarding.rs:3107-3137)
    if !any_editor_focused && !s.shell.cmd_open {
        for ev in ui.events {
            if ev.kind == kui_ui::UiEventKind.KeyDown && !ev.ctrl && !ev.meta && !ev.alt {
                let kname = ui.event_key_name(ev);
                if kname == "1" {
                    s.jump_to_step(OnboardingStep.Workspace);
                    break;
                } else if kname == "2" {
                    s.jump_to_step(OnboardingStep.Tools);
                    break;
                } else if kname == "3" {
                    s.jump_to_step(OnboardingStep.InviteTeam);
                    break;
                } else if kname == "4" {
                    s.jump_to_step(OnboardingStep.FirstAgent);
                    break;
                } else if (kname == "Return" || kname == "Enter") && ui.clicked_eid == 0 {
                    s.advance_step();
                    break;
                } else if kname == "Escape" && s.role_menu_open {
                    s.role_menu_open = false;
                    break;
                } else if kname == "[" {
                    s.previous_step();
                    break;
                } else if kname == "]" {
                    s.advance_step();
                    break;
                }
            }
        }
    }

    clear_stale_editor_focus(s, ui);
}

// --- Visual Helper Builders (Extracted Outside Loops for Compiler Safety) ---

fn render_progress_ring(
    ui: kui_ui::Ui&,
    frac: f32,
    size_px: f32,
    stroke_w: f32,
    fill_color: kgpui::Hsla,
    track_color: kgpui::Hsla,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let cx = size_px * 0.5;
    let cy = size_px * 0.5;
    let r = max(2.0, (size_px - stroke_w) * 0.5);
    pb.add_circle(cx, cy, r, 24);
    pb.stroke_into(dl, stroke_w, track_color, true);
    let f = kui_ui::clamp01(frac);
    if f > 0.005 {
        pb.reset();
        let a0 = -(PI as f32) * 0.5;
        pb.add_arc(cx, cy, r, a0, a0 + f * TAU, 24);
        pb.stroke_into(dl, stroke_w, fill_color, true);
    }
    kui_ui::canvas_el(ui, size_px, size_px, dl.vertices)
}

fn render_tool_logo(ui: kui_ui::Ui&, tool_name: const u8[:], p: kui::ProPalette) -> kui_ui::El {
    let mono_ink = if p.dark { p.ink } else { kui_ui::rgb(0x171717) };
    let trimmed = trim_ws(tool_name);
    let art = kui::pro_app_artwork(tool_name);
    let inner = if eq_ascii_ci(trimmed, "notion") {
        kui::pro_svg(ui, NOTION_SVG, 15.0, 24.0, mono_ink)
    } else if eq_ascii_ci(trimmed, "linear") {
        kui::pro_svg(ui, LINEAR_SVG, 15.0, 24.0, kui_ui::rgb(0x5e6ad2))
    } else if art.len > 0 {
        kui_ui::svg_el(ui, art, 15.0, 24.0, mono_ink)
    } else {
        kui::pro_icon(ui, kui::ProIcon.Grid, 15.0, mono_ink)
    };
    let border_c = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.10) };
    let logo_sh = kui_ui::box_shadow(
        kgpui::hsla(0.0, 0.0, 0.0, if p.dark { 0.24 } else { 0.06 }),
        kui_ui::point(0.0, 1.0),
        1.5,
        0.0,
        false,
    );
    kui_ui::div(ui)
        .size(28.0)
        .flex_none()
        .rounded(8.0)
        .bg(p.logo_tile)
        .border_1()
        .border_color(border_c)
        .shadow(logo_sh)
        .flex_row()
        .items_center()
        .justify_center()
        .child(inner)
}

fn step_label_text(ui: const kui_ui::Ui&, step: OnboardingStep) -> const u8[:] {
    match step {
        Workspace => kui::tr(ui, "Workspace", "工作区设置"),
        Tools => kui::tr(ui, "Connect your tools", "连接常用工具"),
        InviteTeam => kui::tr(ui, "Invite your team", "邀请团队成员"),
        FirstAgent => kui::tr(ui, "Your first agent", "创建首个智能体"),
    }
}

fn step_sublabel_buf(s: const OnboardingScreen&, ui: const kui_ui::Ui&, step: OnboardingStep, st_kind: OnboardingStepState) -> u8[..96] {
    let is_zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    match st_kind {
        Current => buf96(kui::tr(ui, "In progress", "进行中")),
        Skipped => buf96(kui::tr(ui, "Skipped", "已跳过")),
        Todo => match step {
            Workspace => buf96(kui::tr(ui, "About 30 sec", "约 30 秒")),
            Tools => buf96(kui::tr(ui, "Under a minute", "不到 1 分钟")),
            InviteTeam => buf96(kui::tr(ui, "Under a minute", "不到 1 分钟")),
            FirstAgent => buf96(kui::tr(ui, "About 1 min", "约 1 分钟")),
        },
        Done => match step {
            Workspace => {
                let ws_d: const u8[:] = if s.workspace.len > 0 { s.workspace } else { "Acme" };
                buf96(str(ws_d, " · ", team_size_label(ui, s.team_size)))
            },
            Tools => {
                let cnt = connected_tool_count(s);
                if cnt == 0 {
                    buf96(kui::tr(ui, "No tools yet", "暂未连接"))
                } else {
                    buf96(str(cnt, " ", kui::tr(ui, "connected", "项已连接")))
                }
            },
            InviteTeam => {
                let n = s.invites.len;
                if n == 0 {
                    buf96(kui::tr(ui, "Link ready", "链接已就绪"))
                } else {
                    buf96(str(n, " ", kui::tr(ui, "invited", "人已邀请")))
                }
            },
            FirstAgent => {
                let tidx = active_template_idx(s);
                if tidx >= 0 {
                    buf96(tpl_name_text(s.templates[tidx], is_zh))
                } else {
                    buf96(kui::tr(ui, "Support triage", "工单分诊助手"))
                }
            },
        },
    }
}

fn render_step_item(
    s: const OnboardingScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    step: OnboardingStep,
    stacked: bool,
    mobile: bool,
    pill_ready: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let st_kind = step_display_state(s, step);
    let is_curr = st_kind == OnboardingStepState.Current;
    let item_id = step_item_eid(base, step);
    let lbl = step_label_text(ui, step);
    let sub = step_sublabel_buf(s, ui, step, st_kind);

    let mark = match st_kind {
        Done => kui_ui::div(ui)
            .size(16.0).mt(1.0).flex_none().rounded_full()
            .bg(p.ink.opacity(0.09))
            .flex_row().items_center().justify_center()
            .child(kui::pro_svg(ui, BOLD_CHECK_SVG, 11.0, 24.0, p.ink)),
        Current => kui_ui::div(ui)
            .size(16.0).mt(1.0).flex_none().rounded_full()
            .border_2().border_color(p.ink),
        Skipped => kui_ui::div(ui)
            .size(16.0).mt(1.0).flex_none().rounded_full()
            .border_1().border_color(p.line_strong)
            .flex_row().items_center().justify_center()
            .child(kui_ui::div(ui).w(6.0).h(1.5).rounded(1.0).bg(p.faint)),
        Todo => kui_ui::div(ui)
            .size(16.0).mt(1.0).flex_none().rounded_full()
            .border_1().border_color(p.line_strong),
    };

    let lbl_c = match st_kind {
        Current => p.ink,
        Done => p.muted,
        _ => p.text,
    };
    let lbl_wt = match st_kind {
        Current => kui_ui::FontWeight.Medium,
        Done => kui_ui::FontWeight.Medium,
        _ => kui_ui::FontWeight.Regular,
    };
    let sub_c = if st_kind == OnboardingStepState.Todo { p.faint } else { p.muted };

    let sub_tx = kui::pro_view_transition(
        ui,
        kui_ui::eid_index(key(base, "step-sub"), step.number()),
        kui_ui::eid_hash(sub) as i64,
        kui_ui::text_el(ui, sub).text_size(12.0).line_height(16.0).text_color(sub_c).truncate(),
    );

    var row_btn = kui_ui::div(ui)
        .id_u64(item_id)
        .role(kgpui::Role.Button)
        .aria_label(str(lbl, " — ", sub))
        .tab_index(0)
        .relative()
        .p(8.0)
        .rounded(9.0)
        .bg(if is_curr && !pill_ready { p.hover } else { kgpui::transparent_black() })
        .focus_ring(p.focus)
        .cursor_pointer()
        .flex_row()
        .items_start()
        .gap(10.0)
        .child(mark)
        .child(
            kui_ui::div(ui)
                .flex_1().min_w_0().flex_col().gap(1.0)
                .child(
                    kui_ui::text_el(ui, lbl)
                        .text_size(13.0).line_height(18.0).font_weight(lbl_wt).text_color(lbl_c),
                )
                .child(sub_tx),
        );
    if !is_curr {
        row_btn = row_btn.hover_bg(p.hover.opacity(0.65));
    }
    if stacked && !mobile {
        row_btn = row_btn.w(260.0);
    } else {
        row_btn = row_btn.w_full();
    }
    row_btn
}

fn render_checklist_aside(
    s: const OnboardingScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    stacked: bool,
    mobile: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let is_zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let first_name = first_name_of(s.user_name);
    let ws_display: const u8[:] = if s.workspace.len > 0 { s.workspace } else { "Acme" };
    let done_n = s.done_count();
    let progress = kui_ui::clamp01((done_n / 4.0) as f32);
    let pct_spring = kui_ui::clampf(
        kui::pro_spring_f32(ui, key(base, "check-pct-sp"), progress * 100.0, 0.26),
        0.0,
        100.0,
    );
    let pct_i: i64 = (pct_spring + 0.5) as! i64;

    let check_surface_id = key(base, "check-pill");
    let active_step_eid = step_item_eid(base, s.current_step);
    let pill_ready = !s.completed
        && ui.bounds_of(check_surface_id).size.width >= 1.0
        && ui.bounds_of(active_step_eid).size.height >= 1.0;

    var step_list = kui_ui::div(ui)
        .id_u64(check_surface_id)
        .relative()
        .w_full();
    if stacked && !mobile {
        step_list = step_list.flex_row().flex_wrap().gap(6.0);
    } else {
        step_list = step_list.flex_col().gap(1.0);
    }
    if !s.completed {
        step_list = step_list.child(kui::pro_pill_indicator(
            ui,
            check_surface_id,
            active_step_eid,
            9.0,
            p.hover,
            kgpui::transparent_black(),
            false,
        ));
    }

    let steps = step_all();
    for si in 0..4 {
        step_list = step_list.child(render_step_item(s, ui, base, steps[si], stacked, mobile, pill_ready, p));
    }

    let welcome_txt = if is_zh {
        buf128(str("欢迎来到 ", ws_display, "，", first_name))
    } else {
        buf128(str("Welcome to ", ws_display, ", ", first_name))
    };
    let welcome_tx = kui::pro_view_transition(
        ui,
        key(base, "welcome-head-tx"),
        kui_ui::eid_hash(ws_display) as i64,
        kui_ui::div(ui)
            .mt(6.0)
            .child(kui_ui::text_el(ui, welcome_txt).text_size(20.0).line_height(26.0).font_medium().text_color(p.ink)),
    );

    var aside = kui_ui::div(ui).flex_col().gap(20.0);
    if stacked {
        aside = aside.w_full().max_w(600.0);
    } else {
        aside = aside.w(248.0).flex_none().pt(8.0);
    }

    aside = aside
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Getting started", "快速开始")).text_size(12.0).line_height(16.0).font_medium().text_color(p.muted))
                .child(welcome_tx)
                .child(
                    kui_ui::div(ui)
                        .mt(4.0)
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "A few quick steps – about two minutes.", "只需几个简单步骤，约两分钟完成。"))
                                .text_size(13.0).line_height(19.0).text_color(p.muted),
                        ),
                ),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .px_pad(8.0)
                        .flex_col()
                        .gap(6.0)
                        .child(kui::pro_spring_bar_keyed(
                            ui,
                            key(base, "check-pbar"),
                            progress,
                            p.ink,
                            p.chip,
                            3.0,
                            999.0,
                        ))
                        .child(
                            kui_ui::div(ui)
                                .w_full()
                                .flex_row()
                                .items_center()
                                .justify_between()
                                .child(
                                    kui_ui::div(ui)
                                        .flex_row()
                                        .items_center()
                                        .gap(3.0)
                                        .whitespace_nowrap()
                                        .child(kui_ui::text_el(ui, str(done_n)).text_size(12.0).font_medium().text_color(p.ink))
                                        .child(kui_ui::text_el(ui, kui::tr(ui, "of 4 done", "/ 4 已完成")).text_size(12.0).text_color(p.muted))
                                        .child(kui_ui::text_el(ui, str("· ", pct_i, "%")).text_size(12.0).text_color(p.faint)),
                                )
                                .child(render_progress_ring(ui, progress, 14.0, 1.8, p.ink, p.line)),
                        ),
                )
                .child(step_list),
        );

    if !stacked {
        aside = aside.child(
            kui_ui::div(ui)
                .id_u64(key(base, "book-call"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Need a hand?", "需要帮助？"))
                .tab_index(0)
                .w_full()
                .p(8.0)
                .rounded(12.0)
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .size(28.0).flex_none().rounded(8.0).bg(p.chip)
                        .flex_row().items_center().justify_center()
                        .child(kui::pro_svg(ui, HEADSET_SVG, 15.0, 24.0, p.text)),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_1().min_w_0().flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Need a hand?", "需要帮助？")).text_size(13.0).font_medium().text_color(p.ink))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Book a free 15-minute setup call", "预约 15 分钟免费配置指导")).text_size(12.0).text_color(p.muted)),
                ),
        );
    }

    aside
}

fn render_step_head(
    ui: kui_ui::Ui&,
    step_num: i64,
    title: const u8[:],
    subtitle: const u8[:],
    mobile: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let is_zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let kicker = if is_zh {
        if step_num == 1 { "第 1 步，共 4 步" } else if step_num == 2 { "第 2 步，共 4 步" } else if step_num == 3 { "第 3 步，共 4 步" } else { "第 4 步，共 4 步" }
    } else {
        if step_num == 1 { "Step 1 of 4" } else if step_num == 2 { "Step 2 of 4" } else if step_num == 3 { "Step 3 of 4" } else { "Step 4 of 4" }
    };
    kui_ui::div(ui)
        .w_full()
        .mb(20.0)
        .flex_col()
        .child(kui_ui::text_el(ui, kicker).text_size(12.0).line_height(16.0).font_medium().text_color(p.muted))
        .child(
            kui_ui::div(ui)
                .mt(6.0)
                .child(
                    kui_ui::text_el(ui, title)
                        .text_size(if mobile { 20.0 } else { 22.0 })
                        .line_height(if mobile { 26.0 } else { 30.0 })
                        .font_medium()
                        .text_color(p.strong),
                ),
        )
        .child(
            kui_ui::div(ui)
                .mt(4.0)
                .child(kui_ui::text_el(ui, subtitle).text_size(13.0).line_height(20.0).text_color(p.muted)),
        )
}

fn render_step_footer(
    ui: kui_ui::Ui&,
    base: u64,
    can_back: bool,
    primary_label: const u8[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    let skip_id = key(base, "skip-step");
    let skip_hov = ui.is_hovered(skip_id);
    let skip_lbl = kui::tr(ui, "Skip for now", "暂时跳过");
    let skip_btn = kui_ui::div(ui)
        .id_u64(skip_id)
        .role(kgpui::Role.Button)
        .aria_label(skip_lbl)
        .tab_index(0)
        .py_pad(4.0)
        .rounded(6.0)
        .focus_ring(p.focus)
        .cursor_pointer()
        .whitespace_nowrap()
        .child(kui_ui::text_el(ui, skip_lbl).text_size(13.0).text_color(if skip_hov { p.ink } else { p.muted }));

    var right_row = kui_ui::div(ui).flex_row().items_center().gap(8.0);
    if can_back {
        let back_id = key(base, "step-back");
        let back_hov = ui.is_hovered(back_id);
        let back_lbl = kui::tr(ui, "Back", "上一步");
        right_row = right_row.child(
            kui_ui::div(ui)
                .id_u64(back_id)
                .role(kgpui::Role.Button)
                .aria_label(back_lbl)
                .tab_index(0)
                .h(28.0)
                .pl(8.0)
                .pr(10.0)
                .rounded(6.0)
                .bg(p.card)
                .hover_bg(p.hover)
                .border_1()
                .border_color(if back_hov { p.line_strong } else { p.line })
                .focus_ring(p.focus)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .gap(5.0)
                .whitespace_nowrap()
                .child(kui::pro_icon(ui, kui::ProIcon.ChevronLeft, 14.0, p.muted))
                .child(kui_ui::text_el(ui, back_lbl).text_size(13.0).font_medium().text_color(p.ink)),
        );
    }

    let next_id = key(base, "step-continue");
    right_row = right_row.child(
        kui_ui::div(ui)
            .id_u64(next_id)
            .role(kgpui::Role.Button)
            .aria_label(primary_label)
            .tab_index(0)
            .h(28.0)
            .pl(10.0)
            .pr(8.0)
            .rounded(6.0)
            .bg(p.primary)
            .hover_bg(p.primary.opacity(0.88))
            .focus_ring(p.focus)
            .cursor_pointer()
            .flex_row()
            .items_center()
            .gap(5.0)
            .whitespace_nowrap()
            .child(kui_ui::text_el(ui, primary_label).text_size(13.0).font_medium().text_color(p.on_primary))
            .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 14.0, p.on_primary)),
    );

    kui_ui::div(ui)
        .w_full()
        .mt(24.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(skip_btn)
        .child(right_row)
}

// --- Step 1: Workspace ---

fn render_team_size_pill(
    s: const OnboardingScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    sz: TeamSize,
    pill_ready: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let selected = s.team_size == sz;
    let sz_id = team_size_eid(base, sz);
    let hov = ui.is_hovered(sz_id);
    let lbl = team_size_label(ui, sz);
    var pill = kui_ui::div(ui)
        .id_u64(sz_id)
        .role(kgpui::Role.RadioButton)
        .checked(selected)
        .aria_label(lbl)
        .tab_index(0)
        .relative()
        .h(30.0)
        .px_pad(12.0)
        .rounded(7.0)
        .focus_ring(p.focus)
        .cursor_pointer()
        .flex_row()
        .items_center()
        .whitespace_nowrap()
        .child(
            kui_ui::text_el(ui, lbl)
                .text_size(13.0)
                .font_weight(if selected { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                .text_color(if selected || hov { p.ink } else { p.text }),
        );
    if selected && !pill_ready {
        pill = pill.bg(p.card).border_1().border_color(p.ink);
        if !p.dark { pill = pill.shadow_sm(); }
    }
    pill
}

fn render_workspace_step(
    s: const OnboardingScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    mobile: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let ws_focused = ui.is_focused(s.workspace_editor.id);
    let slug_focused = ui.is_focused(s.slug_editor.id);
    let slug_disp: const u8[:] = if s.slug.len > 0 { s.slug } else { "acme" };

    let sz_surface_id = key(base, "team-sz-pill");
    let active_sz_eid = team_size_eid(base, s.team_size);
    let sz_pill_ready = ui.bounds_of(sz_surface_id).size.width >= 1.0
        && ui.bounds_of(active_sz_eid).size.height >= 1.0;

    var size_inner = kui_ui::div(ui)
        .id_u64(sz_surface_id)
        .relative()
        .w_full()
        .flex_row()
        .flex_wrap()
        .gap(4.0)
        .child(kui::pro_pill_indicator(
            ui,
            sz_surface_id,
            active_sz_eid,
            7.0,
            p.card,
            p.ink,
            !p.dark,
        ));
    let sizes = team_size_all();
    for szi in 0..4 {
        size_inner = size_inner.child(render_team_size_pill(s, ui, base, sizes[szi], sz_pill_ready, p));
    }
    let size_pills = kui_ui::div(ui)
        .w_full()
        .p(3.0)
        .rounded(10.0)
        .bg(p.chip)
        .border_1()
        .border_color(p.line)
        .child(size_inner);

    let team_note_txt = match s.team_size {
        Solo => kui::tr(ui, "Private workspace defaults; invite collaborators anytime later.", "默认开启私有工作区，随时可邀请成员加入。"),
        Small => kui::tr(ui, "Shared folders and member-level tool permissions enabled for 2–10 seats.", "已为 2–10 人团队启用共享文件夹与成员工具权限。"),
        Medium => kui::tr(ui, "Role-based access and workspace audit logs ready for 11–50 teammates.", "已为 11–50 人团队准备角色权限控制与工作区审计日志。"),
        Large => kui::tr(ui, "SSO-ready permissions and departmental folder controls enabled for 50+ seats.", "已为 50 人以上团队启用部门级目录与权限管控。"),
    };
    let team_fold_amt = kui::pro_phase(ui, key(base, "team-collab-phase"), s.team_size != TeamSize.Solo, 0.24, 0.18);

    var size_sec = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(7.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "How many people on your team?", "团队规模")).text_size(13.0).font_medium().text_color(p.ink))
        .child(size_pills);
    if team_fold_amt > 0.001 {
        let note_inner = kui::pro_view_transition(
            ui,
            key(base, "team-note-tx"),
            team_size_index(s.team_size) + 1,
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 13.0, p.blue).flex_none())
                .child(kui_ui::text_el(ui, team_note_txt).flex_1().min_w_0().text_size(12.5).line_height(18.0).text_color(p.muted)),
        );
        let note_box = kui_ui::div(ui)
            .w_full()
            .px_pad(12.0)
            .py_pad(9.0)
            .rounded(9.0)
            .bg(p.subtle)
            .border_1()
            .border_color(p.line)
            .child(note_inner);
        size_sec = size_sec.child(kui::pro_fold(ui, key(base, "team-collab-fold"), team_fold_amt, 42.0, note_box));
    }

    let live_url_txt = buf96(str("https://app.kui.dev/", slug_disp));
    let live_url_tx = kui::pro_view_transition(
        ui,
        key(base, "slug-live-tx"),
        kui_ui::eid_hash(slug_disp) as i64,
        kui_ui::div(ui)
            .px_pad(6.0)
            .py_pad(1.0)
            .rounded(5.0)
            .bg(p.chip)
            .whitespace_nowrap()
            .child(kui_ui::text_el(ui, live_url_txt).text_size(11.5).text_color(p.text).whitespace_nowrap()),
    );
    ui.nodes[live_url_tx.idx].style.width = kui_ui::SizeSpec.Auto;

    let ws_line = kui::input_line(
        ui,
        s.workspace_editor,
        "Acme",
        13.0,
        24.0,
        p.ink,
        p.faint,
        p.accent_soft,
    ).aria_label(kui::tr(ui, "Workspace name", "工作区名称"));

    let slug_line = kui::input_line(
        ui,
        s.slug_editor,
        "acme",
        13.0,
        24.0,
        p.ink,
        p.faint,
        p.accent_soft,
    ).aria_label(kui::tr(ui, "Workspace URL", "工作区地址"));

    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .child(render_step_head(
            ui,
            1,
            kui::tr(ui, "Name your workspace", "设置工作区名称"),
            kui::tr(
                ui,
                "This appears in your sidebar, shared artifacts, and teammate invites.",
                "该名称将显示在侧边栏、共享产物及成员邀请中。",
            ),
            mobile,
            p,
        ))
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(20.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_col()
                        .gap(7.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Workspace name", "工作区名称")).text_size(13.0).font_medium().text_color(p.ink))
                        .child(
                            kui_ui::div(ui)
                                .w_full()
                                .h(36.0)
                                .px_pad(11.0)
                                .rounded(9.0)
                                .bg(p.card)
                                .border_1()
                                .border_color(if ws_focused { p.focus } else { p.line_strong })
                                .flex_row()
                                .items_center()
                                .child(ws_line),
                        ),
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_col()
                        .gap(7.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Workspace URL", "工作区地址")).text_size(13.0).font_medium().text_color(p.ink))
                        .child(
                            kui_ui::div(ui)
                                .w_full()
                                .h(36.0)
                                .px_pad(11.0)
                                .rounded(9.0)
                                .bg(p.card)
                                .border_1()
                                .border_color(if slug_focused { p.focus } else { p.line_strong })
                                .flex_row()
                                .items_center()
                                .gap(2.0)
                                .child(kui_ui::text_el(ui, "app.kui.dev/").flex_none().text_size(13.0).text_color(p.muted).whitespace_nowrap())
                                .child(slug_line),
                        )
                        .child(
                            kui_ui::div(ui)
                                .w_full()
                                .flex_row()
                                .items_center()
                                .justify_between()
                                .gap(8.0)
                                .child(
                                    kui_ui::text_el(
                                        ui,
                                        kui::tr(ui, "Used in shared links and agent webhooks.", "用于共享链接与智能体回调地址。"),
                                    ).flex_1().min_w_0().text_size(12.5).text_color(p.muted),
                                )
                                .child(kui_ui::div(ui).flex_none().child(live_url_tx)),
                        ),
                )
                .child(size_sec),
        )
        .child(render_step_footer(ui, base, false, kui::tr(ui, "Continue", "继续"), p))
}

// --- Step 2: Connect your tools ---

fn render_tool_row(
    s: OnboardingScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    ti: i64,
    mobile: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let is_zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let tool_id = s.tools[ti].id;
    let tool_name = s.tools[ti].name;
    let was_conn = s.tools[ti].connected;
    let sw_id_str = buf96(str(s.id_str, "-swc-", tool_id));
    let aria_lbl = buf96(str(kui::tr(ui, "Connect", "连接"), " ", tool_name));
    let sw_el, next_conn = kui::pro_switch_aria(ui, sw_id_str, was_conn, aria_lbl, 34.0, 20.0, false);
    if next_conn != was_conn {
        s.toggle_tool(tool_id);
    }
    let connected = s.tools[ti].connected;
    let desc_txt = tool_desc_text(s.tools[ti], is_zh);

    let conn_amt = kui::pro_phase(
        ui,
        kui_ui::eid_child(key(base, "tool-conn"), tool_id),
        connected,
        0.20,
        0.16,
    );

    var title_row = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(kui_ui::text_el(ui, tool_name).text_size(13.0).line_height(18.0).font_medium().text_color(p.ink).whitespace_nowrap());
    if conn_amt > 0.001 {
        title_row = title_row.child(
            kui_ui::div(ui)
                .relative()
                .top(2.0 * (1.0 - conn_amt))
                .opacity(conn_amt)
                .px_pad(7.0)
                .py_pad(1.0)
                .rounded(6.0)
                .bg(p.green_soft)
                .whitespace_nowrap()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Connected", "已连接"))
                        .text_size(11.5)
                        .line_height(16.0)
                        .font_medium()
                        .text_color(p.green_ink)
                        .whitespace_nowrap(),
                ),
        );
    }

    var desc_el = kui_ui::text_el(ui, desc_txt).text_size(12.5).line_height(18.0).text_color(p.muted);
    if !mobile { desc_el = desc_el.truncate(); }

    var row = kui_ui::div(ui)
        .w_full()
        .min_h(56.0)
        .px_pad(14.0)
        .flex_row()
        .items_center()
        .gap(12.0)
        .child(render_tool_logo(ui, tool_name, p))
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .gap(2.0)
                .child(title_row)
                .child(desc_el),
        )
        .child(sw_el);
    if mobile { row = row.py_pad(8.0); }
    if ti > 0 { row = row.border_t_1().border_color(p.line_soft); }
    row
}

fn render_tools_step(
    s: OnboardingScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    mobile: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let is_zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let card_sh = kui_ui::box_shadow(
        kgpui::hsla(0.0, 0.0, 0.0, if p.dark { 0.35 } else { 0.05 }),
        kui_ui::point(0.0, 1.0),
        2.0,
        0.0,
        false,
    );
    var tools_card = kui_ui::div(ui)
        .w_full()
        .py_pad(4.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .shadow(card_sh)
        .flex_col();

    for ti in 0..s.tools.len {
        tools_card = tools_card.child(render_tool_row(s, ui, base, ti, mobile, p));
    }

    var conn_names: u8[..256] = [];
    var conn_count: i64 = 0;
    for ti in 0..s.tools.len {
        if s.tools[ti].connected {
            if conn_count > 0 && conn_names.len + 4 <= 256 { conn_names.append(" · "); }
            let avail = 256 - conn_names.len;
            if avail > 0 {
                let n = utf8_clip(s.tools[ti].name, avail);
                if n > 0 { conn_names.append(s.tools[ti].name[0..n]); }
            }
            conn_count += 1;
        }
    }

    let fold_amt = kui::pro_phase(ui, key(base, "tools-ready-phase"), conn_count > 0, 0.24, 0.18);

    var root = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .child(render_step_head(
            ui,
            2,
            kui::tr(ui, "Connect your tools", "连接常用工具"),
            kui::tr(
                ui,
                "Your agents can read from and act in the apps you connect. Change this anytime.",
                "智能体可在已连接的应用中读取上下文并执行操作，随时可更改。",
            ),
            mobile,
            p,
        ))
        .child(tools_card);

    if fold_amt > 0.001 {
        let sum_txt = if is_zh {
            buf128(str("已就绪 ", conn_count, " 项集成：", conn_names))
        } else {
            buf128(str(conn_count, if conn_count == 1 { " app ready for agents: " } else { " apps ready for agents: " }, conn_names))
        };
        let sum_vtx = kui::pro_view_transition(
            ui,
            key(base, "tools-sum-tx"),
            kui_ui::eid_hash(conn_names) as i64,
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui_ui::div(ui).size(6.0).flex_none().rounded_full().bg(p.green))
                .child(kui_ui::text_el(ui, sum_txt).flex_1().min_w_0().text_size(12.5).text_color(p.muted).truncate()),
        );
        let sum_box = kui_ui::div(ui)
            .w_full()
            .mt(10.0)
            .px_pad(12.0)
            .py_pad(8.0)
            .rounded(9.0)
            .bg(p.subtle)
            .border_1()
            .border_color(p.line)
            .child(sum_vtx);
        root = root.child(kui::pro_fold(ui, key(base, "tools-ready-fold"), fold_amt, 48.0, sum_box));
    }

    root.child(render_step_footer(ui, base, true, kui::tr(ui, "Continue", "继续"), p))
}

// --- Step 3: Invite your team ---

fn render_invite_chip(
    ui: kui_ui::Ui&,
    base: u64,
    ci: i64,
    email: const u8[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    let rm_id = remove_invite_eid(base, ci);
    let rm_aria = buf96(str(kui::tr(ui, "Remove", "移除"), " ", email));
    kui_ui::div(ui)
        .h(24.0)
        .pl(8.0)
        .pr(4.0)
        .rounded(6.0)
        .bg(p.chip)
        .flex_row()
        .items_center()
        .gap(4.0)
        .whitespace_nowrap()
        .child(kui_ui::text_el(ui, email).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
        .child(
            kui_ui::div(ui)
                .id_u64(rm_id)
                .role(kgpui::Role.Button)
                .aria_label(rm_aria)
                .tab_index(0)
                .size(18.0)
                .rounded(4.0)
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.muted)),
        )
}

fn render_role_option(
    s: const OnboardingScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    role: InviteRole,
    interactive: bool,
    pill_ready: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let active = s.role == role;
    let lbl = invite_role_label(ui, role);
    var opt = kui_ui::div(ui)
        .relative()
        .w_full()
        .h(30.0)
        .px_pad(10.0)
        .rounded(7.0)
        .bg(if active && !pill_ready { p.hover } else { kgpui::transparent_black() })
        .cursor_pointer()
        .flex_row()
        .items_center()
        .justify_between()
        .child(
            kui_ui::text_el(ui, lbl)
                .text_size(13.0)
                .font_weight(if active { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                .text_color(if active { p.ink } else { p.text }),
        );
    if interactive {
        opt = opt
            .id_u64(role_opt_eid(base, role))
            .role(kgpui::Role.MenuItem)
            .aria_label(lbl)
            .tab_index(0)
            .focus_ring(p.focus);
    }
    if !active { opt = opt.hover_bg(p.hover.opacity(0.6)); }
    if active { opt = opt.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)); }
    opt
}

fn render_invites_step(
    s: const OnboardingScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    mobile: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let is_zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let now = kui_ui::now_secs();
    let inv_focused = ui.is_focused(s.invite_editor.id);

    var chips_wrap = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .min_h(36.0)
        .px_pad(8.0)
        .py_pad(5.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(if s.has_invite_error { p.red } else if inv_focused { p.focus } else { p.line_strong })
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(6.0);

    for ci in 0..s.invites.len {
        chips_wrap = chips_wrap.child(render_invite_chip(ui, base, ci, s.invites[ci], p));
    }

    let inv_line = kui::input_line(
        ui,
        s.invite_editor,
        "colleague@acme.com",
        13.0,
        24.0,
        if s.has_invite_error { p.red } else { p.ink },
        p.faint,
        p.accent_soft,
    ).aria_label(kui::tr(ui, "Invite by email", "通过邮箱邀请"));

    chips_wrap = chips_wrap.child(
        kui_ui::div(ui)
            .flex_1()
            .min_w(140.0)
            .h(24.0)
            .flex_row()
            .items_center()
            .child(inv_line),
    );

    let role_lbl_tx = kui::pro_view_transition(
        ui,
        key(base, "role-lbl-tx"),
        invite_role_index(s.role) + 1,
        kui_ui::text_el(ui, invite_role_label(ui, s.role)).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap(),
    );
    ui.nodes[role_lbl_tx.idx].style.width = kui_ui::SizeSpec.Auto;

    var role_trigger = kui_ui::div(ui)
        .id_u64(key(base, "role-trigger"))
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Invite role", "邀请角色"))
        .tab_index(0)
        .expanded(s.role_menu_open)
        .h(36.0)
        .px_pad(10.0)
        .rounded(10.0)
        .bg(p.card)
        .hover_bg(p.hover)
        .border_1()
        .border_color(p.line_strong)
        .focus_ring(p.focus)
        .cursor_pointer()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(6.0)
        .whitespace_nowrap()
        .child(role_lbl_tx)
        .child(kui::pro_icon(
            ui,
            if s.role_menu_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown },
            13.0,
            p.faint,
        ));
    if mobile {
        role_trigger = role_trigger.w_full();
    } else {
        role_trigger = role_trigger.min_w(104.0).flex_none();
    }

    var input_row = kui_ui::div(ui).w_full().gap(8.0);
    if mobile {
        input_row = input_row.flex_col().items_stretch();
    } else {
        input_row = input_row.flex_row().items_start();
    }
    input_row = input_row.child(chips_wrap).child(role_trigger);

    let err_amt = kui::pro_phase(ui, key(base, "inv-err-phase"), s.has_invite_error, 0.20, 0.16);
    var email_sec = kui_ui::div(ui)
        .w_full()
        .relative()
        .flex_col()
        .gap(7.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Email addresses", "成员邮箱")).text_size(13.0).font_medium().text_color(p.ink))
        .child(input_row);

    if err_amt > 0.001 {
        let err_str: const u8[:] = if s.invite_error.len > 0 {
            s.invite_error
        } else if s.last_invite_error.len > 0 {
            s.last_invite_error
        } else {
            kui::tr(ui, "Enter a valid email like teammate@acme.com", "请输入有效邮箱，例如 teammate@acme.com")
        };
        email_sec = email_sec.child(kui::pro_fold(
            ui,
            key(base, "inv-err-fold"),
            err_amt,
            18.0,
            kui_ui::text_el(ui, err_str).text_size(12.0).text_color(p.red),
        ));
    }
    if !s.has_invite_error {
        email_sec = email_sec.child(
            kui_ui::text_el(
                ui,
                kui::tr(ui, "Press Enter or comma to add multiple addresses.", "按回车或空格可连续添加多个邮箱。"),
            ).text_size(12.5).text_color(p.muted),
        );
    }

    // Floating role popover menu (shadow + overlay + z_index + animated pro_phase + pro_pill_indicator)
    let role_amt = kui::pro_phase(ui, key(base, "role-menu-pres"), s.role_menu_open, 0.18, 0.14);
    if role_amt > 0.001 {
        let role_surface_id = key(base, "role-menu-pill");
        let active_role_eid = role_opt_eid(base, s.role);
        let role_pill_ready = s.role_menu_open
            && ui.bounds_of(role_surface_id).size.width >= 1.0
            && ui.bounds_of(active_role_eid).size.height >= 1.0;

        var role_inner = kui_ui::div(ui)
            .id_u64(role_surface_id)
            .relative()
            .w_full()
            .flex_col()
            .gap(1.0);
        if s.role_menu_open {
            role_inner = role_inner.child(kui::pro_pill_indicator(
                ui,
                role_surface_id,
                active_role_eid,
                7.0,
                p.hover,
                kgpui::transparent_black(),
                false,
            ));
        }
        let roles = invite_role_all();
        for ri in 0..3 {
            role_inner = role_inner.child(render_role_option(s, ui, base, roles[ri], s.role_menu_open, role_pill_ready, p));
        }

        let menu_sh = kui_ui::box_shadow(
            kgpui::hsla(0.0, 0.0, 0.0, if p.dark { 0.50 } else { 0.14 }),
            kui_ui::point(0.0, 8.0),
            20.0,
            -4.0,
            false,
        );
        var role_menu = kui_ui::div(ui)
            .absolute()
            .overlay()
            .z_index(20)
            .right(0.0)
            .top(66.0 - 5.0 * (1.0 - role_amt))
            .w(148.0)
            .p(4.0)
            .rounded(10.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .shadow(menu_sh)
            .opacity(role_amt)
            .flex_col()
            .child(role_inner);
        if s.role_menu_open {
            role_menu = role_menu.id_u64(key(base, "role-menu")).role(kgpui::Role.Menu);
        }
        email_sec = email_sec.child(role_menu);
    }

    let queued_amt = kui::pro_phase(ui, key(base, "inv-queued-phase"), s.invites.len > 0, 0.24, 0.18);
    let slug_disp: const u8[:] = if s.slug.len > 0 { s.slug } else { "acme" };
    let join_url = buf96(str("https://app.kui.dev/join/", slug_disp));
    let copied = s.link_copied && (now - s.link_copied_at) < 2.2;
    let copy_el, _ = kui::pro_btn_icon(
        ui,
        str(s.id_str, "-copy-join-link"),
        if copied { kui::ProIcon.Check } else { kui::ProIcon.Copy },
        if copied { kui::tr(ui, "Copied", "已复制") } else { kui::tr(ui, "Copy link", "复制链接") },
        kui::ProBtnStyle.Secondary,
        28.0,
    );

    let link_card = kui_ui::div(ui)
        .w_full()
        .p(12.0)
        .pl(14.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .size(28.0).flex_none().rounded(8.0).bg(p.chip)
                .flex_row().items_center().justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.Link, 15.0, p.text)),
        )
        .child(
            kui_ui::div(ui)
                .flex_1().min_w_0().flex_col().gap(1.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Invite link", "邀请链接")).text_size(13.0).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, join_url).text_size(12.5).text_color(p.muted).truncate()),
        )
        .child(kui_ui::div(ui).flex_none().child(copy_el));

    var inv_body = kui_ui::div(ui).w_full().flex_col().gap(16.0).child(email_sec);
    if queued_amt > 0.001 {
        let inv_n = s.invites.len;
        let role_name = invite_role_label(ui, s.role);
        let q_txt = if is_zh {
            buf128(str("待发送 ", inv_n, " 封邀请 · 默认角色：", role_name))
        } else {
            buf128(str(inv_n, if inv_n == 1 { " teammate queued · " } else { " teammates queued · " }, role_name, " access"))
        };
        let q_key: i64 = inv_n * 8 + invite_role_index(s.role) + 1;
        let q_vtx = kui::pro_view_transition(
            ui,
            key(base, "inv-queued-tx"),
            q_key,
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.green_ink).flex_none())
                .child(kui_ui::text_el(ui, q_txt).flex_1().min_w_0().text_size(12.5).text_color(p.muted)),
        );
        let q_box = kui_ui::div(ui)
            .w_full()
            .px_pad(12.0)
            .py_pad(8.0)
            .rounded(9.0)
            .bg(p.subtle)
            .border_1()
            .border_color(p.line)
            .child(q_vtx);
        inv_body = inv_body.child(kui::pro_fold(ui, key(base, "inv-queued-fold"), queued_amt, 38.0, q_box));
    }
    inv_body = inv_body.child(link_card);

    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .child(render_step_head(
            ui,
            3,
            kui::tr(ui, "Invite your team", "邀请团队成员"),
            kui::tr(
                ui,
                "Share agents, folders, and connected tools with your teammates.",
                "与团队成员共享智能体、文件夹及已连接的工具。",
            ),
            mobile,
            p,
        ))
        .child(inv_body)
        .child(render_step_footer(ui, base, true, kui::tr(ui, "Continue", "继续"), p))
}

// --- Step 4: First Agent ---

fn render_template_card(
    s: const OnboardingScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    ti: i64,
    mobile: bool,
    pill_ready: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let is_zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let tpl = s.templates[ti];
    let checked = s.selected_template == tpl.id;
    let t_name = tpl_name_text(tpl, is_zh);
    let t_desc = tpl_desc_text(tpl, is_zh);
    let t_meta = tpl_meta_text(tpl, is_zh);
    let card_id = template_eid(base, tpl.id);

    let chk_amt = kui::pro_phase(
        ui,
        kui_ui::eid_child(key(base, "tpl-chk"), tpl.id),
        checked,
        0.18,
        0.14,
    );

    var check_slot = kui_ui::div(ui).size(16.0).flex_none().rounded_full();
    if !checked {
        check_slot = check_slot.border_1().border_color(p.line_strong);
    }
    if chk_amt > 0.001 {
        check_slot = check_slot.child(
            kui_ui::div(ui)
                .size(16.0)
                .rounded_full()
                .bg(p.ink.opacity(chk_amt))
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_svg(ui, BOLD_CHECK_SVG, 10.0, 24.0, p.on_primary.opacity(chk_amt))),
        );
    }

    var icon_tile = kui_ui::div(ui)
        .size(28.0)
        .flex_none()
        .rounded(8.0)
        .bg(if checked { p.chip } else { p.card })
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui::pro_icon(ui, tpl.icon, 15.0, p.ink));
    if !checked {
        icon_tile = icon_tile.border_1().border_color(p.line);
    }

    var card = kui_ui::div(ui)
        .id_u64(card_id)
        .role(kgpui::Role.RadioButton)
        .checked(checked)
        .aria_label(t_name)
        .tab_index(0)
        .relative()
        .flex_1()
        .min_w_0()
        .p(14.0)
        .pb(13.0)
        .rounded(12.0)
        .focus_ring(p.focus)
        .cursor_pointer()
        .flex_col()
        .items_start()
        .gap(4.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .mb(10.0)
                .flex_row()
                .items_start()
                .justify_between()
                .child(icon_tile)
                .child(check_slot),
        )
        .child(kui_ui::text_el(ui, t_name).text_size(13.0).line_height(18.0).font_medium().text_color(p.ink))
        .child(kui_ui::text_el(ui, t_desc).text_size(12.5).line_height(18.0).text_color(p.muted))
        .child(kui_ui::div(ui).flex_1())
        .child(
            kui_ui::div(ui)
                .pt(if mobile { 6.0 } else { 10.0 })
                .child(kui_ui::text_el(ui, t_meta).text_size(12.0).line_height(16.0).text_color(p.faint)),
        );

    if !checked {
        card = card.bg(p.subtle).border_1().border_color(p.line_soft).hover_bg(p.hover);
    } else if !pill_ready {
        card = card.bg(p.card).border_1().border_color(p.line_strong);
        if !p.dark { card = card.shadow_sm(); }
    }
    card
}

fn render_first_agent_step(
    s: const OnboardingScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    mobile: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let is_zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let tpl_surface_id = key(base, "tpl-pill");
    let active_tpl_eid = template_eid(base, s.selected_template);
    let tpl_pill_ready = ui.bounds_of(tpl_surface_id).size.width >= 1.0
        && ui.bounds_of(active_tpl_eid).size.height >= 1.0;

    var grid = kui_ui::div(ui)
        .id_u64(tpl_surface_id)
        .relative()
        .w_full()
        .gap(12.0);
    if mobile {
        grid = grid.flex_col();
    } else {
        grid = grid.flex_row().items_stretch();
    }
    if s.templates.len > 0 {
        grid = grid.child(kui::pro_pill_indicator(
            ui,
            tpl_surface_id,
            active_tpl_eid,
            12.0,
            p.card,
            p.line_strong,
            !p.dark,
        ));
    }

    for ti in 0..s.templates.len {
        grid = grid.child(render_template_card(s, ui, base, ti, mobile, tpl_pill_ready, p));
    }

    var root = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .child(render_step_head(
            ui,
            4,
            kui::tr(ui, "Create your first agent", "创建首个智能体"),
            kui::tr(
                ui,
                "Pick a starter workflow. You can edit its prompt, triggers, and tools right after.",
                "选择一个起始工作流，稍后即可自由调整提示词、触发器与工具。",
            ),
            mobile,
            p,
        ))
        .child(grid);

    let active_idx = active_template_idx(s);
    if active_idx >= 0 {
        let tpl = s.templates[active_idx];
        let t_name = tpl_name_text(tpl, is_zh);
        let t_meta = tpl_meta_text(tpl, is_zh);
        let preview_vtx = kui::pro_view_transition(
            ui,
            key(base, "tpl-preview-tx"),
            kui_ui::eid_hash(tpl.id) as i64,
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(kui::pro_icon(ui, tpl.icon, 14.0, p.blue).flex_none())
                        .child(kui_ui::text_el(ui, t_name).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, str("· ", t_meta)).flex_1().min_w_0().text_size(12.0).text_color(p.muted).truncate()),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .px_pad(7.0)
                        .py_pad(1.0)
                        .rounded(5.0)
                        .bg(p.green_soft)
                        .whitespace_nowrap()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Starter ready", "模板就绪")).text_size(11.0).font_medium().text_color(p.green_ink).whitespace_nowrap()),
                ),
        );
        root = root.child(
            kui_ui::div(ui)
                .w_full()
                .mt(12.0)
                .px_pad(14.0)
                .py_pad(10.0)
                .rounded(10.0)
                .bg(p.subtle)
                .border_1()
                .border_color(p.line)
                .child(preview_vtx),
        );
    }

    root.child(render_step_footer(ui, base, true, kui::tr(ui, "Create agent", "创建智能体"), p))
}

// --- Completion / Success View ---

fn render_next_action_row(
    ui: kui_ui::Ui&,
    base: u64,
    idx: i64,
    icon: kui::ProIcon,
    title: const u8[:],
    desc: const u8[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    var row = kui_ui::div(ui)
        .id_u64(next_action_eid(base, idx))
        .role(kgpui::Role.Button)
        .aria_label(title)
        .tab_index(0)
        .w_full()
        .min_h(56.0)
        .px_pad(14.0)
        .py_pad(8.0)
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .cursor_pointer()
        .flex_row()
        .items_center()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .size(28.0).flex_none().rounded(8.0).bg(p.chip)
                .flex_row().items_center().justify_center()
                .child(kui::pro_icon(ui, icon, 15.0, p.ink)),
        )
        .child(
            kui_ui::div(ui)
                .flex_1().min_w_0().flex_col().gap(1.0)
                .child(kui_ui::text_el(ui, title).text_size(13.0).line_height(18.0).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, desc).text_size(12.5).line_height(18.0).text_color(p.muted)),
        )
        .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 15.0, p.faint));
    if idx > 0 { row = row.border_t_1().border_color(p.line_soft); }
    row
}

fn render_success_view(
    s: const OnboardingScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    p: kui::ProPalette,
) -> kui_ui::El {
    let is_zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let first_name = first_name_of(s.user_name);
    let ws_display: const u8[:] = if s.workspace.len > 0 { s.workspace } else { "Acme" };

    let heading_txt = if is_zh {
        buf128(str("一切就绪，", first_name))
    } else {
        buf128(str("You're all set, ", first_name))
    };
    let sub_txt = if is_zh {
        buf128(str(ws_display, " 已配置完成，选择下一步开始使用。"))
    } else {
        buf128(str(ws_display, " is ready. Pick where you'd like to start."))
    };

    let next_card = kui_ui::div(ui)
        .w_full()
        .mt(20.0)
        .py_pad(4.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .child(render_next_action_row(
            ui,
            base,
            0,
            kui::ProIcon.Thread,
            kui::tr(ui, "Open Chat", "打开对话"),
            kui::tr(ui, "Ask your new agent its first question in the workspace.", "在工作区向新智能体提出第一个问题。"),
            p,
        ))
        .child(render_next_action_row(
            ui,
            base,
            1,
            kui::ProIcon.Grid,
            kui::tr(ui, "Browse Integrations", "浏览集成"),
            kui::tr(ui, "Connect more data sources and configure tool permissions.", "连接更多数据源并配置工具权限策略。"),
            p,
        ))
        .child(render_next_action_row(
            ui,
            base,
            2,
            kui::ProIcon.UsageChart,
            kui::tr(ui, "View Analytics", "查看分析"),
            kui::tr(ui, "Monitor agent runs, response quality, and team usage.", "追踪智能体运行情况、响应质量与团队用量。"),
            p,
        ));

    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .size(36.0)
                .mb(16.0)
                .rounded_full()
                .bg(kui_ui::rgb(0x1e8a4f))
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_svg(ui, BOLD_CHECK_SVG, 18.0, 24.0, kui_ui::rgb(0xffffff))),
        )
        .child(kui_ui::text_el(ui, heading_txt).text_size(22.0).line_height(30.0).font_medium().text_color(p.strong))
        .child(kui_ui::div(ui).mt(4.0).child(kui_ui::text_el(ui, sub_txt).text_size(13.0).line_height(20.0).text_color(p.muted)))
        .child(next_card)
}

// --- Loading Skeleton (onboarding.rs:2792-2934) ---

fn render_skel_aside_row(ui: kui_ui::Ui&, idx: i64, phase: f32) -> kui_ui::El {
    let shift: f32 = (idx * 0.06) as f32;
    let shift2: f32 = (idx * 0.08) as f32;
    kui_ui::div(ui)
        .p(8.0)
        .flex_row()
        .items_center()
        .gap(10.0)
        .child(kui::pro_skeleton_bar_shimmer(ui, 16.0, 16.0, 999.0, phase + shift))
        .child(
            kui_ui::div(ui)
                .flex_col()
                .gap(5.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 118.0, 12.0, 4.0, phase + shift))
                .child(kui::pro_skeleton_bar_shimmer(ui, 80.0, 10.0, 4.0, phase + shift2)),
        )
}

fn render_skel_tool_row(ui: kui_ui::Ui&, idx: i64, phase: f32, p: kui::ProPalette) -> kui_ui::El {
    let shift: f32 = (idx * 0.05) as f32;
    let shift2: f32 = (idx * 0.07) as f32;
    var row = kui_ui::div(ui)
        .w_full()
        .h(56.0)
        .px_pad(14.0)
        .flex_row()
        .items_center()
        .gap(12.0)
        .child(kui::pro_skeleton_bar_shimmer(ui, 28.0, 28.0, 8.0, phase + shift))
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .gap(6.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 104.0, 12.0, 4.0, phase + shift))
                .child(kui::pro_skeleton_bar_shimmer(ui, 236.0, 11.0, 4.0, phase + shift2)),
        )
        .child(kui::pro_skeleton_bar_shimmer(ui, 32.0, 20.0, 999.0, phase + shift));
    if idx > 0 { row = row.border_t_1().border_color(p.line_soft); }
    row
}

fn render_skeleton(
    s: const OnboardingScreen&,
    ui: kui_ui::Ui&,
    stacked: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let phase: f32 = if rm {
        0.25
    } else {
        ui.request_animation_frame();
        let elapsed = max(0.0, kui_ui::now_secs() - max(0.0, s.started_at));
        let cyc = elapsed / 1.4;
        (cyc - floor(cyc)) as f32
    };

    var aside_rows = kui_ui::div(ui).w_full().flex_col().gap(8.0);
    for idx in 0..4 {
        aside_rows = aside_rows.child(render_skel_aside_row(ui, idx, phase));
    }

    var aside_skel = kui_ui::div(ui)
        .flex_col()
        .gap(18.0)
        .child(
            kui_ui::div(ui)
                .flex_col()
                .gap(8.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 88.0, 11.0, 4.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, 196.0, 20.0, 6.0, phase + 0.08))
                .child(kui::pro_skeleton_bar_shimmer(ui, 172.0, 12.0, 4.0, phase + 0.14)),
        )
        .child(aside_rows);
    if stacked {
        aside_skel = aside_skel.w_full().max_w(600.0);
    } else {
        aside_skel = aside_skel.w(248.0).flex_none();
    }

    var card_rows = kui_ui::div(ui)
        .w_full()
        .py_pad(6.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col();
    for idx in 0..6 {
        card_rows = card_rows.child(render_skel_tool_row(ui, idx, phase, p));
    }

    let card_skel = kui_ui::div(ui)
        .flex_1()
        .w_full()
        .max_w(600.0)
        .min_w_0()
        .flex_col()
        .gap(16.0)
        .child(
            kui_ui::div(ui)
                .flex_col()
                .gap(8.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 74.0, 11.0, 4.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, 210.0, 22.0, 6.0, phase + 0.05))
                .child(kui::pro_skeleton_bar_shimmer(ui, 340.0, 12.0, 4.0, phase + 0.10)),
        )
        .child(card_rows);

    var wrap = kui_ui::div(ui).w_full().pt(16.0).px_pad(40.0).pb(64.0);
    if stacked {
        wrap = wrap.flex_col().items_center().gap(28.0);
    } else {
        wrap = wrap.flex_row().justify_center().items_start().gap(64.0);
    }
    wrap.child(aside_skel).child(card_skel)
}

// --- Onboarding Page Renderer (Standalone or Hosted Inside AppShell) ---

fn render_page(
    s: OnboardingScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    main_w: f32,
) -> kui_ui::El {
    let p = kui::pro_palette();
    let stacked = main_w < 920.0;
    let mobile = main_w < 620.0;

    // Top sticky breadcrumb bar (`Home / Getting started`, NO bottom border per onboarding.rs:2957)
    let crumb_home_id = key(base, "crumb-home");
    let crumb_hov = ui.is_hovered(crumb_home_id);
    let home_lbl = kui::tr(ui, "Home", "首页");
    var top_bar = kui_ui::div(ui)
        .w_full()
        .h(48.0)
        .flex_none()
        .px_pad(20.0)
        .bg(p.panel)
        .flex_row()
        .items_center()
        .justify_between()
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(8.0)
                .whitespace_nowrap()
                .child(
                    kui_ui::div(ui)
                        .id_u64(crumb_home_id)
                        .role(kgpui::Role.Button)
                        .aria_label(home_lbl)
                        .tab_index(0)
                        .rounded(4.0)
                        .focus_ring(p.focus)
                        .cursor_pointer()
                        .child(kui_ui::text_el(ui, home_lbl).text_size(13.0).text_color(if crumb_hov { p.ink } else { p.muted })),
                )
                .child(kui_ui::text_el(ui, "/").text_size(13.0).text_color(p.faint))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Getting started", "快速开始")).text_size(13.0).font_medium().text_color(p.ink)),
        );

    if !s.empty && !s.loading {
        let dismiss_id = key(base, "dismiss-setup");
        let dis_hov = ui.is_hovered(dismiss_id);
        top_bar = top_bar.child(
            kui_ui::div(ui)
                .id_u64(dismiss_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Dismiss setup", "稍后设置"))
                .tab_index(0)
                .px_pad(8.0)
                .h(26.0)
                .rounded(6.0)
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .whitespace_nowrap()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Dismiss", "关闭向导")).text_size(12.0).text_color(if dis_hov { p.ink } else { p.faint })),
        );
    }

    let body = if s.loading {
        render_skeleton(s, ui, stacked, p)
    } else if s.empty {
        let resume_el, _ = kui::pro_btn(
            ui,
            str(s.id_str, "-restart-onboarding"),
            kui::tr(ui, "Resume setup", "继续配置"),
            kui::ProBtnStyle.Primary,
            32.0,
        );
        kui_ui::div(ui)
            .w_full()
            .pt(48.0)
            .px_pad(20.0)
            .flex_col()
            .items_center()
            .child(
                kui::pro_empty_state(
                    ui,
                    kui::ProIcon.Sparkles,
                    kui::tr(ui, "Workspace setup dismissed", "工作区向导已收起"),
                    kui::tr(
                        ui,
                        "You can resume connecting tools, inviting teammates, or creating starter agents anytime.",
                        "随时可重新打开向导，继续连接工具、邀请成员或创建智能体。",
                    ),
                )
                .max_w(440.0)
                .child(kui_ui::div(ui).mt(4.0).child(resume_el)),
            )
    } else {
        let step_tx_idx: i64 = if s.completed { 4 } else { s.current_step.index() };
        let step_content = if s.completed {
            render_success_view(s, ui, base, p)
        } else {
            match s.current_step {
                Workspace => render_workspace_step(s, ui, base, mobile, p),
                Tools => render_tools_step(s, ui, base, mobile, p),
                InviteTeam => render_invites_step(s, ui, base, mobile, p),
                FirstAgent => render_first_agent_step(s, ui, base, mobile, p),
            }
        };

        let aside = render_checklist_aside(s, ui, base, stacked, mobile, p);
        let card = kui_ui::div(ui)
            .flex_1()
            .w_full()
            .max_w(600.0)
            .min_w_0()
            .child(kui::pro_step_transition(ui, key(base, "wizard-step-tx"), step_tx_idx, step_content));

        if stacked {
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .items_center()
                .gap(28.0)
                .pt(12.0)
                .px_pad(if mobile { 16.0 } else { 32.0 })
                .pb(48.0)
                .child(aside)
                .child(card)
        } else {
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .justify_center()
                .items_start()
                .gap(64.0)
                .pt(16.0)
                .px_pad(40.0)
                .pb(64.0)
                .child(aside)
                .child(card)
        }
    };

    var page = kui_ui::div(ui)
        .id_u64(key(base, "page"))
        .relative()
        .size_full()
        .min_h_0()
        .bg(p.panel)
        .flex_col()
        .overflow_hidden();

    // Emit click-outside scrim BEFORE `scroll`/`body` so the role menu overlay inside `body` sits above it!
    if s.role_menu_open && !s.loading && !s.empty && !s.completed && s.current_step == OnboardingStep.InviteTeam {
        page = page.child(
            kui_ui::div(ui)
                .id_u64(key(base, "role-scrim"))
                .absolute()
                .overlay()
                .z_index(19)
                .inset_0(),
        );
    }

    page = page
        .child(top_bar)
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "scroll"))
                .flex_1()
                .min_h_0()
                .w_full()
                .overflow_y_scroll()
                .child(body),
        );

    if s.link_copied {
        page = page.child(kui::pro_timed_toast(
            ui,
            key(base, "copy-toast"),
            s.toast_timer,
            kui::tr(ui, "Invite link copied to clipboard", "邀请链接已复制到剪贴板"),
        ));
    }
    page
}

// --- Top-Level Screen Render (Full AppShell with Projects Group, Side Cards & User Footer) ---

fn render(s: OnboardingScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let base = kui_ui::eid_hash(s.id_str);
    let shell_base = key(base, "shell");

    s.update(ui, base);

    if s.standalone {
        return s.render_page(ui, base, ui.viewport_w);
    }

    let side_w = s.shell.page_sidebar_width(ui, shell_base);
    let inset_pad: f32 = if s.shell.layout == kui::AppShellLayout.Flat {
        0.0
    } else if side_w == 0.0 {
        16.0
    } else {
        8.0
    };
    let main_w = max(1.0, ui.viewport_w - side_w - inset_pad);
    let page = s.render_page(ui, base, main_w);

    let items: kui::ShellNavItem[8] = [
        kui::ShellNavItem { id: "home", label: kui::tr(ui, "Home", "首页"), icon: kui::ProIcon.Home },
        kui::ShellNavItem { id: "chat", label: kui::tr(ui, "Chat", "对话"), icon: kui::ProIcon.Thread },
        kui::ShellNavItem { id: "analytics", label: kui::tr(ui, "Analytics", "分析"), icon: kui::ProIcon.UsageChart },
        kui::ShellNavItem { id: "integrations", label: kui::tr(ui, "Integrations", "集成"), icon: kui::ProIcon.Grid },
        kui::ShellNavItem { id: "q3", label: kui::tr(ui, "Q3 Campaign", "Q3 推广活动"), icon: kui::ProIcon.ProjectFolder },
        kui::ShellNavItem { id: "brand", label: kui::tr(ui, "Brand assets", "品牌资产"), icon: kui::ProIcon.ProjectFolder },
        kui::ShellNavItem { id: "hiring", label: kui::tr(ui, "Hiring", "团队招新"), icon: kui::ProIcon.ProjectFolder },
        kui::ShellNavItem { id: "research", label: kui::tr(ui, "Research", "研究"), icon: kui::ProIcon.ProjectFolder },
    ];
    let groups: kui::ShellNavGroup[2] = [
        kui::ShellNavGroup { heading: "", start_idx: 0, count: 4 },
        kui::ShellNavGroup { heading: kui::tr(ui, "Projects", "项目"), start_idx: 4, count: 4 },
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
        s.emit(OnboardingEvent.Navigate { target: buf48(s.shell.last_event_arg) });
    }
    root
}

// --- Session-Isolated Preview Demo ---

var previews: OnboardingScreen[16] = [OnboardingScreen {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if ui.begin_demo("onboarding:preview") {
        s = new("onboarding");
    }
    s.render(ui)
}
