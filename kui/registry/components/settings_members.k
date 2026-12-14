// SettingsMembers — Workspace members, seat allocation, pending invitations, role/plan access,
// bulk actions, verified domain auto-join, and teams management inside AppShell.
// Faithful pure-K source-to-source port of KUI registry/src/components/settings_members.rs.

namespace kui_settings_members;

import std;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.editor;
import primitives.pro_icons;
import components.pro_chrome;
import components.app_shell;

let SVG_INFO_CIRCLE: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"10\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></circle><path d=\"M12 16V12\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M12.125 8.25H12M12.25 8.25C12.25 8.11193 12.1381 8 12 8C11.8619 8 11.75 8.11193 11.75 8.25C11.75 8.38807 11.8619 8.5 12 8.5C12.1381 8.5 12.25 8.38807 12.25 8.25Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let SVG_FUNNEL: const u8[:] = "<path d=\"M8.85746 12.5061C6.36901 10.6456 4.59564 8.59915 3.62734 7.44867C3.3276 7.09253 3.22938 6.8319 3.17033 6.3728C2.96811 4.8008 2.86701 4.0148 3.32795 3.5074C3.7889 3 4.60404 3 6.23433 3H17.7657C19.396 3 20.2111 3 20.672 3.5074C21.133 4.0148 21.0319 4.8008 20.8297 6.37281C20.7706 6.83191 20.6724 7.09254 20.3726 7.44867C19.403 8.60062 17.6261 10.6507 15.1326 12.5135C14.907 12.6821 14.7583 12.9567 14.7307 13.2614C14.4837 15.992 14.2559 17.4876 14.1141 18.2442C13.8853 19.4657 12.1532 20.2006 11.226 20.8563C10.6741 21.2466 10.0043 20.782 9.93278 20.1778C9.79643 19.0261 9.53961 16.6864 9.25927 13.2614C9.23409 12.9539 9.08486 12.6761 8.85746 12.5061Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let SVG_USER_PLUS: const u8[:] = "<path d=\"M3 20.5002C3.28417 16.8058 6.3 13.7193 10.0008 13.5379C10.3134 13.5226 10.6446 13.5097 11 13.5L11.995 13.5663C12.6939 13.6129 13.3665 13.7543 14 13.9777\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M18 15.5V21.5M21 18.5L15 18.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><circle cx=\"11\" cy=\"6.5\" r=\"4\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></circle>";

enum MembersTab {
    Members,
    PendingInvites,
    Teams,
}

enum MemberRole {
    Owner,
    Admin,
    Member,
    Viewer,
    Guest,
}

enum MemberPlan {
    Business,
    Pro,
    Free,
}

struct WorkspaceMember {
    id: const u8[:],
    name: const u8[:],
    email: const u8[:],
    usage_pct: i64,
    invited: bool,
    two_factor: bool,
}

struct WorkspaceTeam {
    id: const u8[:],
    name: const u8[:],
    description: const u8[:],
    count: i64,
    m1: const u8[:],
    m2: const u8[:],
    m3: const u8[:],
}

struct SeatOverview {
    total_members: i64,
    active_count: i64,
    invited_count: i64,
    seat_limit: i64,
    admin_count: i64,
}

struct State {
    id_str: const u8[:],
    seat_limit: i64 = 10,
    tab: MembersTab = MembersTab.Members,
    role_filter: i64 = -1, // -1=All, 0..4=MemberRole
    role_filter_open: bool = false,
    invite_open: bool = false,
    invite_role: i64 = 2, // Member
    extra_invited: bool = false,
    team_form_open: bool = false,
    extra_team: bool = false,
    domain_auto_join: bool = true,
    alive_mask: i64 = 63,      // bits 0..5 for 6 default members
    selected_mask: i64 = 0,    // bits 0..5 for bulk selection
    roles_packed: i64 = 0,     // 3 bits per member (0=Owner,1=Admin,2=Member,3=Viewer,4=Guest)
    plans_packed: i64 = 0,     // 2 bits per member (0=Business,1=Pro,2=Free)
    tfa_mask: i64 = 7,         // bits 0..2 have 2FA by default
    search_q: u8[..256] = [],
    invite_email: u8[..256] = [],
    team_name: u8[..256] = [],
    toast_kind: i64 = 0, // 0=none,1=invited,2=role_upd,3=plan_upd,4=removed,5=exported,6=domain,7=team_created,8=resent,9=learn
    active_nav: i64 = 5, // 5=Members
    sidebar_open: bool = true,
}

fn default_roles_packed() -> i64 {
    // 0:alex=Admin(1), 1:jonas=Admin(1), 2:mara=Member(2), 3:lea=Member(2), 4:tom=Viewer(3), 5:sam=Member(2)
    (1 << 0) | (1 << 3) | (2 << 6) | (2 << 9) | (3 << 12) | (2 << 15)
}

fn default_plans_packed() -> i64 {
    // 0:alex=Business(0), 1:jonas=Business(0), 2:mara=Pro(1), 3:lea=Pro(1), 4:tom=Free(2), 5:sam=Pro(1)
    (0 << 0) | (0 << 2) | (1 << 4) | (1 << 6) | (2 << 8) | (1 << 10)
}

