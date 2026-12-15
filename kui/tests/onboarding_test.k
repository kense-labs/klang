// Comprehensive unit & UI parity tests for KUI Pro `onboarding` (OnboardingScreen):
//   1. Rust unit tests: workspace_slug normalization, OnboardingStep helpers, step progression,
//      tool toggling, dynamic invites with case-insensitive dedup, builders & snapshot values
//   2. Desktop (1280x760), Tablet (900x760), Mobile (390x760), Standalone & Flat AppShell layouts,
//      monochrome dark-mode switches with zero duplicate labels, shadows, and no top-bar bottom border
//   3. Interactive Steps 1-4 + Completion: persistent Editors with cursor preservation, live slug sync,
//      tool toggles + summary fold, invite validation/dedup/Backspace pop, role popover + Escape/scrim,
//      real clipboard_write + hover-pausable toast, template selection + equal-height meta alignment,
//      and sidebar active_nav synchronization from Home breadcrumb & completion CTAs
//   4. Root keyboard shortcuts (1/2/3/4, Enter, [/], Esc, editor-focus guard) & BookCall
//   5. Motion mid-transition, reduced_motion stability, loading skeleton, empty/dismiss + resume, i18n
//   6. Demo preview_slot session isolation

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.onboarding;

fn onb_frame(
    s: kui_onboarding::OnboardingScreen&,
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
    let el = kui_onboarding::demo(ui);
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

fn count_drawlist_text_exact(dl: const kui_ui::DrawList&, exact: const u8[:]) -> i64 {
    var n: i64 = 0;
    for cmd in dl.texts {
        if dl.text_slice(cmd) == exact { n += 1; }
    }
    n
}

// 1. Rust unit test parity: workspace_slug normalization + enum/email/name helpers
fn test_workspace_slug_and_helpers() {
    assert(kui_onboarding::workspace_slug("Acme Studio") == "acme-studio");
    assert(kui_onboarding::workspace_slug("  Northwind_AI  Labs!! ") == "northwind-ai-labs");
    assert(kui_onboarding::workspace_slug("   ") == "workspace");
    assert(kui_onboarding::workspace_slug("---!!---") == "workspace");

    // OnboardingStep helpers (ALL, number, from_number, index, from_index)
    let all = kui_onboarding::step_all();
    assert(all.len == 4);
    assert(all[0] == kui_onboarding::OnboardingStep.Workspace && all[0].number() == 1 && all[0].index() == 0);
    assert(all[1] == kui_onboarding::OnboardingStep.Tools && all[1].number() == 2 && all[1].index() == 1);
    assert(all[2] == kui_onboarding::OnboardingStep.InviteTeam && all[2].number() == 3 && all[2].index() == 2);
    assert(all[3] == kui_onboarding::OnboardingStep.FirstAgent && all[3].number() == 4 && all[3].index() == 3);
    assert(kui_onboarding::step_from_number(0) == kui_onboarding::OnboardingStep.Workspace);
    assert(kui_onboarding::step_from_number(1) == kui_onboarding::OnboardingStep.Workspace);
    assert(kui_onboarding::step_from_number(2) == kui_onboarding::OnboardingStep.Tools);
    assert(kui_onboarding::step_from_number(3) == kui_onboarding::OnboardingStep.InviteTeam);
    assert(kui_onboarding::step_from_number(9) == kui_onboarding::OnboardingStep.FirstAgent);
    assert(kui_onboarding::step_from_index(0) == kui_onboarding::OnboardingStep.Workspace);
    assert(kui_onboarding::step_from_index(2) == kui_onboarding::OnboardingStep.InviteTeam);
    assert(kui_onboarding::step_from_index(99) == kui_onboarding::OnboardingStep.FirstAgent);

    assert(kui_onboarding::first_name_of("Alex Morgan") == "Alex");
    assert(kui_onboarding::first_name_of("  Jordan   Lee ") == "Jordan");
    assert(kui_onboarding::first_name_of("   ") == "Alex");

    assert(kui_onboarding::is_valid_email("a@b.co"));
    assert(!kui_onboarding::is_valid_email("not-an-email"));
    assert(!kui_onboarding::is_valid_email("user@.com"));
    assert(!kui_onboarding::is_valid_email("user@acme."));
    assert(!kui_onboarding::is_valid_email("user name@acme.com"));
}

// 2. Rust unit test parity: step_progression_tool_toggle_and_invites_update_snapshot + builders
fn test_step_progression_tool_toggle_invites_and_builders() {
    var s = kui_onboarding::new("test-onb");

    // Default step is Step 2 (Tools) with Step 1 already done and Slack connected.
    assert(s.current_step() == kui_onboarding::OnboardingStep.Tools);
    assert(s.done_count() == 1);
    let snap0 = s.values();
    assert(snap0.workspace == "Acme");
    assert(snap0.slug == "acme");
    assert(snap0.connected_tools.len == 1 && snap0.connected_tools[0] == "slack");
    assert(snap0.invites.len == 1 && snap0.invites[0] == "jamie@acme.com");

    // Toggle Notion on and Slack off, unknown returns found = false.
    let n_on, n_found = s.toggle_tool("notion");
    assert(n_found && n_on);
    let sl_on, sl_found = s.toggle_tool("slack");
    assert(sl_found && !sl_on);
    let _, unk_found = s.toggle_tool("nonexistent");
    assert(!unk_found);
    let snap1 = s.values();
    assert(snap1.connected_tools.len == 1 && snap1.connected_tools[0] == "notion");

    // Advance to Step 3 (InviteTeam), validate email syntax, dedup case-insensitively, and add teammate.
    s.advance_step();
    assert(s.current_step() == kui_onboarding::OnboardingStep.InviteTeam);
    assert(s.done_count() == 2);
    assert(!s.try_add_invite("not-an-email"));
    assert(s.has_invite_error);
    assert(s.try_add_invite("Taylor@Acme.com"));
    assert(!s.has_invite_error);
    assert(s.values().invites.len == 2);
    assert(s.values().invites[1] == "taylor@acme.com");

    // Case-insensitive duplicate returns Ok without adding duplicate chip
    let ev_before_dup = s.events.len;
    assert(s.try_add_invite("JAMIE@ACME.COM"));
    assert(s.values().invites.len == 2);
    assert(s.events.len == ev_before_dup);

    // Skip Step 3 and finish Step 4 into completion state.
    s.skip_current_step();
    assert(s.current_step() == kui_onboarding::OnboardingStep.FirstAgent);
    assert(s.step_states[2] == kui_onboarding::OnboardingStepState.Skipped);
    s.advance_step();
    assert(s.is_completed());
    assert(s.done_count() == 3);
    let done_ev_ok = match s.events[s.events.len - 1] {
        Complete ev => ev.values.invites.len == 2 && ev.values.connected_tools.len == 1,
        _ => false,
    };
    assert(done_ev_ok);

    // Back from completed returns to FirstAgent
    s.previous_step();
    assert(!s.is_completed() && s.current_step() == kui_onboarding::OnboardingStep.FirstAgent);

    // Verify all builders & setters
    let custom_invites: (const u8[:])[2] = ["a@studio.io", "b@studio.io"];
    let custom_tools: kui_onboarding::OnboardingTool[2] = [
        kui_onboarding::tool_new("github", "GitHub", "Inspect PRs and issues.").with_connected(true),
        kui_onboarding::tool_new("figma", "Figma", "Read design frames."),
    ];
    var b = kui_onboarding::new("built-onb")
        .with_standalone(true)
        .with_layout(kui::AppShellLayout.Flat)
        .with_workspace("Northwind Labs")
        .with_user("Jordan Lee", "jordan@northwind.io")
        .with_default_step(kui_onboarding::OnboardingStep.InviteTeam)
        .with_default_invites(custom_invites)
        .with_tools(custom_tools)
        .with_loading(true)
        .with_empty(true);

    assert(b.standalone);
    assert(b.shell().layout == kui::AppShellLayout.Flat);
    assert(b.workspace == "Northwind Labs");
    assert(b.slug == "northwind-labs");
    assert(b.user_name == "Jordan Lee" && b.user_email == "jordan@northwind.io");
    assert(b.current_step() == kui_onboarding::OnboardingStep.InviteTeam);
    assert(b.done_count() == 2);
    assert(b.invites.len == 2 && b.invites[0] == "a@studio.io");
    assert(b.tools.len == 2 && b.tools[0].id == "github" && b.tools[0].connected);
    assert(b.is_loading() && b.is_empty());
    b.set_loading(false);
    b.set_empty(false);
    assert(!b.is_loading() && !b.is_empty());
    assert(b.remove_invite(0) && b.invites.len == 1 && b.invites[0] == "b@studio.io");
    assert(!b.remove_invite(9));
}

// 3. Desktop (1280x760), Tablet (900x760), Mobile (390x760), Standalone, Flat & Dark Monochrome Switch
fn test_layouts_appshell_switches_and_chrome() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);
    defer kui::reset_theme();

    var s = kui_onboarding::new("onboarding");
    let base = kui_ui::eid_hash("onboarding");
    let shell_base = kui_onboarding::key(base, "shell");

    // --- Desktop 1280x760 (Dark Mode, Inset AppShell) ---
    onb_frame(s, ui, dl, 1280.0, 760.0);
    onb_frame(s, ui, dl, 1280.0, 760.0);

    // Full AppShell sidebar: Projects group, side cards, user footer
    assert(kui_ui::drawlist_has_text(dl, "Acme"));
    assert(kui_ui::drawlist_has_text(dl, "Home"));
    assert(kui_ui::drawlist_has_text(dl, "Chat"));
    assert(kui_ui::drawlist_has_text(dl, "Analytics"));
    assert(kui_ui::drawlist_has_text(dl, "Integrations"));
    assert(kui_ui::drawlist_has_text(dl, "Projects"));
    assert(kui_ui::drawlist_has_text(dl, "Q3 Campaign"));
    assert(kui_ui::drawlist_has_text(dl, "Brand assets"));
    assert(kui_ui::drawlist_has_text(dl, "Hiring"));
    assert(kui_ui::drawlist_has_text(dl, "Research"));
    assert(kui_ui::drawlist_has_text(dl, "New in Acme"));
    assert(kui_ui::drawlist_has_text(dl, "Shared folders"));
    assert(kui_ui::drawlist_has_text(dl, "13% done ·"));
    assert(kui_ui::drawlist_has_text(dl, "Alex Morgan"));

    // Onboarding page content
    assert(kui_ui::drawlist_has_text(dl, "Welcome to Acme, Alex"));
    assert(kui_ui::drawlist_has_text(dl, "Step 2 of 4"));
    assert(kui_ui::drawlist_has_text(dl, "Connect your tools"));
    assert(kui_ui::drawlist_has_text(dl, "Connected"));
    assert(kui_ui::drawlist_has_text(dl, "1 app ready for agents: Slack"));
    assert(kui_ui::drawlist_has_text(dl, "Need a hand?"));
    assert(has_node_eid(ui, kui_onboarding::key(base, "book-call")));

    // Top bar has NO bottom border (exact Rust parity)
    let page_b = ui.bounds_of(kui_onboarding::key(base, "page"));
    var top_bar_has_bottom_border = false;
    for q in dl.quads {
        if abs(q.rect.origin.x - page_b.origin.x) < 1.0
            && abs(q.rect.origin.y - page_b.origin.y) < 1.0
            && abs(q.rect.size.height - 48.0) < 1.0
            && q.border_widths.bottom > 0.1
        {
            top_bar_has_bottom_border = true;
        }
    }
    assert(!top_bar_has_bottom_border);

    // Shadows emitted for tool logos + tools card
    assert(dl.shadows.len >= 7);

    // Monochrome 34x20 switches with ZERO duplicate labels
    assert(kui_ui::count_nodes_by_role(ui, kgpui::Role.Switch) == 6);
    assert(count_drawlist_text_exact(dl, "Notion") == 1);
    assert(count_drawlist_text_exact(dl, "Google Drive") == 1);
    assert(count_drawlist_text_exact(dl, "HubSpot") == 1);
    assert(count_drawlist_text_exact(dl, "Linear") == 1);
    assert(count_drawlist_text_exact(dl, "Google Calendar") == 1);
    assert(count_drawlist_text_exact(dl, "Connect Slack") == 0);
    assert(count_drawlist_text_exact(dl, "Connect Notion") == 0);

    let slack_sw_eid = kui_onboarding::tool_switch_eid("onboarding", "slack");
    let sw_b = ui.bounds_of(slack_sw_eid);
    assert(abs(sw_b.size.width - 34.0) < 0.5 && abs(sw_b.size.height - 20.0) < 0.5);

    // Verify dark-mode ON switch track is white (p.primary) and knob is dark (0x111113)
    let p = kui::pro_palette();
    var found_white_track = false;
    var found_dark_knob = false;
    for q in dl.quads {
        if abs(q.rect.origin.x - sw_b.origin.x) < 0.5
            && abs(q.rect.origin.y - sw_b.origin.y) < 0.5
            && abs(q.rect.size.width - 34.0) < 0.5
            && kui_ui::hsla_eq(q.fill, p.primary)
        {
            found_white_track = true;
        }
        if q.rect.origin.x >= sw_b.origin.x && q.rect.origin.x <= sw_b.origin.x + 20.0
            && abs(q.rect.size.width - 16.0) < 0.5
            && abs(q.rect.size.height - 16.0) < 0.5
            && kui_ui::hsla_eq(q.fill, kui_ui::rgb(0x111113))
        {
            found_dark_knob = true;
        }
    }
    assert(found_white_track && found_dark_knob);

    // Desktop aside is 248px and side-by-side with tools card
    let step1_b = ui.bounds_of(kui_onboarding::step_item_eid(base, kui_onboarding::OnboardingStep.Workspace));
    assert(abs(step1_b.size.width - 248.0) < 1.0);
    assert(sw_b.origin.x > step1_b.origin.x + step1_b.size.width + 40.0);

    // --- Tablet 900x760 (main_w = 620 -> stacked && !mobile: 260px checklist items, no Need a hand) ---
    onb_frame(s, ui, dl, 900.0, 760.0);
    onb_frame(s, ui, dl, 900.0, 760.0);
    assert(!has_node_eid(ui, kui_onboarding::key(base, "book-call")));
    let tab_step1_b = ui.bounds_of(kui_onboarding::step_item_eid(base, kui_onboarding::OnboardingStep.Workspace));
    assert(abs(tab_step1_b.size.width - 260.0) < 1.0);

    // --- Mobile 390x760 (stacked && mobile, AppShell mobile drawer) ---
    onb_frame(s, ui, dl, 390.0, 760.0);
    onb_frame(s, ui, dl, 390.0, 760.0);
    assert(!has_node_eid(ui, kui_onboarding::key(shell_base, "side-pane")));
    assert(has_node_eid(ui, kui_onboarding::key(shell_base, "mobile-open")));
    assert(!has_node_eid(ui, kui_onboarding::key(base, "book-call")));
    let mob_step4_b = ui.bounds_of(kui_onboarding::step_item_eid(base, kui_onboarding::OnboardingStep.FirstAgent));
    let mob_sw_b = ui.bounds_of(slack_sw_eid);
    assert(mob_sw_b.origin.y > mob_step4_b.origin.y + mob_step4_b.size.height);
    assert(mob_sw_b.origin.x + mob_sw_b.size.width <= 390.0);

    // Open mobile drawer and verify sidebar nav appears, then Escape closes it
    assert(kui_ui::click_eid(ui, kui_onboarding::key(shell_base, "mobile-open")));
    onb_frame(s, ui, dl, 390.0, 760.0);
    kui_ui::advance_test_clock(0.30);
    onb_frame(s, ui, dl, 390.0, 760.0);
    assert(s.shell.mobile_side_open);
    assert(kui_ui::drawlist_has_text(dl, "Q3 Campaign"));
    kui_ui::press_key(ui, "Escape");
    onb_frame(s, ui, dl, 390.0, 760.0);
    assert(!s.shell.mobile_side_open);

    // --- Standalone mode hides AppShell completely ---
    var sa = kui_onboarding::new("sa-onb").with_standalone(true);
    let sa_base = kui_ui::eid_hash("sa-onb");
    let sa_shell_base = kui_onboarding::key(sa_base, "shell");
    onb_frame(sa, ui, dl, 1280.0, 760.0);
    assert(!has_node_eid(ui, kui_onboarding::key(sa_shell_base, "side-pane")));
    assert(kui_ui::drawlist_has_text(dl, "Connect your tools"));
    assert(!kui_ui::drawlist_has_text(dl, "Q3 Campaign"));

    // --- Flat AppShell layout ---
    var fl = kui_onboarding::new("flat-onb").with_layout(kui::AppShellLayout.Flat);
    let fl_base = kui_ui::eid_hash("flat-onb");
    let fl_shell_base = kui_onboarding::key(fl_base, "shell");
    onb_frame(fl, ui, dl, 1280.0, 760.0);
    assert(has_node_eid(ui, kui_onboarding::key(fl_shell_base, "flat-top-bar")));
}

