// Comprehensive parity tests for KUI Pro `settings-members` (SettingsMembersScreen):
//   1. Port of Rust unit test 1: `seat_overview_counts_active_invited_and_admins_accurately` (+ seat_limit clamping & MemberRole::is_admin)
//   2. Port of Rust unit test 2: `member_filtering_respects_pending_tab_role_and_search`
//   3. Multi-invite validation (empty / no-@ / case-insensitive dedup), input clearing, live filter participation, resend & revoke
//   4. Row expandable `pro_fold` strips: RowRole (5 roles), RowPlan (3 plans), RowMore (2FA real toggle, Remove member, self-protection)
//   5. Header select-all / indeterminate checkbox + bulk selection bar (`Change role` + `Remove` + `Clear`)
//   6. Teams tab: multi-team creation (button + Return, custom & default description), overlapping avatars + `+N` overflow
//   7. Banner `"Usage & limits"` -> `Navigate("Billing")`, CSV export, dynamic `verified_domain` & auto-join switch, keyboard shortcuts (`/` & `Escape`)
//   8. Loading skeleton (`with_loading` / `set_loading` / `reduced_motion`), all 4 empty states, and `pro_timed_toast` hover-pause / auto-dismiss
//   9. AppShell Settings preset (`< Settings`, `Members` active, `<680px` mobile drawer), `standalone()`, container-measured `<720px` narrow layout hiding `Plan` & `Usage`, dark mode, Chinese i18n, and `preview_slot` session isolation.

import std;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.settings_members;

