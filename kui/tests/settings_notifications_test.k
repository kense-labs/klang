// Comprehensive parity tests for KUI Pro `settings-notifications` (SettingsNotificationsScreen):
//   - Port of Rust unit test 1: `default_notification_matrix_and_bulk_override` (+ dynamic types up to 16)
//   - Port of Rust unit test 2: `screen_switches_channels_and_quiet_window_emit_save` (+ builders & reset_defaults)
//   - `time_is_night` hour parser & real sun/moon glyph logic
//   - `pro_switch_aria` zero duplicate switch labels check + `pro_fold` animations + timed toast hover-pause/auto-dismiss + reduced_motion
//   - Anchored floating combobox popovers (`DigestTime`, `NotifyAll`, `TypeChannel(i)`, `QuietFrom`, `QuietTo`):
//     overlay positioning without layout shift, `aria_expanded`/`aria_selected`/`aria_label`,
//     keyboard nav (`Down`/`j`/`Up`/`k`/`Return`/`Escape`), hover-highlight sync, outside-click dismissal & trigger switching
//   - Filter tabs (`Role.TabList` + `pro_pill_indicator`), empty filter reset, and bulk override
//   - Loading skeleton (`pro_skeleton_bar_shimmer`), Empty restore-defaults state, and standalone mode
//   - AppShell Settings preset (`< Settings` back, `Notifications` active, custom user footer, mobile drawer),
//     container-measured `<600px` stacking, dark mode, Chinese i18n, and `preview_slot` session isolation.

import std;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.settings_notifications;

fn sn_frame(
    s: kui_settings_notifications::SettingsNotificationsScreen&,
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
    let el = kui_settings_notifications::demo(ui);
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

fn count_drawlist_text(dl: const kui_ui::DrawList&, exact: const u8[:]) -> i64 {
    var count: i64 = 0;
    for t in dl.texts {
        let start: i64 = t.text_offset;
        let end: i64 = start + t.text_len;
        if start >= 0 && end <= dl.text_buf.len {
            if dl.text_buf[start..end] == exact {
                count += 1;
            }
        }
    }
    count
}

fn click_point(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: x, y: y, button: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: x, y: y, button: 1, .. }, "");
}

// 1. Direct port of Rust `default_notification_matrix_and_bulk_override` + dynamic custom types
fn test_default_notification_matrix_and_bulk_override() {
    let all_ch = kui_settings_notifications::channel_all();
    assert(all_ch.len == 4);
    assert(all_ch[0].label() == "Email and mobile");
    assert(all_ch[1].label() == "Email");
    assert(all_ch[2].label() == "Mobile");
    assert(all_ch[3].label() == "Inbox only");

    var vals = kui_settings_notifications::notifications_default();
    assert(vals.digest_enabled);
    assert(vals.digest_time == "08:00");
    assert(vals.timezone == "Europe/Vienna");
    assert(!vals.weekly_report);
    assert(!vals.quiet_hours.enabled);
    assert(vals.quiet_hours.from == "22:00");
    assert(vals.quiet_hours.to == "08:00");
    assert(vals.types.len == 8);

    let ch_mentions, ok_mentions = vals.channel_for("mentions");
    assert(ok_mentions && ch_mentions == kui_settings_notifications::NotificationChannel.Both);
    let ch_finished, ok_finished = vals.channel_for("finished-runs");
    assert(ok_finished && ch_finished == kui_settings_notifications::NotificationChannel.Mobile);
    let ch_shared, ok_shared = vals.channel_for("shared");
    assert(ok_shared && ch_shared == kui_settings_notifications::NotificationChannel.Email);
    let _, ok_missing = vals.channel_for("nonexistent");
    assert(!ok_missing);

    assert(vals.set_type_channel("finished-runs", kui_settings_notifications::NotificationChannel.Inbox));
    assert(!vals.set_type_channel("finished-runs", kui_settings_notifications::NotificationChannel.Inbox));
    let ch_fin2, ok_fin2 = vals.channel_for("finished-runs");
    assert(ok_fin2 && ch_fin2 == kui_settings_notifications::NotificationChannel.Inbox);

    assert(vals.set_all_channels(kui_settings_notifications::NotificationChannel.Email));
    for i in 0..vals.types.len {
        assert(vals.types[i].channel == kui_settings_notifications::NotificationChannel.Email);
    }
    assert(!vals.set_all_channels(kui_settings_notifications::NotificationChannel.Email));

    // Dynamic NotificationTypePref list supports custom entries beyond the 8 defaults (up to 16)
    vals.types.push(kui_settings_notifications::type_pref_new(
        "deployments",
        "Deployments",
        "Production deploys completed or rolled back",
        kui_settings_notifications::NotificationChannel.Mobile,
    ));
    vals.types.push(kui_settings_notifications::type_pref_new(
        "billing-alerts",
        "Billing alerts",
        "Invoice receipts and payment retries",
        kui_settings_notifications::NotificationChannel.Inbox,
    ));
    assert(vals.types.len == 10);
    let ch_dep, ok_dep = vals.channel_for("deployments");
    assert(ok_dep && ch_dep == kui_settings_notifications::NotificationChannel.Mobile);
    assert(vals.set_type_channel("deployments", kui_settings_notifications::NotificationChannel.Both));
    let ch_dep2, _ = vals.channel_for("deployments");
    assert(ch_dep2 == kui_settings_notifications::NotificationChannel.Both);
}

