// Comprehensive parity tests for KUI Pro `settings-profile` (SettingsProfileScreen):
//   - Port of both Rust unit tests (`profile_initials_full_name_and_validation` +
//     `immediate_choices_password_and_dirty_text_workflow`)
//   - AppShell Settings preset (`← Settings`, Personal/Workspace groups, bottom user footer sync, mobile drawer)
//   - Standalone mode & container-measured narrow breakpoint (< 600px stacking)
//   - Anchored floating combobox popovers (Role, Timezone, WeekStart): zero layout push,
//     Down/Up/Return/Escape keyboard nav, hover highlight, outside-scrim dismissal, direct trigger switch
//   - Persistent editors (`Editor` + `LongEditor`), 500-char UTF-8 over-limit error & save blocking
//   - Email "Change" unlock + focus + select_all replacement, trim on save, Cmd/Ctrl+S shortcut
//   - Password drawer animated fold, auto-focus, UTF-8 char >= 8 guard, masked bullet / Eye reveal, Escape close
//   - Loading skeleton shimmer, reduced-motion stability, timed toast auto-dismiss + hover pause, ZH i18n
//   - `previews[16]` session isolation via `ui.preview_slot` + `begin_demo`

import std;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.settings_profile;

fn sp_frame(
    s: kui_settings_profile::SettingsProfileScreen&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 820.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = s.render(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn sp_demo_frame(
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 820.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_settings_profile::demo(ui);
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

fn node_expanded(ui: const kui_ui::Ui&, id: u64) -> bool {
    for n in ui.nodes {
        if n.eid == id { return n.style.expanded; }
    }
    false
}

fn node_selected(ui: const kui_ui::Ui&, id: u64) -> bool {
    for n in ui.nodes {
        if n.eid == id { return n.style.selected; }
    }
    false
}

fn click_point(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: x, y: y, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: x, y: y, button: 1, clicks: 1, .. }, "");
}

fn repeat_char(ch: const u8[:], count: i64) -> u8[..2048] {
    var out: u8[..2048] = [];
    for _ in 0..count {
        if out.len + ch.len <= 2048 {
            out.append(ch);
        }
    }
    out
}

// 1. Rust unit test port: `profile_initials_full_name_and_validation`
fn test_profile_initials_full_name_and_validation() {
    let p = kui_settings_profile::profile_default();
    assert(p.full_name() == "Alex Morgan");
    assert(p.initials() == "AM");
    assert(p.is_valid());

    let single = kui_settings_profile::profile_new("Elena", "", "elena@acme.com");
    assert(single.full_name() == "Elena");
    assert(single.initials() == "E");
    assert(single.is_valid());

    let last_only = kui_settings_profile::profile_new("", "Sato", "sato@acme.com");
    assert(last_only.full_name() == "Sato");
    assert(last_only.initials() == "S");
    assert(!last_only.is_valid()); // first name required

    let blank_both = kui_settings_profile::profile_new("   ", "  ", "alex@acme.com");
    assert(blank_both.full_name() == "Alex Morgan");
    assert(blank_both.initials() == "AM");
    assert(!blank_both.is_valid());

    let bad_email = kui_settings_profile::profile_new("Alex", "Morgan", "invalid-email");
    assert(!bad_email.is_valid());
    assert(!kui_settings_profile::profile_new("Alex", "Morgan", "@acme.com").is_valid());
    assert(!kui_settings_profile::profile_new("Alex", "Morgan", "alex@").is_valid());

    let ok_500 = kui_settings_profile::profile_new("Alex", "Morgan", "alex@acme.com")
        .with_context(repeat_char("x", 500));
    assert(ok_500.is_valid());

    let over_ctx = kui_settings_profile::profile_new("Alex", "Morgan", "alex@acme.com")
        .with_context(repeat_char("x", 501));
    assert(!over_ctx.is_valid());

    // Multi-byte UTF-8 character count (500 CJK chars = 1500 bytes -> valid; 501 CJK chars -> invalid)
    let ok_cjk = kui_settings_profile::profile_new("Alex", "Morgan", "alex@acme.com")
        .with_context(repeat_char("中", 500));
    assert(ok_cjk.is_valid());
    let over_cjk = kui_settings_profile::profile_new("Alex", "Morgan", "alex@acme.com")
        .with_context(repeat_char("中", 501));
    assert(!over_cjk.is_valid());

    // Builders & WeekStart helpers
    let built = kui_settings_profile::profile_new("Maya", "Lin", "maya@studio.io")
        .with_role("Product & design")
        .with_timezone("UTC")
        .with_week_start(kui_settings_profile::WeekStart.Saturday)
        .with_avatar("emerald")
        .with_has_password(true);
    assert(built.has_role && built.role == "Product & design");
    assert(built.timezone == "UTC");
    assert(built.week_start == kui_settings_profile::WeekStart.Saturday);
    assert(built.has_avatar && built.avatar == "emerald");
    assert(built.has_password);

    let days = kui_settings_profile::week_start_all();
    assert(days.len == 3);
    assert(days[0].label() == "Monday");
    assert(days[1].label() == "Sunday");
    assert(days[2].label() == "Saturday");
}

// 2. Rust unit test port: `immediate_choices_password_and_dirty_text_workflow`
fn test_immediate_choices_password_and_dirty_text_workflow() {
    var s = kui_settings_profile::new("test-sp");

    // Immediate choice updates emit Save without leaving dirty text
    s.select_role("Engineering");
    s.select_timezone("Asia/Tokyo");
    s.select_week_start(kui_settings_profile::WeekStart.Sunday);
    assert(!s.is_dirty());
    assert(s.profile().has_role && s.profile().role == "Engineering");
    assert(s.profile().timezone == "Asia/Tokyo");
    assert(s.profile().week_start == kui_settings_profile::WeekStart.Sunday);

    // Password requires >= 8 Unicode characters
    assert(!s.save_password("short"));
    assert(!s.save_password("密码12345")); // 7 Unicode chars (11 UTF-8 bytes!) -> MUST reject
    assert(!s.profile().has_password);
    assert(s.save_password("strong-pass-2026"));
    assert(s.profile().has_password);

    // Text draft dirty/discard/save cycle (with trimming on save)
    s.set_draft_identity("Jordan", "Lee", "Prefers concise diffs.");
    assert(s.is_dirty());
    s.discard_changes();
    assert(!s.is_dirty());
    assert(s.profile().first_name == "Alex");

    s.set_draft_identity("  Jordan  ", "  Lee  ", "Prefers concise diffs.");
    assert(s.is_dirty());
    assert(s.commit_save());
    assert(!s.is_dirty());
    assert(s.profile().first_name == "Jordan");
    assert(s.profile().last_name == "Lee");
    assert(s.profile().full_name() == "Jordan Lee");

    // Exact 6 emitted events matching Rust unit test (3 choices + PasswordUpdated + Save + commit_save)
    assert(s.events.len == 6);
    var saw_pw_updated = false;
    var save_count: i64 = 0;
    for ev in s.events {
        match ev {
            PasswordUpdated => { saw_pw_updated = true; },
            Save _ => { save_count += 1; },
            _ => {},
        }
    }
    assert(saw_pw_updated);
    assert(save_count == 5);

    // Avatar upload/remove + screen builders
    s.upload_avatar("ocean");
    assert(s.profile().has_avatar && s.profile().avatar == "ocean");
    s.remove_avatar();
    assert(!s.profile().has_avatar);

    let custom = kui_settings_profile::new("sp-built")
        .with_profile(kui_settings_profile::profile_new("Sam", "Park", "sam@northwind.io"))
        .with_workspace("Northwind")
        .with_loading(true)
        .with_standalone(true);
    assert(custom.profile().full_name() == "Sam Park");
    assert(custom.workspace() == "Northwind");
    assert(custom.is_loading());
    assert(custom.standalone);
}

// 3. AppShell Settings preset, footer sync, desktop/mobile breakpoints, container-measured narrow, standalone
fn test_appshell_settings_preset_desktop_mobile_and_standalone() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_profile::new("settings-profile");
    let base = kui_ui::eid_hash("settings-profile");
    let shell_base = kui_settings_profile::key(base, "shell");

    // --- Desktop 1280x820 ---
    sp_frame(s, ui, dl, 1280.0, 820.0);
    sp_frame(s, ui, dl, 1280.0, 820.0);

    // Full Settings AppShell preset: `← Settings`, Personal & Workspace groups, all 9 items, bottom user footer
    assert(kui_ui::drawlist_has_text(dl, "Settings"));
    assert(kui_ui::drawlist_has_text(dl, "Personal"));
    assert(kui_ui::drawlist_has_text(dl, "Workspace"));
    assert(kui_ui::drawlist_has_text(dl, "Profile"));
    assert(kui_ui::drawlist_has_text(dl, "Preferences"));
    assert(kui_ui::drawlist_has_text(dl, "Notifications"));
    assert(kui_ui::drawlist_has_text(dl, "Privacy"));
    assert(kui_ui::drawlist_has_text(dl, "General"));
    assert(kui_ui::drawlist_has_text(dl, "Members"));
    assert(kui_ui::drawlist_has_text(dl, "Models"));
    assert(kui_ui::drawlist_has_text(dl, "Security"));
    assert(kui_ui::drawlist_has_text(dl, "Billing"));
    assert(kui_ui::drawlist_has_text(dl, "Alex Morgan"));
    assert(kui_ui::drawlist_has_text(dl, "Manage your personal details."));
    assert(kui_ui::drawlist_has_text(dl, "Learn more"));
    assert(kui_ui::drawlist_has_text(dl, "Time preferences"));
    assert(kui_ui::drawlist_has_text(dl, "Europe/Vienna"));
    assert(kui_ui::drawlist_has_text(dl, "Monday"));

    // Desktop card width capped at max_w(760)
    let card_b = ui.bounds_of(kui_settings_profile::key(base, "profile-card"));
    assert(card_b.size.width > 600.0 && card_b.size.width <= 761.0);

    // Desktop input width is 240px and sits horizontally on the right of the row
    let fn_b = ui.bounds_of(kui_settings_profile::key(base, "first-name-box"));
    assert(abs(fn_b.size.width - 240.0) < 1.5);
    assert(fn_b.origin.x > card_b.origin.x + 200.0);

    // Clicking `← Settings` emits Navigate("Back to app"); clicking Billing emits Navigate("Billing")
    s.clear_events();
    assert(kui_ui::click_eid(ui, kui_settings_profile::key(shell_base, "back-btn")));
    sp_frame(s, ui, dl, 1280.0, 820.0);
    assert(s.events.len == 1);
    match s.events[0] {
        Navigate nav => { assert(nav.label == "Back to app"); },
        _ => { assert(false); },
    }

    s.clear_events();
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(shell_base, 100 + 8))); // Billing
    sp_frame(s, ui, dl, 1280.0, 820.0);
    assert(s.events.len == 1);
    match s.events[0] {
        Navigate nav => { assert(nav.label == "Billing"); },
        _ => { assert(false); },
    }

    // Saving updated name & email dynamically updates sidebar user footer
    s.set_draft_identity("Jordan", "Lee", "");
    s.draft.email = kui_settings_profile::buf128("jordan@acme.com");
    assert(s.commit_save());
    sp_frame(s, ui, dl, 1280.0, 820.0);
    assert(kui_ui::drawlist_has_text(dl, "Jordan Lee"));

    // Open user menu popover and verify saved email appears dynamically
    assert(kui_ui::click_eid(ui, kui_settings_profile::key(shell_base, "user-btn")));
    sp_frame(s, ui, dl, 1280.0, 820.0);
    kui_ui::advance_test_clock(0.30);
    sp_frame(s, ui, dl, 1280.0, 820.0);
    assert(kui_ui::drawlist_has_text(dl, "jordan@acme.com"));
    kui_ui::press_key(ui, "Escape");
    sp_frame(s, ui, dl, 1280.0, 820.0);

    // --- Mobile 390x820 (< 680px mobile drawer + < 600px vertical card stacking) ---
    sp_frame(s, ui, dl, 390.0, 820.0);
    sp_frame(s, ui, dl, 390.0, 820.0);
    assert(!has_node_eid(ui, kui_settings_profile::key(shell_base, "side-pane")));
    assert(has_node_eid(ui, kui_settings_profile::key(shell_base, "mobile-open")));
    let m_card_b = ui.bounds_of(kui_settings_profile::key(base, "profile-card"));
    let m_fn_b = ui.bounds_of(kui_settings_profile::key(base, "first-name-box"));
    // Narrow row stacks vertically: input spans full card inner width (card_w - 28px padding - 2px border)
    assert(m_fn_b.size.width > m_card_b.size.width - 34.0);
    assert(m_fn_b.origin.x < m_card_b.origin.x + 20.0);

    // Mobile drawer opens and closes via Escape
    assert(kui_ui::click_eid(ui, kui_settings_profile::key(shell_base, "mobile-open")));
    sp_frame(s, ui, dl, 390.0, 820.0);
    kui_ui::advance_test_clock(0.30);
    sp_frame(s, ui, dl, 390.0, 820.0);
    assert(s.shell.mobile_side_open);
    assert(kui_ui::drawlist_has_text(dl, "Workspace"));
    kui_ui::press_key(ui, "Escape");
    sp_frame(s, ui, dl, 390.0, 820.0);
    assert(!s.shell.mobile_side_open);

    // --- Container-measured narrow (< 600px) inside wide 1280px viewport + Standalone mode ---
    var ui_s = kui_ui::Ui { .. };
    var dl_s = kui_ui::DrawList { .. };
    kui::init(ui_s);
    var st_alone = kui_settings_profile::new("sp-alone").with_standalone(true);
    let a_base = kui_ui::eid_hash("sp-alone");
    for _ in 0..2 {
        if ui_s.events.len > 0 { kui_ui::dispatch_events(ui_s); }
        ui_s.begin_frame(1280.0, 820.0);
        let el = st_alone.render(ui_s);
        let root = kui_ui::div(ui_s).size_full().flex_row().child(kui_ui::div(ui_s).w(520.0).h(820.0).flex_none().child(el));
        kui_ui::finish_frame(ui_s, dl_s, root.idx);
        ui_s.clear_events();
    }
    // Standalone omits AppShell sidebar & back button
    assert(!kui_ui::drawlist_has_text(dl_s, "Billing"));
    // Measured container width (520 < 600) triggers narrow stacking even on 1280px viewport!
    assert(st_alone.page_width < 600.0);
    let a_card_b = ui_s.bounds_of(kui_settings_profile::key(a_base, "profile-card"));
    let a_fn_b = ui_s.bounds_of(kui_settings_profile::key(a_base, "first-name-box"));
    assert(a_fn_b.size.width > a_card_b.size.width - 34.0);
}