fn sm_frame(
    s: kui_settings_members::SettingsMembersScreen&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = s.render(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn demo_frame(
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_settings_members::demo(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn has_node_eid(ui: const kui_ui::Ui&, id: u64) -> bool {
    for n in ui.nodes {
        if n.eid == id { return true; }
    }
    false
}

fn find_node_idx(ui: const kui_ui::Ui&, id: u64) -> i64 {
    for i in 0..ui.nodes.len {
        if ui.nodes[i].eid == id { return i; }
    }
    -1
}

// 1. Direct port of Rust `seat_overview_counts_active_invited_and_admins_accurately` + clamping & role checks
fn test_seat_overview_counts_active_invited_and_admins_accurately() {
    let roster = kui_settings_members::default_workspace_members();
    let stats = kui_settings_members::compute_seat_overview(roster, 10);
    assert(stats.total_members == 6);
    assert(stats.active_count == 5);
    assert(stats.invited_count == 1);
    assert(stats.seat_limit == 10);
    assert(stats.admin_count == 2);

    // seat_limit clamps to max(seat_limit, total_members)
    let clamped = kui_settings_members::compute_seat_overview(roster, 3);
    assert(clamped.seat_limit == 6);

    // MemberRole.is_admin() covers Owner & Admin only
    assert(kui_settings_members::is_admin(kui_settings_members::MemberRole.Owner));
    assert(kui_settings_members::is_admin(kui_settings_members::MemberRole.Admin));
    assert(!kui_settings_members::is_admin(kui_settings_members::MemberRole.Member));
    assert(!kui_settings_members::is_admin(kui_settings_members::MemberRole.Viewer));
    assert(!kui_settings_members::is_admin(kui_settings_members::MemberRole.Guest));

    // MemberStatus & display_name
    assert(roster[0].status == kui_settings_members::MemberStatus.Active);
    assert(kui_settings_members::display_name(roster[0]) == "Alex Morgan");
    assert(roster[5].status == kui_settings_members::MemberStatus.Invited);
    assert(kui_settings_members::display_name(roster[5]) == "sam@acme.com");
}

// 2. Direct port of Rust `member_filtering_respects_pending_tab_role_and_search`
fn test_member_filtering_respects_pending_tab_role_and_search() {
    let roster = kui_settings_members::default_workspace_members();

    let pending = kui_settings_members::filter_members(
        roster,
        kui_settings_members::MembersTab.PendingInvites,
        false,
        kui_settings_members::MemberRole.Member,
        "",
    );
    assert(pending.len == 1 && pending[0] == 5);
    assert(roster[pending[0]].invited);

    let admins = kui_settings_members::filter_members(
        roster,
        kui_settings_members::MembersTab.Members,
        true,
        kui_settings_members::MemberRole.Admin,
        "",
    );
    assert(admins.len == 2 && admins[0] == 0 && admins[1] == 1);

    let mara = kui_settings_members::filter_members(
        roster,
        kui_settings_members::MembersTab.Members,
        false,
        kui_settings_members::MemberRole.Member,
        "mara@acme",
    );
    assert(mara.len == 1 && mara[0] == 2);

    // Case-insensitive name search with outer spaces
    let by_name = kui_settings_members::filter_members(
        roster,
        kui_settings_members::MembersTab.Members,
        false,
        kui_settings_members::MemberRole.Member,
        "  FISCHER ",
    );
    assert(by_name.len == 1 && by_name[0] == 4);
}

// 3. Multi-invite validation, dedup, input clearing, filter participation, resend & revoke
fn test_multi_invite_validation_dedup_resend_and_revoke() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_members::new("sm-inv").standalone();
    let base = kui_ui::eid_hash("sm-inv");
    sm_frame(s, ui, dl);
    assert(s.members.len == 6);

    // Open invite form
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "btn-invite-members")));
    sm_frame(s, ui, dl);
    assert(s.invite_open);
    kui_ui::advance_test_clock(0.30);
    sm_frame(s, ui, dl);

    // Empty submit rejected
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "inv-send")));
    sm_frame(s, ui, dl);
    assert(s.invite_open);
    assert(s.members.len == 6);
    assert(s.events().len == 0);

    // Email without '@' rejected
    ui.set_focus(s.invite_email_ed.id, false);
    kui_ui::type_text(ui, "invalid-email");
    sm_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "inv-send")));
    sm_frame(s, ui, dl);
    assert(s.invite_open);
    assert(s.members.len == 6);
    assert(s.events().len == 0);

    // Select Admin role (index 1 in [Owner, Admin, Member, Guest]) and submit valid email #1 via Return
    kui::set_text(s.invite_email_ed, "Nina@Acme.com");
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "inv-role-1")));
    sm_frame(s, ui, dl);
    assert(s.invite_role == kui_settings_members::MemberRole.Admin);
    ui.set_focus(s.invite_email_ed.id, false);
    kui_ui::press_key(ui, "Return");
    sm_frame(s, ui, dl);
    assert(!s.invite_open);
    assert(s.members.len == 7);
    assert(s.invite_email_ed.value.len == 0); // cleared after submit!
    assert(s.members[6].email == "nina@acme.com");
    assert(s.members[6].role == kui_settings_members::MemberRole.Admin);
    assert(s.members[6].invited);
    let ev0_ok = match s.events()[0] {
        Invited iv => iv.email == "nina@acme.com" && iv.role == kui_settings_members::MemberRole.Admin,
        _ => false,
    };
    assert(ev0_ok);

    // Invite email #2 (Guest) via Send invite button
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "btn-invite-members")));
    sm_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    sm_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "inv-role-3")));
    sm_frame(s, ui, dl);
    assert(s.invite_role == kui_settings_members::MemberRole.Guest);
    ui.set_focus(s.invite_email_ed.id, false);
    kui_ui::type_text(ui, "omar@partner.io");
    sm_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "inv-send")));
    sm_frame(s, ui, dl);
    assert(s.members.len == 8);
    assert(s.invite_email_ed.value.len == 0);
    assert(s.members[7].email == "omar@partner.io");
    assert(s.members[7].role == kui_settings_members::MemberRole.Guest);

    // Duplicate email does not add a duplicate row
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "btn-invite-members")));
    sm_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    sm_frame(s, ui, dl);
    kui::set_text(s.invite_email_ed, "NINA@ACME.COM");
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "inv-send")));
    sm_frame(s, ui, dl);
    assert(s.members.len == 8);
    assert(s.invite_email_ed.value.len == 0);

    // Newly invited rows participate in Pending invites tab & search filter!
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "tab-1")));
    sm_frame(s, ui, dl);
    assert(s.tab == kui_settings_members::MembersTab.PendingInvites);
    assert(kui_ui::drawlist_has_text(dl, "sam@acme.com"));
    assert(kui_ui::drawlist_has_text(dl, "nina@acme.com"));
    assert(kui_ui::drawlist_has_text(dl, "omar@partner.io"));
    assert(!kui_ui::drawlist_has_text(dl, "Alex Morgan"));

    // Search narrows pending invites to nina only
    ui.set_focus(s.search_ed.id, false);
    kui_ui::type_text(ui, "nina");
    sm_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "nina@acme.com"));
    assert(!kui_ui::drawlist_has_text(dl, "omar@partner.io"));
    assert(has_node_eid(ui, kui_settings_members::key(base, "clear-member-search")));

    // Open More strip on newly invited row -> Resend invite + Revoke invite
    let nina_id = s.members[6].id;
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, str("more-", nina_id))));
    sm_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    sm_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Resend invite"));
    assert(kui_ui::drawlist_has_text(dl, "Revoke invite"));

    // Resend invite
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, str("row-resend-", nina_id))));
    sm_frame(s, ui, dl);
    let resent_ok = match s.events()[s.events().len - 1] {
        InviteResent ir => ir.email == "nina@acme.com",
        _ => false,
    };
    assert(resent_ok);
    kui_ui::advance_test_clock(0.18);
    sm_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Resent invitation to nina@acme.com"));

    // Reopen More strip and Revoke invite
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, str("more-", nina_id))));
    sm_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    sm_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, str("row-remove-", nina_id))));
    sm_frame(s, ui, dl);
    assert(s.members.len == 7);
    let revoked_ok = match s.events()[s.events().len - 1] {
        Removed rm => rm.member_id == nina_id,
        _ => false,
    };
    assert(revoked_ok);

    // Clear search button resets query
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "clear-member-search")));
    sm_frame(s, ui, dl);
    assert(s.search_ed.value.len == 0);
    assert(kui_ui::drawlist_has_text(dl, "omar@partner.io"));
}

