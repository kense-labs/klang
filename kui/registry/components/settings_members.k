// SettingsMembers — Workspace members, seat allocation, pending invitations, role/plan access,
// bulk selection actions, 2FA management, verified domain auto-join, and teams management inside
// AppShell (Settings preset) or standalone mode.
// 1:1 source-level pure-K port of KUI registry/src/components/settings_members.rs.

namespace kui_settings_members;

import std;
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
import primitives.editor;
import primitives.pro_icons;
import components.pro_chrome;
import components.app_shell;

const MAX_MEMBERS: i64 = 32;
const MAX_TEAMS: i64 = 16;
const MAX_TEAM_MEMBERS: i64 = 16;

const SVG_INFO_CIRCLE: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"10\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></circle><path d=\"M12 16V12\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M12.125 8.25H12M12.25 8.25C12.25 8.11193 12.1381 8 12 8C11.8619 8 11.75 8.11193 11.75 8.25C11.75 8.38807 11.8619 8.5 12 8.5C12.1381 8.5 12.25 8.38807 12.25 8.25Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

const SVG_FUNNEL: const u8[:] = "<path d=\"M8.85746 12.5061C6.36901 10.6456 4.59564 8.59915 3.62734 7.44867C3.3276 7.09253 3.22938 6.8319 3.17033 6.3728C2.96811 4.8008 2.86701 4.0148 3.32795 3.5074C3.7889 3 4.60404 3 6.23433 3H17.7657C19.396 3 20.2111 3 20.672 3.5074C21.133 4.0148 21.0319 4.8008 20.8297 6.37281C20.7706 6.83191 20.6724 7.09254 20.3726 7.44867C19.403 8.60062 17.6261 10.6507 15.1326 12.5135C14.907 12.6821 14.7583 12.9567 14.7307 13.2614C14.4837 15.992 14.2559 17.4876 14.1141 18.2442C13.8853 19.4657 12.1532 20.2006 11.226 20.8563C10.6741 21.2466 10.0043 20.782 9.93278 20.1778C9.79643 19.0261 9.53961 16.6864 9.25927 13.2614C9.23409 12.9539 9.08486 12.6761 8.85746 12.5061Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

const SVG_USER_PLUS: const u8[:] = "<path d=\"M3 20.5002C3.28417 16.8058 6.3 13.7193 10.0008 13.5379C10.3134 13.5226 10.6446 13.5097 11 13.5L11.995 13.5663C12.6939 13.6129 13.3665 13.7543 14 13.9777\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M18 15.5V21.5M21 18.5L15 18.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><circle cx=\"11\" cy=\"6.5\" r=\"4\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></circle>";

// --- Key & Buffer Helpers ---

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn domain_switch_eid(id_str: const u8[:]) -> u64 {
    kui_ui::eid_hash(str(id_str, "-sw-domain-auto-join"))
}

fn buf64(src: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    var n = min(src.len, 64);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf128(src: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    var n = min(src.len, 128);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf160(src: const u8[:]) -> u8[..160] {
    var out: u8[..160] = [];
    var n = min(src.len, 160);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf256(src: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    var n = min(src.len, 256);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(src[0..n]); }
    out
}

fn trim_ascii(src: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    var hi: i64 = src.len;
    while lo < hi && (src[lo] == ' ' || src[lo] == '\t' || src[lo] == '\r' || src[lo] == '\n') { lo += 1; }
    while hi > lo && (src[hi - 1] == ' ' || src[hi - 1] == '\t' || src[hi - 1] == '\r' || src[hi - 1] == '\n') { hi -= 1; }
    src[lo..hi]
}

fn to_ascii_lower_128(src: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    var n = min(src.len, 128);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 { n -= 1; }
    for i in 0..n {
        var b = src[i];
        if b >= 'A' && b <= 'Z' { b += 32; }
        out.push(b);
    }
    out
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

fn contains_byte(src: const u8[:], needle: u8) -> bool {
    for b in src {
        if b == needle { return true; }
    }
    false
}

// --- Public Data Model & Pure Logic (1:1 Rust Parity) ---

// Active top-level tab on SettingsMembersScreen.
enum MembersTab {
    Members,
    PendingInvites,
    Teams,
}

fn tab_label(ui: const kui_ui::Ui&, t: MembersTab) -> const u8[:] {
    match t {
        Members => kui::tr(ui, "Members", "成员"),
        PendingInvites => kui::tr(ui, "Pending invites", "待接受邀请"),
        Teams => kui::tr(ui, "Teams", "团队"),
    }
}

fn tab_to_int(t: MembersTab) -> i64 {
    match t {
        Members => 0,
        PendingInvites => 1,
        Teams => 2,
    }
}

fn tab_from_int(v: i64) -> MembersTab {
    if v == 1 { return MembersTab.PendingInvites; }
    if v == 2 { return MembersTab.Teams; }
    MembersTab.Members
}

// Workspace permission role assigned to a member or pending invite.
enum MemberRole {
    Owner,
    Admin,
    Member,
    Viewer,
    Guest,
}

const ALL_ROLES: MemberRole[5] = [
    MemberRole.Owner,
    MemberRole.Admin,
    MemberRole.Member,
    MemberRole.Viewer,
    MemberRole.Guest,
];

const INVITE_ROLES: MemberRole[4] = [
    MemberRole.Owner,
    MemberRole.Admin,
    MemberRole.Member,
    MemberRole.Guest,
];

fn is_admin(r: MemberRole) -> bool {
    r == MemberRole.Owner || r == MemberRole.Admin
}

fn role_label(ui: const kui_ui::Ui&, r: MemberRole) -> const u8[:] {
    match r {
        Owner => kui::tr(ui, "Owner", "所有者"),
        Admin => kui::tr(ui, "Admin", "管理员"),
        Member => kui::tr(ui, "Member", "成员"),
        Viewer => kui::tr(ui, "Viewer", "只读成员"),
        Guest => kui::tr(ui, "Guest", "访客"),
    }
}

fn role_icon(r: MemberRole) -> kui::ProIcon {
    match r {
        Owner => kui::ProIcon.Shield,
        Admin => kui::ProIcon.Shield,
        Member => kui::ProIcon.User,
        Viewer => kui::ProIcon.Eye,
        Guest => kui::ProIcon.Eye,
    }
}

fn role_to_int(r: MemberRole) -> i64 {
    match r {
        Owner => 0,
        Admin => 1,
        Member => 2,
        Viewer => 3,
        Guest => 4,
    }
}

fn role_from_int(v: i64) -> MemberRole {
    if v == 0 { return MemberRole.Owner; }
    if v == 1 { return MemberRole.Admin; }
    if v == 3 { return MemberRole.Viewer; }
    if v == 4 { return MemberRole.Guest; }
    MemberRole.Member
}

// Seat plan tier assigned to an individual member.
enum MemberPlan {
    Business,
    Pro,
    Free,
}

const ALL_PLANS: MemberPlan[3] = [
    MemberPlan.Business,
    MemberPlan.Pro,
    MemberPlan.Free,
];

fn plan_label(ui: const kui_ui::Ui&, pl: MemberPlan) -> const u8[:] {
    match pl {
        Business => kui::tr(ui, "Business", "商业版"),
        Pro => kui::tr(ui, "Pro", "专业版"),
        Free => kui::tr(ui, "Free", "免费版"),
    }
}

fn plan_to_int(pl: MemberPlan) -> i64 {
    match pl {
        Business => 0,
        Pro => 1,
        Free => 2,
    }
}

fn plan_from_int(v: i64) -> MemberPlan {
    if v == 0 { return MemberPlan.Business; }
    if v == 2 { return MemberPlan.Free; }
    MemberPlan.Pro
}

// Membership status for a workspace roster row.
enum MemberStatus {
    Active,
    Invited,
}

// Workspace member or invited email entry.
struct WorkspaceMember {
    id: u8[..64] = [],
    has_name: bool = false,
    name: u8[..128] = [],
    email: u8[..128] = [],
    role: MemberRole = MemberRole.Member,
    plan: MemberPlan = MemberPlan.Pro,
    usage: f32 = 0.0,
    status: MemberStatus = MemberStatus.Active,
    invited: bool = false,
    two_factor: bool = false,
}

fn member_active(
    id: const u8[:],
    name: const u8[:],
    email: const u8[:],
    role: MemberRole,
    plan: MemberPlan,
    usage: f32,
    two_factor: bool,
) -> WorkspaceMember {
    WorkspaceMember {
        id: buf64(id),
        has_name: true,
        name: buf128(name),
        email: buf128(email),
        role: role,
        plan: plan,
        usage: kui_ui::clamp01(usage),
        status: MemberStatus.Active,
        invited: false,
        two_factor: two_factor,
    }
}

fn member_invited(
    id: const u8[:],
    email: const u8[:],
    role: MemberRole,
    plan: MemberPlan,
) -> WorkspaceMember {
    WorkspaceMember {
        id: buf64(id),
        has_name: false,
        name: [],
        email: buf128(email),
        role: role,
        plan: plan,
        usage: 0.0,
        status: MemberStatus.Invited,
        invited: true,
        two_factor: false,
    }
}

fn display_name(m: const WorkspaceMember&) -> const u8[:] {
    if m.has_name && m.name.len > 0 { return m.name; }
    m.email
}

// Workspace team grouping member ids.
struct WorkspaceTeam {
    id: u8[..64] = [],
    name: u8[..128] = [],
    description: u8[..256] = [],
    member_ids: u8[..64][..16] = [],
}

fn team_new(
    id: const u8[:],
    name: const u8[:],
    description: const u8[:],
    member_ids: const (const u8[:])[:],
) -> WorkspaceTeam {
    var ids: u8[..64][..16] = [];
    let n = min(member_ids.len, MAX_TEAM_MEMBERS);
    for i in 0..n {
        ids.push(buf64(member_ids[i]));
    }
    WorkspaceTeam {
        id: buf64(id),
        name: buf128(name),
        description: buf256(description),
        member_ids: ids,
    }
}

// Computed overview statistics for the seat summary header.
struct SeatOverview {
    total_members: i64 = 0,
    active_count: i64 = 0,
    invited_count: i64 = 0,
    seat_limit: i64 = 10,
    admin_count: i64 = 0,
}

// Compute seat and role totals from the current roster (clamping seat_limit >= total_members).
fn compute_seat_overview(members: const WorkspaceMember[:], seat_limit: i64) -> SeatOverview {
    let total_members = members.len;
    var invited_count: i64 = 0;
    var admin_count: i64 = 0;
    for i in 0..members.len {
        if members[i].invited || members[i].status == MemberStatus.Invited {
            invited_count += 1;
        }
        if is_admin(members[i].role) {
            admin_count += 1;
        }
    }
    let active_count = max(0, total_members - invited_count);
    SeatOverview {
        total_members: total_members,
        active_count: active_count,
        invited_count: invited_count,
        seat_limit: max(seat_limit, total_members),
        admin_count: admin_count,
    }
}

// Filter workspace members by tab, optional role filter, and case-insensitive name/email search.
fn filter_members(
    members: const WorkspaceMember[:],
    tab: MembersTab,
    has_role_filter: bool = false,
    role_filter: MemberRole = MemberRole.Member,
    query: const u8[:] = "",
) -> i64[..32] {
    let q = trim_ascii(query);
    var out: i64[..32] = [];
    for idx in 0..members.len {
        if out.len >= MAX_MEMBERS { break; }
        let m = members[idx];
        let inv = m.invited || m.status == MemberStatus.Invited;
        if tab == MembersTab.PendingInvites && !inv {
            continue;
        }
        if has_role_filter && m.role != role_filter {
            continue;
        }
        let text_ok = q.len == 0
            || kui::contains_ci(m.email, q)
            || (m.has_name && m.name.len > 0 && kui::contains_ci(m.name, q));
        if text_ok {
            out.push(idx);
        }
    }
    out
}

// Sample workspace members matching the reference Settings / Teams DOM.
fn default_workspace_members() -> WorkspaceMember[..32] {
    var out: WorkspaceMember[..32] = [];
    out.push(member_active("alex", "Alex Morgan", "alex@acme.com", MemberRole.Admin, MemberPlan.Business, 0.68, true));
    out.push(member_active("jonas", "Jonas Weber", "jonas@acme.com", MemberRole.Admin, MemberPlan.Business, 0.42, true));
    out.push(member_active("mara", "Mara Klein", "mara@acme.com", MemberRole.Member, MemberPlan.Pro, 0.81, true));
    out.push(member_active("lea", "Lea Braun", "lea@acme.com", MemberRole.Member, MemberPlan.Pro, 0.23, false));
    out.push(member_active("tom", "Tom Fischer", "tom@acme.com", MemberRole.Viewer, MemberPlan.Free, 0.05, false));
    out.push(member_invited("sam", "sam@acme.com", MemberRole.Member, MemberPlan.Pro));
    out
}

// Sample workspace teams for the Teams tab.
fn default_workspace_teams() -> WorkspaceTeam[..16] {
    var out: WorkspaceTeam[..16] = [];
    let p_ids: (const u8[:])[3] = ["alex", "jonas", "mara"];
    let e_ids: (const u8[:])[3] = ["jonas", "mara", "lea"];
    let d_ids: (const u8[:])[3] = ["alex", "lea", "tom"];
    out.push(team_new("product", "Product & Leadership", "Roadmap, launches, and workspace administration", p_ids));
    out.push(team_new("engineering", "Engineering", "Core platform, agents, and deployment pipelines", e_ids));
    out.push(team_new("design", "Design & Research", "Brand systems, user research, and QA review", d_ids));
    out
}

// Events emitted by SettingsMembersScreen (all 9 Rust variants).
enum SettingsMembersEvent {
    Navigate { label: u8[..64] },
    Invited { email: u8[..128], role: MemberRole },
    InviteResent { email: u8[..128] },
    RoleChanged { member_id: u8[..64], role: MemberRole },
    PlanChanged { member_id: u8[..64], plan: MemberPlan },
    Removed { member_id: u8[..64] },
    DomainAutoJoinChanged { enabled: bool },
    ExportedCsv { count: i64 },
    TeamCreated { name: u8[..128] },
}

enum PopoverKind {
    None,
    RoleFilter,
    RowRole,
    RowPlan,
    RowMore,
    BulkRole,
}

// KUI Pro Settings / Members & Teams screen (`settings-members`).
struct SettingsMembersScreen {
    id_str: const u8[:] = "settings-members",
    shell: kui::AppShell = kui::AppShell {
        id_str: "settings-members-shell",
        preset: kui::AppShellPreset.Settings,
        active_nav: 5,
        back_label: "Settings",
        side_cards: false,
        has_work_area: false,
        panel_open: false,
        ..
    },
    workspace_name: u8[..128] = [],
    user_name: u8[..128] = [],
    user_email: u8[..128] = [],
    standalone: bool = false,
    loading: bool = false,
    empty: bool = false,
    me: u8[..64] = [],
    seat_limit: i64 = 10,
    tab: MembersTab = MembersTab.Members,
    members: WorkspaceMember[..32] = [],
    teams: WorkspaceTeam[..16] = [],
    selected_ids: u8[..64][..32] = [],
    has_role_filter: bool = false,
    role_filter: MemberRole = MemberRole.Member,
    invite_open: bool = false,
    invite_role: MemberRole = MemberRole.Member,
    team_form_open: bool = false,
    domain_auto_join: bool = true,
    verified_domain: u8[..128] = [],
    popover_kind: PopoverKind = PopoverKind.None,
    popover_row: i64 = -1,
    row_strip_cache: PopoverKind[32] = [PopoverKind.RowMore; 32],
    last_selected_count: i64 = 0,
    next_invite_seq: i64 = 7,
    next_team_seq: i64 = 4,
    search_ed: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Search, .. },
    invite_email_ed: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Single, .. },
    team_name_ed: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Single, .. },
    team_desc_ed: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Single, .. },
    toast_msg: u8[..160] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    started_at: f64 = -1.0,
    page_width: f32 = 960.0,
    last_vp_w: f32 = 0.0,
    events: SettingsMembersEvent[..16] = [],
}