// 4. Interactive Wizard: Persistent Editors, Tool Switch, Invites, Role Menu, Clipboard, Templates & Nav Sync
fn test_interactive_steps_editors_clipboard_and_nav_sync() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_onboarding::new("onb-flow");
    let base = kui_ui::eid_hash("onb-flow");
    onb_frame(s, ui, dl);
    onb_frame(s, ui, dl);

    // Jump to Step 1 via checklist click
    assert(kui_ui::click_eid(ui, kui_onboarding::step_item_eid(base, kui_onboarding::OnboardingStep.Workspace)));
    onb_frame(s, ui, dl);
    assert(s.current_step() == kui_onboarding::OnboardingStep.Workspace);
    assert(kui_ui::drawlist_has_text(dl, "Name your workspace"));

    // Focus workspace_editor & test persistent cursor editing (Home + insert at index 0!)
    ui.set_focus(s.workspace_editor.id, false);
    kui_ui::press_key(ui, "Home");
    onb_frame(s, ui, dl);
    assert(s.workspace_editor.cursor == 0);
    kui_ui::type_text(ui, "My ");
    onb_frame(s, ui, dl);
    assert(s.workspace_editor.value == "My Acme");
    assert(s.workspace == "My Acme");
    assert(s.slug == "my-acme");
    assert(kui_ui::drawlist_has_text(dl, "https://app.kui.dev/my-acme"));

    // Editing slug_editor marks slug_customized so further workspace edits don't overwrite slug
    ui.set_focus(s.slug_editor.id, false);
    kui_ui::type_text(ui, "-hq");
    onb_frame(s, ui, dl);
    assert(s.slug_customized);
    assert(s.slug == "my-acme-hq");
    ui.set_focus(s.workspace_editor.id, false);
    kui_ui::press_key(ui, "End");
    kui_ui::type_text(ui, " Co");
    onb_frame(s, ui, dl);
    assert(s.workspace == "My Acme Co");
    assert(s.slug == "my-acme-hq");
    ui.clear_focus();

    // Team size radio pills: Solo folds note away, Medium unfolds 11-50 note
    assert(kui_ui::click_eid(ui, kui_onboarding::team_size_eid(base, kui_onboarding::TeamSize.Solo)));
    onb_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    onb_frame(s, ui, dl);
    assert(s.team_size == kui_onboarding::TeamSize.Solo);
    assert(!kui_ui::drawlist_has_text(dl, "Shared folders and member-level"));

    assert(kui_ui::click_eid(ui, kui_onboarding::team_size_eid(base, kui_onboarding::TeamSize.Medium)));
    onb_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    onb_frame(s, ui, dl);
    assert(s.team_size == kui_onboarding::TeamSize.Medium);
    assert(kui_ui::drawlist_has_text(dl, "Role-based access and workspace audit logs"));

    // Continue -> Step 2 (Tools)
    assert(kui_ui::click_eid(ui, kui_onboarding::key(base, "step-continue")));
    onb_frame(s, ui, dl);
    assert(s.current_step() == kui_onboarding::OnboardingStep.Tools);

    // Click Notion switch -> immediately updates connected state, badge & summary bar
    assert(kui_ui::click_eid(ui, kui_onboarding::tool_switch_eid("onb-flow", "notion")));
    onb_frame(s, ui, dl);
    assert(s.tools[1].connected);
    assert(kui_ui::drawlist_has_text(dl, "2 apps ready for agents: Slack · Notion"));
    let tog_ev_ok = match s.events[s.events.len - 1] {
        ToolToggled ev => ev.id == "notion" && ev.connected,
        _ => false,
    };
    assert(tog_ev_ok);

    // Continue -> Step 3 (Invite your team)
    assert(kui_ui::click_eid(ui, kui_onboarding::key(base, "step-continue")));
    onb_frame(s, ui, dl);
    assert(s.current_step() == kui_onboarding::OnboardingStep.InviteTeam);
    assert(kui_ui::drawlist_has_text(dl, "jamie@acme.com"));

    // Invalid email + comma shows error and strips delimiter
    ui.set_focus(s.invite_editor.id, false);
    kui_ui::type_text(ui, "oops,");
    onb_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    onb_frame(s, ui, dl);
    assert(s.has_invite_error);
    assert(s.invite_editor.value == "oops");
    assert(kui_ui::drawlist_has_text(dl, "Enter a valid email like teammate@acme.com"));

    // Complete email with "@acme.com " -> adds chip, clears error & input
    kui_ui::type_text(ui, "@acme.com ");
    onb_frame(s, ui, dl);
    assert(!s.has_invite_error);
    assert(s.invite_editor.value.len == 0);
    assert(s.invites.len == 2 && s.invites[1] == "oops@acme.com");

    // Duplicate email (case-insensitive) via Return does not duplicate chip
    kui_ui::type_text(ui, "OOPS@ACME.COM");
    kui_ui::press_key(ui, "Return");
    onb_frame(s, ui, dl);
    assert(s.invites.len == 2);
    assert(s.invite_editor.value.len == 0);

    // Backspace on empty focused invite_editor pops last invite chip!
    kui_ui::press_key(ui, "Backspace");
    onb_frame(s, ui, dl);
    assert(s.invites.len == 1 && s.invites[0] == "jamie@acme.com");
    let rm_ev_ok = match s.events[s.events.len - 1] {
        InviteRemoved ev => ev.email == "oops@acme.com",
        _ => false,
    };
    assert(rm_ev_ok);
    ui.clear_focus();

    // Role popover: open, verify Menu role & shadow, select Admin, reopen & Escape close
    assert(kui_ui::click_eid(ui, kui_onboarding::key(base, "role-trigger")));
    onb_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.22);
    onb_frame(s, ui, dl);
    assert(s.role_menu_open);
    assert(kui_ui::count_nodes_by_role(ui, kgpui::Role.Menu) >= 1);
    assert(kui_ui::count_nodes_by_role(ui, kgpui::Role.MenuItem) == 3);
    assert(dl.shadows.len >= 1);

    assert(kui_ui::click_eid(ui, kui_onboarding::role_opt_eid(base, kui_onboarding::InviteRole.Admin)));
    onb_frame(s, ui, dl);
    assert(!s.role_menu_open);
    assert(s.role == kui_onboarding::InviteRole.Admin);
    assert(kui_ui::drawlist_has_text(dl, "1 teammate queued · Admin access"));
    let role_ev_ok = match s.events[s.events.len - 1] {
        RoleChanged ev => ev.role == kui_onboarding::InviteRole.Admin,
        _ => false,
    };
    assert(role_ev_ok);

    // Reopen role menu and dismiss via Escape
    assert(kui_ui::click_eid(ui, kui_onboarding::key(base, "role-trigger")));
    onb_frame(s, ui, dl);
    assert(s.role_menu_open);
    kui_ui::press_key(ui, "Escape");
    onb_frame(s, ui, dl);
    assert(!s.role_menu_open);

    // Reopen role menu and dismiss via click-outside scrim
    assert(kui_ui::click_eid(ui, kui_onboarding::key(base, "role-trigger")));
    onb_frame(s, ui, dl);
    assert(s.role_menu_open && has_node_eid(ui, kui_onboarding::key(base, "role-scrim")));
    assert(kui_ui::click_eid(ui, kui_onboarding::key(base, "role-scrim")));
    onb_frame(s, ui, dl);
    assert(!s.role_menu_open);

    // Copy join link writes exact URL to clipboard and shows animated hover-pausable toast
    assert(kui_ui::click_eid(ui, kui_onboarding::copy_link_eid("onb-flow")));
    onb_frame(s, ui, dl);
    assert(kui::clipboard_read(ui) == "https://app.kui.dev/join/my-acme-hq");
    assert(kui_ui::drawlist_has_text(dl, "Copied"));
    assert(ui.needs_redraw);
    kui_ui::advance_test_clock(0.25);
    onb_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Invite link copied to clipboard"));

    // Hovering toast pauses auto-dismiss timer across 1.5s
    assert(kui_ui::hover_eid(ui, kui_onboarding::key(base, "copy-toast")));
    onb_frame(s, ui, dl);
    kui_ui::advance_test_clock(1.5);
    onb_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Invite link copied to clipboard"));
    // Move pointer away and advance past 2.6s -> toast auto-dismisses and button reverts
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 5.0, y: 5.0, .. }, "");
    onb_frame(s, ui, dl);
    kui_ui::advance_test_clock(2.8);
    onb_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Copy link"));
    assert(!kui_ui::drawlist_has_text(dl, "Invite link copied to clipboard"));

    // Remove remaining invite via chip close button -> queued summary folds closed
    assert(kui_ui::click_eid(ui, kui_onboarding::remove_invite_eid(base, 0)));
    onb_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    onb_frame(s, ui, dl);
    assert(s.invites.len == 0);
    assert(!kui_ui::drawlist_has_text(dl, "teammate queued"));

    // Continue -> Step 4 (First agent)
    assert(kui_ui::click_eid(ui, kui_onboarding::key(base, "step-continue")));
    onb_frame(s, ui, dl);
    onb_frame(s, ui, dl);
    assert(s.current_step() == kui_onboarding::OnboardingStep.FirstAgent);

    // Verify all 3 template cards have equal height on desktop
    let t0_b = ui.bounds_of(kui_onboarding::template_eid(base, "support-triage"));
    let t1_b = ui.bounds_of(kui_onboarding::template_eid(base, "research-brief"));
    let t2_b = ui.bounds_of(kui_onboarding::template_eid(base, "meeting-prep"));
    assert(abs(t0_b.size.height - t1_b.size.height) < 1.0);
    assert(abs(t1_b.size.height - t2_b.size.height) < 1.0);

    // Select Research brief template
    assert(kui_ui::click_eid(ui, kui_onboarding::template_eid(base, "research-brief")));
    onb_frame(s, ui, dl);
    assert(s.selected_template == "research-brief");
    let tpl_ev_ok = match s.events[s.events.len - 1] {
        TemplateSelected ev => ev.id == "research-brief",
        _ => false,
    };
    assert(tpl_ev_ok);

    // Click "Create agent" -> completion view
    assert(kui_ui::click_eid(ui, kui_onboarding::key(base, "step-continue")));
    onb_frame(s, ui, dl);
    assert(s.is_completed());
    assert(s.done_count() == 4);
    assert(kui_ui::drawlist_has_text(dl, "You're all set, Alex"));
    assert(kui_ui::drawlist_has_text(dl, "My Acme Co is ready."));

    // Sidebar active_nav sync from Completion CTAs and Home breadcrumb!
    assert(kui_ui::click_eid(ui, kui_onboarding::next_action_eid(base, 0))); // Open Chat -> nav 1
    onb_frame(s, ui, dl);
    assert(s.shell.active_nav == 1);
    let nav1_ok = match s.events[s.events.len - 1] { Navigate ev => ev.target == "Chat", _ => false };
    assert(nav1_ok);

    assert(kui_ui::click_eid(ui, kui_onboarding::next_action_eid(base, 1))); // Browse Integrations -> nav 3
    onb_frame(s, ui, dl);
    assert(s.shell.active_nav == 3);

    assert(kui_ui::click_eid(ui, kui_onboarding::next_action_eid(base, 2))); // View Analytics -> nav 2
    onb_frame(s, ui, dl);
    assert(s.shell.active_nav == 2);

    assert(kui_ui::click_eid(ui, kui_onboarding::key(base, "crumb-home"))); // Home -> nav 0
    onb_frame(s, ui, dl);
    assert(s.shell.active_nav == 0);
    let nav0_ok = match s.events[s.events.len - 1] { Navigate ev => ev.target == "Home", _ => false };
    assert(nav0_ok);
}