// 4. Anchored floating combobox popovers: zero layout push, keyboard nav, hover, outside-scrim dismiss
fn test_anchored_combobox_popovers_keyboard_and_outside_dismiss() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 5.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_profile::new("sp-combo");
    let base = kui_ui::eid_hash("sp-combo");
    let role_trg = kui_settings_profile::key(base, "role-select");
    let tz_trg = kui_settings_profile::key(base, "tz-select");
    let week_trg = kui_settings_profile::key(base, "week-select");
    let time_card = kui_settings_profile::key(base, "time-card");
    let popover_id = kui_settings_profile::key(base, "select-popover");

    sp_frame(s, ui, dl);
    sp_frame(s, ui, dl);
    let time_y_closed = ui.bounds_of(time_card).origin.y;
    assert(!node_expanded(ui, role_trg));
    assert(!has_node_eid(ui, popover_id));

    // Click Role trigger -> opens anchored overlay popover WITHOUT pushing time-card down!
    assert(kui_ui::click_eid(ui, role_trg));
    sp_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    sp_frame(s, ui, dl);
    assert(s.open_menu == kui_settings_profile::OpenMenu.Role);
    assert(node_expanded(ui, role_trg));
    assert(has_node_eid(ui, popover_id));
    assert(abs(ui.bounds_of(time_card).origin.y - time_y_closed) < 0.5);
    assert(kui_ui::drawlist_has_text(dl, "Product & design"));
    assert(kui_ui::drawlist_has_text(dl, "Engineering"));

    // Keyboard Down -> highlight 1 ("Engineering"), Up -> 0, Down -> 1, Return -> commits "Engineering" & closes!
    kui_ui::press_key(ui, "Down");
    sp_frame(s, ui, dl);
    assert(s.menu_highlight == 1);
    kui_ui::press_key(ui, "Up");
    sp_frame(s, ui, dl);
    assert(s.menu_highlight == 0);
    kui_ui::press_key(ui, "Down");
    sp_frame(s, ui, dl);
    assert(s.menu_highlight == 1);

    s.clear_events();
    kui_ui::press_key(ui, "Return");
    sp_frame(s, ui, dl);
    assert(s.open_menu == kui_settings_profile::OpenMenu.None);
    assert(s.profile().has_role && s.profile().role == "Engineering");
    assert(!s.is_dirty());
    assert(s.events.len == 1);
    kui_ui::advance_test_clock(0.25);
    sp_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Role updated"));

    // Re-open Role -> highlight starts at selected index 1, aria_selected true on opt 1; Escape closes without changing
    assert(kui_ui::click_eid(ui, role_trg));
    sp_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    sp_frame(s, ui, dl);
    assert(s.menu_highlight == 1);
    assert(node_selected(ui, kui_settings_profile::opt_eid(base, 1)));
    assert(!node_selected(ui, kui_settings_profile::opt_eid(base, 0)));

    kui_ui::press_key(ui, "Escape");
    sp_frame(s, ui, dl);
    assert(s.open_menu == kui_settings_profile::OpenMenu.None);
    assert(s.profile().role == "Engineering");

    // Open Timezone popover -> click "Asia/Tokyo" (index 5)
    assert(kui_ui::click_eid(ui, tz_trg));
    sp_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    sp_frame(s, ui, dl);
    assert(s.open_menu == kui_settings_profile::OpenMenu.Timezone);
    assert(kui_ui::click_eid(ui, kui_settings_profile::opt_eid(base, 5)));
    sp_frame(s, ui, dl);
    assert(s.open_menu == kui_settings_profile::OpenMenu.None);
    assert(s.profile().timezone == "Asia/Tokyo");

    // Open WeekStart popover -> hover Saturday (index 2) updates highlight; outside click dismisses cleanly
    assert(kui_ui::click_eid(ui, week_trg));
    sp_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    sp_frame(s, ui, dl);
    assert(s.open_menu == kui_settings_profile::OpenMenu.WeekStart);
    assert(kui_ui::hover_eid(ui, kui_settings_profile::opt_eid(base, 2)));
    sp_frame(s, ui, dl);
    assert(s.menu_highlight == 2);

    // Click outside popover in top-left of page area -> backdrop scrim dismisses popover
    let page_b = ui.bounds_of(kui_settings_profile::key(base, "page-root"));
    click_point(ui, page_b.origin.x + 20.0, page_b.origin.y + 20.0);
    sp_frame(s, ui, dl);
    assert(s.open_menu == kui_settings_profile::OpenMenu.None);
    assert(s.profile().week_start == kui_settings_profile::WeekStart.Monday);

    // Clicking an uncovered trigger directly while a popover is open switches to that trigger's popover
    assert(kui_ui::click_eid(ui, week_trg));
    sp_frame(s, ui, dl);
    assert(s.open_menu == kui_settings_profile::OpenMenu.WeekStart);
    let role_b = ui.bounds_of(role_trg);
    click_point(ui, role_b.origin.x + role_b.size.width * 0.5, role_b.origin.y + role_b.size.height * 0.5);
    sp_frame(s, ui, dl);
    assert(s.open_menu == kui_settings_profile::OpenMenu.Role);
}