fn init_editors(s: SettingsMembersScreen&, base: u64) {
    s.search_ed = kui::Editor { id: key(base, "search-editor"), mode: kui::InputMode.Search, .. };
    s.invite_email_ed = kui::Editor { id: key(base, "invite-email-editor"), mode: kui::InputMode.Single, .. };
    s.team_name_ed = kui::Editor { id: key(base, "team-name-editor"), mode: kui::InputMode.Single, .. };
    s.team_desc_ed = kui::Editor { id: key(base, "team-desc-editor"), mode: kui::InputMode.Single, .. };
}

fn ensure_editors(s: SettingsMembersScreen&, base: u64) {
    let search_eid = key(base, "search-editor");
    if s.search_ed.id != search_eid {
        init_editors(s, base);
    }
}

fn init_screen(s: SettingsMembersScreen&, id: const u8[:]) {
    let base = kui_ui::eid_hash(id);
    s.id_str = id;
    s.shell = kui::app_shell_with_active(
        kui::app_shell_with_preset(
            kui::app_shell_new("settings-members-shell", kui::AppShellLayout.Inset),
            kui::AppShellPreset.Settings,
        ),
        5,
    );
    s.workspace_name = buf128("Acme");
    s.user_name = buf128("Alex Morgan");
    s.user_email = buf128("alex@acme.com");
    s.standalone = false;
    s.loading = false;
    s.empty = false;
    s.me = buf64("alex");
    s.seat_limit = 10;
    s.tab = MembersTab.Members;
    s.members = default_workspace_members();
    s.teams = default_workspace_teams();
    s.selected_ids.resize(0);
    s.has_role_filter = false;
    s.role_filter = MemberRole.Member;
    s.invite_open = false;
    s.invite_role = MemberRole.Member;
    s.team_form_open = false;
    s.domain_auto_join = true;
    s.verified_domain = buf128("acme.com");
    s.popover_kind = PopoverKind.None;
    s.popover_row = -1;
    for i in 0..32 { s.row_strip_cache[i] = PopoverKind.RowMore; }
    s.last_selected_count = 0;
    s.next_invite_seq = 7;
    s.next_team_seq = 4;
    s.toast_msg.resize(0);
    s.toast_timer = kui::ProToastTimer {};
    s.started_at = -1.0;
    s.page_width = 960.0;
    s.last_vp_w = 0.0;
    s.events.resize(0);
    init_editors(s, base);
}

fn new(id: const u8[:] = "settings-members") -> SettingsMembersScreen {
    var s = SettingsMembersScreen {};
    init_screen(s, id);
    s
}

// --- Builders & Mutators (1:1 Rust Parity) ---

fn standalone(s: SettingsMembersScreen) -> SettingsMembersScreen {
    var out = s;
    out.standalone = true;
    out
}

fn with_standalone(s: SettingsMembersScreen, is_standalone: bool) -> SettingsMembersScreen {
    var out = s;
    out.standalone = is_standalone;
    out
}

fn with_workspace(s: SettingsMembersScreen, workspace: const u8[:]) -> SettingsMembersScreen {
    var out = s;
    out.workspace_name = buf128(workspace);
    out
}

fn with_user(s: SettingsMembersScreen, name: const u8[:], email: const u8[:]) -> SettingsMembersScreen {
    var out = s;
    out.user_name = buf128(name);
    out.user_email = buf128(email);
    out
}

fn with_me(s: SettingsMembersScreen, me_id: const u8[:]) -> SettingsMembersScreen {
    var out = s;
    out.me = buf64(me_id);
    deselect_member(out, out.me);
    out
}

fn with_tab(s: SettingsMembersScreen, tab: MembersTab) -> SettingsMembersScreen {
    var out = s;
    out.tab = tab;
    out
}

fn with_members(s: SettingsMembersScreen, members: const WorkspaceMember[:]) -> SettingsMembersScreen {
    var out = s;
    out.members.resize(0);
    let n = min(members.len, MAX_MEMBERS);
    for i in 0..n {
        out.members.push(members[i]);
    }
    out.selected_ids.resize(0);
    out.popover_kind = PopoverKind.None;
    out.popover_row = -1;
    out.next_invite_seq = max(out.next_invite_seq, out.members.len + 1);
    out
}

fn with_teams(s: SettingsMembersScreen, teams: const WorkspaceTeam[:]) -> SettingsMembersScreen {
    var out = s;
    out.teams.resize(0);
    let n = min(teams.len, MAX_TEAMS);
    for i in 0..n {
        out.teams.push(teams[i]);
    }
    out.next_team_seq = max(out.next_team_seq, out.teams.len + 1);
    out
}

fn with_seat_limit(s: SettingsMembersScreen, limit: i64) -> SettingsMembersScreen {
    var out = s;
    out.seat_limit = max(1, limit);
    out
}

fn with_verified_domain(s: SettingsMembersScreen, domain: const u8[:]) -> SettingsMembersScreen {
    var out = s;
    let trimmed = trim_ascii(domain);
    let clean: const u8[:] = if trimmed.len > 0 && trimmed[0] == '@' { trimmed[1..trimmed.len] } else { trimmed };
    if clean.len > 0 {
        out.verified_domain = buf128(clean);
    }
    out
}

fn with_loading(s: SettingsMembersScreen, loading: bool) -> SettingsMembersScreen {
    var out = s;
    out.loading = loading;
    out
}

fn set_loading(s: SettingsMembersScreen&, loading: bool) {
    s.loading = loading;
}

fn with_empty(s: SettingsMembersScreen, empty: bool) -> SettingsMembersScreen {
    var out = s;
    out.empty = empty;
    out
}

fn set_empty(s: SettingsMembersScreen&, empty: bool) {
    s.empty = empty;
}

// --- Events, Toast, Selection & Mutations ---

fn emit(s: SettingsMembersScreen&, ev: SettingsMembersEvent) {
    if s.events.len >= 16 {
        for i in 1..s.events.len {
            s.events[i - 1] = s.events[i];
        }
        s.events[s.events.len - 1] = ev;
        return;
    }
    s.events.push(ev);
}

fn events(s: const SettingsMembersScreen&) -> const SettingsMembersEvent[:] {
    s.events
}

fn clear_events(s: SettingsMembersScreen&) {
    s.events.resize(0);
}