// 5. Keyboard Shortcuts (1/2/3/4, Enter, [/], editor-focus guard) & BookCall
fn test_keyboard_shortcuts_and_book_call() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 30.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_onboarding::new("onb-kbd");
    let base = kui_ui::eid_hash("onb-kbd");
    onb_frame(s, ui, dl);

    // Book a call emits BookCall
    assert(kui_ui::click_eid(ui, kui_onboarding::key(base, "book-call")));
    onb_frame(s, ui, dl);
    let book_ok = match s.events[s.events.len - 1] { BookCall => true, _ => false };
    assert(book_ok);

    // 1/2/3/4 step jump shortcuts when no editor is focused
    ui.clear_focus();
    kui_ui::press_key(ui, "1");
    onb_frame(s, ui, dl);
    assert(s.current_step() == kui_onboarding::OnboardingStep.Workspace);

    // While workspace_editor IS focused, pressing "3" must NOT jump to step 3!
    ui.set_focus(s.workspace_editor.id, false);
    kui_ui::press_key(ui, "3");
    onb_frame(s, ui, dl);
    assert(s.current_step() == kui_onboarding::OnboardingStep.Workspace);
    ui.clear_focus();

    kui_ui::press_key(ui, "3");
    onb_frame(s, ui, dl);
    assert(s.current_step() == kui_onboarding::OnboardingStep.InviteTeam);

    kui_ui::press_key(ui, "[");
    onb_frame(s, ui, dl);
    assert(s.current_step() == kui_onboarding::OnboardingStep.Tools);

    kui_ui::press_key(ui, "]");
    onb_frame(s, ui, dl);
    assert(s.current_step() == kui_onboarding::OnboardingStep.InviteTeam);

    kui_ui::press_key(ui, "4");
    onb_frame(s, ui, dl);
    assert(s.current_step() == kui_onboarding::OnboardingStep.FirstAgent);

    kui_ui::press_key(ui, "Return");
    onb_frame(s, ui, dl);
    assert(s.is_completed());
}

