// Comprehensive parity tests for KUI Pro `settings-general` (SettingsGeneralScreen):
//   - Port of Rust unit test 1: `slug_sanitization_and_workspace_validation` (+ Unicode initials & 2,000-char UTF-8 counts)
//   - Port of Rust unit test 2: `dirty_save_discard_and_delete_guard_workflow` (+ icon cycle & removal)
//   - 2,000-char over-limit blocking via 4,096-byte `LongEditor` + persistent cursor editing + `Cmd/Ctrl+Enter`
//   - Screen-level keyboard shortcuts (`Cmd/Ctrl+S` save, page-level `Escape` delete drawer dismiss)
//   - Motion (`ctx-box-h` spring 84<->184, `scroll-pb` spring 56<->88, `delete-confirm-fold`, `dirty-bar-pres`, `pro_timed_toast` hover-pause & auto-dismiss, reduced_motion)
//   - Loading skeleton (`with_loading` / `set_loading`) & `with_standalone` mode
//   - AppShell Settings preset (`< Settings` back -> `Navigate("Back to app")`, Personal/Workspace groups, custom user footer), desktop vs mobile (<600px) row stacking, Chinese i18n, and `preview_slot` session isolation.

import std;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.settings_general;

fn sg_frame(
    s: kui_settings_general::SettingsGeneralScreen&,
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
    let el = kui_settings_general::demo(ui);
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

fn repeat_ascii(ch: u8, count: i64) -> u8[>..] {
    var out: u8[>..] = [];
    for _ in 0..count {
        out.push(ch);
    }
    out
}

fn repeat_str(s: const u8[:], count: i64) -> u8[>..] {
    var out: u8[>..] = [];
    for _ in 0..count {
        out.append(s);
    }
    out
}

// 1. Direct port of Rust `slug_sanitization_and_workspace_validation` + Unicode initials & char counting
fn test_slug_sanitization_and_workspace_validation() {
    assert(kui_settings_general::sanitize_slug("  Acme Labs_2026! ") == "acme-labs-2026");
    assert(kui_settings_general::sanitize_slug("---") == "");
    assert(kui_settings_general::sanitize_slug("Northwind HQ!") == "northwind-hq");

    let valid = kui_settings_general::workspace_new("Acme", "acme").with_context("Three core teams.");
    assert(valid.is_valid());

    let empty_name = kui_settings_general::workspace_new("   ", "acme");
    assert(!empty_name.is_valid());

    let empty_slug = kui_settings_general::workspace_new("Acme", "---");
    assert(!empty_slug.is_valid());

    let exact_2000 = kui_settings_general::workspace_new("Acme", "acme").with_context(repeat_ascii('a', 2000));
    assert(kui::utf8_char_count(exact_2000.context) == 2000);
    assert(exact_2000.is_valid());

    let over_limit = kui_settings_general::workspace_new("Acme", "acme").with_context(repeat_ascii('a', 2001));
    assert(kui::utf8_char_count(over_limit.context) == 2001);
    assert(!over_limit.is_valid());

    // Multi-byte UTF-8 counts Unicode chars (not UTF-8 bytes): 900 CJK chars = 2,700 bytes <= 2,000 chars
    let cjk_ok = kui_settings_general::workspace_new("星河科技", "xinghe").with_context(repeat_str("星", 900));
    assert(cjk_ok.context.len == 2700);
    assert(kui::utf8_char_count(cjk_ok.context) == 900);
    assert(cjk_ok.is_valid());

    // Unicode initials (ASCII, lowercase, Latin-1 accent, CJK, whitespace fallback)
    assert(kui_settings_general::first_upper_initial("Acme") == "A");
    assert(kui_settings_general::first_upper_initial("  northwind") == "N");
    assert(kui_settings_general::first_upper_initial("星河工作区") == "星");
    assert(kui_settings_general::first_upper_initial("   ") == "A");
    assert(kui_settings_general::first_upper_initial("éclair") == "É");

    // Formatted char counter
    assert(kui_settings_general::format_char_count(0) == "0");
    assert(kui_settings_general::format_char_count(999) == "999");
    assert(kui_settings_general::format_char_count(1000) == "1,000");
    assert(kui_settings_general::format_char_count(1005) == "1,005");
    assert(kui_settings_general::format_char_count(1050) == "1,050");
    assert(kui_settings_general::format_char_count(2000) == "2,000");
    assert(kui_settings_general::format_char_count(2001) == "2,001");
}

// 2. Direct port of Rust `dirty_save_discard_and_delete_guard_workflow` + icon remove & trim rules
fn test_dirty_save_discard_and_delete_guard_workflow() {
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_general::new("test-sg");
    assert(s.workspace().name == "Acme");
    assert(s.workspace().slug == "acme");
    assert(!s.workspace().has_icon);
    assert(s.user().name == "Alex Morgan");
    assert(s.user().email == "alex@acme.com");
    assert(!s.is_dirty());

    // Icon upload saves immediately and emits Save
    s.upload_icon("indigo");
    assert(s.workspace().has_icon && s.workspace().icon == "indigo");
    assert(!s.is_dirty());

    // Draft edits mark dirty; discard reverts
    s.set_draft_fields("Northwind", "northwind-hq", "Enterprise ops.");
    assert(s.is_dirty());
    s.discard_changes();
    assert(!s.is_dirty());
    assert(s.draft().name == "Acme");
    assert(s.name_ed.value == "Acme");

    // Commit trims name, normalizes slug, and emits Save
    s.set_draft_fields("  Northwind  ", "Northwind HQ!", "Enterprise ops.");
    assert(s.commit_save());
    assert(!s.is_dirty());
    assert(s.workspace().name == "Northwind");
    assert(s.workspace().slug == "northwind-hq");
    assert(s.workspace().context == "Enterprise ops.");

    // Delete confirmation stays blocked until exact workspace name matches (trimmed)
    s.open_delete_confirm();
    assert(s.is_delete_open());
    s.set_delete_confirmation("Acme");
    assert(!s.can_confirm_delete());
    assert(!s.confirm_delete());

    s.set_delete_confirmation("  Northwind  ");
    assert(s.can_confirm_delete());
    assert(s.confirm_delete());
    assert(!s.is_delete_open());

    let emitted = s.events();
    assert(emitted.len == 3);
    let ev0_ok = match emitted[0] {
        Save sv => sv.workspace.has_icon && sv.workspace.icon == "indigo",
        _ => false,
    };
    let ev1_ok = match emitted[1] {
        Save sv => sv.workspace.name == "Northwind" && sv.workspace.slug == "northwind-hq",
        _ => false,
    };
    let ev2_ok = match emitted[2] {
        Delete => true,
        _ => false,
    };
    assert(ev0_ok && ev1_ok && ev2_ok);

    // Icon removal saves immediately; second remove is a no-op
    s.remove_icon();
    assert(!s.workspace().has_icon);
    assert(s.events().len == 4);
    s.remove_icon();
    assert(s.events().len == 4);
}

// 3. Persistent Editor & LongEditor (2,000-char over-limit blocking, mid-string cursor edit, Cmd/Ctrl+Enter)
fn test_long_context_over_limit_and_persistent_editors() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_general::new("sg-ed");
    let base = kui_ui::eid_hash("sg-ed");
    sg_frame(s, ui, dl);

    // Focus name_ed and verify mid-string cursor editing persists across frames
    ui.set_focus(s.name_ed.id, false);
    kui_ui::press_key(ui, "Home");
    sg_frame(s, ui, dl);
    assert(s.name_ed.cursor == 0);
    kui_ui::type_text(ui, "New ");
    sg_frame(s, ui, dl);
    assert(s.draft().name == "New Acme");
    assert(s.is_dirty());
    assert(ui.needs_redraw);
    kui_ui::advance_test_clock(0.18);
    sg_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Unsaved changes"));

    // Press Return inside single-line name editor -> commits save!
    kui_ui::press_key(ui, "Return");
    sg_frame(s, ui, dl);
    assert(!s.is_dirty());
    assert(s.workspace().name == "New Acme");
    kui_ui::advance_test_clock(0.18);
    sg_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Changes saved"));

    // Populate exact 2,000-char context, verify counter and valid state
    let ctx_2000 = repeat_ascii('x', 2000);
    s.set_draft_fields("New Acme", "acme", ctx_2000);
    sg_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "2,000 / 2,000"));
    assert(!kui_ui::drawlist_has_text(dl, "over the 2,000-character limit"));

    // Type 1 more character into focused LongEditor -> reaches 2,001 chars and blocks Save!
    let prev_events = s.events().len;
    ui.set_focus(s.context_ed.id, false);
    kui_ui::type_text(ui, "!");
    sg_frame(s, ui, dl);
    assert(kui::utf8_char_count(s.draft().context) == 2001);
    assert(kui_ui::drawlist_has_text(dl, "2,001 / 2,000"));
    assert(kui_ui::drawlist_has_text(dl, "Company context is over the 2,000-character limit."));

    // Clicking Save button while over limit is blocked
    kui_ui::advance_test_clock(0.30);
    sg_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_settings_general::key(base, "save-btn")));
    sg_frame(s, ui, dl);
    assert(s.is_dirty());
    assert(s.events().len == prev_events);

    // Pressing Cmd+S while over limit is also blocked
    kui_ui::press_key(ui, "s", false, false, true);
    sg_frame(s, ui, dl);
    assert(s.is_dirty());
    assert(s.events().len == prev_events);

    // Backspace returns to 2,000 chars; Cmd+Return (command_submit: true) saves!
    ui.set_focus(s.context_ed.id, false);
    kui_ui::press_key(ui, "Backspace");
    sg_frame(s, ui, dl);
    assert(kui::utf8_char_count(s.draft().context) == 2000);
    assert(kui_ui::drawlist_has_text(dl, "2,000 / 2,000"));

    kui_ui::press_key(ui, "Return", false, false, true);
    sg_frame(s, ui, dl);
    assert(!s.is_dirty());
    assert(kui::utf8_char_count(s.workspace().context) == 2000);
    assert(s.events().len == prev_events + 1);

    // Plain Return inside multiline LongEditor inserts newline without submitting
    s.set_draft_fields("New Acme", "acme", "Line 1");
    ui.set_focus(s.context_ed.id, false);
    kui_ui::press_key(ui, "Return");
    sg_frame(s, ui, dl);
    kui_ui::type_text(ui, "Line 2");
    sg_frame(s, ui, dl);
    assert(s.draft().context == "Line 1\nLine 2");
    assert(s.is_dirty());
}