fn show_toast(s: SettingsMembersScreen&, msg: const u8[:]) {
    s.toast_msg = buf160(msg);
    s.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

fn is_selected(s: const SettingsMembersScreen&, member_id: const u8[:]) -> bool {
    for i in 0..s.selected_ids.len {
        if s.selected_ids[i] == member_id { return true; }
    }
    false
}

fn select_member(s: SettingsMembersScreen&, member_id: const u8[:]) {
    if member_id == s.me || is_selected(s, member_id) || s.selected_ids.len >= MAX_MEMBERS { return; }
    s.selected_ids.push(buf64(member_id));
}

fn deselect_member(s: SettingsMembersScreen&, member_id: const u8[:]) {
    var pos: i64 = -1;
    for i in 0..s.selected_ids.len {
        if s.selected_ids[i] == member_id {
            pos = i;
            break;
        }
    }
    if pos < 0 { return; }
    for i in (pos + 1)..s.selected_ids.len {
        s.selected_ids[i - 1] = s.selected_ids[i];
    }
    s.selected_ids.resize(s.selected_ids.len - 1);
}

fn toggle_select_member(s: SettingsMembersScreen&, member_id: const u8[:]) {
    if member_id == s.me { return; }
    if is_selected(s, member_id) {
        deselect_member(s, member_id);
    } else {
        select_member(s, member_id);
    }
}

fn clear_selection(s: SettingsMembersScreen&) {
    s.selected_ids.resize(0);
}

fn remove_member_at(s: SettingsMembersScreen&, idx: i64) {
    if idx < 0 || idx >= s.members.len { return; }
    let removed_id = s.members[idx].id;
    deselect_member(s, removed_id);
    for i in (idx + 1)..s.members.len {
        s.members[i - 1] = s.members[i];
        s.row_strip_cache[i - 1] = s.row_strip_cache[i];
    }
    s.members.resize(s.members.len - 1);
    if s.members.len < 32 {
        s.row_strip_cache[s.members.len] = PopoverKind.RowMore;
    }
}

fn active_domain(s: const SettingsMembersScreen&) -> const u8[:] {
    let trimmed = trim_ascii(s.verified_domain);
    if trimmed.len > 0 { return trimmed; }
    "acme.com"
}

fn active_workspace(s: const SettingsMembersScreen&) -> const u8[:] {
    let trimmed = trim_ascii(s.workspace_name);
    if trimmed.len > 0 { return trimmed; }
    "Acme"
}

fn submit_invite(s: SettingsMembersScreen&) -> bool {
    let raw = trim_ascii(s.invite_email_ed.value);
    if raw.len == 0 || !contains_byte(raw, '@') {
        return false;
    }
    let email = to_ascii_lower_128(raw);
    let role = s.invite_role;
    var exists = false;
    for i in 0..s.members.len {
        if ascii_eq_ci(s.members[i].email, email) {
            exists = true;
            break;
        }
    }
    if !exists && s.members.len < MAX_MEMBERS {
        let inv_id = str("inv-", s.next_invite_seq);
        s.next_invite_seq += 1;
        s.members.push(member_invited(inv_id, email, role, MemberPlan.Pro));
    }
    s.empty = false;
    s.invite_open = false;
    kui::set_text(s.invite_email_ed, "");
    s.emit(SettingsMembersEvent.Invited { email: email, role: role });
    s.show_toast(str("Invitation sent to ", email));
    true
}

fn submit_team(s: SettingsMembersScreen&) -> bool {
    let name_raw = trim_ascii(s.team_name_ed.value);
    if name_raw.len == 0 {
        return false;
    }
    let name = buf128(name_raw);
    let desc_raw = trim_ascii(s.team_desc_ed.value);
    let desc = if desc_raw.len > 0 {
        buf256(desc_raw)
    } else {
        buf256("Shared workspace agents and project permissions")
    };
    if s.teams.len < MAX_TEAMS {
        let tid = str("team-", s.next_team_seq);
        s.next_team_seq += 1;
        var ids: u8[..64][..16] = [];
        if s.me.len > 0 {
            ids.push(s.me);
        }
        s.teams.push(WorkspaceTeam {
            id: buf64(tid),
            name: name,
            description: desc,
            member_ids: ids,
        });
    }
    s.empty = false;
    s.team_form_open = false;
    kui::set_text(s.team_name_ed, "");
    kui::set_text(s.team_desc_ed, "");
    s.emit(SettingsMembersEvent.TeamCreated { name: name });
    s.show_toast(str("Created team ", name));
    true
}

fn close_popover(s: SettingsMembersScreen&) {
    s.popover_kind = PopoverKind.None;
    s.popover_row = -1;
}

// --- Frame Input Processing ---

fn handle_row_clicks(s: SettingsMembersScreen&, ui: kui_ui::Ui&, base: u64) {
    if s.empty || s.tab == MembersTab.Teams { return; }
    let count = s.members.len;
    for mi in 0..count {
        let mid = s.members[mi].id;
        let is_me = mid == s.me;
        let invited = s.members[mi].invited || s.members[mi].status == MemberStatus.Invited;
        let person = buf128(display_name(s.members[mi]));
        let email = s.members[mi].email;

        if !is_me && ui.was_clicked(key(base, str("chk-", mid))) {
            s.toggle_select_member(mid);
        }
        if ui.was_clicked(key(base, str("role-btn-", mid))) {
            if s.popover_kind == PopoverKind.RowRole && s.popover_row == mi {
                s.close_popover();
            } else {
                s.popover_kind = PopoverKind.RowRole;
                s.popover_row = mi;
                s.row_strip_cache[mi] = PopoverKind.RowRole;
            }
        }
        if ui.was_clicked(key(base, str("plan-btn-", mid))) {
            if s.popover_kind == PopoverKind.RowPlan && s.popover_row == mi {
                s.close_popover();
            } else {
                s.popover_kind = PopoverKind.RowPlan;
                s.popover_row = mi;
                s.row_strip_cache[mi] = PopoverKind.RowPlan;
            }
        }
        if ui.was_clicked(key(base, str("more-", mid))) {
            if s.popover_kind == PopoverKind.RowMore && s.popover_row == mi {
                s.close_popover();
            } else {
                s.popover_kind = PopoverKind.RowMore;
                s.popover_row = mi;
                s.row_strip_cache[mi] = PopoverKind.RowMore;
            }
        }

        if s.popover_row == mi && s.popover_kind == PopoverKind.RowRole {
            for ri in 0..5 {
                if ui.was_clicked(key(base, str("row-role-opt-", mid, "-", ri))) {
                    let r = ALL_ROLES[ri];
                    s.members[mi].role = r;
                    s.close_popover();
                    s.emit(SettingsMembersEvent.RoleChanged { member_id: mid, role: r });
                    s.show_toast(str("Updated role for ", person));
                    break;
                }
            }
        } else if s.popover_row == mi && s.popover_kind == PopoverKind.RowPlan {
            for pi in 0..3 {
                if ui.was_clicked(key(base, str("row-plan-opt-", mid, "-", pi))) {
                    let pl = ALL_PLANS[pi];
                    s.members[mi].plan = pl;
                    s.close_popover();
                    s.emit(SettingsMembersEvent.PlanChanged { member_id: mid, plan: pl });
                    s.show_toast(str("Updated plan for ", person));
                    break;
                }
            }
        } else if s.popover_row == mi && s.popover_kind == PopoverKind.RowMore {
            if invited {
                if ui.was_clicked(key(base, str("row-resend-", mid))) {
                    s.close_popover();
                    s.emit(SettingsMembersEvent.InviteResent { email: email });
                    s.show_toast(str("Resent invitation to ", email));
                }
            } else {
                if ui.was_clicked(key(base, str("row-2fa-", mid))) {
                    s.members[mi].two_factor = !s.members[mi].two_factor;
                    s.close_popover();
                    s.show_toast(str("Updated 2FA policy for ", person));
                }
            }
            if !is_me && ui.was_clicked(key(base, str("row-remove-", mid))) {
                s.remove_member_at(mi);
                s.close_popover();
                s.emit(SettingsMembersEvent.Removed { member_id: mid });
                s.show_toast(str("Removed ", person));
                return;
            }
        }
    }
}

fn update(s: SettingsMembersScreen&, ui: kui_ui::Ui&, base: u64) {
    s.ensure_editors(base);
    if s.started_at < 0.0 {
        s.started_at = kui_ui::now_secs();
    }

    let shell_overlay_open = !s.standalone && (
        s.shell.cmd_open
        || s.shell.ws_menu_open
        || s.shell.user_menu_open
        || s.shell.mobile_side_open
    );

    // Header & tab clicks
    if ui.was_clicked(key(base, "learn-more")) {
        s.show_toast("Roles: Owner · Admin · Member · Viewer · Guest");
    }
    for ti in 0..3 {
        if ui.was_clicked(key(base, str("tab-", ti))) {
            s.tab = tab_from_int(ti);
            s.close_popover();
        }
    }

    if s.loading {
        return;
    }

    // Clear-search button checked before outer search-box click
    let clear_search_hit = ui.was_clicked(key(base, "clear-member-search"));
    if clear_search_hit {
        kui::set_text(s.search_ed, "");
    }
    if !clear_search_hit && ui.was_clicked(key(base, "search-box")) {
        ui.set_focus(s.search_ed.id, false);
    }
    if s.invite_open && ui.was_clicked(key(base, "invite-email-box")) {
        ui.set_focus(s.invite_email_ed.id, false);
    }
    if s.team_form_open && ui.was_clicked(key(base, "team-name-box")) {
        ui.set_focus(s.team_name_ed.id, false);
    }
    if s.team_form_open && ui.was_clicked(key(base, "team-desc-box")) {
        ui.set_focus(s.team_desc_ed.id, false);
    }

    // Capture focus state BEFORE editor handlers clear it so `/` doesn't hijack typing
    let was_any_ed_focused = ui.is_focused(s.search_ed.id)
        || ui.is_focused(s.invite_email_ed.id)
        || ui.is_focused(s.team_name_ed.id)
        || ui.is_focused(s.team_desc_ed.id);

    // Persistent Editor input handling
    let search_ev = kui::edit_input(s.search_ed, ui);
    if search_ev == kui::EditEvent.Cancelled {
        s.close_popover();
    }

    if s.invite_open {
        let inv_ev = kui::edit_input(s.invite_email_ed, ui);
        if inv_ev == kui::EditEvent.Submitted {
            if s.submit_invite() && ui.is_focused(s.invite_email_ed.id) {
                ui.clear_focus();
            }
        } else if inv_ev == kui::EditEvent.Cancelled {
            s.invite_open = false;
            if ui.is_focused(s.invite_email_ed.id) {
                ui.clear_focus();
            }
        }
    }

    if s.team_form_open {
        let tn_ev = kui::edit_input(s.team_name_ed, ui);
        if tn_ev == kui::EditEvent.Submitted {
            if s.submit_team() && ui.is_focused(s.team_name_ed.id) {
                ui.clear_focus();
            }
        } else if tn_ev == kui::EditEvent.Cancelled {
            s.team_form_open = false;
            if ui.is_focused(s.team_name_ed.id) {
                ui.clear_focus();
            }
        }

        let td_ev = kui::edit_input(s.team_desc_ed, ui);
        if td_ev == kui::EditEvent.Submitted {
            if s.submit_team() && ui.is_focused(s.team_desc_ed.id) {
                ui.clear_focus();
            }
        } else if td_ev == kui::EditEvent.Cancelled {
            s.team_form_open = false;
            if ui.is_focused(s.team_desc_ed.id) {
                ui.clear_focus();
            }
        }
    }

    // Banner link: Usage & limits -> Navigate("Billing")
    if ui.was_clicked(key(base, "link-usage-limits")) {
        s.emit(SettingsMembersEvent.Navigate { label: buf64("Billing") });
    }

    // Toolbar clicks
    if ui.was_clicked(key(base, "btn-role-filter")) {
        if s.popover_kind == PopoverKind.RoleFilter {
            s.close_popover();
        } else {
            s.popover_kind = PopoverKind.RoleFilter;
            s.popover_row = -1;
        }
    }
    if s.popover_kind == PopoverKind.RoleFilter {
        if ui.was_clicked(key(base, "rf-all")) {
            s.has_role_filter = false;
            s.close_popover();
        }
        for ri in 0..5 {
            if ui.was_clicked(key(base, str("rf-opt-", ri))) {
                s.has_role_filter = true;
                s.role_filter = ALL_ROLES[ri];
                s.close_popover();
                break;
            }
        }
    }

    if ui.was_clicked(key(base, "btn-export")) {
        let count = s.members.len;
        s.emit(SettingsMembersEvent.ExportedCsv { count: count });
        s.show_toast(str("Exported ", count, " members as CSV"));
    }

    if ui.was_clicked(key(base, "btn-invite-members")) {
        s.invite_open = !s.invite_open;
        if s.invite_open {
            ui.set_focus(s.invite_email_ed.id, false);
        }
    }

    if s.invite_open {
        for ri in 0..4 {
            if ui.was_clicked(key(base, str("inv-role-", ri))) {
                s.invite_role = INVITE_ROLES[ri];
            }
        }
        if ui.was_clicked(key(base, "inv-cancel")) {
            s.invite_open = false;
            if ui.is_focused(s.invite_email_ed.id) { ui.clear_focus(); }
        }
        if ui.was_clicked(key(base, "inv-send")) {
            if s.submit_invite() && ui.is_focused(s.invite_email_ed.id) {
                ui.clear_focus();
            }
        }
    }

    // Bulk selection bar clicks
    if s.selected_ids.len > 0 {
        if ui.was_clicked(key(base, "bulk-role-btn")) {
            if s.popover_kind == PopoverKind.BulkRole {
                s.close_popover();
            } else {
                s.popover_kind = PopoverKind.BulkRole;
                s.popover_row = -1;
            }
        }
        if s.popover_kind == PopoverKind.BulkRole {
            for ri in 0..5 {
                if ui.was_clicked(key(base, str("bulk-role-opt-", ri))) {
                    let r = ALL_ROLES[ri];
                    var updated: i64 = 0;
                    for mi in 0..s.members.len {
                        if is_selected(s, s.members[mi].id) {
                            s.members[mi].role = r;
                            s.emit(SettingsMembersEvent.RoleChanged { member_id: s.members[mi].id, role: r });
                            updated += 1;
                        }
                    }
                    s.close_popover();
                    s.show_toast(str("Updated role for ", updated, " member(s)"));
                    break;
                }
            }
        }
        if ui.was_clicked(key(base, "bulk-remove")) {
            var kept: WorkspaceMember[..32] = [];
            var removed_n: i64 = 0;
            for mi in 0..s.members.len {
                let m = s.members[mi];
                if m.id != s.me && is_selected(s, m.id) {
                    removed_n += 1;
                    s.emit(SettingsMembersEvent.Removed { member_id: m.id });
                } else {
                    kept.push(m);
                }
            }
            s.members = kept;
            for i in 0..32 { s.row_strip_cache[i] = PopoverKind.RowMore; }
            s.selected_ids.resize(0);
            s.close_popover();
            s.show_toast(str("Removed ", removed_n, " member(s)"));
        }
        if ui.was_clicked(key(base, "bulk-clear")) {
            s.selected_ids.resize(0);
            s.close_popover();
        }
    }

    // Header select-all / indeterminate checkbox
    if !s.empty && s.tab != MembersTab.Teams && ui.was_clicked(key(base, "chk-all")) {
        let visible = filter_members(s.members, s.tab, s.has_role_filter, s.role_filter, s.search_ed.value);
        var selectable_n: i64 = 0;
        var selected_n: i64 = 0;
        for vi in 0..visible.len {
            let m = s.members[visible[vi]];
            if m.id != s.me {
                selectable_n += 1;
                if is_selected(s, m.id) { selected_n += 1; }
            }
        }
        if selectable_n > 0 {
            let all_now = selected_n == selectable_n;
            for vi in 0..visible.len {
                let mid = s.members[visible[vi]].id;
                if mid != s.me {
                    if all_now {
                        deselect_member(s, mid);
                    } else {
                        select_member(s, mid);
                    }
                }
            }
        }
    }

    // Per-row checkboxes, role/plan/more buttons & expandable strip actions
    handle_row_clicks(s, ui, base);

    // Empty-state CTAs
    if ui.was_clicked(key(base, "empty-invite-cta")) {
        s.invite_open = true;
        ui.set_focus(s.invite_email_ed.id, false);
    }
    if ui.was_clicked(key(base, "clear-filters-cta")) {
        s.has_role_filter = false;
        s.tab = MembersTab.Members;
        kui::set_text(s.search_ed, "");
    }
    if ui.was_clicked(key(base, "empty-new-team")) {
        s.team_form_open = true;
        ui.set_focus(s.team_name_ed.id, false);
    }

    // Teams tab actions
    if ui.was_clicked(key(base, "btn-new-team")) {
        s.team_form_open = !s.team_form_open;
        if s.team_form_open {
            ui.set_focus(s.team_name_ed.id, false);
        }
    }
    if s.team_form_open {
        if ui.was_clicked(key(base, "team-cancel")) {
            s.team_form_open = false;
            if ui.is_focused(s.team_name_ed.id) || ui.is_focused(s.team_desc_ed.id) { ui.clear_focus(); }
        }
        if ui.was_clicked(key(base, "team-create")) {
            if s.submit_team() && (ui.is_focused(s.team_name_ed.id) || ui.is_focused(s.team_desc_ed.id)) {
                ui.clear_focus();
            }
        }
    }

    // Track last non-zero selection count so bulk-bar-fold doesn't flash "0 selected" while closing
    if s.selected_ids.len > 0 {
        s.last_selected_count = s.selected_ids.len;
    }

    // Screen-level keyboard shortcuts: Escape closes popovers/forms/selection; `/` focuses search
    if !shell_overlay_open {
        var esc_hit = false;
        var slash_hit = false;
        for ev in ui.events {
            if ev.kind == kui_ui::UiEventKind.KeyDown {
                let kn = ui.event_key_name(ev);
                if kn == "Escape" {
                    esc_hit = true;
                } else if kn == "/" && !ev.meta && !ev.ctrl {
                    slash_hit = true;
                }
            }
        }
        if esc_hit {
            if s.popover_kind != PopoverKind.None
                || s.invite_open
                || s.team_form_open
                || s.selected_ids.len > 0
            {
                s.close_popover();
                s.invite_open = false;
                s.team_form_open = false;
                s.selected_ids.resize(0);
            }
        } else if slash_hit && !was_any_ed_focused && s.tab != MembersTab.Teams {
            ui.set_focus(s.search_ed.id, false);
        }
    }
}

// --- Shared Micro-Component Render Helpers ---

fn sm_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    label: const u8[:],
    has_icon: bool,
    icon: kui::ProIcon,
    style_kind: kui::ProBtnStyle,
    small: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let height_px: f32 = if small { 28.0 } else { 32.0 };
    let pad_x: f32 = if small { 9.0 } else { 12.0 };
    let fs: f32 = if small { 12.5 } else { 13.0 };
    let isz: f32 = if small { 13.0 } else { 14.0 };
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
    let fg_c = match style_kind {
        Primary => p.on_primary,
        Danger => p.red_ink,
        Ghost => p.text,
        _ => p.ink,
    };
    let bc = match style_kind {
        Primary => kgpui::transparent_black(),
        Ghost => kgpui::transparent_black(),
        Danger => p.red.opacity(0.28),
        _ => p.line_strong,
    };
    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(0)
        .h(height_px)
        .px_pad(pad_x)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .gap(5.0)
        .rounded(7.0)
        .bg(bg_c)
        .hover_bg(hov_c)
        .cursor_pointer()
        .focus_ring(p.focus);
    if bc.a > 0.001 {
        btn = btn.border_1().border_color(bc);
    }
    if has_icon {
        btn = btn.child(kui::pro_icon(ui, icon, isz, fg_c));
    }
    btn.child(kui_ui::text_el(ui, label).text_size(fs).font_medium().text_color(fg_c).whitespace_nowrap())
}