// 2. Direct port of Rust `screen_switches_channels_and_quiet_window_emit_save` + builders & reset_defaults
fn test_screen_switches_channels_and_quiet_window_emit_save() {
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_notifications::new("test-sn");
    assert(s.workspace() == "Acme");
    assert(s.user().name == "Alex Morgan");
    assert(s.user().email == "alex@acme.com");

    s.set_digest_time("09:00");
    assert(s.notifications().digest_time == "09:00");

    s.toggle_weekly_report();
    assert(s.notifications().weekly_report);

    assert(s.set_channel("approvals", kui_settings_notifications::NotificationChannel.Mobile));
    let ch_app, ok_app = s.notifications().channel_for("approvals");
    assert(ok_app && ch_app == kui_settings_notifications::NotificationChannel.Mobile);

    s.toggle_quiet_hours();
    assert(s.notifications().quiet_hours.enabled);
    s.set_quiet_window("23:00", "07:00");
    assert(s.notifications().quiet_hours.from == "23:00");
    assert(s.notifications().quiet_hours.to == "07:00");

    s.set_all_channels(kui_settings_notifications::NotificationChannel.Inbox);
    for i in 0..s.notifications().types.len {
        assert(s.notifications().types[i].channel == kui_settings_notifications::NotificationChannel.Inbox);
    }

    assert(s.events().len == 6);
    for ei in 0..s.events().len {
        let is_save = match s.events()[ei] {
            Save _ => true,
            _ => false,
        };
        assert(is_save);
    }

    // No-op updates do not emit duplicate Save events
    s.set_digest_time("09:00");
    s.set_quiet_window("23:00", "07:00");
    s.set_all_channels(kui_settings_notifications::NotificationChannel.Inbox);
    assert(!s.set_channel("approvals", kui_settings_notifications::NotificationChannel.Inbox));
    assert(s.events().len == 6);

    // toggle_digest and reset_defaults emit Save
    s.toggle_digest();
    assert(!s.notifications().digest_enabled);
    assert(s.events().len == 7);

    s.reset_defaults();
    assert(s.notifications().digest_enabled);
    assert(s.notifications().digest_time == "08:00");
    assert(!s.notifications().weekly_report);
    assert(!s.notifications().quiet_hours.enabled);
    assert(s.notifications().quiet_hours.from == "22:00");
    assert(s.notifications().quiet_hours.to == "08:00");
    assert(s.notifications().types.len == 8);
    assert(s.events().len == 8);

    // Custom builders: with_notifications, with_workspace, with_user
    var custom_vals = kui_settings_notifications::notifications_default();
    custom_vals.timezone = kui_settings_notifications::buf64("America/New_York");
    custom_vals.quiet_hours = kui_settings_notifications::quiet_hours_new(true, "21:00", "06:00");
    let custom_s = kui_settings_notifications::new("custom-sn")
        .with_notifications(custom_vals)
        .with_workspace("Northwind")
        .with_user(kui_settings_notifications::user_new("Jordan Lee", "jordan@northwind.dev"));
    assert(custom_s.workspace() == "Northwind");
    assert(custom_s.user().name == "Jordan Lee");
    assert(custom_s.user().email == "jordan@northwind.dev");
    assert(custom_s.notifications().timezone == "America/New_York");
    assert(custom_s.notifications().quiet_hours.enabled);
    assert(custom_s.notifications().quiet_hours.from == "21:00");
    assert(custom_s.notifications().quiet_hours.to == "06:00");
}