// 5. Persistent editors, email Change select_all, 500-char limit blocking, Cmd/Ctrl+S, password drawer
fn test_editors_email_select_all_500_char_limit_cmd_s_and_password_drawer() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_profile::new("sp-ed");
    let base = kui_ui::eid_hash("sp-ed");

    sp_frame(s, ui, dl, 1280.0, 1120.0);
    sp_frame(s, ui, dl, 1280.0, 1120.0);

    // Persistent cursor editing in First name: Home -> insert "  Dr. " (cursor must NOT reset!)
    ui.set_focus(s.first_ed.id, false);
    kui_ui::press_key(ui, "Home");
    sp_frame(s, ui, dl, 1280.0, 1120.0);
    assert(s.first_ed.cursor == 0);
    kui_ui::type_text(ui, "  Dr. ");
    sp_frame(s, ui, dl, 1280.0, 1120.0);
    assert(s.draft.first_name == "  Dr. Alex");
    assert(s.is_dirty());
    assert(ui.needs_redraw);
    kui_ui::advance_test_clock(0.25);
    sp_frame(s, ui, dl, 1280.0, 1120.0);
    assert(kui_ui::drawlist_has_text(dl, "Unsaved changes"));

    // Cmd+S saves and trims leading whitespace
    s.clear_events();
    kui_ui::press_key(ui, "s", false, false, true);
    sp_frame(s, ui, dl, 1280.0, 1120.0);
    assert(!s.is_dirty());
    assert(s.profile().first_name == "Dr. Alex");
    assert(s.first_ed.value == "Dr. Alex");
    assert(s.events.len == 1);
    kui_ui::advance_test_clock(0.25);
    sp_frame(s, ui, dl, 1280.0, 1120.0);
    assert(kui_ui::drawlist_has_text(dl, "Profile saved"));

    // Email "Change" unlocks, focuses, AND selects all (`select_all == true`)
    assert(!s.email_editing);
    assert(s.email_ed.read_only);
    assert(kui_ui::click_eid(ui, kui_settings_profile::key(base, "change-email")));
    sp_frame(s, ui, dl, 1280.0, 1120.0);
    assert(s.email_editing);
    assert(!s.email_ed.read_only);
    assert(ui.is_focused(s.email_ed.id));
    assert(s.email_ed.select_all);

    // Typing replaces the entire selected email cleanly
    kui_ui::type_text(ui, "  dr.alex@northwind.io  ");
    sp_frame(s, ui, dl, 1280.0, 1120.0);
    assert(s.draft.email == "  dr.alex@northwind.io  ");
    assert(kui_ui::click_eid(ui, kui_settings_profile::key(base, "save-email")));
    sp_frame(s, ui, dl, 1280.0, 1120.0);
    assert(!s.email_editing);
    assert(s.email_ed.read_only);
    assert(s.profile().email == "dr.alex@northwind.io");

    // 500-char context over-limit via LongEditor: 501 chars blocks save and shows error
    s.set_draft_identity("Dr. Alex", "Morgan", repeat_char("a", 500));
    sp_frame(s, ui, dl, 1280.0, 1120.0);
    assert(kui_ui::drawlist_has_text(dl, "500 / 500"));
    assert(!kui_ui::drawlist_has_text(dl, "Personal context is over the 500-character limit."));

    ui.set_focus(s.context_ed.id, false);
    kui_ui::type_text(ui, "Z");
    sp_frame(s, ui, dl, 1280.0, 1120.0);
    assert(kui::utf8_char_count(s.draft.context) == 501);
    assert(!s.draft.is_valid());
    assert(kui_ui::drawlist_has_text(dl, "501 / 500"));
    assert(kui_ui::drawlist_has_text(dl, "Personal context is over the 500-character limit."));

    // Ctrl+S MUST be blocked while over the 500-char limit
    kui_ui::press_key(ui, "s", false, true, false);
    sp_frame(s, ui, dl, 1280.0, 1120.0);
    assert(s.is_dirty());
    assert(kui::utf8_char_count(s.profile().context) == 0);

    // Backspace 1 char -> 500 / 500 -> Ctrl+S succeeds!
    kui_ui::press_key(ui, "Backspace");
    sp_frame(s, ui, dl, 1280.0, 1120.0);
    assert(kui::utf8_char_count(s.draft.context) == 500);
    assert(s.draft.is_valid());
    kui_ui::press_key(ui, "s", false, true, false);
    sp_frame(s, ui, dl, 1280.0, 1120.0);
    assert(!s.is_dirty());
    assert(kui::utf8_char_count(s.profile().context) == 500);

    // Password drawer: clicking "Add password" opens drawer & auto-focuses password_ed
    assert(!s.password_open);
    assert(kui_ui::click_eid(ui, kui_settings_profile::key(base, "toggle-password-btn")));
    sp_frame(s, ui, dl, 1280.0, 1120.0);
    kui_ui::advance_test_clock(0.30);
    sp_frame(s, ui, dl, 1280.0, 1120.0);
    assert(s.password_open);
    assert(ui.is_focused(s.password_ed.id));

    // Typing password renders masked bullets, NOT plaintext; Eye toggle reveals plaintext
    kui_ui::type_text(ui, "secret99");
    sp_frame(s, ui, dl, 1280.0, 1120.0);
    assert(s.password_draft == "secret99");
    assert(!kui_ui::drawlist_has_text(dl, "secret99"));
    assert(kui_ui::drawlist_has_text(dl, "••••••••"));

    assert(kui_ui::click_eid(ui, kui_settings_profile::key(base, "reveal-password")));
    sp_frame(s, ui, dl, 1280.0, 1120.0);
    assert(s.password_revealed);
    assert(kui_ui::drawlist_has_text(dl, "secret99"));

    // Page-level Escape closes password drawer and clears draft (even if editor not focused)
    ui.clear_focus();
    kui_ui::press_key(ui, "Escape");
    sp_frame(s, ui, dl, 1280.0, 1120.0);
    assert(!s.password_open);
    assert(s.password_draft.len == 0);

    // Re-open, type >= 8 chars, press Return -> saves password & updates card copy
    assert(kui_ui::click_eid(ui, kui_settings_profile::key(base, "toggle-password-btn")));
    sp_frame(s, ui, dl, 1280.0, 1120.0);
    kui_ui::type_text(ui, "strong-pass-2026");
    sp_frame(s, ui, dl, 1280.0, 1120.0);
    s.clear_events();
    kui_ui::press_key(ui, "Return");
    sp_frame(s, ui, dl, 1280.0, 1120.0);
    assert(!s.password_open);
    assert(s.profile().has_password);
    assert(kui_ui::drawlist_has_text(dl, "Change password"));
    kui_ui::advance_test_clock(0.25);
    sp_frame(s, ui, dl, 1280.0, 1120.0);
    assert(kui_ui::drawlist_has_text(dl, "Password updated"));
    assert(s.events.len == 2);

    // Avatar Upload cycles through presets & Remove clears it; Learn more emits event
    assert(kui_ui::click_eid(ui, kui_settings_profile::key(base, "upload-avatar")));
    sp_frame(s, ui, dl, 1280.0, 1120.0);
    assert(s.profile().has_avatar && s.profile().avatar == "ocean");
    assert(has_node_eid(ui, kui_settings_profile::key(base, "remove-avatar")));

    assert(kui_ui::click_eid(ui, kui_settings_profile::key(base, "upload-avatar")));
    sp_frame(s, ui, dl, 1280.0, 1120.0);
    assert(s.profile().avatar == "emerald");

    assert(kui_ui::click_eid(ui, kui_settings_profile::key(base, "remove-avatar")));
    sp_frame(s, ui, dl, 1280.0, 1120.0);
    assert(!s.profile().has_avatar);

    s.clear_events();
    assert(kui_ui::click_eid(ui, kui_settings_profile::key(base, "learn-more")));
    sp_frame(s, ui, dl, 1280.0, 1120.0);
    assert(s.events.len == 1);
    match s.events[0] {
        LearnMore => {},
        _ => { assert(false); },
    }
}