// 6. Motion, Reduced Motion, Loading Skeleton, Dismiss/Empty + Resume, Chinese i18n
fn test_motion_skeleton_empty_and_i18n() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 50.0);
    defer kui_ui::set_test_clock(false);

    // Loading skeleton animates shimmer and hides Dismiss
    var s = kui_onboarding::new("onb-state").with_loading(true);
    let base = kui_ui::eid_hash("onb-state");
    onb_frame(s, ui, dl);
    assert(!has_node_eid(ui, kui_onboarding::key(base, "dismiss-setup")));
    assert(!kui_ui::drawlist_has_text(dl, "Connect your tools"));
    assert(ui.needs_redraw);

    // Switch off loading -> wizard appears with Dismiss button
    s.set_loading(false);
    onb_frame(s, ui, dl);
    onb_frame(s, ui, dl);
    assert(has_node_eid(ui, kui_onboarding::key(base, "dismiss-setup")));
    assert(kui_ui::drawlist_has_text(dl, "· 25%"));

    // Mid-transition spring % and step slide animation
    assert(kui_ui::click_eid(ui, kui_onboarding::key(base, "step-continue")));
    onb_frame(s, ui, dl);
    assert(ui.needs_redraw);
    kui_ui::advance_test_clock(0.08);
    onb_frame(s, ui, dl);
    assert(ui.needs_redraw); // still animating mid-transition!
    kui_ui::advance_test_clock(0.60);
    onb_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "· 50%"));

    // Dismiss -> Empty state with Resume setup CTA inside card
    assert(kui_ui::click_eid(ui, kui_onboarding::key(base, "dismiss-setup")));
    onb_frame(s, ui, dl);
    assert(s.is_empty());
    let dis_ok = match s.events[s.events.len - 1] { Dismissed => true, _ => false };
    assert(dis_ok);
    assert(kui_ui::drawlist_has_text(dl, "Workspace setup dismissed"));
    assert(kui_ui::drawlist_has_text(dl, "Resume setup"));

    // Click Resume setup -> restores active step
    assert(kui_ui::click_eid(ui, kui_onboarding::restart_btn_eid("onb-state")));
    onb_frame(s, ui, dl);
    assert(!s.is_empty());
    assert(kui_ui::drawlist_has_text(dl, "Invite your team"));

    // Chinese i18n
    ui.chinese = true;
    onb_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "快速开始"));
    assert(kui_ui::drawlist_has_text(dl, "欢迎来到 Acme，Alex"));
    assert(kui_ui::drawlist_has_text(dl, "邀请团队成员"));
    assert(kui_ui::drawlist_has_text(dl, "暂时跳过"));
    ui.chinese = false;

    // reduced_motion settles cleanly with zero continuous RAFs
    ui.reduced_motion = true;
    kui_ui::press_key(ui, "2");
    onb_frame(s, ui, dl);
    onb_frame(s, ui, dl);
    assert(!ui.needs_redraw);

    // Loading skeleton under reduced_motion also produces zero continuous RAFs
    s.set_loading(true);
    onb_frame(s, ui, dl);
    assert(!ui.needs_redraw);
}