fn sm_icon_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    icon: kui::ProIcon,
    aria: const u8[:],
    size_px: f32,
    active: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .tab_index(0)
        .size(size_px)
        .flex_none()
        .rounded(7.0)
        .bg(if active { p.select } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui::pro_icon(ui, icon, max(12.0, size_px * 0.52), if active { p.ink } else { p.muted }))
}

fn render_checkbox(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    is_checked: bool,
    indeterminate: bool,
    is_disabled: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let filled = is_checked || indeterminate;
    var box_el = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.CheckBox)
        .aria_label(aria)
        .checked(is_checked)
        .size(16.0)
        .flex_none()
        .rounded(4.5)
        .bg(if filled { p.primary } else { p.card })
        .flex_row()
        .items_center()
        .justify_center();
    if is_disabled {
        box_el = box_el.tab_index(-1).disabled(true).opacity(0.38);
    } else {
        box_el = box_el.tab_index(0).cursor_pointer().focus_ring(p.focus);
    }
    if !filled {
        box_el = box_el.border_1().border_color(p.line_strong);
    }
    if indeterminate {
        box_el = box_el.child(kui::pro_icon(ui, kui::ProIcon.Minus, 11.0, p.on_primary));
    } else if is_checked {
        box_el = box_el.child(kui::pro_icon(ui, kui::ProIcon.Check, 11.0, p.on_primary));
    }
    box_el
}

fn render_empty_card(
    ui: kui_ui::Ui&,
    icon: kui::ProIcon,
    title: const u8[:],
    desc: const u8[:],
    cta_eid: u64,
    cta_label: const u8[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    kui_ui::div(ui)
        .w_full()
        .mt(12.0)
        .p(28.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .items_center()
        .justify_center()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .size(40.0)
                .rounded(10.0)
                .bg(p.subtle)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, icon, 20.0, p.muted)),
        )
        .child(kui_ui::text_el(ui, title).text_size(14.0).font_medium().text_color(p.ink))
        .child(kui_ui::text_el(ui, desc).max_w(420.0).text_size(13.0).line_height(19.0).text_color(p.muted).text_center())
        .child(
            kui_ui::div(ui)
                .mt(4.0)
                .child(sm_btn(ui, cta_eid, cta_label, false, kui::ProIcon.Plus, kui::ProBtnStyle.Primary, true, p)),
        )
}

// --- Section Renderers ---