// 4. Row expandable strips: RowRole, RowPlan, RowMore (2FA toggle, Remove, Self-protection)
fn test_row_strips_role_plan_2fa_remove_and_self_protection() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_members::new("sm-row").standalone();
    let base = kui_ui::eid_hash("sm-row");
    sm_frame(s, ui, dl);

    // RowRole strip for mara (index 2): change Member -> Owner
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "role-btn-mara")));
    sm_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    sm_frame(s, ui, dl);
    assert(has_node_eid(ui, kui_settings_members::key(base, "row-role-opt-mara-0")));
    assert(has_node_eid(ui, kui_settings_members::key(base, "row-role-opt-mara-4")));
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "row-role-opt-mara-0")));
    sm_frame(s, ui, dl);
    assert(s.members[2].role == kui_settings_members::MemberRole.Owner);
    let rc_ok = match s.events()[s.events().len - 1] {
        RoleChanged rc => rc.member_id == "mara" && rc.role == kui_settings_members::MemberRole.Owner,
        _ => false,
    };
    assert(rc_ok);
    // Admins count increased from 2 to 3
    let ov = kui_settings_members::compute_seat_overview(s.members, s.seat_limit);
    assert(ov.admin_count == 3);

    // RowPlan strip for mara: change Pro -> Business
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "plan-btn-mara")));
    sm_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    sm_frame(s, ui, dl);
    assert(has_node_eid(ui, kui_settings_members::key(base, "row-plan-opt-mara-0")));
    assert(has_node_eid(ui, kui_settings_members::key(base, "row-plan-opt-mara-2")));
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "row-plan-opt-mara-0")));
    sm_frame(s, ui, dl);
    assert(s.members[2].plan == kui_settings_members::MemberPlan.Business);
    let pc_ok = match s.events()[s.events().len - 1] {
        PlanChanged pc => pc.member_id == "mara" && pc.plan == kui_settings_members::MemberPlan.Business,
        _ => false,
    };
    assert(pc_ok);

    // RowMore strip for lea (initially two_factor == false): toggle 2FA on, then off, then remove
    assert(!s.members[3].two_factor);
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "more-lea")));
    sm_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    sm_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Require 2FA"));
    assert(kui_ui::drawlist_has_text(dl, "Remove member"));
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "row-2fa-lea")));
    sm_frame(s, ui, dl);
    assert(s.members[3].two_factor);
    kui_ui::advance_test_clock(0.18);
    sm_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Updated 2FA policy for Lea Braun"));

    // Reopen More for lea: now reads "2FA verified"; toggle off
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "more-lea")));
    sm_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    sm_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "2FA verified"));
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "row-2fa-lea")));
    sm_frame(s, ui, dl);
    assert(!s.members[3].two_factor);

    // Reopen More for lea and remove her
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "more-lea")));
    sm_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    sm_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "row-remove-lea")));
    sm_frame(s, ui, dl);
    assert(s.members.len == 5);
    assert(!kui_ui::drawlist_has_text(dl, "Lea Braun"));

    // RowMore strip for self ("alex"): shows self-protection note, NO remove button
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "more-alex")));
    sm_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    sm_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Your own admin seat cannot be removed here."));
    assert(!has_node_eid(ui, kui_settings_members::key(base, "row-remove-alex")));
}