// 3. `time_is_night` hour parser & real sun/moon glyph behavior
fn test_time_is_night_and_glyphs() {
    assert(kui_settings_notifications::time_is_night("00:00"));
    assert(kui_settings_notifications::time_is_night("05:59"));
    assert(!kui_settings_notifications::time_is_night("06:00"));
    assert(!kui_settings_notifications::time_is_night("07:00"));
    assert(!kui_settings_notifications::time_is_night("08:00"));
    assert(!kui_settings_notifications::time_is_night("12:00"));
    assert(!kui_settings_notifications::time_is_night("17:00"));
    assert(!kui_settings_notifications::time_is_night("17:59"));
    assert(kui_settings_notifications::time_is_night("18:00"));
    assert(kui_settings_notifications::time_is_night("20:00"));
    assert(kui_settings_notifications::time_is_night("22:00"));
    assert(kui_settings_notifications::time_is_night("23:00"));
    assert(kui_settings_notifications::time_is_night("  19 :30"));
    // Invalid / empty strings fall back to hour 8 (daytime) matching Rust `.unwrap_or(8)`
    assert(!kui_settings_notifications::time_is_night(""));
    assert(!kui_settings_notifications::time_is_night("not-a-time"));
    assert(!kui_settings_notifications::time_is_night(":30"));

    // Verify rendering quiet hours with daytime `from` ("09:00") and nighttime `to` ("21:00") succeeds cleanly
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 5.0);
    defer kui_ui::set_test_clock(false);

    var vals = kui_settings_notifications::notifications_default();
    vals.digest_time = kui_settings_notifications::buf16("18:00");
    vals.quiet_hours = kui_settings_notifications::quiet_hours_new(true, "09:00", "21:00");
    var s = kui_settings_notifications::new("sn-glyph").with_notifications(vals);
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(kui_ui::drawlist_has_text(dl, "18:00"));
    assert(kui_ui::drawlist_has_text(dl, "09:00"));
    assert(kui_ui::drawlist_has_text(dl, "21:00"));
    assert(dl.tri_ranges.len > 0);
}

// 4. `pro_switch_aria` zero duplicate labels + `pro_fold` motion + timed toast hover-pause & reduced_motion
fn test_pro_switch_aria_zero_duplicate_labels_and_folds() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_notifications::new("sn-sw");
    let base = kui_ui::eid_hash("sn-sw");
    let digest_sw = kui_settings_notifications::digest_switch_eid("sn-sw");
    let weekly_sw = kui_settings_notifications::weekly_switch_eid("sn-sw");
    let quiet_sw = kui_settings_notifications::quiet_switch_eid("sn-sw");
    let digest_fold = kui_settings_notifications::key(base, "digest-time-fold");
    let quiet_fold = kui_settings_notifications::key(base, "quiet-schedule-fold");
    let toast_eid = kui_settings_notifications::key(base, "toast");

    sn_frame(s, ui, dl, 1280.0, 1400.0);

    // CRITICAL: Each of the 3 monochrome switches uses `pro_switch_aria` — ZERO duplicate text beside tracks!
    assert(count_drawlist_text(dl, "Daily digest") == 1);
    assert(count_drawlist_text(dl, "Weekly usage report") == 1);
    assert(count_drawlist_text(dl, "Hold pushes at night") == 1);

    // Verify switch dimensions (34x20) and accessibility Role.Switch + aria_label
    let d_idx = find_node_idx(ui, digest_sw);
    let w_idx = find_node_idx(ui, weekly_sw);
    let q_idx = find_node_idx(ui, quiet_sw);
    assert(d_idx >= 0 && w_idx >= 0 && q_idx >= 0);
    assert(ui.nodes[d_idx].style.role == kgpui::Role.Switch);
    assert(ui.nodes[d_idx].style.checked);
    assert(ui.nodes[d_idx].aria_len > 0);
    assert(abs(ui.bounds_of(digest_sw).size.width - 34.0) < 0.5);
    assert(abs(ui.bounds_of(digest_sw).size.height - 20.0) < 0.5);
    assert(!ui.nodes[w_idx].style.checked);
    assert(!ui.nodes[q_idx].style.checked);

    // Initially digest Send-at row is mounted; quiet Schedule row is folded away
    assert(has_node_eid(ui, digest_fold));
    assert(!has_node_eid(ui, quiet_fold));

    // Toggle Daily digest OFF -> folds Send-at smoothly and shows bottom-right toast
    assert(kui_ui::click_eid(ui, digest_sw));
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(!s.notifications().digest_enabled);
    assert(s.events().len == 1);
    assert(ui.needs_redraw);
    kui_ui::advance_test_clock(0.06);
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(has_node_eid(ui, digest_fold)); // still animating mid-fold
    kui_ui::advance_test_clock(0.45);
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(!has_node_eid(ui, digest_fold));
    assert(kui_ui::drawlist_has_text(dl, "Daily digest turned off"));

    // Toggle Weekly usage report ON -> emits Save + shows toast
    assert(kui_ui::click_eid(ui, weekly_sw));
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(s.notifications().weekly_report);
    assert(s.events().len == 2);
    kui_ui::advance_test_clock(0.20);
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(kui_ui::drawlist_has_text(dl, "Weekly usage report enabled"));

    // Toggle Quiet hours ON -> unfolds Schedule row smoothly via pro_fold
    assert(kui_ui::click_eid(ui, quiet_sw));
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(s.notifications().quiet_hours.enabled);
    assert(s.events().len == 3);
    kui_ui::advance_test_clock(0.45);
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(has_node_eid(ui, quiet_fold));
    assert(kui_ui::drawlist_has_text(dl, "Schedule"));
    assert(kui_ui::drawlist_has_text(dl, "22:00"));
    assert(kui_ui::drawlist_has_text(dl, "08:00"));
    assert(kui_ui::drawlist_has_text(dl, "Quiet hours enabled"));

    // Still zero duplicate labels after all state changes
    assert(count_drawlist_text(dl, "Daily digest") == 1);
    assert(count_drawlist_text(dl, "Weekly usage report") == 1);
    assert(count_drawlist_text(dl, "Hold pushes at night") == 1);

    // Toast hover pauses auto-dismiss past 2.60s; unhovering dismisses it
    assert(kui_ui::hover_eid(ui, toast_eid));
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    kui_ui::advance_test_clock(3.0);
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(kui_ui::drawlist_has_text(dl, "Quiet hours enabled"));

    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 10.0, y: 10.0, .. }, "");
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    kui_ui::advance_test_clock(2.8);
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(!kui_ui::drawlist_has_text(dl, "Quiet hours enabled"));

    // Reduced motion snaps fold immediately in 1 frame
    ui.reduced_motion = true;
    assert(kui_ui::click_eid(ui, quiet_sw));
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(!s.notifications().quiet_hours.enabled);
    assert(!has_node_eid(ui, quiet_fold));
    assert(kui_ui::click_eid(ui, digest_sw));
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(s.notifications().digest_enabled);
    assert(has_node_eid(ui, digest_fold));
}