// 4. Keyboard shortcuts: Cmd/Ctrl+S save & page-level Escape dismissing delete drawer
fn test_keyboard_shortcuts_cmd_s_and_escape() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_general::new("sg-keys");
    let base = kui_ui::eid_hash("sg-keys");
    sg_frame(s, ui, dl);

    // Cmd+S saves dirty changes even when no editor is focused
    s.set_draft_fields("Helios", "Helios Labs!", "B2B SaaS.");
    sg_frame(s, ui, dl);
    assert(s.is_dirty());
    kui_ui::press_key(ui, "s", false, false, true);
    sg_frame(s, ui, dl);
    assert(!s.is_dirty());
    assert(s.workspace().name == "Helios");
    assert(s.workspace().slug == "helios-labs");

    // Ctrl+S also saves
    s.set_draft_fields("Helios Ops", "helios-ops", "B2B SaaS.");
    kui_ui::press_key(ui, "s", false, true, false);
    sg_frame(s, ui, dl);
    assert(!s.is_dirty());
    assert(s.workspace().name == "Helios Ops");

    // Open delete drawer via button click; Escape dismisses even when delete_ed is NOT focused!
    assert(kui_ui::click_eid(ui, kui_settings_general::key(base, "delete-trigger")));
    sg_frame(s, ui, dl);
    assert(s.is_delete_open());
    assert(!ui.is_focused(s.delete_ed.id));
    kui_ui::advance_test_clock(0.30);
    sg_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Delete Helios Ops"));

    kui_ui::press_key(ui, "Escape");
    sg_frame(s, ui, dl);
    assert(!s.is_delete_open());

    // Open again, open AppShell ⌘K palette -> Escape closes ⌘K FIRST without closing delete drawer
    s.open_delete_confirm();
    sg_frame(s, ui, dl);
    kui_ui::press_key(ui, "k", false, false, true);
    sg_frame(s, ui, dl);
    assert(s.shell.cmd_open && s.is_delete_open());
    kui_ui::press_key(ui, "Escape");
    sg_frame(s, ui, dl);
    assert(!s.shell.cmd_open && s.is_delete_open());

    // Type matching workspace name in delete_ed and press Return -> confirms deletion!
    ui.set_focus(s.delete_ed.id, false);
    kui_ui::type_text(ui, "Helios Ops");
    sg_frame(s, ui, dl);
    assert(s.can_confirm_delete());
    kui_ui::press_key(ui, "Return");
    sg_frame(s, ui, dl);
    assert(!s.is_delete_open());
    kui_ui::advance_test_clock(0.18);
    sg_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Workspace scheduled for deletion"));
    let last_del = match s.events()[s.events().len - 1] {
        Delete => true,
        _ => false,
    };
    assert(last_del);
}