// 5. Header select-all / indeterminate checkbox + bulk role change, clear, and bulk remove
fn test_header_select_all_and_bulk_actions() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 30.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_members::new("sm-bulk").standalone();
    let base = kui_ui::eid_hash("sm-bulk");
    sm_frame(s, ui, dl);

    // Clicking disabled self checkbox does nothing
    assert(!kui_ui::click_eid(ui, kui_settings_members::key(base, "chk-alex")) || s.selected_ids.len == 0);
    sm_frame(s, ui, dl);
    assert(s.selected_ids.len == 0);

    // Select 1 member -> indeterminate header checkbox + bulk bar unfolds
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "chk-jonas")));
    sm_frame(s, ui, dl);
    assert(s.selected_ids.len == 1);
    let head_idx = find_node_idx(ui, kui_settings_members::key(base, "chk-all"));
    assert(head_idx >= 0 && !ui.nodes[head_idx].style.checked);
    kui_ui::advance_test_clock(0.30);
    sm_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "1 selected"));
    assert(kui_ui::drawlist_has_text(dl, "Change role"));

    // Click header chk-all -> selects all 5 non-me visible members; header checked == true
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "chk-all")));
    sm_frame(s, ui, dl);
    assert(s.selected_ids.len == 5);
    assert(!kui_settings_members::is_selected(s, "alex"));
    let head_idx2 = find_node_idx(ui, kui_settings_members::key(base, "chk-all"));
    assert(head_idx2 >= 0 && ui.nodes[head_idx2].style.checked);
    assert(kui_ui::drawlist_has_text(dl, "5 selected"));

    // Click header chk-all again -> deselects all visible
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "chk-all")));
    sm_frame(s, ui, dl);
    assert(s.selected_ids.len == 0);

    // Select lea + tom, bulk Change role -> Viewer -> Admin
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "chk-lea")));
    sm_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "chk-tom")));
    sm_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    sm_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "2 selected"));

    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "bulk-role-btn")));
    sm_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    sm_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "bulk-role-opt-1"))); // Admin
    sm_frame(s, ui, dl);
    assert(s.members[3].role == kui_settings_members::MemberRole.Admin);
    assert(s.members[4].role == kui_settings_members::MemberRole.Admin);
    kui_ui::advance_test_clock(0.18);
    sm_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Updated role for 2 member(s)"));

    // Clear button clears selection
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "bulk-clear")));
    sm_frame(s, ui, dl, 1280.0, 1100.0);
    assert(s.selected_ids.len == 0);

    // Select tom + sam and bulk Remove (tall viewport so row 6 is inside scroll clip rect)
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "chk-tom")));
    sm_frame(s, ui, dl, 1280.0, 1100.0);
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "chk-sam")));
    sm_frame(s, ui, dl, 1280.0, 1100.0);
    kui_ui::advance_test_clock(0.30);
    sm_frame(s, ui, dl, 1280.0, 1100.0);
    assert(s.selected_ids.len == 2);
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "bulk-remove")));
    sm_frame(s, ui, dl, 1280.0, 1100.0);
    assert(s.members.len == 4);
    assert(s.selected_ids.len == 0);
    kui_ui::advance_test_clock(0.18);
    sm_frame(s, ui, dl, 1280.0, 1100.0);
    assert(kui_ui::drawlist_has_text(dl, "Removed 2 member(s)"));
}

// 6. Multi-team creation, custom/default descriptions, and overlapping avatars (+N overflow)
fn test_teams_multi_creation_and_avatar_overflow() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 40.0);
    defer kui_ui::set_test_clock(false);

    // Add a custom team with 6 members to verify `+2` overflow indicator
    var custom_teams = kui_settings_members::default_workspace_teams();
    let six_ids: (const u8[:])[6] = ["alex", "jonas", "mara", "lea", "tom", "sam"];
    custom_teams.push(kui_settings_members::team_new("all-hands", "All Hands", "Whole company updates", six_ids));

    var s = kui_settings_members::new("sm-teams")
        .standalone()
        .with_teams(custom_teams)
        .with_tab(kui_settings_members::MembersTab.Teams);
    let base = kui_ui::eid_hash("sm-teams");
    sm_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "4 workspace teams"));
    assert(kui_ui::drawlist_has_text(dl, "Product & Leadership"));
    assert(kui_ui::drawlist_has_text(dl, "+2"));

    // Verify overlapping team avatars (ml(-6.0) causes avatar 1 to overlap avatar 0)
    let av0 = ui.bounds_of(kui_settings_members::key(base, "team-av-product-0"));
    let av1 = ui.bounds_of(kui_settings_members::key(base, "team-av-product-1"));
    assert(av0.size.width >= 26.0);
    assert(av1.origin.x < av0.origin.x + av0.size.width - 3.0);

    // Open New team form
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "btn-new-team")));
    sm_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    sm_frame(s, ui, dl);
    assert(s.team_form_open);

    // Empty name rejected
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "team-create")));
    sm_frame(s, ui, dl);
    assert(s.team_form_open);
    assert(s.teams.len == 4);

    // Create Team #1 with custom description via button
    ui.set_focus(s.team_name_ed.id, false);
    kui_ui::type_text(ui, "Security");
    sm_frame(s, ui, dl);
    ui.set_focus(s.team_desc_ed.id, false);
    kui_ui::type_text(ui, "SOC 2, audits, and SSO keys");
    sm_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "team-create")));
    sm_frame(s, ui, dl);
    assert(!s.team_form_open);
    assert(s.teams.len == 5);
    assert(s.team_name_ed.value.len == 0 && s.team_desc_ed.value.len == 0);
    assert(s.teams[4].name == "Security");
    assert(s.teams[4].description == "SOC 2, audits, and SSO keys");
    let tc_ok = match s.events()[s.events().len - 1] {
        TeamCreated tc => tc.name == "Security",
        _ => false,
    };
    assert(tc_ok);

    // Create Team #2 with empty description via Return -> falls back to default description
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "btn-new-team")));
    sm_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    sm_frame(s, ui, dl);
    ui.set_focus(s.team_name_ed.id, false);
    kui_ui::type_text(ui, "Data Platform");
    sm_frame(s, ui, dl);
    kui_ui::press_key(ui, "Return");
    sm_frame(s, ui, dl);
    assert(s.teams.len == 6);
    assert(s.teams[5].name == "Data Platform");
    assert(s.teams[5].description == "Shared workspace agents and project permissions");
    assert(kui_ui::drawlist_has_text(dl, "6 workspace teams"));
}