// 5. Anchored floating combobox popovers: zero layout reflow, keyboard nav, hover sync, outside-click dismissal
fn test_anchored_combobox_popovers_keyboard_and_dismissal() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_notifications::new("sn-pop");
    s.toggle_quiet_hours();
    s.clear_events();
    let base = kui_ui::eid_hash("sn-pop");
    let digest_trg = kui_settings_notifications::key(base, "digest-time");
    let all_trg = kui_settings_notifications::key(base, "notify-all-btn");
    let type0_trg = kui_settings_notifications::type_trig_eid(base, 0);
    let qf_trg = kui_settings_notifications::key(base, "quiet-from");
    let qt_trg = kui_settings_notifications::key(base, "quiet-to");
    let pop_eid = kui_settings_notifications::key(base, "select-popover");
    let scrim_eid = kui_settings_notifications::key(base, "select-scrim");
    let types_card = kui_settings_notifications::key(base, "types-card");

    // Settle layout so trigger & card bounds are recorded
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    kui_ui::advance_test_clock(0.45);
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    let types_y_closed = ui.bounds_of(types_card).origin.y;

    // Open DigestTime combobox popover
    assert(kui_ui::click_eid(ui, digest_trg));
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    kui_ui::advance_test_clock(0.20);
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(has_node_eid(ui, pop_eid));
    assert(has_node_eid(ui, scrim_eid));
    assert(kui_ui::drawlist_has_text(dl, "07:00"));
    assert(kui_ui::drawlist_has_text(dl, "18:00"));

    // Floating popover must NOT push underlying cards down!
    assert(abs(ui.bounds_of(types_card).origin.y - types_y_closed) < 0.5);

    // Check aria_expanded on trigger & aria_selected on current "08:00" option (idx 1)
    let dt_n = find_node_idx(ui, digest_trg);
    assert(dt_n >= 0 && ui.nodes[dt_n].style.expanded);
    let opt1_n = find_node_idx(ui, kui_settings_notifications::opt_eid(base, 1));
    let opt2_n = find_node_idx(ui, kui_settings_notifications::opt_eid(base, 2));
    assert(opt1_n >= 0 && ui.nodes[opt1_n].style.selected);
    assert(opt2_n >= 0 && !ui.nodes[opt2_n].style.selected);
    assert(s.menu_highlight == 1);

    // Keyboard navigation: Down, j, Up, k, and wraparound
    kui_ui::press_key(ui, "Down");
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(s.menu_highlight == 2); // "09:00"

    kui_ui::press_key(ui, "j");
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(s.menu_highlight == 3); // "10:00"

    kui_ui::press_key(ui, "Up");
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(s.menu_highlight == 2); // "09:00"

    kui_ui::press_key(ui, "k");
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(s.menu_highlight == 1); // "08:00"

    // Hover-highlight sync: hovering option 5 ("17:00") updates menu_highlight to 5
    assert(kui_ui::hover_eid(ui, kui_settings_notifications::opt_eid(base, 5)));
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(s.menu_highlight == 5);

    // Return commits highlighted option ("17:00"), closes popover, emits Save
    kui_ui::press_key(ui, "Return");
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(s.notifications().digest_time == "17:00");
    assert(s.open_menu.kind == kui_settings_notifications::OpenMenuKind.None);
    assert(s.events().len == 1);

    // Reopen DigestTime -> Escape closes without changing digest_time
    kui_ui::advance_test_clock(0.30);
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(kui_ui::click_eid(ui, digest_trg));
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(s.open_menu.kind == kui_settings_notifications::OpenMenuKind.DigestTime);
    kui_ui::press_key(ui, "Down");
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    kui_ui::press_key(ui, "Escape");
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(s.open_menu.kind == kui_settings_notifications::OpenMenuKind.None);
    assert(s.notifications().digest_time == "17:00");
    assert(s.events().len == 1);

    // Open TypeChannel(0) ("Mentions"), switch directly by clicking NotifyAll trigger, then dismiss via outside click!
    kui_ui::advance_test_clock(0.30);
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(kui_ui::click_eid(ui, type0_trg));
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(s.open_menu.kind == kui_settings_notifications::OpenMenuKind.TypeChannel);
    assert(s.open_menu.row_idx == 0);

    // Click NotifyAll trigger coordinates while TypeChannel scrim is active -> switches directly to NotifyAll
    let all_b = ui.bounds_of(all_trg);
    click_point(ui, all_b.origin.x + all_b.size.width * 0.5, all_b.origin.y + all_b.size.height * 0.5);
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(s.open_menu.kind == kui_settings_notifications::OpenMenuKind.NotifyAll);
    kui_ui::advance_test_clock(0.20);
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(kui_ui::drawlist_has_text(dl, "Set every type to"));

    // Click outside on empty top-left of page -> scrim dismisses popover
    let page_b = ui.bounds_of(kui_settings_notifications::key(base, "page-root"));
    click_point(ui, page_b.origin.x + 8.0, page_b.origin.y + 8.0);
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(s.open_menu.kind == kui_settings_notifications::OpenMenuKind.None);

    // QuietFrom & QuietTo popovers via click + option click (also verifies place_flyout stays inside viewport!)
    kui_ui::advance_test_clock(0.30);
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(kui_ui::click_eid(ui, qf_trg));
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(s.open_menu.kind == kui_settings_notifications::OpenMenuKind.QuietFrom);
    kui_ui::advance_test_clock(0.20);
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    let qf_pop_b = ui.bounds_of(pop_eid);
    assert(qf_pop_b.origin.y >= 8.0 && qf_pop_b.origin.y + qf_pop_b.size.height <= 1400.0);
    assert(kui_ui::click_eid(ui, kui_settings_notifications::opt_eid(base, 3))); // "23:00"
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(s.notifications().quiet_hours.from == "23:00");
    assert(s.events().len == 2);

    kui_ui::advance_test_clock(0.30);
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(kui_ui::click_eid(ui, qt_trg));
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(s.open_menu.kind == kui_settings_notifications::OpenMenuKind.QuietTo);
    kui_ui::press_key(ui, "Up"); // 08:00 (idx 2) -> 07:00 (idx 1)
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    kui_ui::press_key(ui, "Return");
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(s.notifications().quiet_hours.to == "07:00");
    assert(s.events().len == 3);

    // AppShell Cmd+K takes Escape priority when both cmd palette & combobox are open
    kui_ui::advance_test_clock(0.30);
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(kui_ui::click_eid(ui, digest_trg));
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    kui_ui::press_key(ui, "k", false, false, true); // Cmd+K opens shell command palette
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(s.shell.cmd_open && s.open_menu.kind == kui_settings_notifications::OpenMenuKind.DigestTime);
    kui_ui::press_key(ui, "Escape");
    sn_frame(s, ui, dl, 1280.0, 1400.0);
    assert(!s.shell.cmd_open && s.open_menu.kind == kui_settings_notifications::OpenMenuKind.DigestTime);
}