// 7. Session isolation across preview slots (demo entrypoint)
fn test_demo_preview_slot_isolation() {
    var ui0 = kui_ui::Ui { preview_slot: 0, .. };
    var ui1 = kui_ui::Ui { preview_slot: 1, .. };
    var dl0 = kui_ui::DrawList { .. };
    var dl1 = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui0);
    kui::init(ui1);
    ui0.reduced_motion = true;
    ui1.reduced_motion = true;

    let base = kui_ui::eid_hash("onboarding");

    demo_frame(ui0, dl0);
    demo_frame(ui1, dl1);
    assert(kui_ui::drawlist_has_text(dl0, "Connect your tools"));
    assert(kui_ui::drawlist_has_text(dl1, "Connect your tools"));

    // Advance slot 0 to Step 3 and dismiss it
    assert(kui_ui::click_eid(ui0, kui_onboarding::key(base, "step-continue")));
    demo_frame(ui0, dl0);
    assert(kui_ui::drawlist_has_text(dl0, "Invite your team"));
    assert(kui_ui::click_eid(ui0, kui_onboarding::key(base, "dismiss-setup")));
    demo_frame(ui0, dl0);
    assert(kui_ui::drawlist_has_text(dl0, "Workspace setup dismissed"));

    // Slot 1 MUST remain completely unaffected on Step 2!
    demo_frame(ui1, dl1);
    assert(kui_ui::drawlist_has_text(dl1, "Connect your tools"));
    assert(!kui_ui::drawlist_has_text(dl1, "Workspace setup dismissed"));
}

fn main() {
    test_workspace_slug_and_helpers();
    test_step_progression_tool_toggle_invites_and_builders();
    test_layouts_appshell_switches_and_chrome();
    test_interactive_steps_editors_clipboard_and_nav_sync();
    test_keyboard_shortcuts_and_book_call();
    test_motion_skeleton_empty_and_i18n();
    test_demo_preview_slot_isolation();
    print("onboarding_test: all 7 tests passed\n");
}