// 7. Banner Usage & limits nav, CSV export, dynamic verified_domain, keyboard shortcuts (/ & Escape)
fn test_banner_nav_export_domain_and_keyboard_shortcuts() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 50.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_members::new("sm-keys")
        .standalone()
        .with_workspace("Northwind")
        .with_verified_domain("northwind.io");
    let base = kui_ui::eid_hash("sm-keys");
    sm_frame(s, ui, dl, 1280.0, 1100.0);

    // Dynamic verified_domain rendered instead of hardcoded @acme.com
    assert(kui_ui::drawlist_has_text(dl, "Verified domain auto-join for @northwind.io"));
    assert(kui_ui::drawlist_has_text(dl, "verified @northwind.io email"));

    // Clicking "Usage & limits" emits Navigate("Billing")
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "link-usage-limits")));
    sm_frame(s, ui, dl, 1280.0, 1100.0);
    let bill_ok = match s.events()[s.events().len - 1] {
        Navigate nv => nv.label == "Billing",
        _ => false,
    };
    assert(bill_ok);

    // Export emits ExportedCsv(6)
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "btn-export")));
    sm_frame(s, ui, dl, 1280.0, 1100.0);
    let exp_ok = match s.events()[s.events().len - 1] {
        ExportedCsv ec => ec.count == 6,
        _ => false,
    };
    assert(exp_ok);

    // Verified domain switch toggles and emits DomainAutoJoinChanged(false) with dynamic domain toast
    assert(kui_ui::click_eid(ui, kui_settings_members::domain_switch_eid("sm-keys")));
    sm_frame(s, ui, dl, 1280.0, 1100.0);
    assert(!s.domain_auto_join);
    let dom_ok = match s.events()[s.events().len - 1] {
        DomainAutoJoinChanged da => !da.enabled,
        _ => false,
    };
    assert(dom_ok);
    kui_ui::advance_test_clock(0.18);
    sm_frame(s, ui, dl, 1280.0, 1100.0);
    assert(kui_ui::drawlist_has_text(dl, "Disabled @northwind.io auto-join"));

    // '/' focuses search_ed when no editor is focused; persistent cursor mid-string editing works
    ui.clear_focus();
    kui_ui::press_key(ui, "/");
    sm_frame(s, ui, dl, 1280.0, 1100.0);
    assert(ui.is_focused(s.search_ed.id));
    kui_ui::type_text(ui, "ra");
    sm_frame(s, ui, dl, 1280.0, 1100.0);
    kui_ui::press_key(ui, "Home");
    sm_frame(s, ui, dl, 1280.0, 1100.0);
    assert(s.search_ed.cursor == 0);
    kui_ui::type_text(ui, "ma");
    sm_frame(s, ui, dl, 1280.0, 1100.0);
    assert(s.search_ed.value == "mara");
    assert(kui_ui::drawlist_has_text(dl, "Mara Klein"));
    assert(!kui_ui::drawlist_has_text(dl, "Alex Morgan"));
    kui::set_text(s.search_ed, "");
    sm_frame(s, ui, dl, 1280.0, 1100.0);

    // Role filter dropdown via button -> filter to Admin only -> reset to All roles
    ui.clear_focus();
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "btn-role-filter")));
    sm_frame(s, ui, dl, 1280.0, 1100.0);
    assert(s.popover_kind == kui_settings_members::PopoverKind.RoleFilter);
    kui_ui::advance_test_clock(0.30);
    sm_frame(s, ui, dl, 1280.0, 1100.0);
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "rf-opt-1"))); // Admin
    sm_frame(s, ui, dl, 1280.0, 1100.0);
    assert(s.has_role_filter && s.role_filter == kui_settings_members::MemberRole.Admin);
    assert(kui_ui::drawlist_has_text(dl, "Alex Morgan"));
    assert(kui_ui::drawlist_has_text(dl, "Jonas Weber"));
    assert(!kui_ui::drawlist_has_text(dl, "Mara Klein"));
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "btn-role-filter")));
    sm_frame(s, ui, dl, 1280.0, 1100.0);
    kui_ui::advance_test_clock(0.30);
    sm_frame(s, ui, dl, 1280.0, 1100.0);
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "rf-all")));
    sm_frame(s, ui, dl, 1280.0, 1100.0);
    assert(!s.has_role_filter);

    // Escape closes popover, invite form, AND clears bulk selection!
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "btn-role-filter")));
    sm_frame(s, ui, dl, 1280.0, 1100.0);
    assert(s.popover_kind == kui_settings_members::PopoverKind.RoleFilter);
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "btn-invite-members")));
    sm_frame(s, ui, dl, 1280.0, 1100.0);
    assert(s.invite_open);
    kui_settings_members::select_member(s, "jonas");
    assert(s.selected_ids.len == 1);

    ui.clear_focus();
    kui_ui::press_key(ui, "Escape");
    sm_frame(s, ui, dl, 1280.0, 1100.0);
    assert(s.popover_kind == kui_settings_members::PopoverKind.None);
    assert(!s.invite_open);
    assert(s.selected_ids.len == 0);

    // Verify with_me, with_members, with_seat_limit builders
    var custom_m: kui_settings_members::WorkspaceMember[..32] = [];
    custom_m.push(kui_settings_members::member_active("jonas", "Jonas Weber", "jonas@northwind.io", kui_settings_members::MemberRole.Owner, kui_settings_members::MemberPlan.Business, 0.5, true));
    custom_m.push(kui_settings_members::member_active("alex", "Alex Morgan", "alex@northwind.io", kui_settings_members::MemberRole.Member, kui_settings_members::MemberPlan.Pro, 0.2, false));
    var s2 = kui_settings_members::new("sm-builders")
        .with_standalone(true)
        .with_members(custom_m)
        .with_me("jonas")
        .with_seat_limit(20);
    let b2 = kui_ui::eid_hash("sm-builders");
    sm_frame(s2, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "of 20"));
    assert(kui_ui::click_eid(ui, kui_settings_members::key(b2, "more-jonas")));
    sm_frame(s2, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.30);
    sm_frame(s2, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Your own admin seat cannot be removed here."));
    assert(!has_node_eid(ui, kui_settings_members::key(b2, "row-remove-jonas")));
}