// 6. Filter tabs (`Role.TabList` + `pro_pill_indicator`), empty filter reset, and bulk override
fn test_filter_tabs_empty_filter_and_bulk_override() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 30.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_notifications::new("sn-filt");
    let base = kui_ui::eid_hash("sn-filt");
    let bar_eid = kui_settings_notifications::key(base, "notif-ch-filter-bar");

    sn_frame(s, ui, dl, 1280.0, 1200.0);
    sn_frame(s, ui, dl, 1280.0, 1200.0);

    let bar_idx = find_node_idx(ui, bar_eid);
    assert(bar_idx >= 0 && ui.nodes[bar_idx].style.role == kgpui::Role.TabList);
    assert(kui_ui::drawlist_has_text(dl, "All (8)"));
    assert(kui_ui::drawlist_has_text(dl, "Email (7)"));
    assert(kui_ui::drawlist_has_text(dl, "Mobile (5)"));
    assert(kui_ui::drawlist_has_text(dl, "Inbox only (0)"));

    // Click "Inbox only (0)" -> shows empty-filter message & "Show all" reset button
    assert(kui_ui::click_eid(ui, kui_settings_notifications::filter_tab_eid(base, 3)));
    sn_frame(s, ui, dl, 1280.0, 1200.0);
    assert(s.channel_filter == kui_settings_notifications::ChannelFilter.Inbox);
    assert(kui_ui::drawlist_has_text(dl, "No notification types use this channel."));
    assert(kui_ui::drawlist_has_text(dl, "Show all"));
    assert(!kui_ui::drawlist_has_text(dl, "Mentions"));

    // Click "Show all" -> resets filter back to All
    assert(kui_ui::click_eid(ui, kui_settings_notifications::key(base, "notif-filter-reset")));
    sn_frame(s, ui, dl, 1280.0, 1200.0);
    assert(s.channel_filter == kui_settings_notifications::ChannelFilter.All);
    assert(kui_ui::drawlist_has_text(dl, "Mentions"));

    // Click "Mobile (5)" -> filters out email-only rows ("Shared with you") while keeping "Finished runs"
    assert(kui_ui::click_eid(ui, kui_settings_notifications::filter_tab_eid(base, 2)));
    sn_frame(s, ui, dl, 1280.0, 1200.0);
    assert(kui_ui::drawlist_has_text(dl, "Finished runs"));
    assert(!kui_ui::drawlist_has_text(dl, "Shared with you"));

    // Bulk override via "Notify on" popover -> select "Inbox only" (opt 3)
    assert(kui_ui::click_eid(ui, kui_settings_notifications::key(base, "notify-all-btn")));
    sn_frame(s, ui, dl, 1280.0, 1200.0);
    kui_ui::advance_test_clock(0.20);
    sn_frame(s, ui, dl, 1280.0, 1200.0);
    assert(kui_ui::click_eid(ui, kui_settings_notifications::opt_eid(base, 3)));
    sn_frame(s, ui, dl, 1280.0, 1200.0);
    kui_ui::advance_test_clock(0.18);
    sn_frame(s, ui, dl, 1280.0, 1200.0);
    assert(kui_ui::drawlist_has_text(dl, "Inbox only (8)"));
    assert(kui_ui::drawlist_has_text(dl, "Email (0)"));
    assert(kui_ui::drawlist_has_text(dl, "Mobile (0)"));
    assert(kui_ui::drawlist_has_text(dl, "All types set to: Inbox only"));
}