// 5. Context expand spring (84 <-> 184), icon cycle/remove, timed toast hover-pause/dismiss, reduced_motion
fn test_motion_springs_icon_cycle_toast_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 30.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_general::new("sg-motion");
    let base = kui_ui::eid_hash("sg-motion");
    let ctx_box_eid = kui_settings_general::key(base, "ctx-box");
    let expand_eid = kui_settings_general::key(base, "expand-context");
    let upload_eid = kui_settings_general::key(base, "upload-icon");
    let remove_eid = kui_settings_general::key(base, "remove-icon");
    let toast_eid = kui_settings_general::key(base, "toast");

    sg_frame(s, ui, dl);
    assert(abs(ui.bounds_of(ctx_box_eid).size.height - 84.0) < 0.5);

    // Click expand -> spring interpolates smoothly from 84.0 toward 184.0
    assert(kui_ui::click_eid(ui, expand_eid));
    sg_frame(s, ui, dl);
    assert(s.context_expanded);
    kui_ui::advance_test_clock(0.08);
    sg_frame(s, ui, dl);
    let mid_h = ui.bounds_of(ctx_box_eid).size.height;
    assert(mid_h > 86.0 && mid_h < 182.0);
    assert(ui.needs_redraw);

    kui_ui::advance_test_clock(0.55);
    sg_frame(s, ui, dl);
    assert(abs(ui.bounds_of(ctx_box_eid).size.height - 184.0) < 1.0);

    // Cycle all 4 icon presets via Upload button, then remove via X badge
    let expected: (const u8[:])[4] = ["indigo", "emerald", "amber", "violet"];
    for idx in 0..4 {
        assert(kui_ui::click_eid(ui, upload_eid));
        sg_frame(s, ui, dl);
        assert(s.workspace().has_icon && s.workspace().icon == expected[idx]);
        assert(has_node_eid(ui, remove_eid));
    }
    kui_ui::advance_test_clock(0.18);
    sg_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Workspace icon updated"));

    // Hover toast -> pauses auto-dismiss past 2.60s!
    kui_ui::advance_test_clock(0.20);
    sg_frame(s, ui, dl);
    assert(kui_ui::hover_eid(ui, toast_eid));
    sg_frame(s, ui, dl);
    kui_ui::advance_test_clock(3.0);
    sg_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Workspace icon updated"));

    // Unhover and advance past 2.60s -> toast auto-dismisses
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 10.0, y: 10.0, .. }, "");
    sg_frame(s, ui, dl);
    kui_ui::advance_test_clock(2.8);
    sg_frame(s, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "Workspace icon updated"));

    // Click remove icon badge
    assert(kui_ui::click_eid(ui, remove_eid));
    sg_frame(s, ui, dl);
    assert(!s.workspace().has_icon);
    kui_ui::advance_test_clock(0.18);
    sg_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Workspace icon removed"));

    // Reduced motion snaps spring immediately (184 -> 84 in 1 frame)
    ui.reduced_motion = true;
    assert(kui_ui::click_eid(ui, expand_eid));
    sg_frame(s, ui, dl);
    assert(!s.context_expanded);
    assert(abs(ui.bounds_of(ctx_box_eid).size.height - 84.0) < 0.5);
}