fn render_tab_btn(
    ui: kui_ui::Ui&,
    base: u64,
    ti: i64,
    t: MembersTab,
    is_sel: bool,
    pill_ready: bool,
    badge_cnt: i64,
    p: kui::ProPalette,
) -> kui_ui::El {
    var btn = kui_ui::div(ui)
        .id_u64(key(base, str("tab-", ti)))
        .role(kgpui::Role.Tab)
        .aria_label(tab_label(ui, t))
        .tab_index(0)
        .selected(is_sel)
        .relative()
        .h(28.0)
        .px_pad(11.0)
        .rounded(6.0)
        .border_1()
        .border_color(if is_sel {
            if pill_ready { kgpui::transparent_black() } else { p.line_strong }
        } else {
            p.line
        })
        .bg(if is_sel && !pill_ready { p.select } else { kgpui::transparent_black() })
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(
            kui_ui::text_el(ui, tab_label(ui, t))
                .text_size(13.0)
                .font_weight(if is_sel { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                .text_color(if is_sel { p.ink } else { p.text })
                .whitespace_nowrap(),
        );
    if !is_sel {
        btn = btn.hover_bg(p.hover);
    }
    if badge_cnt > 0 {
        btn = btn.child(
            kui_ui::div(ui)
                .px_pad(5.0)
                .h(16.0)
                .rounded_full()
                .bg(p.chip)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::text_el(ui, str(badge_cnt)).text_size(11.0).text_color(p.muted).whitespace_nowrap()),
        );
    }
    btn
}

fn render_overview_stats(
    ui: kui_ui::Ui&,
    base: u64,
    overview: SeatOverview,
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var seat_pct: f32 = 0.0;
    if overview.seat_limit > 0 {
        let num: f32 = overview.total_members;
        let den: f32 = overview.seat_limit;
        seat_pct = kui_ui::clamp01(num / den);
    }

    let cell_1 = kui_ui::div(ui)
        .id_u64(key(base, "stat-members"))
        .flex_1()
        .min_w_0()
        .p(15.0)
        .flex_col()
        .gap(2.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Members", "成员总数")).text_size(12.0).text_color(p.muted))
        .child(
            kui_ui::text_el(ui, str(overview.total_members))
                .text_size(20.0)
                .line_height(28.0)
                .font_medium()
                .text_color(p.strong),
        )
        .child(
            kui_ui::text_el(
                ui,
                str(
                    overview.active_count,
                    " ",
                    kui::tr(ui, "active", "已激活"),
                    " · ",
                    overview.invited_count,
                    " ",
                    kui::tr(ui, "invited", "待接受"),
                ),
            )
            .text_size(12.0)
            .text_color(p.muted),
        );

    var cell_2 = kui_ui::div(ui)
        .id_u64(key(base, "stat-seats"))
        .flex_1()
        .min_w_0()
        .p(15.0)
        .flex_col()
        .gap(2.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Seats", "席位")).text_size(12.0).text_color(p.muted))
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_end()
                .gap(4.0)
                .child(
                    kui_ui::text_el(ui, str(overview.total_members))
                        .text_size(20.0)
                        .line_height(28.0)
                        .font_medium()
                        .text_color(p.strong),
                )
                .child(
                    kui_ui::text_el(ui, str("of ", overview.seat_limit))
                        .pb(2.0)
                        .text_size(13.0)
                        .text_color(p.muted),
                ),
        )
        .child(
            kui_ui::div(ui)
                .mt(6.0)
                .w_full()
                .child(kui::pro_spring_bar_keyed(
                    ui,
                    key(base, "seats-overview-bar"),
                    seat_pct,
                    p.blue,
                    p.chip,
                    4.0,
                    2.0,
                )),
        );
    cell_2 = if narrow {
        cell_2.border_t_1().border_color(p.line)
    } else {
        cell_2.border_l_1().border_color(p.line)
    };

    var cell_3 = kui_ui::div(ui)
        .id_u64(key(base, "stat-admins"))
        .flex_1()
        .min_w_0()
        .p(15.0)
        .flex_col()
        .gap(2.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Admins", "管理员")).text_size(12.0).text_color(p.muted))
        .child(
            kui_ui::text_el(ui, str(overview.admin_count))
                .text_size(20.0)
                .line_height(28.0)
                .font_medium()
                .text_color(p.strong),
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Can invite, remove and bill", "可邀请成员、移除席位与管理账单"))
                .text_size(12.0)
                .text_color(p.muted),
        );
    cell_3 = if narrow {
        cell_3.border_t_1().border_color(p.line)
    } else {
        cell_3.border_l_1().border_color(p.line)
    };

    var card = kui_ui::div(ui)
        .id_u64(key(base, "overview-stats"))
        .w_full()
        .mt(20.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .child(cell_1)
        .child(cell_2)
        .child(cell_3);
    if narrow { card.flex_col() } else { card.flex_row() }
}

fn render_invite_role_btn(
    ui: kui_ui::Ui&,
    base: u64,
    ri: i64,
    r: MemberRole,
    active: bool,
    pill_ready: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    kui_ui::div(ui)
        .id_u64(key(base, str("inv-role-", ri)))
        .role(kgpui::Role.RadioButton)
        .aria_label(role_label(ui, r))
        .tab_index(0)
        .selected(active)
        .relative()
        .h(26.0)
        .px_pad(10.0)
        .rounded(6.0)
        .bg(if active && !pill_ready { p.card } else { kgpui::transparent_black() })
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .child(
            kui_ui::text_el(ui, role_label(ui, r))
                .text_size(12.0)
                .font_medium()
                .text_color(if active { p.ink } else { p.muted })
                .whitespace_nowrap(),
        )
}

fn render_invite_form(
    s: const SettingsMembersScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let seg_id = key(base, "inv-role-pill");
    var active_ri: i64 = 2;
    for ri in 0..4 {
        if INVITE_ROLES[ri] == s.invite_role { active_ri = ri; }
    }
    let active_eid = key(base, str("inv-role-", active_ri));
    let pill_ready = ui.bounds_of(seg_id).size.width >= 1.0 && ui.bounds_of(active_eid).size.height >= 1.0;

    var role_seg = kui_ui::div(ui)
        .id_u64(seg_id)
        .relative()
        .flex_none()
        .p(2.0)
        .rounded(8.0)
        .bg(p.chip)
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(kui::pro_pill_indicator(ui, seg_id, active_eid, 6.0, p.card, p.line, true));
    for ri in 0..4 {
        role_seg = role_seg.child(render_invite_role_btn(
            ui,
            base,
            ri,
            INVITE_ROLES[ri],
            s.invite_role == INVITE_ROLES[ri],
            pill_ready,
            p,
        ));
    }

    let inv_focused = ui.is_focused(s.invite_email_ed.id);
    let dom = active_domain(s);
    let email_ph = str("colleague@", dom);
    let ws = active_workspace(s);
    let inv_title: u8[>..] = if ui.chinese {
        "邀请新成员加入工作区"
    } else {
        str("Invite people to ", ws)
    };

    var email_box = kui_ui::div(ui)
        .id_u64(key(base, "invite-email-box"))
        .h(32.0)
        .px_pad(10.0)
        .rounded(7.0)
        .bg(p.subtle)
        .border_1()
        .border_color(if inv_focused { p.focus } else { p.line_strong })
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(kui::pro_icon(ui, kui::ProIcon.Mail, 14.0, p.muted))
        .child(kui::input_line(
            ui,
            s.invite_email_ed,
            email_ph,
            13.0,
            28.0,
            p.ink,
            p.muted,
            p.accent_soft,
        ));
    email_box = if narrow { email_box.w_full() } else { email_box.flex_1().min_w(180.0) };

    var controls = kui_ui::div(ui)
        .w_full()
        .gap(8.0)
        .child(email_box)
        .child(role_seg)
        .child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(sm_btn(ui, key(base, "inv-cancel"), kui::tr(ui, "Cancel", "取消"), false, kui::ProIcon.Close, kui::ProBtnStyle.Ghost, true, p))
                .child(sm_btn(ui, key(base, "inv-send"), kui::tr(ui, "Send invite", "发送邀请"), false, kui::ProIcon.Mail, kui::ProBtnStyle.Primary, true, p)),
        );
    controls = if narrow {
        controls.flex_col().items_start()
    } else {
        controls.flex_row().items_center()
    };

    kui_ui::div(ui)
        .w_full()
        .pt(12.0)
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "invite-form-card"))
                .w_full()
                .p(14.0)
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line_strong)
                .flex_col()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .flex_wrap()
                        .items_center()
                        .justify_between()
                        .gap(6.0)
                        .child(kui_ui::text_el(ui, inv_title).text_size(13.0).font_medium().text_color(p.strong))
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Enter sends · Esc closes", "回车发送 · Esc 关闭"))
                                .text_size(12.0)
                                .text_color(p.muted),
                        ),
                )
                .child(controls),
        )
}

fn render_bulk_bar(
    s: const SettingsMembersScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    p: kui::ProPalette,
) -> kui_ui::El {
    let count = if s.selected_ids.len > 0 { s.selected_ids.len } else { max(1, s.last_selected_count) };
    let bulk_role_open = s.popover_kind == PopoverKind.BulkRole && s.selected_ids.len > 0;
    let frame_tint = if p.dark {
        kgpui::hsla(0.0, 0.0, 1.0, 0.04)
    } else {
        kgpui::hsla(0.0, 0.0, 0.0, 0.025)
    };

    let bar_row = kui_ui::div(ui)
        .id_u64(key(base, "bulk-bar-row"))
        .w_full()
        .px_pad(12.0)
        .py_pad(6.0)
        .rounded(10.0)
        .bg(frame_tint)
        .border_1()
        .border_color(p.line)
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(6.0)
                .child(
                    kui_ui::text_el(ui, str(count, " ", kui::tr(ui, "selected", "项已选")))
                        .mr(6.0)
                        .text_size(13.0)
                        .font_medium()
                        .text_color(p.strong)
                        .whitespace_nowrap(),
                )
                .child(sm_btn(
                    ui,
                    key(base, "bulk-role-btn"),
                    kui::tr(ui, "Change role", "批量改角色"),
                    true,
                    kui::ProIcon.Shield,
                    kui::ProBtnStyle.Secondary,
                    true,
                    p,
                ))
                .child(sm_btn(
                    ui,
                    key(base, "bulk-remove"),
                    kui::tr(ui, "Remove", "移除"),
                    true,
                    kui::ProIcon.Trash,
                    kui::ProBtnStyle.Danger,
                    true,
                    p,
                )),
        )
        .child(sm_btn(
            ui,
            key(base, "bulk-clear"),
            kui::tr(ui, "Clear", "取消选择"),
            false,
            kui::ProIcon.Close,
            kui::ProBtnStyle.Ghost,
            true,
            p,
        ));

    var wrap = kui_ui::div(ui).w_full().pt(12.0).flex_col().child(bar_row);

    let bulk_role_amt = kui::pro_phase(ui, key(base, "bulk-role-phase"), bulk_role_open, 0.22, 0.16);
    if bulk_role_amt > 0.001 {
        var menu = kui_ui::div(ui)
            .w_full()
            .p(4.0)
            .rounded(8.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .flex_row()
            .flex_wrap()
            .items_center()
            .gap(4.0);
        for ri in 0..5 {
            let r = ALL_ROLES[ri];
            menu = menu.child(sm_btn(
                ui,
                key(base, str("bulk-role-opt-", ri)),
                role_label(ui, r),
                true,
                role_icon(r),
                kui::ProBtnStyle.Ghost,
                true,
                p,
            ));
        }
        wrap = wrap.child(kui::pro_fold(
            ui,
            key(base, "bulk-role-fold"),
            bulk_role_amt,
            46.0,
            kui_ui::div(ui).w_full().pt(6.0).child(menu),
        ));
    }
    wrap
}

fn render_member_strip(
    m: const WorkspaceMember&,
    ui: kui_ui::Ui&,
    base: u64,
    is_me: bool,
    strip_kind: PopoverKind,
    p: kui::ProPalette,
) -> kui_ui::El {
    let mid = m.id;
    let invited = m.invited || m.status == MemberStatus.Invited;
    var strip = kui_ui::div(ui)
        .w_full()
        .px_pad(14.0)
        .py_pad(8.0)
        .bg(p.subtle)
        .border_t_1()
        .border_color(p.line)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(6.0);

    if strip_kind == PopoverKind.RowRole {
        for ri in 0..5 {
            let r = ALL_ROLES[ri];
            let chosen = m.role == r;
            strip = strip.child(sm_btn(
                ui,
                key(base, str("row-role-opt-", mid, "-", ri)),
                role_label(ui, r),
                true,
                role_icon(r),
                if chosen { kui::ProBtnStyle.Primary } else { kui::ProBtnStyle.Secondary },
                true,
                p,
            ));
        }
        return strip;
    }

    if strip_kind == PopoverKind.RowPlan {
        for pi in 0..3 {
            let pl = ALL_PLANS[pi];
            let chosen = m.plan == pl;
            strip = strip.child(sm_btn(
                ui,
                key(base, str("row-plan-opt-", mid, "-", pi)),
                plan_label(ui, pl),
                false,
                kui::ProIcon.Check,
                if chosen { kui::ProBtnStyle.Primary } else { kui::ProBtnStyle.Secondary },
                true,
                p,
            ));
        }
        return strip;
    }

    // RowMore strip
    if invited {
        strip = strip.child(sm_btn(
            ui,
            key(base, str("row-resend-", mid)),
            kui::tr(ui, "Resend invite", "重发邀请"),
            true,
            kui::ProIcon.Mail,
            kui::ProBtnStyle.Secondary,
            true,
            p,
        ));
    } else {
        let tfa_lbl = if m.two_factor {
            kui::tr(ui, "2FA verified", "已开启双重验证")
        } else {
            kui::tr(ui, "Require 2FA", "要求开启 2FA")
        };
        strip = strip.child(sm_btn(
            ui,
            key(base, str("row-2fa-", mid)),
            tfa_lbl,
            true,
            kui::ProIcon.KeyLock,
            kui::ProBtnStyle.Secondary,
            true,
            p,
        ));
    }

    if !is_me {
        let rm_lbl = if invited {
            kui::tr(ui, "Revoke invite", "撤回邀请")
        } else {
            kui::tr(ui, "Remove member", "移除成员")
        };
        strip = strip.child(sm_btn(
            ui,
            key(base, str("row-remove-", mid)),
            rm_lbl,
            true,
            kui::ProIcon.Trash,
            kui::ProBtnStyle.Danger,
            true,
            p,
        ));
    } else {
        strip = strip.child(
            kui_ui::text_el(
                ui,
                kui::tr(ui, "Your own admin seat cannot be removed here.", "无法在此移除您自己的管理员席位。"),
            )
            .text_size(12.0)
            .text_color(p.muted),
        );
    }
    strip
}