// 8. Loading skeleton, all 4 empty states, and timed toast hover-pause & auto-dismiss
fn test_loading_skeleton_all_four_empty_states_and_toast() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 60.0);
    defer kui_ui::set_test_clock(false);

    // Loading skeleton with shimmer animation + reduced_motion freeze
    var s = kui_settings_members::new("sm-states").standalone().with_loading(true);
    let base = kui_ui::eid_hash("sm-states");
    sm_frame(s, ui, dl);
    assert(has_node_eid(ui, kui_settings_members::key(base, "loading-skeleton")));
    assert(!has_node_eid(ui, kui_settings_members::key(base, "members-table")));
    assert(ui.needs_redraw);

    ui.reduced_motion = true;
    sm_frame(s, ui, dl);
    assert(!ui.needs_redraw);
    ui.reduced_motion = false;

    // Runtime set_loading(false) reveals roster
    s.set_loading(false);
    sm_frame(s, ui, dl);
    assert(!has_node_eid(ui, kui_settings_members::key(base, "loading-skeleton")));
    assert(has_node_eid(ui, kui_settings_members::key(base, "members-table")));

    // Empty state 1: "No members yet" (with_empty / set_empty)
    s.set_empty(true);
    sm_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "No members yet"));
    assert(has_node_eid(ui, kui_settings_members::key(base, "empty-invite-cta")));
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "empty-invite-cta")));
    sm_frame(s, ui, dl);
    assert(s.invite_open);

    // Empty state 2: "No teams yet" on Teams tab while empty == true
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "tab-2")));
    sm_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "No teams yet"));
    assert(has_node_eid(ui, kui_settings_members::key(base, "empty-new-team")));
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "empty-new-team")));
    sm_frame(s, ui, dl);
    assert(s.team_form_open);

    // Empty state 3: "No matching members" + Clear filters CTA
    s.set_empty(false);
    s.tab = kui_settings_members::MembersTab.Members;
    kui::set_text(s.search_ed, "zzz-nobody");
    sm_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "No matching members"));
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "clear-filters-cta")));
    sm_frame(s, ui, dl);
    assert(s.search_ed.value.len == 0);
    assert(has_node_eid(ui, kui_settings_members::key(base, "members-table")));

    // Empty state 4: "No pending invites" when filtering PendingInvites with role=Owner (0 matches)
    s.tab = kui_settings_members::MembersTab.PendingInvites;
    s.has_role_filter = true;
    s.role_filter = kui_settings_members::MemberRole.Owner;
    sm_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "No pending invites"));
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "clear-filters-cta")));
    sm_frame(s, ui, dl);
    assert(s.tab == kui_settings_members::MembersTab.Members);
    assert(!s.has_role_filter);

    // Toast hover-pause & auto-dismiss
    assert(kui_ui::click_eid(ui, kui_settings_members::key(base, "learn-more")));
    sm_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    sm_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Roles: Owner"));

    // Hover pauses toast timer past 2.60s
    assert(kui_ui::hover_eid(ui, kui_settings_members::key(base, "toast")));
    sm_frame(s, ui, dl);
    kui_ui::advance_test_clock(3.0);
    sm_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Roles: Owner"));

    // Unhover and advance past 2.60s -> auto-dismisses
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 10.0, y: 10.0, .. }, "");
    sm_frame(s, ui, dl);
    kui_ui::advance_test_clock(2.70);
    sm_frame(s, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "Roles: Owner"));
}