// 6. Loading skeleton, reduced motion, auto-dismiss toast + hover pause, Chinese i18n, session isolation
fn test_loading_skeleton_motion_toast_i18n_and_session_isolation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_profile::new("sp-load").with_loading(true);
    let base = kui_ui::eid_hash("sp-load");

    // Loading renders skeleton and requests animation frames
    sp_frame(s, ui, dl);
    assert(has_node_eid(ui, kui_settings_profile::key(base, "loading-skeleton")));
    assert(!has_node_eid(ui, kui_settings_profile::key(base, "profile-card")));
    assert(ui.needs_redraw);

    // Reduced motion freezes loading shimmer redraws
    ui.reduced_motion = true;
    sp_frame(s, ui, dl);
    assert(has_node_eid(ui, kui_settings_profile::key(base, "loading-skeleton")));
    assert(!ui.needs_redraw);

    // Switching loading -> false reveals full interactive cards
    ui.reduced_motion = false;
    s.set_loading(false);
    sp_frame(s, ui, dl);
    assert(!has_node_eid(ui, kui_settings_profile::key(base, "loading-skeleton")));
    assert(has_node_eid(ui, kui_settings_profile::key(base, "profile-card")));

    // Timed toast pauses while hovered and auto-dismisses after 2.60s unhovered
    s.select_role("Engineering");
    sp_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    sp_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Role updated"));
    let toast_eid = kui_settings_profile::key(base, "toast");
    kui_ui::advance_test_clock(1.0);
    sp_frame(s, ui, dl);
    assert(kui_ui::hover_eid(ui, toast_eid));
    sp_frame(s, ui, dl);
    kui_ui::advance_test_clock(3.0); // 3s while hovered -> still visible because hover pauses timer!
    sp_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Role updated"));

    // Move mouse away and advance past remaining 1.6s -> auto-dismissed!
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 5.0, y: 5.0, .. }, "");
    sp_frame(s, ui, dl);
    kui_ui::advance_test_clock(2.0);
    sp_frame(s, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "Role updated"));

    // Chinese localization
    ui.chinese = true;
    sp_frame(s, ui, dl, 1280.0, 1080.0);
    assert(kui_ui::drawlist_has_text(dl, "个人资料"));
    assert(kui_ui::drawlist_has_text(dl, "时间偏好"));
    assert(kui_ui::drawlist_has_text(dl, "个人背景"));
    assert(kui_ui::drawlist_has_text(dl, "研发工程"));
    assert(kui_ui::drawlist_has_text(dl, "星期一"));
    assert(kui_ui::drawlist_has_text(dl, "设置密码"));

    // Session isolation via `preview_slot` + `begin_demo`
    var ui0 = kui_ui::Ui { preview_slot: 0, .. };
    var ui1 = kui_ui::Ui { preview_slot: 1, .. };
    var dl0 = kui_ui::DrawList { .. };
    var dl1 = kui_ui::DrawList { .. };
    kui::init(ui0);
    kui::init(ui1);

    sp_demo_frame(ui0, dl0);
    sp_demo_frame(ui1, dl1);

    // Modify slot 0 via UI click on Role -> select Engineering
    let demo_base = kui_ui::eid_hash("settings-profile");
    assert(kui_ui::click_eid(ui0, kui_settings_profile::key(demo_base, "role-select")));
    sp_demo_frame(ui0, dl0);
    assert(kui_ui::click_eid(ui0, kui_settings_profile::opt_eid(demo_base, 1)));
    sp_demo_frame(ui0, dl0);
    assert(kui_ui::drawlist_has_text(dl0, "Engineering"));

    // Slot 1 must remain completely untouched ("Choose your role")
    sp_demo_frame(ui1, dl1);
    assert(kui_ui::drawlist_has_text(dl1, "Choose your role"));
    assert(!kui_ui::drawlist_has_text(dl1, "Engineering"));
}

fn main() {
    test_profile_initials_full_name_and_validation();
    test_immediate_choices_password_and_dirty_text_workflow();
    test_appshell_settings_preset_desktop_mobile_and_standalone();
    test_anchored_combobox_popovers_keyboard_and_outside_dismiss();
    test_editors_email_select_all_500_char_limit_cmd_s_and_password_drawer();
    test_loading_skeleton_motion_toast_i18n_and_session_isolation();
    print("settings_profile_test: ALL 6 TEST SUITES PASSED\n");
}