fn render_member_row_block(
    s: const SettingsMembersScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    mi: i64,
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let m = s.members[mi];
    let mid = m.id;
    let is_me = mid == s.me;
    let picked = is_selected(s, mid);
    let invited = m.invited || m.status == MemberStatus.Invited;
    let disp = display_name(m);

    let role_open = s.popover_row == mi && s.popover_kind == PopoverKind.RowRole;
    let plan_open = s.popover_row == mi && s.popover_kind == PopoverKind.RowPlan;
    let more_open = s.popover_row == mi && s.popover_kind == PopoverKind.RowMore;
    let row_open = role_open || plan_open || more_open;

    let row_chk = render_checkbox(
        ui,
        key(base, str("chk-", mid)),
        str("Select ", disp),
        picked,
        false,
        is_me,
        p,
    );

    let avatar_el = if m.has_name && m.name.len > 0 {
        kui::pro_person_avatar(ui, m.name, 28.0)
    } else {
        kui_ui::div(ui)
            .size(28.0)
            .flex_none()
            .rounded_full()
            .bg(if p.dark { kui_ui::rgb(0x492739) } else { kui_ui::rgb(0xfce7f3) })
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.Mail, 13.0, p.pink))
    };

    var top_line = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(5.0)
        .min_w_0()
        .child(
            kui_ui::text_el(ui, disp)
                .truncate()
                .text_size(13.0)
                .font_medium()
                .text_color(p.strong),
        );
    if is_me {
        top_line = top_line.child(
            kui_ui::text_el(ui, kui::tr(ui, "(You)", "(你)"))
                .flex_none()
                .text_size(12.5)
                .text_color(p.muted)
                .whitespace_nowrap(),
        );
    }
    if invited {
        top_line = top_line.child(
            kui_ui::div(ui)
                .px_pad(6.0)
                .h(18.0)
                .flex_none()
                .rounded(4.0)
                .bg(p.chip)
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Invited", "待接受"))
                        .text_size(11.0)
                        .font_medium()
                        .text_color(p.muted)
                        .whitespace_nowrap(),
                ),
        );
    }
    if m.two_factor {
        top_line = top_line.child(kui::pro_badge(ui, "2FA", kui::ProTone.Green, false));
    }

    var name_stack = kui_ui::div(ui).flex_1().min_w_0().flex_col().child(top_line);
    if m.has_name && m.name.len > 0 {
        name_stack = name_stack.child(
            kui_ui::text_el(ui, m.email)
                .truncate()
                .text_size(12.0)
                .text_color(p.muted),
        );
    }

    let role_btn = kui_ui::div(ui)
        .id_u64(key(base, str("role-btn-", mid)))
        .role(kgpui::Role.Button)
        .aria_label(str("Role of ", disp))
        .tab_index(0)
        .h(28.0)
        .px_pad(8.0)
        .ml(-8.0)
        .rounded(6.0)
        .bg(if role_open { p.chip } else { kgpui::transparent_black() })
        .hover_bg(p.chip)
        .focus_ring(p.focus)
        .cursor_pointer()
        .flex_row()
        .items_center()
        .gap(5.0)
        .child(kui::pro_icon(ui, role_icon(m.role), 13.5, p.muted))
        .child(kui_ui::text_el(ui, role_label(ui, m.role)).text_size(13.0).text_color(p.text).whitespace_nowrap())
        .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 11.0, p.muted));

    var row = kui_ui::div(ui)
        .id_u64(key(base, str("member-row-", mid)))
        .w_full()
        .min_h(56.0)
        .pl(14.0)
        .pr(10.0)
        .border_t_1()
        .border_color(p.line)
        .bg(if picked { p.hover } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(kui_ui::div(ui).w(28.0).flex_none().flex_row().items_center().child(row_chk))
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(avatar_el)
                .child(name_stack),
        )
        .child(
            kui_ui::div(ui)
                .w(if narrow { 100.0 } else { 122.0 })
                .flex_none()
                .flex_row()
                .items_center()
                .child(role_btn),
        );

    if !narrow {
        let is_biz = m.plan == MemberPlan.Business;
        let plan_btn = kui_ui::div(ui)
            .id_u64(key(base, str("plan-btn-", mid)))
            .role(kgpui::Role.Button)
            .aria_label(str("Plan of ", disp))
            .tab_index(0)
            .h(24.0)
            .pl(8.0)
            .pr(6.0)
            .rounded(6.0)
            .bg(if is_biz { p.accent_soft } else { p.chip })
            .hover_bg(if is_biz { p.accent_soft } else { p.chip_hover })
            .focus_ring(p.focus)
            .cursor_pointer()
            .flex_row()
            .items_center()
            .gap(4.0)
            .child(
                kui_ui::text_el(ui, plan_label(ui, m.plan))
                    .text_size(12.0)
                    .font_medium()
                    .text_color(if is_biz { p.blue } else { p.text })
                    .whitespace_nowrap(),
            )
            .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 11.0, if is_biz { p.blue } else { p.muted }));

        let pct: i64 = round(m.usage * 100.0) as! i64;
        let bar_fill = if pct >= 80 { kui_ui::rgb(0xd97506) } else { p.faint };
        let usage_cell = if invited {
            kui_ui::div(ui)
                .w(116.0)
                .flex_none()
                .child(kui_ui::text_el(ui, "—").text_size(12.0).text_color(p.muted))
        } else {
            kui_ui::div(ui)
                .w(116.0)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .w(56.0)
                        .flex_none()
                        .child(kui::pro_spring_bar_keyed(
                            ui,
                            key(base, str("member-usage-bar-", mid)),
                            max(0.03, min(1.0, m.usage)),
                            bar_fill,
                            p.chip,
                            4.0,
                            2.0,
                        )),
                )
                .child(kui_ui::text_el(ui, str(pct, "%")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
        };

        row = row
            .child(kui_ui::div(ui).w(106.0).flex_none().flex_row().items_center().child(plan_btn))
            .child(usage_cell);
    }

    row = row.child(
        kui_ui::div(ui)
            .w(36.0)
            .flex_none()
            .flex_row()
            .justify_end()
            .child(sm_icon_btn(
                ui,
                key(base, str("more-", mid)),
                kui::ProIcon.MoreHorizontal,
                str("More for ", disp),
                28.0,
                more_open,
                p,
            )),
    );

    var row_wrap = kui_ui::div(ui).w_full().flex_col().child(row);
    let strip_amt = kui::pro_phase(ui, key(base, str("row-strip-phase-", mid)), row_open, 0.22, 0.16);
    if strip_amt > 0.001 {
        let shown_kind = if row_open { s.popover_kind } else { s.row_strip_cache[mi] };
        let strip = render_member_strip(m, ui, base, is_me, shown_kind, p);
        row_wrap = row_wrap.child(kui::pro_fold(
            ui,
            key(base, str("row-strip-fold-", mid)),
            strip_amt,
            46.0,
            strip,
        ));
    }
    row_wrap
}

fn render_members_table(
    s: const SettingsMembersScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    visible: const i64[:],
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var selectable_n: i64 = 0;
    var selected_vis: i64 = 0;
    for vi in 0..visible.len {
        let m = s.members[visible[vi]];
        if m.id != s.me {
            selectable_n += 1;
            if is_selected(s, m.id) { selected_vis += 1; }
        }
    }
    let all_checked = selectable_n > 0 && selected_vis == selectable_n;
    let some_checked = selected_vis > 0 && !all_checked;

    let head_chk = render_checkbox(
        ui,
        key(base, "chk-all"),
        kui::tr(ui, "Select all members", "全选成员"),
        all_checked,
        some_checked,
        selectable_n == 0,
        p,
    );

    var header = kui_ui::div(ui)
        .id_u64(key(base, "members-header"))
        .w_full()
        .min_h(40.0)
        .pl(14.0)
        .pr(10.0)
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(kui_ui::div(ui).w(28.0).flex_none().flex_row().items_center().child(head_chk))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Name", "姓名")).flex_1().min_w_0().text_size(12.0).text_color(p.muted))
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Role", "角色"))
                .w(if narrow { 100.0 } else { 122.0 })
                .flex_none()
                .text_size(12.0)
                .text_color(p.muted),
        );
    if !narrow {
        header = header
            .child(kui_ui::text_el(ui, kui::tr(ui, "Plan", "套餐")).id_u64(key(base, "col-plan")).w(106.0).flex_none().text_size(12.0).text_color(p.muted))
            .child(kui_ui::text_el(ui, kui::tr(ui, "Usage", "用量")).id_u64(key(base, "col-usage")).w(116.0).flex_none().text_size(12.0).text_color(p.muted));
    }
    header = header.child(kui_ui::div(ui).w(36.0).flex_none());

    var table = kui_ui::div(ui)
        .id_u64(key(base, "members-table"))
        .w_full()
        .mt(12.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .overflow_hidden()
        .flex_col()
        .child(header);

    for vi in 0..visible.len {
        table = table.child(render_member_row_block(s, ui, base, visible[vi], narrow, p));
    }
    table
}

fn find_member_label(s: const SettingsMembersScreen&, mid: const u8[:]) -> const u8[:] {
    for i in 0..s.members.len {
        if s.members[i].id == mid {
            return display_name(s.members[i]);
        }
    }
    mid
}

fn render_team_avatar_item(
    ui: kui_ui::Ui&,
    eid: u64,
    label: const u8[:],
    fi: i64,
    p: kui::ProPalette,
) -> kui_ui::El {
    var wrap = kui_ui::div(ui)
        .id_u64(eid)
        .rounded_full()
        .border_1()
        .border_color(p.card)
        .child(kui::pro_person_avatar(ui, label, 26.0));
    if fi > 0 {
        wrap = wrap.ml(-6.0);
    }
    wrap
}

fn render_team_row(
    s: const SettingsMembersScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    ti: i64,
    p: kui::ProPalette,
) -> kui_ui::El {
    let team = s.teams[ti];
    var faces = kui_ui::div(ui).flex_none().flex_row().items_center();
    let show_n = min(4, team.member_ids.len);
    for fi in 0..show_n {
        let lbl = find_member_label(s, team.member_ids[fi]);
        faces = faces.child(render_team_avatar_item(ui, key(base, str("team-av-", team.id, "-", fi)), lbl, fi, p));
    }
    if team.member_ids.len > 4 {
        faces = faces.child(
            kui_ui::text_el(ui, str("+", team.member_ids.len - 4))
                .ml(6.0)
                .text_size(12.0)
                .text_color(p.muted)
                .whitespace_nowrap(),
        );
    }

    var row = kui_ui::div(ui)
        .id_u64(key(base, str("team-row-", team.id)))
        .w_full()
        .min_h(60.0)
        .pl(14.0)
        .pr(12.0)
        .py_pad(10.0)
        .hover_bg(p.hover)
        .flex_row()
        .items_center()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .size(30.0)
                .flex_none()
                .rounded(8.0)
                .bg(p.chip)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::text_el(ui, kui::person_initials(team.name)).text_size(11.5).font_medium().text_color(p.text)),
        )
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .child(kui_ui::text_el(ui, team.name).truncate().text_size(13.0).font_medium().text_color(p.strong))
                .child(
                    kui_ui::text_el(ui, str(team.member_ids.len, " ", kui::tr(ui, "members", "位成员"), " · ", team.description))
                        .truncate()
                        .text_size(12.0)
                        .text_color(p.muted),
                ),
        )
        .child(faces);
    if ti > 0 {
        row = row.border_t_1().border_color(p.line);
    }
    row
}