// 6. Loading skeleton & standalone mode + custom builders
fn test_loading_skeleton_and_standalone_builders() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 40.0);
    defer kui_ui::set_test_clock(false);

    let custom_ws = kui_settings_general::workspace_new("Starlight", "starlight").with_icon("emerald");
    let custom_user = kui_settings_general::user_new("Jordan Lee", "jordan@starlight.dev");
    var s = kui_settings_general::new("sg-load")
        .with_workspace(custom_ws)
        .with_user(custom_user)
        .with_loading(true);
    let base = kui_ui::eid_hash("sg-load");

    // Loading state renders skeleton shimmer, hides form editors & dirty bar
    assert(s.is_loading());
    sg_frame(s, ui, dl);
    assert(has_node_eid(ui, kui_settings_general::key(base, "loading-skeleton")));
    assert(!has_node_eid(ui, s.name_ed.id));
    assert(kui_ui::drawlist_has_text(dl, "General"));
    assert(kui_ui::drawlist_has_text(dl, "Jordan Lee"));
    assert(ui.needs_redraw);

    // Reduced motion freezes loading shimmer
    ui.reduced_motion = true;
    sg_frame(s, ui, dl);
    assert(!ui.needs_redraw);
    ui.reduced_motion = false;

    // Runtime set_loading(false) switches to ready view with custom workspace values
    s.set_loading(false);
    assert(!s.is_loading());
    sg_frame(s, ui, dl);
    assert(!has_node_eid(ui, kui_settings_general::key(base, "loading-skeleton")));
    assert(has_node_eid(ui, s.name_ed.id));
    assert(kui_ui::drawlist_has_text(dl, "Starlight"));
    assert(kui_ui::drawlist_has_text(dl, "starlight"));

    // Standalone mode omits AppShell sidebar chrome
    var st_alone = kui_settings_general::new("sg-alone").with_standalone(true);
    sg_frame(st_alone, ui, dl, 900.0, 700.0);
    assert(kui_ui::drawlist_has_text(dl, "Workspace icon"));
    assert(!kui_ui::drawlist_has_text(dl, "Personal"));
    assert(!kui_ui::drawlist_has_text(dl, "Notifications"));
}