fn role_from_int(v: i64) -> MemberRole {
    if v == 0 { return MemberRole.Owner; }
    if v == 1 { return MemberRole.Admin; }
    if v == 3 { return MemberRole.Viewer; }
    if v == 4 { return MemberRole.Guest; }
    MemberRole.Member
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

fn plan_from_int(v: i64) -> MemberPlan {
    if v == 0 { return MemberPlan.Business; }
    if v == 2 { return MemberPlan.Free; }
    MemberPlan.Pro
}

fn plan_label(ui: const kui_ui::Ui&, pl: MemberPlan) -> const u8[:] {
    match pl {
        Business => kui::tr(ui, "Business", "商业版"),
        Pro => kui::tr(ui, "Pro", "专业版"),
        Free => kui::tr(ui, "Free", "免费版"),
    }
}

fn tab_from_int(v: i64) -> MembersTab {
    if v == 1 { return MembersTab.PendingInvites; }
    if v == 2 { return MembersTab.Teams; }
    MembersTab.Members
}

fn tab_to_int(t: MembersTab) -> i64 {
    match t { Members => 0, PendingInvites => 1, Teams => 2 }
}

fn new(id: const u8[:] = "settings-members") -> State {
    State {
        id_str: id,
        seat_limit: 10,
        tab: MembersTab.Members,
        role_filter: -1,
        role_filter_open: false,
        invite_open: false,
        invite_role: 2,
        extra_invited: false,
        team_form_open: false,
        extra_team: false,
        domain_auto_join: true,
        alive_mask: 63,
        selected_mask: 0,
        roles_packed: default_roles_packed(),
        plans_packed: default_plans_packed(),
        tfa_mask: 7,
        search_q: [],
        invite_email: [],
        team_name: [],
        toast_kind: 0,
        active_nav: 5,
        sidebar_open: true,
    }
}

fn render_text_box(ui: kui_ui::Ui&, eid: u64, buf: u8[..256]&, placeholder: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    var ed = kui::Editor { id: eid, mode: kui::InputMode.Single, placeholder: placeholder, value: buf, cursor: buf.len, .. };
    let _ = ed.handle_input(ui);
    buf = ed.value;
    let empty = buf.len == 0;
    let shown: const u8[:] = if empty { placeholder } else { buf };
    kui_ui::div(ui)
        .id_u64(eid).role(kgpui::Role.TextInput).aria_label(placeholder).tab_index(0)
        .flex_1().min_w(0.0).h_full().flex_row().items_center().cursor_text().overflow_hidden()
        .child(kui_ui::text_el(ui, shown).text_size(12.5).text_color(if empty { p.faint } else { p.ink }).whitespace_nowrap().truncate())
}

fn settings_nav_items(ui: const kui_ui::Ui&) -> kui::ShellNavItem[9] {
    [
        kui::ShellNavItem { id: "profile", label: kui::tr(ui, "Profile", "个人资料"), icon: kui::ProIcon.User, badge: "" },
        kui::ShellNavItem { id: "preferences", label: kui::tr(ui, "Preferences", "偏好设置"), icon: kui::ProIcon.Sliders, badge: "" },
        kui::ShellNavItem { id: "notifications", label: kui::tr(ui, "Notifications", "通知"), icon: kui::ProIcon.Bell, badge: "" },
        kui::ShellNavItem { id: "privacy", label: kui::tr(ui, "Privacy", "隐私"), icon: kui::ProIcon.Shield, badge: "" },
        kui::ShellNavItem { id: "general", label: kui::tr(ui, "General", "常规"), icon: kui::ProIcon.Settings, badge: "" },
        kui::ShellNavItem { id: "members", label: kui::tr(ui, "Members", "成员与团队"), icon: kui::ProIcon.Users, badge: "" },
        kui::ShellNavItem { id: "models", label: kui::tr(ui, "Models", "模型"), icon: kui::ProIcon.Building, badge: "" },
        kui::ShellNavItem { id: "security", label: kui::tr(ui, "Security", "安全"), icon: kui::ProIcon.KeyLock, badge: "" },
        kui::ShellNavItem { id: "billing", label: kui::tr(ui, "Billing", "账单与订阅"), icon: kui::ProIcon.CreditCard, badge: "" },
    ]
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(st.id_str);
    let narrow = ui.viewport_w < 860.0;

    let members: WorkspaceMember[6] = [
        WorkspaceMember { id: "alex", name: "Alex Morgan", email: "alex@acme.com", usage_pct: 68, invited: false, two_factor: true },
        WorkspaceMember { id: "jonas", name: "Jonas Weber", email: "jonas@acme.com", usage_pct: 42, invited: false, two_factor: true },
        WorkspaceMember { id: "mara", name: "Mara Klein", email: "mara@acme.com", usage_pct: 81, invited: false, two_factor: true },
        WorkspaceMember { id: "lea", name: "Lea Braun", email: "lea@acme.com", usage_pct: 23, invited: false, two_factor: false },
        WorkspaceMember { id: "tom", name: "Tom Fischer", email: "tom@acme.com", usage_pct: 5, invited: false, two_factor: false },
        WorkspaceMember { id: "sam", name: "", email: "sam@acme.com", usage_pct: 0, invited: true, two_factor: false },
    ];

    let teams: WorkspaceTeam[3] = [
        WorkspaceTeam { id: "product", name: "Product & Leadership", description: "Roadmap, launches, and workspace administration", count: 3, m1: "Alex Morgan", m2: "Jonas Weber", m3: "Mara Klein" },
        WorkspaceTeam { id: "engineering", name: "Engineering", description: "Core platform, agents, and deployment pipelines", count: 3, m1: "Jonas Weber", m2: "Mara Klein", m3: "Lea Braun" },
        WorkspaceTeam { id: "design", name: "Design & Research", description: "Brand systems, user research, and QA review", count: 3, m1: "Alex Morgan", m2: "Lea Braun", m3: "Tom Fischer" },
    ];

    let learn_eid = kui_ui::eid_child(base, "learn-more");
    let rf_btn_eid = kui_ui::eid_child(base, "btn-rf");
    let invite_btn_eid = kui_ui::eid_child(base, "btn-invite");
    let search_eid = kui_ui::eid_child(base, "search-mem");
    let inv_ed_eid = kui_ui::eid_child(base, "inv-email");
    let team_ed_eid = kui_ui::eid_child(base, "team-name");

    if ui.was_clicked(learn_eid) { st.toast_kind = 9; }
    if ui.was_clicked(rf_btn_eid) { st.role_filter_open = !st.role_filter_open; }
    if ui.was_clicked(invite_btn_eid) { st.invite_open = !st.invite_open; }

    for ti in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(base, 10 + ti)) {
            st.tab = tab_from_int(ti);
            st.role_filter_open = false;
        }
    }
    if ui.was_clicked(kui_ui::eid_index(base, 29)) {
        st.role_filter = -1;
        st.role_filter_open = false;
    }
    for ri in 0..5 {
        if ui.was_clicked(kui_ui::eid_index(base, 30 + ri)) {
            st.role_filter = ri;
            st.role_filter_open = false;
        }
        if ui.was_clicked(kui_ui::eid_index(base, 40 + ri)) {
            st.invite_role = ri;
        }
    }

    // Per-row interactive clicks (checkbox, role cycle, plan cycle, resend/remove)
    for mi in 0..6 {
        if ui.was_clicked(kui_ui::eid_index(base, 60 + mi)) && mi != 0 {
            st.selected_mask = st.selected_mask ^ (1 << mi);
        }
        if ui.was_clicked(kui_ui::eid_index(base, 80 + mi)) {
            let cur = (st.roles_packed >> (mi * 3)) & 7;
            let nxt = (cur + 1) % 5;
            st.roles_packed = (st.roles_packed & ~(7 << (mi * 3))) | (nxt << (mi * 3));
            st.toast_kind = 2;
        }
        if ui.was_clicked(kui_ui::eid_index(base, 100 + mi)) {
            let cur = (st.plans_packed >> (mi * 2)) & 3;
            let nxt = (cur + 1) % 3;
            st.plans_packed = (st.plans_packed & ~(3 << (mi * 2))) | (nxt << (mi * 2));
            st.toast_kind = 3;
        }
        if ui.was_clicked(kui_ui::eid_index(base, 120 + mi)) && mi != 0 {
            if members[mi].invited {
                st.toast_kind = 8;
            } else {
                st.alive_mask = st.alive_mask & ~(1 << mi);
                st.selected_mask = st.selected_mask & ~(1 << mi);
                st.toast_kind = 4;
            }
        }
    }

    let export_btn, export_hit = kui::pro_btn_icon(ui, str(st.id_str, "-export"), kui::ProIcon.Download, kui::tr(ui, "Export", "导出"), kui::ProBtnStyle.Ghost, 28.0);
    if export_hit { st.toast_kind = 5; }

    let inv_cancel, inv_cancel_hit = kui::pro_btn(ui, str(st.id_str, "-inv-cancel"), kui::tr(ui, "Cancel", "取消"), kui::ProBtnStyle.Ghost, 28.0);
    let inv_send, inv_send_hit = kui::pro_btn(ui, str(st.id_str, "-inv-send"), kui::tr(ui, "Send invite", "发送邀请"), kui::ProBtnStyle.Primary, 28.0);
    if inv_cancel_hit { st.invite_open = false; }
    if inv_send_hit {
        st.extra_invited = true;
        st.invite_open = false;
        st.toast_kind = 1;
    }

    let bulk_rm_btn, bulk_rm_hit = kui::pro_btn_icon(ui, str(st.id_str, "-bulk-rm"), kui::ProIcon.Trash, kui::tr(ui, "Remove", "移除"), kui::ProBtnStyle.Danger, 26.0);
    let bulk_clr_btn, bulk_clr_hit = kui::pro_btn(ui, str(st.id_str, "-bulk-clr"), kui::tr(ui, "Clear", "取消选择"), kui::ProBtnStyle.Ghost, 26.0);
    if bulk_rm_hit && st.selected_mask != 0 {
        st.alive_mask = st.alive_mask & ~(st.selected_mask & ~1);
        st.selected_mask = 0;
        st.toast_kind = 4;
    }
    if bulk_clr_hit { st.selected_mask = 0; }

    let new_team_btn, new_team_hit = kui::pro_btn_icon(ui, str(st.id_str, "-new-team"), kui::ProIcon.Plus, kui::tr(ui, "New team", "新建团队"), kui::ProBtnStyle.Primary, 28.0);
    if new_team_hit { st.team_form_open = !st.team_form_open; }
    let t_cancel, t_cancel_hit = kui::pro_btn(ui, str(st.id_str, "-t-cancel"), kui::tr(ui, "Cancel", "取消"), kui::ProBtnStyle.Ghost, 28.0);
    let t_create, t_create_hit = kui::pro_btn(ui, str(st.id_str, "-t-create"), kui::tr(ui, "Create team", "创建团队"), kui::ProBtnStyle.Primary, 28.0);
    if t_cancel_hit { st.team_form_open = false; }
    if t_create_hit { st.extra_team = true; st.team_form_open = false; st.toast_kind = 7; }

    let dom_sw, dom_hit = kui::pro_switch(ui, str(st.id_str, "-domain-sw"), st.domain_auto_join, "");
    if dom_hit { st.toast_kind = 6; }

    let search_el = render_text_box(ui, search_eid, st.search_q, kui::tr(ui, "Search name or email", "搜索姓名或邮箱"));
    let inv_el = render_text_box(ui, inv_ed_eid, st.invite_email, "colleague@acme.com");
    let team_el = render_text_box(ui, team_ed_eid, st.team_name, kui::tr(ui, "Team name (e.g. Security)", "团队名称"));

    // Compute overview stats
    var total_m: i64 = 0;
    var invited_m: i64 = 0;
    var admin_m: i64 = 0;
    var sel_cnt: i64 = 0;
    for mi in 0..6 {
        if ((st.alive_mask >> mi) & 1) == 0 { continue; }
        total_m += 1;
        if members[mi].invited { invited_m += 1; }
        let r = (st.roles_packed >> (mi * 3)) & 7;
        if r == 0 || r == 1 { admin_m += 1; }
        if ((st.selected_mask >> mi) & 1) != 0 { sel_cnt += 1; }
    }
    if st.extra_invited {
        total_m += 1;
        invited_m += 1;
        if st.invite_role == 0 || st.invite_role == 1 { admin_m += 1; }
    }
    let active_m = max(0, total_m - invited_m);

    // Tab strip
    let t_labels: const u8[:][3] = [
        kui::tr(ui, "Members", "成员"),
        kui::tr(ui, "Pending invites", "待接受邀请"),
        kui::tr(ui, "Teams", "团队"),
    ];
    var tab_strip = kui_ui::div(ui).w_full().mt(16.0).flex_row().items_center().gap(6.0);
    for ti in 0..3 {
        let sel = tab_to_int(st.tab) == ti;
        var tbtn = kui_ui::div(ui)
            .id_u64(kui_ui::eid_index(base, 10 + ti)).role(kgpui::Role.Tab).tab_index(0).selected(sel)
            .h(28.0).px_pad(11.0).rounded(6.0).cursor_pointer()
            .bg(if sel { p.select } else { kgpui::transparent_black() }).hover_bg(p.hover)
            .border_1().border_color(if sel { p.line_strong } else { p.line })
            .flex_row().items_center().gap(6.0)
            .child(kui_ui::text_el(ui, t_labels[ti]).text_size(12.5).font_medium().text_color(if sel { p.ink } else { p.text }).whitespace_nowrap());
        if ti == 1 && invited_m > 0 {
            tbtn = tbtn.child(kui::pro_badge(ui, str(invited_m), kui::ProTone.Neutral, false));
        }
        tab_strip = tab_strip.child(tbtn);
    }

    var body_col = kui_ui::div(ui).w_full().flex_col();

    if st.tab == MembersTab.Teams {
        let t_cnt = 3 + (if st.extra_team { 1 } else { 0 });
        body_col = body_col.child(
            kui_ui::div(ui).w_full().mt(16.0).flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, str(t_cnt, " ", kui::tr(ui, "workspace teams", "个工作区团队"))).text_size(13.0).text_color(p.muted))
                .child(new_team_btn)
        );
        if st.team_form_open {
            body_col = body_col.child(
                kui_ui::div(ui).w_full().mt(10.0).p(12.0).rounded(12.0).bg(p.card).border_1().border_color(p.line_strong)
                    .flex_row().items_center().gap(8.0)
                    .child(kui_ui::div(ui).flex_1().h(32.0).px_pad(10.0).rounded(7.0).bg(p.subtle).border_1().border_color(p.line_strong).flex_row().items_center().child(team_el))
                    .child(t_cancel)
                    .child(t_create)
            );
        }
        var tcard = kui_ui::div(ui).w_full().mt(12.0).rounded(12.0).bg(p.card).border_1().border_color(p.line).overflow_hidden().flex_col();
        for ti in 0..3 {
            let tm = teams[ti];
            var trow = kui_ui::div(ui).min_h(58.0).pl(14.0).pr(12.0).py_pad(9.0).hover_bg(p.hover).flex_row().items_center().gap(12.0)
                .child(
                    kui_ui::div(ui).size(30.0).flex_none().rounded(8.0).bg(p.chip).flex_row().items_center().justify_center()
                        .child(kui_ui::text_el(ui, kui::person_initials(tm.name)).text_size(11.5).font_medium().text_color(p.text))
                )
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
                        .child(kui_ui::text_el(ui, tm.name).text_size(13.0).font_medium().text_color(p.strong))
                        .child(kui_ui::text_el(ui, str(tm.count, " ", kui::tr(ui, "members", "位成员"), " · ", tm.description)).text_size(11.5).text_color(p.muted).truncate())
                )
                .child(
                    kui_ui::div(ui).flex_none().flex_row().items_center().gap(3.0)
                        .child(kui::pro_person_avatar(ui, tm.m1, 24.0))
                        .child(kui::pro_person_avatar(ui, tm.m2, 24.0))
                        .child(kui::pro_person_avatar(ui, tm.m3, 24.0))
                );
            if ti > 0 { trow = trow.border_t_1().border_color(p.line); }
            tcard = tcard.child(trow);
        }
        if st.extra_team {
            let tname: const u8[:] = if st.team_name.len > 0 { st.team_name } else { "Security" };
            tcard = tcard.child(
                kui_ui::div(ui).min_h(58.0).pl(14.0).pr(12.0).py_pad(9.0).border_t_1().border_color(p.line).flex_row().items_center().gap(12.0)
                    .child(kui_ui::div(ui).size(30.0).flex_none().rounded(8.0).bg(p.chip).flex_row().items_center().justify_center().child(kui_ui::text_el(ui, kui::person_initials(tname)).text_size(11.5).font_medium().text_color(p.text)))
                    .child(
                        kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
                            .child(kui_ui::text_el(ui, tname).text_size(13.0).font_medium().text_color(p.strong))
                            .child(kui_ui::text_el(ui, str("1 ", kui::tr(ui, "members", "位成员"), " · Shared workspace agents and project permissions")).text_size(11.5).text_color(p.muted).truncate())
                    )
                    .child(kui::pro_person_avatar(ui, "Alex Morgan", 24.0))
            );
        }
        body_col = body_col.child(tcard);
    } else {
        // Overview 3-column stats card
        let seat_pct: f32 = (total_m as f32) / max(1, st.seat_limit);
        let stats_card = kui_ui::div(ui)
            .w_full().mt(16.0).rounded(12.0).bg(p.card).border_1().border_color(p.line).flex_row()
            .child(
                kui_ui::div(ui).flex_1().min_w(0.0).p(13.0).flex_col().gap(2.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Members", "成员总数")).text_size(11.5).text_color(p.muted))
                    .child(kui_ui::text_el(ui, str(total_m)).text_size(20.0).font_medium().text_color(p.strong))
                    .child(kui_ui::text_el(ui, str(active_m, " ", kui::tr(ui, "active", "已激活"), " · ", invited_m, " ", kui::tr(ui, "invited", "待接受"))).text_size(11.5).text_color(p.muted))
            )
            .child(
                kui_ui::div(ui).flex_1().min_w(0.0).p(13.0).border_l_1().border_color(p.line).flex_col().gap(2.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Seats", "席位")).text_size(11.5).text_color(p.muted))
                    .child(
                        kui_ui::div(ui).flex_row().items_end().gap(5.0)
                            .child(kui_ui::text_el(ui, str(total_m)).text_size(20.0).font_medium().text_color(p.strong))
                            .child(kui_ui::text_el(ui, str("of ", st.seat_limit)).text_size(12.5).text_color(p.muted).pb(2.0))
                    )
                    .child(kui_ui::div(ui).w_full().mt(4.0).child(kui::pro_spring_bar(ui, seat_pct, p.blue, 4.0)))
            )
            .child(
                kui_ui::div(ui).flex_1().min_w(0.0).p(13.0).border_l_1().border_color(p.line).flex_col().gap(2.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Admins", "管理员")).text_size(11.5).text_color(p.muted))
                    .child(kui_ui::text_el(ui, str(admin_m)).text_size(20.0).font_medium().text_color(p.strong))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Can invite, remove and bill", "可邀请成员、移除席位与管理账单")).text_size(11.5).text_color(p.muted).truncate())
            );

        let info_banner = kui_ui::div(ui)
            .w_full().mt(12.0).px_pad(12.0).py_pad(9.0).rounded(10.0).bg(p.accent_soft)
            .flex_row().items_center().gap(8.0)
            .child(kui_ui::svg_el(ui, SVG_INFO_CIRCLE, 15.0, 24.0, p.blue))
            .child(kui_ui::text_el(ui, kui::tr(ui, "Extra usage and spending limits are set on", "超额用量与支出上限可在以下页面配置：")).text_size(12.5).text_color(p.blue))
            .child(kui_ui::text_el(ui, kui::tr(ui, "Usage & limits", "用量与限额")).text_size(12.5).font_semibold().text_color(p.blue).whitespace_nowrap());

        // Toolbar
        let rf_lbl = if st.role_filter < 0 { kui::tr(ui, "Role", "角色") } else { role_label(ui, role_from_int(st.role_filter)) };
        let toolbar = kui_ui::div(ui).w_full().mt(16.0).flex_row().items_center().justify_between().gap(8.0)
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(8.0)
                    .child(
                        kui_ui::div(ui).w(if narrow { 170.0 } else { 220.0 }).h(28.0).px_pad(9.0).rounded(6.0)
                            .bg(p.card).border_1().border_color(p.line_strong).flex_row().items_center().gap(6.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Search, 13.5, p.muted))
                            .child(search_el)
                    )
                    .child(
                        kui_ui::div(ui).id_u64(rf_btn_eid).role(kgpui::Role.Button).tab_index(0)
                            .h(28.0).px_pad(10.0).rounded(6.0).bg(p.card)
                            .border_1().border_color(if st.role_filter >= 0 || st.role_filter_open { p.ink } else { p.line_strong })
                            .hover_bg(p.hover).cursor_pointer().flex_row().items_center().gap(6.0)
                            .child(kui_ui::svg_el(ui, SVG_FUNNEL, 13.5, 24.0, p.muted))
                            .child(kui_ui::text_el(ui, rf_lbl).text_size(12.5).text_color(p.ink).whitespace_nowrap())
                            .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 12.0, p.muted))
                    )
            )
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(6.0)
                    .child(export_btn)
                    .child(
                        kui_ui::div(ui).id_u64(invite_btn_eid).role(kgpui::Role.Button).tab_index(0)
                            .h(28.0).px_pad(10.0).rounded(6.0).bg(p.primary).cursor_pointer()
                            .flex_row().items_center().gap(6.0)
                            .child(kui_ui::svg_el(ui, SVG_USER_PLUS, 13.5, 24.0, p.on_primary))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Invite members", "邀请成员")).text_size(12.0).font_medium().text_color(p.on_primary).whitespace_nowrap())
                    )
            );

        body_col = body_col.child(stats_card).child(info_banner).child(toolbar);

        if st.role_filter_open {
            var rf_bar = kui_ui::div(ui).w_full().mt(8.0).p(4.0).rounded(8.0).bg(p.card).border_1().border_color(p.line_strong).flex_row().items_center().gap(4.0).flex_wrap()
                .child(
                    kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 29)).h(26.0).px_pad(9.0).rounded(6.0).cursor_pointer()
                        .bg(if st.role_filter < 0 { p.primary } else { kgpui::transparent_black() }).hover_bg(p.hover)
                        .flex_row().items_center()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "All roles", "全部角色")).text_size(12.0).font_medium().text_color(if st.role_filter < 0 { p.on_primary } else { p.ink }).whitespace_nowrap())
                );
            for ri in 0..5 {
                let r = role_from_int(ri);
                let act = st.role_filter == ri;
                rf_bar = rf_bar.child(
                    kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 30 + ri)).h(26.0).px_pad(9.0).rounded(6.0).cursor_pointer()
                        .bg(if act { p.primary } else { kgpui::transparent_black() }).hover_bg(p.hover)
                        .flex_row().items_center().gap(5.0)
                        .child(kui::pro_icon(ui, role_icon(r), 12.5, if act { p.on_primary } else { p.muted }))
                        .child(kui_ui::text_el(ui, role_label(ui, r)).text_size(12.0).font_medium().text_color(if act { p.on_primary } else { p.ink }).whitespace_nowrap())
                );
            }
            body_col = body_col.child(rf_bar);
        }

        if st.invite_open {
            var rseg = kui_ui::div(ui).p(2.0).rounded(8.0).bg(p.chip).flex_row().items_center().gap(2.0);
            let iroles: i64[4] = [0, 1, 2, 4];
            for idx in 0..4 {
                let ri = iroles[idx];
                let act = st.invite_role == ri;
                rseg = rseg.child(
                    kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 40 + ri)).h(24.0).px_pad(8.0).rounded(6.0).cursor_pointer()
                        .bg(if act { p.card } else { kgpui::transparent_black() })
                        .flex_row().items_center()
                        .child(kui_ui::text_el(ui, role_label(ui, role_from_int(ri))).text_size(11.5).font_medium().text_color(if act { p.ink } else { p.muted }).whitespace_nowrap())
                );
            }
            body_col = body_col.child(
                kui_ui::div(ui).w_full().mt(10.0).p(13.0).rounded(12.0).bg(p.card).border_1().border_color(p.line_strong).flex_col().gap(8.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().justify_between()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Invite people to Acme", "邀请新成员加入工作区")).text_size(13.0).font_medium().text_color(p.strong))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Enter sends · Esc closes", "回车发送 · Esc 关闭")).text_size(11.5).text_color(p.muted))
                    )
                    .child(
                        kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0)
                            .child(
                                kui_ui::div(ui).flex_1().h(32.0).px_pad(10.0).rounded(7.0).bg(p.subtle).border_1().border_color(p.line_strong)
                                    .flex_row().items_center().gap(6.0)
                                    .child(kui::pro_icon(ui, kui::ProIcon.Mail, 14.0, p.muted))
                                    .child(inv_el)
                            )
                            .child(rseg)
                            .child(inv_cancel)
                            .child(inv_send)
                    )
            );
        }

        if sel_cnt > 0 {
            body_col = body_col.child(
                kui_ui::div(ui).w_full().mt(10.0).px_pad(12.0).py_pad(6.0).rounded(10.0).bg(p.subtle).border_1().border_color(p.line)
                    .flex_row().items_center().justify_between()
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(8.0)
                            .child(kui_ui::text_el(ui, str(sel_cnt, " ", kui::tr(ui, "selected", "项已选"))).text_size(12.5).font_medium().text_color(p.strong))
                            .child(bulk_rm_btn)
                    )
                    .child(bulk_clr_btn)
            );
        }

        // Members table
        var table = kui_ui::div(ui)
            .w_full().mt(12.0).rounded(12.0).bg(p.card).border_1().border_color(p.line).overflow_hidden().flex_col()
            .child(
                kui_ui::div(ui).min_h(38.0).pl(14.0).pr(10.0).flex_row().items_center().gap(8.0)
                    .child(kui_ui::div(ui).w(24.0).flex_none())
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Name", "姓名")).flex_1().min_w(0.0).text_size(11.5).text_color(p.muted))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Role", "角色")).w(104.0).flex_none().text_size(11.5).text_color(p.muted))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Plan", "套餐")).w(88.0).flex_none().text_size(11.5).text_color(p.muted))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Usage", "用量")).w(98.0).flex_none().text_size(11.5).text_color(p.muted))
                    .child(kui_ui::div(ui).w(28.0).flex_none())
            );

        for mi in 0..6 {
            if ((st.alive_mask >> mi) & 1) == 0 { continue; }
            let m = members[mi];
            if st.tab == MembersTab.PendingInvites && !m.invited { continue; }
            let r_int = (st.roles_packed >> (mi * 3)) & 7;
            let p_int = (st.plans_packed >> (mi * 2)) & 3;
            if st.role_filter >= 0 && r_int != st.role_filter { continue; }
            if st.search_q.len > 0 && !kui::contains_ci(m.name, st.search_q) && !kui::contains_ci(m.email, st.search_q) { continue; }

            let is_me = mi == 0;
            let picked = ((st.selected_mask >> mi) & 1) != 0;
            let role = role_from_int(r_int);
            let plan = plan_from_int(p_int);
            let disp: const u8[:] = if m.name.len > 0 { m.name } else { m.email };
            let is_biz = plan == MemberPlan.Business;

            var chk = kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(base, 60 + mi)).role(kgpui::Role.CheckBox).tab_index(if is_me { -1 } else { 0 })
                .size(16.0).rounded(4.5).flex_none().flex_row().items_center().justify_center();
            if is_me {
                chk = chk.bg(p.card).border_1().border_color(p.line_strong).opacity(0.35);
            } else if picked {
                chk = chk.bg(p.primary).cursor_pointer().child(kui::pro_icon(ui, kui::ProIcon.Check, 10.5, p.on_primary));
            } else {
                chk = chk.bg(p.card).border_1().border_color(p.line_strong).cursor_pointer();
            }

            let avatar = if m.name.len > 0 {
                kui::pro_person_avatar(ui, m.name, 28.0)
            } else {
                kui_ui::div(ui).size(28.0).flex_none().rounded_full().bg(if p.dark { kui_ui::rgb(0x492739) } else { kui_ui::rgb(0xfce7f3) })
                    .flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Mail, 13.0, p.pink))
            };

            var top_name = kui_ui::div(ui).flex_row().items_center().gap(5.0).min_w(0.0)
                .child(kui_ui::text_el(ui, disp).text_size(12.5).font_medium().text_color(p.strong).truncate());
            if is_me {
                top_name = top_name.child(kui_ui::text_el(ui, kui::tr(ui, "(You)", "(你)")).text_size(11.5).text_color(p.muted).whitespace_nowrap());
            }
            if m.invited {
                top_name = top_name.child(kui::pro_badge(ui, kui::tr(ui, "Invited", "待接受"), kui::ProTone.Neutral, false));
            }
            if m.two_factor {
                top_name = top_name.child(kui::pro_badge(ui, "2FA", kui::ProTone.Green, false));
            }

            var name_stack = kui_ui::div(ui).flex_1().min_w(0.0).flex_col().child(top_name);
            if m.name.len > 0 {
                name_stack = name_stack.child(kui_ui::text_el(ui, m.email).text_size(11.5).text_color(p.muted).truncate());
            }

            let usage_el = if m.invited {
                kui_ui::text_el(ui, "—").w(98.0).flex_none().text_size(12.0).text_color(p.muted)
            } else {
                let bar_c = if m.usage_pct >= 80 { kui_ui::rgb(0xd97506) } else { p.faint };
                kui_ui::div(ui).w(98.0).flex_none().flex_row().items_center().gap(7.0)
                    .child(kui_ui::div(ui).w(48.0).flex_none().child(kui::pro_spring_bar(ui, m.usage_pct / 100.0, bar_c, 4.0)))
                    .child(kui_ui::text_el(ui, str(m.usage_pct, "%")).text_size(11.5).font_mono().text_color(p.muted).whitespace_nowrap())
            };

            let act_cell = if is_me {
                kui_ui::div(ui).w(28.0).flex_none()
            } else {
                kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 120 + mi)).role(kgpui::Role.Button).tab_index(0)
                    .size(28.0).flex_none().rounded(6.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, if m.invited { kui::ProIcon.Mail } else { kui::ProIcon.Trash }, 13.5, p.muted))
            };

            table = table.child(
                kui_ui::div(ui).min_h(52.0).pl(14.0).pr(10.0).border_t_1().border_color(p.line)
                    .bg(if picked { p.hover } else { kgpui::transparent_black() }).hover_bg(p.hover)
                    .flex_row().items_center().gap(8.0)
                    .child(kui_ui::div(ui).w(24.0).flex_none().child(chk))
                    .child(kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(9.0).child(avatar).child(name_stack))
                    .child(
                        kui_ui::div(ui).w(104.0).flex_none().flex_row().items_center()
                            .child(
                                kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 80 + mi)).role(kgpui::Role.Button).tab_index(0)
                                    .h(26.0).px_pad(7.0).rounded(6.0).hover_bg(p.chip).cursor_pointer()
                                    .flex_row().items_center().gap(4.0)
                                    .child(kui::pro_icon(ui, role_icon(role), 13.0, p.muted))
                                    .child(kui_ui::text_el(ui, role_label(ui, role)).text_size(12.0).text_color(p.text).whitespace_nowrap())
                            )
                    )
                    .child(
                        kui_ui::div(ui).w(88.0).flex_none().flex_row().items_center()
                            .child(
                                kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 100 + mi)).role(kgpui::Role.Button).tab_index(0)
                                    .h(23.0).px_pad(8.0).rounded(6.0).bg(if is_biz { p.accent_soft } else { p.chip }).cursor_pointer()
                                    .flex_row().items_center().gap(3.0)
                                    .child(kui_ui::text_el(ui, plan_label(ui, plan)).text_size(11.5).font_medium().text_color(if is_biz { p.blue } else { p.text }).whitespace_nowrap())
                            )
                    )
                    .child(usage_el)
                    .child(act_cell)
            );
        }

        if st.extra_invited {
            let em: const u8[:] = if st.invite_email.len > 0 { st.invite_email } else { "colleague@acme.com" };
            table = table.child(
                kui_ui::div(ui).min_h(52.0).pl(14.0).pr(10.0).border_t_1().border_color(p.line)
                    .flex_row().items_center().gap(8.0)
                    .child(kui_ui::div(ui).w(24.0).flex_none())
                    .child(
                        kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(9.0)
                            .child(kui_ui::div(ui).size(28.0).flex_none().rounded_full().bg(if p.dark { kui_ui::rgb(0x492739) } else { kui_ui::rgb(0xfce7f3) }).flex_row().items_center().justify_center().child(kui::pro_icon(ui, kui::ProIcon.Mail, 13.0, p.pink)))
                            .child(kui_ui::text_el(ui, em).text_size(12.5).font_medium().text_color(p.strong).truncate())
                            .child(kui::pro_badge(ui, kui::tr(ui, "Invited", "待接受"), kui::ProTone.Neutral, false))
                    )
                    .child(kui_ui::text_el(ui, role_label(ui, role_from_int(st.invite_role))).w(104.0).flex_none().text_size(12.0).text_color(p.text))
                    .child(kui::pro_badge(ui, kui::tr(ui, "Pro", "专业版"), kui::ProTone.Neutral, false))
                    .child(kui_ui::text_el(ui, "—").w(98.0).flex_none().text_size(12.0).text_color(p.muted))
                    .child(kui_ui::div(ui).w(28.0).flex_none())
            );
        }

        // Verified domain auto-join card
        let dom_card = kui_ui::div(ui)
            .w_full().mt(18.0).rounded(12.0).bg(p.card).border_1().border_color(p.line)
            .min_h(58.0).pl(16.0).pr(14.0).py_pad(11.0)
            .flex_row().items_center().justify_between().gap(16.0)
            .child(
                kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(11.0)
                    .child(
                        kui_ui::div(ui).size(30.0).flex_none().rounded(8.0).bg(p.subtle).border_1().border_color(p.line_strong)
                            .flex_row().items_center().justify_center()
                            .child(kui::pro_icon(ui, kui::ProIcon.Globe, 15.0, p.muted))
                    )
                    .child(
                        kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
                            .child(
                                kui_ui::div(ui).flex_row().items_center().gap(6.0).flex_wrap()
                                    .child(kui_ui::text_el(ui, str(kui::tr(ui, "Verified domain auto-join for ", "已验证域名自动加入："), "@acme.com")).text_size(13.0).font_medium().text_color(p.strong))
                                    .child(kui::pro_badge(ui, kui::tr(ui, "Verified", "已验证"), kui::ProTone.Green, false))
                            )
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Anyone signing in with a verified @acme.com email joins automatically as Member.", "使用已验证 @acme.com 企业邮箱登录的同事将自动以成员身份加入。")).text_size(11.5).text_color(p.muted))
                    )
            )
            .child(dom_sw);

        body_col = body_col.child(table).child(dom_card);
    }

    let scroll_col = kui_ui::div(ui)
        .w_full().max_w(820.0).flex_col()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Members & teams", "成员与团队")).text_size(22.0).font_medium().text_color(p.strong))
        .child(
            kui_ui::div(ui).mt(3.0).flex_row().items_center().gap(6.0).flex_wrap()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Invite people, set what they can do and group them into teams.", "邀请团队成员、分配席位角色并按职能组建协作团队。")).text_size(13.0).text_color(p.text))
                .child(
                    kui_ui::div(ui).id_u64(learn_eid).role(kgpui::Role.Button).tab_index(0).border_b_1().border_color(p.line_strong).cursor_pointer()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Learn more", "了解更多")).text_size(12.5).text_color(p.text).whitespace_nowrap())
                )
        )
        .child(tab_strip)
        .child(body_col);

    var page = kui_ui::div(ui)
        .relative().size_full().bg(p.panel).overflow_hidden()
        .child(
            kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "scroll")).size_full().overflow_y_scroll()
                .pt(22.0).pb(36.0).px_pad(if narrow { 18.0 } else { 28.0 })
                .flex_col().items_center().child(scroll_col)
        );

    if st.toast_kind != 0 {
        let tmsg = if st.toast_kind == 1 { kui::tr(ui, "Invitation sent", "已发送邀请邮件") }
            else if st.toast_kind == 2 { kui::tr(ui, "Member role updated", "成员角色已更新") }
            else if st.toast_kind == 3 { kui::tr(ui, "Member plan updated", "成员套餐已更新") }
            else if st.toast_kind == 4 { kui::tr(ui, "Member removed", "已移除成员") }
            else if st.toast_kind == 5 { kui::tr(ui, "Exported members as CSV", "已导出成员名单 CSV") }
            else if st.toast_kind == 6 { if st.domain_auto_join { "Enabled @acme.com auto-join" } else { "Disabled @acme.com auto-join" } }
            else if st.toast_kind == 7 { kui::tr(ui, "Created workspace team", "已创建工作区团队") }
            else if st.toast_kind == 8 { kui::tr(ui, "Resent invitation email", "已重发邀请邮件") }
            else { "Roles: Owner · Admin · Member · Viewer · Guest" };
        page = page.child(kui_ui::div(ui).absolute().top(12.0).right(14.0).child(kui::pro_toast_banner(ui, tmsg, p.green)));
    }

    let navs = settings_nav_items(ui);
    let shell, _ = kui::render_app_shell(ui, str(st.id_str, "-shell"), "Acme", navs, st.active_nav, st.sidebar_open, page, false);
    shell
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:settings-members");
    let sid2 = kui_ui::eid_child(sid, "s2");
    let sid3 = kui_ui::eid_child(sid, "s3");
    let sq_id = kui_ui::eid_child(sid, "sq");
    let ie_id = kui_ui::eid_child(sid, "ie");
    let tn_id = kui_ui::eid_child(sid, "tn");

    var b1: i64 = 0;
    var b2: i64 = 0;
    var b3: i64 = 0;
    var side_closed = false;
    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            // alive=63, dom_auto=1, inv_role=2
            r.int_val = 63 | (1 << 12) | (2 << 18);
        }
        b1 = r.int_val;
        side_closed = r.bool_val;
    }
    {
        let r2 .= ui.state_of(sid2);
        if !r2.initialized {
            r2.initialized = true;
            r2.int_val = default_roles_packed();
        }
        b2 = r2.int_val;
    }
    {
        let r3 .= ui.state_of(sid3);
        if !r3.initialized {
            r3.initialized = true;
            r3.int_val = default_plans_packed();
        }
        b3 = r3.int_val;
    }

    var st = State {
        id_str: "settings-members",
        seat_limit: 10,
        tab: tab_from_int((b1 >> 13) & 3),
        role_filter: ((b1 >> 15) & 7) - 1,
        role_filter_open: ((b1 >> 21) & 1) != 0,
        invite_open: ((b1 >> 22) & 1) != 0,
        invite_role: (b1 >> 18) & 7,
        extra_invited: ((b1 >> 23) & 1) != 0,
        team_form_open: ((b1 >> 24) & 1) != 0,
        extra_team: ((b1 >> 25) & 1) != 0,
        domain_auto_join: ((b1 >> 12) & 1) != 0,
        alive_mask: b1 & 63,
        selected_mask: (b1 >> 6) & 63,
        roles_packed: b2,
        plans_packed: b3,
        tfa_mask: 7,
        search_q: ui.read_text_state(sq_id, ""),
        invite_email: ui.read_text_state(ie_id, ""),
        team_name: ui.read_text_state(tn_id, ""),
        toast_kind: (b1 >> 26) & 15,
        active_nav: 5,
        sidebar_open: !side_closed,
    };

    let el = st.render(ui);

    ui.write_text_state(sq_id, st.search_q);
    ui.write_text_state(ie_id, st.invite_email);
    ui.write_text_state(tn_id, st.team_name);
    {
        let rw .= ui.state_of(sid);
        rw.int_val = (st.alive_mask & 63)
            | ((st.selected_mask & 63) << 6)
            | (if st.domain_auto_join { 1 << 12 } else { 0 })
            | ((tab_to_int(st.tab) & 3) << 13)
            | (((st.role_filter + 1) & 7) << 15)
            | ((st.invite_role & 7) << 18)
            | (if st.role_filter_open { 1 << 21 } else { 0 })
            | (if st.invite_open { 1 << 22 } else { 0 })
            | (if st.extra_invited { 1 << 23 } else { 0 })
            | (if st.team_form_open { 1 << 24 } else { 0 })
            | (if st.extra_team { 1 << 25 } else { 0 })
            | ((st.toast_kind & 15) << 26);
        rw.bool_val = !st.sidebar_open;
    }
    {
        let rw2 .= ui.state_of(sid2);
        rw2.int_val = st.roles_packed;
    }
    {
        let rw3 .= ui.state_of(sid3);
        rw3.int_val = st.plans_packed;
    }
    el
}