// 7. Loading skeleton, Empty restore-defaults state, and Standalone mode
fn test_loading_skeleton_empty_restore_and_standalone() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 40.0);
    defer kui_ui::set_test_clock(false);

    let custom_user = kui_settings_notifications::user_new("Sam Rivera", "sam@acme.com");
    var s = kui_settings_notifications::new("sn-load")
        .with_user(custom_user)
        .with_loading(true);
    let base = kui_ui::eid_hash("sn-load");

    // Loading state renders skeleton shimmer and hides switches/comboboxes
    assert(s.is_loading());
    sn_frame(s, ui, dl, 1280.0, 1000.0);
    assert(has_node_eid(ui, kui_settings_notifications::key(base, "loading-skeleton")));
    assert(!has_node_eid(ui, kui_settings_notifications::digest_switch_eid("sn-load")));
    assert(kui_ui::drawlist_has_text(dl, "Notifications"));
    assert(kui_ui::drawlist_has_text(dl, "Sam Rivera"));
    assert(ui.needs_redraw);

    // Reduced motion freezes loading shimmer
    ui.reduced_motion = true;
    sn_frame(s, ui, dl, 1280.0, 1000.0);
    assert(!ui.needs_redraw);
    ui.reduced_motion = false;

    // set_loading(false) transitions to live form
    s.set_loading(false);
    assert(!s.is_loading());
    sn_frame(s, ui, dl, 1280.0, 1000.0);
    assert(!has_node_eid(ui, kui_settings_notifications::key(base, "loading-skeleton")));
    assert(has_node_eid(ui, kui_settings_notifications::digest_switch_eid("sn-load")));

    // Empty notification types state (`with_empty` & `set_empty`) + Restore defaults CTA
    var empty_s = kui_settings_notifications::new("sn-empty").with_empty(true);
    let emp_base = kui_ui::eid_hash("sn-empty");
    assert(empty_s.is_empty());
    assert(empty_s.notifications().types.len == 0);
    sn_frame(empty_s, ui, dl, 1280.0, 1000.0);
    assert(has_node_eid(ui, kui_settings_notifications::key(emp_base, "types-empty-card")));
    assert(kui_ui::drawlist_has_text(dl, "No notification types"));
    assert(kui_ui::drawlist_has_text(dl, "Restore defaults"));

    // Clicking "Restore defaults" restores all 8 canonical types, emits Save, and shows toast
    assert(kui_ui::click_eid(ui, kui_settings_notifications::key(emp_base, "restore-defaults-btn")));
    sn_frame(empty_s, ui, dl, 1280.0, 1000.0);
    assert(!empty_s.is_empty());
    assert(empty_s.notifications().types.len == 8);
    assert(empty_s.events().len == 1);
    kui_ui::advance_test_clock(0.20);
    sn_frame(empty_s, ui, dl, 1280.0, 1000.0);
    assert(kui_ui::drawlist_has_text(dl, "Mentions"));
    assert(kui_ui::drawlist_has_text(dl, "Notification defaults restored"));

    // Runtime set_empty(true) -> set_empty(false)
    empty_s.set_empty(true);
    assert(empty_s.is_empty() && empty_s.notifications().types.len == 0);
    empty_s.set_empty(false);
    assert(!empty_s.is_empty() && empty_s.notifications().types.len == 8);

    // Standalone mode omits AppShell sidebar chrome
    var alone = kui_settings_notifications::new("sn-alone").with_standalone(true);
    sn_frame(alone, ui, dl, 900.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Daily digest"));
    assert(!kui_ui::drawlist_has_text(dl, "Personal"));
    assert(!kui_ui::drawlist_has_text(dl, "Billing"));
}