fn render_teams_panel(
    s: const SettingsMembersScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let team_cnt: i64 = if s.empty { 0 } else { s.teams.len };
    var col = kui_ui::div(ui)
        .w_full()
        .mt(20.0)
        .flex_col()
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::text_el(ui, str(team_cnt, " ", kui::tr(ui, "workspace teams", "个工作区团队")))
                        .text_size(13.0)
                        .text_color(p.muted),
                )
                .child(sm_btn(
                    ui,
                    key(base, "btn-new-team"),
                    kui::tr(ui, "New team", "新建团队"),
                    true,
                    kui::ProIcon.Plus,
                    kui::ProBtnStyle.Primary,
                    true,
                    p,
                )),
        );

    let team_form_amt = kui::pro_phase(ui, key(base, "team-form-phase"), s.team_form_open, 0.22, 0.16);
    if team_form_amt > 0.001 {
        let tn_focused = ui.is_focused(s.team_name_ed.id);
        let td_focused = ui.is_focused(s.team_desc_ed.id);

        var name_box = kui_ui::div(ui)
            .id_u64(key(base, "team-name-box"))
            .h(32.0)
            .px_pad(10.0)
            .rounded(7.0)
            .bg(p.subtle)
            .border_1()
            .border_color(if tn_focused { p.focus } else { p.line_strong })
            .flex_row()
            .items_center()
            .child(kui::input_line(
                ui,
                s.team_name_ed,
                kui::tr(ui, "Team name (e.g. Security)", "团队名称"),
                13.0,
                28.0,
                p.ink,
                p.muted,
                p.accent_soft,
            ));
        name_box = if narrow { name_box.w_full() } else { name_box.flex_1().min_w(160.0) };

        var desc_box = kui_ui::div(ui)
            .id_u64(key(base, "team-desc-box"))
            .h(32.0)
            .px_pad(10.0)
            .rounded(7.0)
            .bg(p.subtle)
            .border_1()
            .border_color(if td_focused { p.focus } else { p.line_strong })
            .flex_row()
            .items_center()
            .child(kui::input_line(
                ui,
                s.team_desc_ed,
                kui::tr(ui, "Description (optional)", "团队描述（可选）"),
                13.0,
                28.0,
                p.ink,
                p.muted,
                p.accent_soft,
            ));
        desc_box = if narrow { desc_box.w_full() } else { desc_box.flex_1().min_w(160.0) };

        var form_card = kui_ui::div(ui)
            .id_u64(key(base, "team-form-card"))
            .w_full()
            .p(14.0)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .gap(8.0)
            .child(name_box)
            .child(desc_box)
            .child(
                kui_ui::div(ui)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(sm_btn(ui, key(base, "team-cancel"), kui::tr(ui, "Cancel", "取消"), false, kui::ProIcon.Close, kui::ProBtnStyle.Ghost, true, p))
                    .child(sm_btn(ui, key(base, "team-create"), kui::tr(ui, "Create team", "创建团队"), false, kui::ProIcon.Plus, kui::ProBtnStyle.Primary, true, p)),
            );
        form_card = if narrow {
            form_card.flex_col().items_start()
        } else {
            form_card.flex_row().items_center()
        };

        col = col.child(kui::pro_fold(
            ui,
            key(base, "team-form-fold"),
            team_form_amt,
            if narrow { 132.0 } else { 74.0 },
            kui_ui::div(ui).w_full().pt(12.0).child(form_card),
        ));
    }

    if s.empty || s.teams.len == 0 {
        return col.child(render_empty_card(
            ui,
            kui::ProIcon.Users,
            kui::tr(ui, "No teams yet", "暂无团队"),
            kui::tr(
                ui,
                "Group members into teams to share agents, projects, and folder permissions.",
                "将成员按职能分组，便于统一共享智能体与项目文件夹权限。",
            ),
            key(base, "empty-new-team"),
            kui::tr(ui, "New team", "新建团队"),
            p,
        ));
    }

    var card = kui_ui::div(ui)
        .id_u64(key(base, "teams-card"))
        .w_full()
        .mt(12.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .overflow_hidden()
        .flex_col();
    for ti in 0..s.teams.len {
        card = card.child(render_team_row(s, ui, base, ti, p));
    }
    col.child(card)
}

fn render_domain_card(
    s: SettingsMembersScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let dom = buf128(active_domain(s));
    let sw_id_str = str(s.id_str, "-sw-domain-auto-join");
    let dom_sw_el, dom_hit = kui::pro_switch(ui, sw_id_str, s.domain_auto_join, "");
    let dom_sw = dom_sw_el.aria_label(kui::tr(ui, "Allow verified domain auto-join", "开启企业域名自动加入"));
    if dom_hit {
        let enabled = s.domain_auto_join;
        s.emit(SettingsMembersEvent.DomainAutoJoinChanged { enabled: enabled });
        if enabled {
            s.show_toast(str("Enabled @", dom, " auto-join"));
        } else {
            s.show_toast(str("Disabled @", dom, " auto-join"));
        }
    }

    let tile_bg = if p.dark { kui_ui::rgb(0x2a2a2e) } else { kui_ui::rgb(0xffffff) };
    let heading_txt = str(
        kui::tr(ui, "Verified domain auto-join for ", "已验证域名自动加入："),
        "@",
        dom,
    );
    let sub_txt: u8[>..] = if ui.chinese {
        str("使用已验证 @", dom, " 企业邮箱登录的同事将自动以成员身份加入。")
    } else {
        str("Anyone signing in with a verified @", dom, " email joins automatically as Member.")
    };

    var card = kui_ui::div(ui)
        .id_u64(key(base, "domain-card"))
        .w_full()
        .mt(24.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .min_h(62.0)
        .pl(16.0)
        .pr(14.0)
        .py_pad(12.0)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_row()
                .items_center()
                .gap(12.0)
                .child(
                    kui_ui::div(ui)
                        .size(30.0)
                        .flex_none()
                        .rounded(8.0)
                        .bg(tile_bg)
                        .border_1()
                        .border_color(p.line_strong)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.Globe, 15.0, p.muted)),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .gap(2.0)
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .flex_wrap()
                                .items_center()
                                .gap(6.0)
                                .child(kui_ui::text_el(ui, heading_txt).text_size(13.0).font_medium().text_color(p.strong))
                                .child(kui::pro_badge(ui, kui::tr(ui, "Verified", "已验证"), kui::ProTone.Green, false)),
                        )
                        .child(kui_ui::text_el(ui, sub_txt).text_size(12.0).text_color(p.muted)),
                ),
        )
        .child(dom_sw);

    if narrow {
        card.flex_col().items_start().gap(10.0)
    } else {
        card.flex_row().items_center().justify_between().gap(20.0)
    }
}

fn render_skeleton_stat(ui: kui_ui::Ui&, idx: i64, phase: f32) -> kui_ui::El {
    let off: f32 = idx * 0.08;
    kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .flex_col()
        .gap(8.0)
        .child(kui::pro_skeleton_bar_shimmer(ui, 64.0, 12.0, 4.0, phase + off))
        .child(kui::pro_skeleton_bar_shimmer(ui, 48.0, 22.0, 5.0, phase + off + 0.04))
        .child(kui::pro_skeleton_bar_shimmer(ui, 110.0, 10.0, 4.0, phase + off + 0.08))
}

fn render_skeleton_row(ui: kui_ui::Ui&, idx: i64, phase: f32, p: kui::ProPalette) -> kui_ui::El {
    let off: f32 = idx * 0.06;
    var row = kui_ui::div(ui)
        .w_full()
        .h(56.0)
        .px_pad(16.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 28.0, 28.0, 14.0, phase + off))
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(6.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, 120.0, 13.0, 4.0, phase + off + 0.04))
                        .child(kui::pro_skeleton_bar_shimmer(ui, 150.0, 11.0, 4.0, phase + off + 0.08)),
                ),
        )
        .child(kui::pro_skeleton_bar_shimmer(ui, 84.0, 22.0, 6.0, phase + off + 0.12));
    if idx > 0 {
        row = row.border_t_1().border_color(p.line);
    }
    row
}

fn render_loading_skeleton(
    ui: kui_ui::Ui&,
    base: u64,
    narrow: bool,
    phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    var stat_card = kui_ui::div(ui)
        .w_full()
        .p(16.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .gap(20.0);
    stat_card = if narrow { stat_card.flex_col() } else { stat_card.flex_row().items_center().justify_between() };
    for i in 0..3 {
        stat_card = stat_card.child(render_skeleton_stat(ui, i, phase));
    }

    var rows_card = kui_ui::div(ui)
        .w_full()
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col();
    for i in 0..5 {
        rows_card = rows_card.child(render_skeleton_row(ui, i, phase, p));
    }

    kui_ui::div(ui)
        .id_u64(key(base, "loading-skeleton"))
        .w_full()
        .mt(20.0)
        .flex_col()
        .gap(16.0)
        .child(stat_card)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .flex_wrap()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, if narrow { 160.0 } else { 220.0 }, 28.0, 7.0, phase + 0.24))
                .child(kui::pro_skeleton_bar_shimmer(ui, 160.0, 28.0, 7.0, phase + 0.30)),
        )
        .child(rows_card)
}