// 7. AppShell Settings preset, desktop/mobile responsive stacking, Chinese i18n, and preview_slot isolation
fn test_appshell_responsive_stacking_i18n_and_session_isolation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 50.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_general::new("settings-general");
    let base = kui_ui::eid_hash("settings-general");
    let shell_base = kui_settings_general::key(base, "shell");

    // --- Desktop 1280x760 ---
    sg_frame(s, ui, dl, 1280.0, 760.0);
    sg_frame(s, ui, dl, 1280.0, 760.0);

    // Settings sidebar preset: < Settings back, Personal (4) + Workspace (5, General active), Search, Alex Morgan
    assert(kui_ui::drawlist_has_text(dl, "Settings"));
    assert(kui_ui::drawlist_has_text(dl, "Search..."));
    assert(kui_ui::drawlist_has_text(dl, "Personal"));
    assert(kui_ui::drawlist_has_text(dl, "Profile"));
    assert(kui_ui::drawlist_has_text(dl, "Preferences"));
    assert(kui_ui::drawlist_has_text(dl, "Notifications"));
    assert(kui_ui::drawlist_has_text(dl, "Privacy"));
    assert(kui_ui::drawlist_has_text(dl, "Workspace"));
    assert(kui_ui::drawlist_has_text(dl, "General"));
    assert(kui_ui::drawlist_has_text(dl, "Members"));
    assert(kui_ui::drawlist_has_text(dl, "Models"));
    assert(kui_ui::drawlist_has_text(dl, "Security"));
    assert(kui_ui::drawlist_has_text(dl, "Billing"));
    assert(kui_ui::drawlist_has_text(dl, "Alex Morgan"));
    assert(s.shell.active_nav == 4);

    // Clicking `< Settings` back button emits Navigate("Back to app")
    assert(kui_ui::click_eid(ui, kui_settings_general::key(shell_base, "back-btn")));
    sg_frame(s, ui, dl, 1280.0, 760.0);
    let back_ok = match s.events()[s.events().len - 1] {
        Navigate nv => nv.label == "Back to app",
        _ => false,
    };
    assert(back_ok);

    // Clicking `Members` (nav index 5) emits Navigate("Members")
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(shell_base, 100 + 5)));
    sg_frame(s, ui, dl, 1280.0, 760.0);
    let nav_ok = match s.events()[s.events().len - 1] {
        Navigate nv => nv.label == "Members",
        _ => false,
    };
    assert(nav_ok);

    // Desktop layout: workspace-card horizontally centered with max_w 760; name-box sits on right at 260px width
    let page_b = ui.bounds_of(kui_settings_general::key(base, "page-root"));
    let ws_card_b = ui.bounds_of(kui_settings_general::key(base, "workspace-card"));
    let name_box_b = ui.bounds_of(kui_settings_general::key(base, "name-box"));
    assert(ws_card_b.size.width <= 760.5 && ws_card_b.size.width >= 700.0);
    let left_gap = ws_card_b.origin.x - page_b.origin.x;
    let right_gap = (page_b.origin.x + page_b.size.width) - (ws_card_b.origin.x + ws_card_b.size.width);
    assert(abs(left_gap - right_gap) < 2.0);
    assert(abs(name_box_b.size.width - 260.0) < 1.0);
    assert(name_box_b.origin.x > ws_card_b.origin.x + 300.0);

    // Input hover border elevates from resting border to p.line_strong
    let p_light = kui::pro_palette();
    assert(kui_ui::hover_eid(ui, kui_settings_general::key(base, "name-box")));
    sg_frame(s, ui, dl, 1280.0, 760.0);
    var found_hover_bdr = false;
    for q in dl.quads {
        if abs(q.rect.origin.x - name_box_b.origin.x) < 1.0
            && abs(q.rect.origin.y - name_box_b.origin.y) < 1.0
            && abs(q.rect.size.width - name_box_b.size.width) < 1.0
            && kui_ui::hsla_eq(q.border_color, p_light.line_strong)
        {
            found_hover_bdr = true;
            break;
        }
    }
    assert(found_hover_bdr);

    // Container-measured narrow breakpoint: standalone inside 500px pane on 1280px window stacks vertically!
    var embedded = kui_settings_general::new("sg-embed").with_standalone(true);
    let emb_base = kui_ui::eid_hash("sg-embed");
    for _ in 0..2 {
        ui.begin_frame(1280.0, 760.0);
        let emb_el = embedded.render(ui);
        let root = kui_ui::div(ui).size_full().flex_row()
            .child(kui_ui::div(ui).w(500.0).h_full().flex_none().child(emb_el));
        kui_ui::finish_frame(ui, dl, root.idx);
        ui.clear_events();
    }
    assert(embedded.page_width < 600.0);
    let emb_card = ui.bounds_of(kui_settings_general::key(emb_base, "workspace-card"));
    let emb_name = ui.bounds_of(kui_settings_general::key(emb_base, "name-box"));
    assert(emb_name.size.width >= emb_card.size.width - 36.0);

    // Dark mode renders cleanly without layout regressions
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui);
    sg_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "General"));
    assert(kui_ui::drawlist_has_text(dl, "Company context"));
    kui::reset_theme();
    kui::sync_theme_to_ui(ui);

    // --- Mobile 390x760 ---
    sg_frame(s, ui, dl, 390.0, 760.0);
    sg_frame(s, ui, dl, 390.0, 760.0);
    assert(!has_node_eid(ui, kui_settings_general::key(shell_base, "side-pane")));
    assert(has_node_eid(ui, kui_settings_general::key(shell_base, "mobile-open")));

    // Mobile stacks rows vertically with full-width inputs inside the card
    let m_card_b = ui.bounds_of(kui_settings_general::key(base, "workspace-card"));
    let m_name_b = ui.bounds_of(kui_settings_general::key(base, "name-box"));
    let m_row_b = ui.bounds_of(kui_settings_general::key(base, "row-name"));
    assert(m_name_b.size.width >= m_card_b.size.width - 36.0); // full width minus horizontal row padding
    assert(m_name_b.origin.y > m_row_b.origin.y + 36.0);       // stacked below row title + subtitle
    assert(m_card_b.origin.x >= 0.0 && m_card_b.origin.x + m_card_b.size.width <= 390.0);

    // Opening mobile drawer reveals Settings sidebar; Escape closes it
    assert(kui_ui::click_eid(ui, kui_settings_general::key(shell_base, "mobile-open")));
    sg_frame(s, ui, dl, 390.0, 760.0);
    kui_ui::advance_test_clock(0.30);
    sg_frame(s, ui, dl, 390.0, 760.0);
    assert(s.shell.mobile_side_open);
    assert(kui_ui::drawlist_has_text(dl, "Personal"));
    kui_ui::press_key(ui, "Escape");
    sg_frame(s, ui, dl, 390.0, 760.0);
    assert(!s.shell.mobile_side_open);

    // --- Chinese localization ---
    ui.chinese = true;
    sg_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "常规"));
    assert(kui_ui::drawlist_has_text(dl, "工作区图标"));
    assert(kui_ui::drawlist_has_text(dl, "公司背景"));
    assert(kui_ui::drawlist_has_text(dl, "危险操作"));
    assert(kui_ui::drawlist_has_text(dl, "删除工作区"));
    assert(kui_ui::drawlist_has_text(dl, "个人"));
    assert(kui_ui::drawlist_has_text(dl, "工作区"));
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

    // Mutate slot 0: open delete drawer + edit name
    assert(kui_ui::click_eid(ui0, kui_settings_general::key(base, "delete-trigger")));
    demo_frame(ui0, dl, 1280.0, 760.0);
    ui0.set_focus(kui_settings_general::key(base, "name-editor"), false);
    kui_ui::type_text(ui0, "X");
    demo_frame(ui0, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.20);
    demo_frame(ui0, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "AcmeX"));
    assert(kui_ui::drawlist_has_text(dl, "Unsaved changes"));
    assert(kui_ui::drawlist_has_text(dl, "to confirm"));

    // Slot 1 remains completely untouched
    demo_frame(ui1, dl, 1280.0, 760.0);
    assert(!kui_ui::drawlist_has_text(dl, "AcmeX"));
    assert(!kui_ui::drawlist_has_text(dl, "Unsaved changes"));
    assert(!kui_ui::drawlist_has_text(dl, "to confirm"));
}