// 8. AppShell Settings preset, desktop/mobile responsive breakpoints, dark mode, Chinese i18n, and preview_slot isolation
fn test_appshell_responsive_i18n_and_session_isolation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 50.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_notifications::new("settings-notifications");
    s.toggle_quiet_hours();
    s.clear_events();
    let base = kui_ui::eid_hash("settings-notifications");
    let shell_base = kui_settings_notifications::key(base, "shell");

    // --- Desktop 1280x1200 ---
    sn_frame(s, ui, dl, 1280.0, 1200.0);
    kui_ui::advance_test_clock(0.30);
    sn_frame(s, ui, dl, 1280.0, 1200.0);

    // AppShell Settings preset: < Settings, Search..., Personal (Notifications active = 2), Workspace, Alex Morgan
    assert(s.shell.active_nav == 2);
    assert(kui_ui::drawlist_has_text(dl, "Settings"));
    assert(kui_ui::drawlist_has_text(dl, "Search..."));
    assert(kui_ui::drawlist_has_text(dl, "Personal"));
    assert(kui_ui::drawlist_has_text(dl, "Workspace"));
    assert(kui_ui::drawlist_has_text(dl, "Alex Morgan"));
    assert(kui_ui::drawlist_has_text(dl, "Notify me about"));

    // `< Settings` back button emits Navigate("Back to app")
    assert(kui_ui::click_eid(ui, kui_settings_notifications::key(shell_base, "back-btn")));
    sn_frame(s, ui, dl, 1280.0, 1200.0);
    let back_ok = match s.events()[s.events().len - 1] {
        Navigate nv => nv.label == "Back to app",
        _ => false,
    };
    assert(back_ok);

    // Clicking `Security` (nav index 7) emits Navigate("Security")
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(shell_base, 100 + 7)));
    sn_frame(s, ui, dl, 1280.0, 1200.0);
    let nav_ok = match s.events()[s.events().len - 1] {
        Navigate nv => nv.label == "Security",
        _ => false,
    };
    assert(nav_ok);

    // Desktop geometry: centered max_w 760 cards, 112px time triggers, 176px channel trigger
    let page_b = ui.bounds_of(kui_settings_notifications::key(base, "page-root"));
    let digest_card_b = ui.bounds_of(kui_settings_notifications::key(base, "digest-card"));
    let dt_b = ui.bounds_of(kui_settings_notifications::key(base, "digest-time"));
    let qf_b = ui.bounds_of(kui_settings_notifications::key(base, "quiet-from"));
    let qt_b = ui.bounds_of(kui_settings_notifications::key(base, "quiet-to"));
    let ch0_b = ui.bounds_of(kui_settings_notifications::type_trig_eid(base, 0));
    assert(digest_card_b.size.width <= 760.5 && digest_card_b.size.width >= 700.0);
    let lg = digest_card_b.origin.x - page_b.origin.x;
    let rg = (page_b.origin.x + page_b.size.width) - (digest_card_b.origin.x + digest_card_b.size.width);
    assert(abs(lg - rg) < 2.0);
    assert(abs(dt_b.size.width - 112.0) < 1.0);
    assert(abs(qf_b.size.width - 112.0) < 1.0);
    assert(abs(qt_b.size.width - 112.0) < 1.0);
    assert(abs(ch0_b.size.width - 176.0) < 1.0);

    // Container-measured narrow breakpoint: standalone inside 500px container on 1280px window stacks rows!
    var emb = kui_settings_notifications::new("sn-emb").with_standalone(true);
    emb.toggle_quiet_hours();
    let emb_base = kui_ui::eid_hash("sn-emb");
    for _ in 0..3 {
        ui.begin_frame(1280.0, 1200.0);
        let el = emb.render(ui);
        let root = kui_ui::div(ui).size_full().flex_row()
            .child(kui_ui::div(ui).w(500.0).h_full().flex_none().child(el));
        kui_ui::finish_frame(ui, dl, root.idx);
        ui.clear_events();
        kui_ui::advance_test_clock(0.15);
    }
    assert(emb.page_width < 600.0);
    let emb_dcard = ui.bounds_of(kui_settings_notifications::key(emb_base, "digest-card"));
    let emb_dt = ui.bounds_of(kui_settings_notifications::key(emb_base, "digest-time"));
    let emb_ch0 = ui.bounds_of(kui_settings_notifications::type_trig_eid(emb_base, 0));
    let emb_qf = ui.bounds_of(kui_settings_notifications::key(emb_base, "quiet-from"));
    let emb_qt = ui.bounds_of(kui_settings_notifications::key(emb_base, "quiet-to"));
    assert(emb_dt.size.width >= emb_dcard.size.width - 36.0);
    assert(emb_ch0.size.width >= emb_dcard.size.width - 36.0);
    assert(emb_qf.size.width > 120.0 && abs(emb_qf.size.width - emb_qt.size.width) < 2.0);
    assert(!kui_ui::drawlist_has_text(dl, "Notify me about"));

    // --- Mobile 390x1200 ---
    sn_frame(s, ui, dl, 390.0, 1200.0);
    sn_frame(s, ui, dl, 390.0, 1200.0);
    assert(!has_node_eid(ui, kui_settings_notifications::key(shell_base, "side-pane")));
    assert(has_node_eid(ui, kui_settings_notifications::key(shell_base, "mobile-open")));
    assert(!kui_ui::drawlist_has_text(dl, "Notify me about"));

    let m_card = ui.bounds_of(kui_settings_notifications::key(base, "digest-card"));
    let m_dt = ui.bounds_of(kui_settings_notifications::key(base, "digest-time"));
    let m_ch0 = ui.bounds_of(kui_settings_notifications::type_trig_eid(base, 0));
    let m_all = ui.bounds_of(kui_settings_notifications::key(base, "notify-all-btn"));
    assert(m_card.origin.x >= 0.0 && m_card.origin.x + m_card.size.width <= 390.0);
    assert(m_dt.size.width >= m_card.size.width - 36.0);
    assert(m_ch0.size.width >= m_card.size.width - 36.0);
    assert(m_all.size.width < 150.0); // auto-width on narrow, not fixed 176px

    // Mobile drawer opens & Escape dismisses it
    assert(kui_ui::click_eid(ui, kui_settings_notifications::key(shell_base, "mobile-open")));
    sn_frame(s, ui, dl, 390.0, 1200.0);
    kui_ui::advance_test_clock(0.30);
    sn_frame(s, ui, dl, 390.0, 1200.0);
    assert(s.shell.mobile_side_open);
    assert(kui_ui::drawlist_has_text(dl, "Personal"));
    kui_ui::press_key(ui, "Escape");
    sn_frame(s, ui, dl, 390.0, 1200.0);
    assert(!s.shell.mobile_side_open);

    // --- Dark mode ---
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui);
    sn_frame(s, ui, dl, 1280.0, 1200.0);
    assert(kui_ui::drawlist_has_text(dl, "Notifications"));
    assert(kui_ui::drawlist_has_text(dl, "Quiet hours"));
    kui::reset_theme();
    kui::sync_theme_to_ui(ui);

    // --- Chinese localization ---
    ui.chinese = true;
    sn_frame(s, ui, dl, 1280.0, 1200.0);
    assert(kui_ui::drawlist_has_text(dl, "通知"));
    assert(kui_ui::drawlist_has_text(dl, "邮件摘要"));
    assert(kui_ui::drawlist_has_text(dl, "每日摘要"));
    assert(kui_ui::drawlist_has_text(dl, "通知类型"));
    assert(kui_ui::drawlist_has_text(dl, "免打扰时段"));
    assert(kui_ui::drawlist_has_text(dl, "夜间暂缓推送"));
    assert(count_drawlist_text(dl, "每日摘要") == 1);
    assert(count_drawlist_text(dl, "每周用量报告") == 1);
    assert(count_drawlist_text(dl, "夜间暂缓推送") == 1);
    ui.chinese = false;

    // --- Session isolation across preview_slot 0 and preview_slot 1 ---
    var ui0 = kui_ui::Ui { .. };
    var ui1 = kui_ui::Ui { .. };
    kui::init(ui0);
    kui::init(ui1);
    ui0.preview_slot = 0;
    ui1.preview_slot = 1;

    demo_frame(ui0, dl, 1280.0, 1200.0);
    demo_frame(ui1, dl, 1280.0, 1200.0);

    // Mutate slot 0: switch filter to Inbox only + toggle quiet hours ON
    assert(kui_ui::click_eid(ui0, kui_settings_notifications::filter_tab_eid(base, 3)));
    demo_frame(ui0, dl, 1280.0, 1200.0);
    assert(kui_ui::click_eid(ui0, kui_settings_notifications::quiet_switch_eid("settings-notifications")));
    demo_frame(ui0, dl, 1280.0, 1200.0);
    kui_ui::advance_test_clock(0.30);
    demo_frame(ui0, dl, 1280.0, 1200.0);
    assert(kui_ui::drawlist_has_text(dl, "No notification types use this channel."));
    assert(kui_ui::drawlist_has_text(dl, "Schedule"));

    // Slot 1 remains completely untouched
    demo_frame(ui1, dl, 1280.0, 1200.0);
    assert(!kui_ui::drawlist_has_text(dl, "No notification types use this channel."));
    assert(!kui_ui::drawlist_has_text(dl, "Schedule"));
    assert(kui_ui::drawlist_has_text(dl, "Mentions"));
}