fn render_role_filter_bar(
    s: const SettingsMembersScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    p: kui::ProPalette,
) -> kui_ui::El {
    var rf_bar = kui_ui::div(ui)
        .w_full()
        .p(4.0)
        .rounded(8.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(4.0)
        .child(sm_btn(
            ui,
            key(base, "rf-all"),
            kui::tr(ui, "All roles", "全部角色"),
            false,
            kui::ProIcon.Users,
            if !s.has_role_filter { kui::ProBtnStyle.Primary } else { kui::ProBtnStyle.Ghost },
            true,
            p,
        ));
    for ri in 0..5 {
        let r = ALL_ROLES[ri];
        let act = s.has_role_filter && s.role_filter == r;
        rf_bar = rf_bar.child(sm_btn(
            ui,
            key(base, str("rf-opt-", ri)),
            role_label(ui, r),
            true,
            role_icon(r),
            if act { kui::ProBtnStyle.Primary } else { kui::ProBtnStyle.Ghost },
            true,
            p,
        ));
    }
    kui_ui::div(ui).w_full().pt(8.0).child(rf_bar)
}

fn render_roster_panel(
    s: SettingsMembersScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    overview: SeatOverview,
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let role_filter_open = s.popover_kind == PopoverKind.RoleFilter;
    let search_focused = ui.is_focused(s.search_ed.id);

    let info_banner = kui_ui::div(ui)
        .id_u64(key(base, "info-banner"))
        .w_full()
        .mt(16.0)
        .px_pad(12.0)
        .py_pad(10.0)
        .rounded(10.0)
        .bg(p.accent_soft)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(8.0)
        .child(kui_ui::svg_el(ui, SVG_INFO_CIRCLE, 15.0, 24.0, p.blue))
        .child(
            kui_ui::text_el(
                ui,
                kui::tr(ui, "Extra usage and spending limits are set on", "超额用量与支出上限可在以下页面配置："),
            )
            .text_size(13.0)
            .text_color(p.blue),
        )
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "link-usage-limits"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Usage & limits", "用量与限额"))
                .tab_index(0)
                .border_b_1()
                .border_color(p.blue)
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Usage & limits", "用量与限额"))
                        .text_size(13.0)
                        .font_medium()
                        .text_color(p.blue)
                        .whitespace_nowrap(),
                ),
        );

    // Search input + optional clear-search button
    var search_box = kui_ui::div(ui)
        .id_u64(key(base, "search-box"))
        .h(28.0)
        .px_pad(9.0)
        .rounded(6.0)
        .bg(p.card)
        .border_1()
        .border_color(if search_focused { p.focus } else { p.line_strong })
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(kui::pro_icon(ui, kui::ProIcon.Search, 14.0, p.muted))
        .child(kui::input_line(
            ui,
            s.search_ed,
            kui::tr(ui, "Search name or email", "搜索姓名或邮箱"),
            13.0,
            24.0,
            p.ink,
            p.muted,
            p.accent_soft,
        ));
    if s.search_ed.value.len > 0 {
        search_box = search_box.child(sm_icon_btn(
            ui,
            key(base, "clear-member-search"),
            kui::ProIcon.Close,
            kui::tr(ui, "Clear search", "清空搜索"),
            20.0,
            false,
            p,
        ));
    }
    search_box = if narrow { search_box.flex_1().min_w(140.0) } else { search_box.w(232.0).flex_none() };

    let rf_lbl = if s.has_role_filter {
        role_label(ui, s.role_filter)
    } else {
        kui::tr(ui, "Role", "角色")
    };
    let role_filter_btn = kui_ui::div(ui)
        .id_u64(key(base, "btn-role-filter"))
        .role(kgpui::Role.Button)
        .aria_label(rf_lbl)
        .tab_index(0)
        .h(28.0)
        .px_pad(10.0)
        .flex_none()
        .rounded(6.0)
        .bg(p.card)
        .border_1()
        .border_color(if s.has_role_filter || role_filter_open { p.ink } else { p.line_strong })
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .cursor_pointer()
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(kui_ui::svg_el(ui, SVG_FUNNEL, 14.0, 24.0, p.muted))
        .child(kui_ui::text_el(ui, rf_lbl).text_size(13.0).text_color(p.ink).whitespace_nowrap())
        .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 12.0, p.muted));

    let invite_btn = kui_ui::div(ui)
        .id_u64(key(base, "btn-invite-members"))
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Invite members", "邀请成员"))
        .tab_index(0)
        .h(28.0)
        .px_pad(10.0)
        .flex_none()
        .rounded(6.0)
        .bg(p.primary)
        .hover_bg(kui::pro_mix_color(p.primary, p.on_primary, 0.12))
        .focus_ring(p.focus)
        .cursor_pointer()
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(kui_ui::svg_el(ui, SVG_USER_PLUS, 14.0, 24.0, p.on_primary))
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Invite members", "邀请成员"))
                .text_size(12.5)
                .font_medium()
                .text_color(p.on_primary)
                .whitespace_nowrap(),
        );

    let actions_right = kui_ui::div(ui)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(sm_btn(
            ui,
            key(base, "btn-export"),
            kui::tr(ui, "Export", "导出"),
            true,
            kui::ProIcon.Download,
            kui::ProBtnStyle.Ghost,
            true,
            p,
        ))
        .child(invite_btn);

    let toolbar = if narrow {
        kui_ui::div(ui)
            .id_u64(key(base, "members-toolbar"))
            .w_full()
            .mt(20.0)
            .flex_col()
            .gap(8.0)
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .child(search_box)
                    .child(role_filter_btn),
            )
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .justify_end()
                    .child(actions_right),
            )
    } else {
        kui_ui::div(ui)
            .id_u64(key(base, "members-toolbar"))
            .w_full()
            .mt(28.0)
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
                    .child(search_box)
                    .child(role_filter_btn),
            )
            .child(actions_right)
    };

    var panel = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .child(render_overview_stats(ui, base, overview, narrow, p))
        .child(info_banner)
        .child(toolbar);

    // Fold 1: Role filter bar
    let rf_amt = kui::pro_phase(ui, key(base, "role-filter-phase"), role_filter_open, 0.22, 0.16);
    if rf_amt > 0.001 {
        panel = panel.child(kui::pro_fold(
            ui,
            key(base, "role-filter-fold"),
            rf_amt,
            46.0,
            render_role_filter_bar(s, ui, base, p),
        ));
    }

    // Fold 2: Invite form
    let inv_amt = kui::pro_phase(ui, key(base, "invite-form-phase"), s.invite_open, 0.22, 0.16);
    if inv_amt > 0.001 {
        panel = panel.child(kui::pro_fold(
            ui,
            key(base, "invite-form-fold"),
            inv_amt,
            if narrow { 164.0 } else { 96.0 },
            render_invite_form(s, ui, base, narrow, p),
        ));
    }

    // Fold 3: Bulk selection bar (+ nested Fold 4: bulk role menu)
    let bulk_amt = kui::pro_phase(ui, key(base, "bulk-bar-phase"), s.selected_ids.len > 0, 0.22, 0.16);
    if bulk_amt > 0.001 {
        panel = panel.child(kui::pro_fold(
            ui,
            key(base, "bulk-bar-fold"),
            bulk_amt,
            52.0,
            render_bulk_bar(s, ui, base, p),
        ));
    }

    // Roster view (Members table OR empty states) inside pro_view_transition
    let rf_code: i64 = if s.has_role_filter { role_to_int(s.role_filter) + 1 } else { 0 };
    let empty_bit: i64 = if s.empty { 1 } else { 0 };
    let roster_vtx_key: i64 = tab_to_int(s.tab) * 32 + rf_code * 2 + empty_bit;

    let roster_view = if s.empty || s.members.len == 0 {
        render_empty_card(
            ui,
            kui::ProIcon.Users,
            kui::tr(ui, "No members yet", "暂无成员"),
            kui::tr(
                ui,
                "Invite teammates by email to share workspace projects, models, and billing.",
                "通过邮箱邀请同事共享工作区项目、模型配额与团队账单。",
            ),
            key(base, "empty-invite-cta"),
            kui::tr(ui, "Invite members", "邀请成员"),
            p,
        )
    } else {
        let visible = filter_members(s.members, s.tab, s.has_role_filter, s.role_filter, s.search_ed.value);
        if visible.len == 0 {
            let empty_title = if s.tab == MembersTab.PendingInvites {
                kui::tr(ui, "No pending invites", "暂无待接受邀请")
            } else {
                kui::tr(ui, "No matching members", "未找到匹配的成员")
            };
            render_empty_card(
                ui,
                kui::ProIcon.Search,
                empty_title,
                kui::tr(
                    ui,
                    "Try clearing your search or role filter, or send a new email invite.",
                    "请尝试清空搜索词或角色筛选，或发送新的邮箱邀请。",
                ),
                key(base, "clear-filters-cta"),
                kui::tr(ui, "Clear filters", "清除筛选"),
                p,
            )
        } else {
            render_members_table(s, ui, base, visible, narrow, p)
        }
    };

    panel = panel
        .child(kui::pro_view_transition(ui, key(base, "members-roster-vtx"), roster_vtx_key, roster_view))
        .child(render_domain_card(s, ui, base, narrow, p));
    panel
}

fn render_page(s: SettingsMembersScreen&, ui: kui_ui::Ui&, base: u64, page_w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;

    let elapsed: f32 = max(0.0, (kui_ui::now_secs() - s.started_at) as f32);
    let scaled = elapsed * 0.9;
    var frac = scaled - (scaled as! i64);
    if frac < 0.0 { frac += 1.0; }
    let skel_phase: f32 = if rm { 0.25 } else { frac };
    if s.loading && !rm {
        ui.request_animation_frame();
    }

    let narrow = page_w < 720.0;
    let empty_roster: WorkspaceMember[..32] = [];
    let overview = if s.empty {
        compute_seat_overview(empty_roster, s.seat_limit)
    } else {
        compute_seat_overview(s.members, s.seat_limit)
    };

    // Tab strip with pro_pill_indicator
    let tab_surface_id = key(base, "members-tab-pill");
    let active_tab_idx = tab_to_int(s.tab);
    let active_tab_eid = key(base, str("tab-", active_tab_idx));
    let tab_pill_ready = ui.bounds_of(tab_surface_id).size.width >= 1.0
        && ui.bounds_of(active_tab_eid).size.height >= 1.0;

    var tab_strip = kui_ui::div(ui)
        .id_u64(tab_surface_id)
        .mt(24.0)
        .relative()
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(8.0)
        .child(kui::pro_pill_indicator(ui, tab_surface_id, active_tab_eid, 6.0, p.select, p.line_strong, false));

    let tabs: MembersTab[3] = [MembersTab.Members, MembersTab.PendingInvites, MembersTab.Teams];
    for ti in 0..3 {
        let badge_cnt: i64 = if ti == 1 && !s.loading && overview.invited_count > 0 {
            overview.invited_count
        } else {
            0
        };
        tab_strip = tab_strip.child(render_tab_btn(
            ui,
            base,
            ti,
            tabs[ti],
            active_tab_idx == ti,
            tab_pill_ready,
            badge_cnt,
            p,
        ));
    }

    let tab_vtx_key: i64 = if s.loading { 100 } else { active_tab_idx };
    let tab_body = if s.loading {
        render_loading_skeleton(ui, base, narrow, skel_phase, p)
    } else if s.tab == MembersTab.Teams {
        render_teams_panel(s, ui, base, narrow, p)
    } else {
        render_roster_panel(s, ui, base, overview, narrow, p)
    };

    let content = kui_ui::div(ui)
        .id_u64(key(base, "content-col"))
        .w_full()
        .max_w(880.0)
        .pt(if narrow { 32.0 } else { 46.0 })
        .pb(56.0)
        .px_pad(if narrow { 20.0 } else { 32.0 })
        .flex_col()
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Members & teams", "成员与团队"))
                .text_size(24.0)
                .line_height(32.0)
                .font_medium()
                .text_color(p.strong),
        )
        .child(
            kui_ui::div(ui)
                .mt(4.0)
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(5.0)
                .child(
                    kui_ui::text_el(
                        ui,
                        kui::tr(
                            ui,
                            "Invite people, set what they can do and group them into teams.",
                            "邀请团队成员、分配席位角色并按职能组建协作团队。",
                        ),
                    )
                    .text_size(13.0)
                    .line_height(20.0)
                    .text_color(p.text),
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "learn-more"))
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Learn more", "了解更多"))
                        .tab_index(0)
                        .border_b_1()
                        .border_color(p.line_strong)
                        .cursor_pointer()
                        .focus_ring(p.focus)
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Learn more", "了解更多"))
                                .text_size(13.0)
                                .line_height(20.0)
                                .text_color(p.text)
                                .whitespace_nowrap(),
                        ),
                ),
        )
        .child(tab_strip)
        .child(kui::pro_view_transition(ui, key(base, "members-tab-vtx"), tab_vtx_key, tab_body));

    var page = kui_ui::div(ui)
        .id_u64(key(base, "page-root"))
        .relative()
        .size_full()
        .min_h_0()
        .bg(p.panel)
        .overflow_hidden()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "scroll"))
                .flex_1()
                .min_h_0()
                .w_full()
                .overflow_y_scroll()
                .flex_col()
                .items_center()
                .child(content),
        );

    if s.toast_msg.len > 0 {
        page = page.child(
            kui::pro_timed_toast(ui, key(base, "toast"), s.toast_timer, s.toast_msg)
                .overlay()
                .z_index(28),
        );
    }

    page
}

// --- Top-Level Screen Render (Full AppShell Settings Preset + Standalone Mode) ---

fn render(s: SettingsMembersScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let base = kui_ui::eid_hash(s.id_str);
    let shell_base = key(base, "shell");

    s.update(ui, base);

    let fallback_w: f32 = if s.standalone {
        ui.viewport_w
    } else {
        let side_w = s.shell.page_sidebar_width(ui, shell_base);
        let inset: f32 = if side_w == 0.0 { 16.0 } else { 8.0 };
        max(1.0, ui.viewport_w - side_w - inset - 2.0)
    };
    let measured = ui.bounds_of(key(base, "page-root")).size.width;
    let vp_changed = abs(ui.viewport_w - s.last_vp_w) > 0.5;
    s.last_vp_w = ui.viewport_w;
    if s.standalone && measured <= 1.0 {
        ui.request_animation_frame();
    }
    let page_w = if measured > 1.0 && !vp_changed { measured } else { fallback_w };
    s.page_width = page_w;

    let page = s.render_page(ui, base, page_w);
    if s.standalone {
        return page;
    }

    let ws_str: const u8[:] = active_workspace(s);
    let uname_str: const u8[:] = if trim_ascii(s.user_name).len > 0 { s.user_name } else { "Alex Morgan" };
    let uemail_str: const u8[:] = if trim_ascii(s.user_email).len > 0 { s.user_email } else { "alex@acme.com" };

    // Uses AppShellPreset.Settings directly: < Settings back button, Personal/Workspace groups
    // (General=Building, Members=Users active, Models=Sparkles, Security=KeyLock, Billing=CreditCard),
    // bottom user footer, collapsible icon rail, ⌘K search, and <680px mobile slide-in drawer.
    let root = s.shell.app_shell_page(
        ui,
        page,
        true,
        shell_base,
        ws_str,
        uname_str,
        uemail_str,
    );

    if s.shell.last_event == kui::AppShellEvent.Navigate {
        s.emit(SettingsMembersEvent.Navigate { label: buf64(s.shell.last_event_arg) });
    } else if s.shell.last_event == kui::AppShellEvent.Back {
        s.emit(SettingsMembersEvent.Navigate { label: buf64("Back to app") });
    }
    root
}

// --- Session-Isolated Preview Demo ---

var previews: SettingsMembersScreen[16] = [SettingsMembersScreen {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if ui.begin_demo("settings-members:preview") {
        init_screen(s, "settings-members");
    }
    s.render(ui)
}