// 9. AppShell Settings preset, desktop/narrow/mobile (<720px hides Plan & Usage), i18n, dark mode, session isolation
fn test_appshell_responsive_narrow_i18n_and_session_isolation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 80.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_members::new("settings-members")
        .with_workspace("Acme")
        .with_user("Morgan Lee", "morgan@acme.com");
    let base = kui_ui::eid_hash("settings-members");
    let shell_base = kui_settings_members::key(base, "shell");

    // --- Desktop 1280x760 ---
    sm_frame(s, ui, dl, 1280.0, 760.0);
    sm_frame(s, ui, dl, 1280.0, 760.0);

    // AppShellPreset.Settings: < Settings back button, Personal/Workspace groups, Members active (5), custom user footer
    assert(kui_ui::drawlist_has_text(dl, "Settings"));
    assert(kui_ui::drawlist_has_text(dl, "Personal"));
    assert(kui_ui::drawlist_has_text(dl, "Workspace"));
    assert(kui_ui::drawlist_has_text(dl, "General"));
    assert(kui_ui::drawlist_has_text(dl, "Members"));
    assert(kui_ui::drawlist_has_text(dl, "Models"));
    assert(kui_ui::drawlist_has_text(dl, "Billing"));
    assert(kui_ui::drawlist_has_text(dl, "Morgan Lee"));
    assert(s.shell.active_nav == 5);

    // Desktop wide (>= 720px): max_w(880) centered content, stats cells side-by-side, AND Plan & Usage columns visible!
    assert(s.page_width >= 720.0);
    let page_b = ui.bounds_of(kui_settings_members::key(base, "page-root"));
    let col_b = ui.bounds_of(kui_settings_members::key(base, "content-col"));
    assert(col_b.size.width <= 880.5 && col_b.size.width >= 820.0);
    let left_gap = col_b.origin.x - page_b.origin.x;
    let right_gap = (page_b.origin.x + page_b.size.width) - (col_b.origin.x + col_b.size.width);
    assert(abs(left_gap - right_gap) < 2.0);
    let st_m = ui.bounds_of(kui_settings_members::key(base, "stat-members"));
    let st_s = ui.bounds_of(kui_settings_members::key(base, "stat-seats"));
    assert(abs(st_m.origin.y - st_s.origin.y) < 2.0);
    assert(st_s.origin.x > st_m.origin.x + 150.0);
    assert(has_node_eid(ui, kui_settings_members::key(base, "col-plan")));
    assert(has_node_eid(ui, kui_settings_members::key(base, "col-usage")));
    assert(has_node_eid(ui, kui_settings_members::key(base, "plan-btn-alex")));
    assert(kui_ui::drawlist_has_text(dl, "Plan"));
    assert(kui_ui::drawlist_has_text(dl, "Usage"));
    assert(kui_ui::drawlist_has_text(dl, "68%"));

    // Clicking `< Settings` emits Navigate("Back to app")
    assert(kui_ui::click_eid(ui, kui_settings_members::key(shell_base, "back-btn")));
    sm_frame(s, ui, dl, 1280.0, 760.0);
    let back_ok = match s.events()[s.events().len - 1] {
        Navigate nv => nv.label == "Back to app",
        _ => false,
    };
    assert(back_ok);

    // Clicking `Models` (index 6) emits Navigate("Models")
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(shell_base, 100 + 6)));
    sm_frame(s, ui, dl, 1280.0, 760.0);
    let nav_ok = match s.events()[s.events().len - 1] {
        Navigate nv => nv.label == "Models",
        _ => false,
    };
    assert(nav_ok);

    // Container-measured narrow breakpoint: standalone inside 640px pane (<720px) on 1280px window stacks stats & hides Plan/Usage!
    var embedded = kui_settings_members::new("sm-embed").standalone();
    let emb_base = kui_ui::eid_hash("sm-embed");
    for _ in 0..2 {
        ui.begin_frame(1280.0, 760.0);
        let emb_el = embedded.render(ui);
        let root = kui_ui::div(ui).size_full().flex_row()
            .child(kui_ui::div(ui).w(640.0).h_full().flex_none().child(emb_el));
        kui_ui::finish_frame(ui, dl, root.idx);
        ui.clear_events();
    }
    assert(embedded.page_width < 720.0);
    let e_m = ui.bounds_of(kui_settings_members::key(emb_base, "stat-members"));
    let e_s = ui.bounds_of(kui_settings_members::key(emb_base, "stat-seats"));
    assert(e_s.origin.y > e_m.origin.y + 40.0);
    assert(!has_node_eid(ui, kui_settings_members::key(emb_base, "col-plan")));
    assert(!has_node_eid(ui, kui_settings_members::key(emb_base, "col-usage")));
    assert(!has_node_eid(ui, kui_settings_members::key(emb_base, "plan-btn-alex")));
    assert(!kui_ui::drawlist_has_text(dl, "68%"));

    // --- Mobile 390x760 (<680px drawer + <720px narrow table) ---
    sm_frame(s, ui, dl, 390.0, 760.0);
    sm_frame(s, ui, dl, 390.0, 760.0);
    assert(!has_node_eid(ui, kui_settings_members::key(shell_base, "side-pane")));
    assert(has_node_eid(ui, kui_settings_members::key(shell_base, "mobile-open")));
    assert(!has_node_eid(ui, kui_settings_members::key(base, "col-plan")));
    assert(!has_node_eid(ui, kui_settings_members::key(base, "col-usage")));
    assert(!has_node_eid(ui, kui_settings_members::key(base, "plan-btn-alex")));
    assert(!kui_ui::drawlist_has_text(dl, "68%"));
    let m_st1 = ui.bounds_of(kui_settings_members::key(base, "stat-members"));
    let m_st2 = ui.bounds_of(kui_settings_members::key(base, "stat-seats"));
    assert(m_st2.origin.y > m_st1.origin.y + 40.0);

    // Open mobile drawer -> shows Settings sidebar -> Escape closes drawer
    assert(kui_ui::click_eid(ui, kui_settings_members::key(shell_base, "mobile-open")));
    sm_frame(s, ui, dl, 390.0, 760.0);
    kui_ui::advance_test_clock(0.30);
    sm_frame(s, ui, dl, 390.0, 760.0);
    assert(s.shell.mobile_side_open);
    assert(kui_ui::drawlist_has_text(dl, "Personal"));
    kui_ui::press_key(ui, "Escape");
    sm_frame(s, ui, dl, 390.0, 760.0);
    assert(!s.shell.mobile_side_open);

    // Dark mode renders cleanly
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui);
    sm_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Members & teams"));
    kui::reset_theme();
    kui::sync_theme_to_ui(ui);

    // Chinese localization (tall viewport so Verified domain card at bottom is visible too)
    ui.chinese = true;
    sm_frame(s, ui, dl, 1280.0, 1100.0);
    assert(kui_ui::drawlist_has_text(dl, "成员与团队"));
    assert(kui_ui::drawlist_has_text(dl, "待接受邀请"));
    assert(kui_ui::drawlist_has_text(dl, "邀请成员"));
    assert(kui_ui::drawlist_has_text(dl, "已验证"));
    ui.chinese = false;

    // --- Session isolation across preview_slot 0 and preview_slot 1 ---
    var ui0 = kui_ui::Ui { .. };
    var ui1 = kui_ui::Ui { .. };
    kui::init(ui0);
    kui::init(ui1);
    ui0.preview_slot = 0;
    ui1.preview_slot = 1;

    demo_frame(ui0, dl, 1280.0, 760.0);
    demo_frame(ui1, dl, 1280.0, 760.0);

    // Mutate slot 0: switch to Teams tab and open New team form
    assert(kui_ui::click_eid(ui0, kui_settings_members::key(base, "tab-2")));
    demo_frame(ui0, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "3 workspace teams"));

    // Slot 1 remains untouched on Members tab
    demo_frame(ui1, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Alex Morgan"));
    assert(!kui_ui::drawlist_has_text(dl, "3 workspace teams"));
}
