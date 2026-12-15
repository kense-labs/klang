// Comprehensive parity tests for KUI Pro shared shell infrastructure:
//   - pro_chrome.k (`pro_underline_indicator`, `pro_skeleton_bar_shimmer`)
//   - app_shell.k (Inset/Flat desktop & mobile, presets, back_label, unread dots, ⌘K live filter,
//     NewTab URL editor, work tabs, left/right drag resizers + double-click reset, 48px icon rail,
//     Getting Started fold + strikethrough, session-isolated demos, reduced motion)
//   - app_shell_flat.k (`app_shell_flat_with_preset`, `app_shell_flat_with_workspace`, `app_shell_flat_shell`)

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";

fn shell_frame(sh: kui::AppShell&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, w: f32 = 1280.0, h: f32 = 760.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui::app_shell_render(sh, ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn flat_frame(fsh: kui::AppShellFlat&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, w: f32 = 1280.0, h: f32 = 760.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui::app_shell_flat_render(fsh, ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn demo_frame(ui: kui_ui::Ui&, dl: kui_ui::DrawList&, flat: bool, w: f32 = 1280.0, h: f32 = 760.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui::app_shell_demo(ui, flat);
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

fn drag_between(ui: kui_ui::Ui&, x0: f32, y0: f32, x1: f32, y1: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x0, y: y0, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: x0, y: y0, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x1, y: y1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: x1, y: y1, button: 1, clicks: 1, .. }, "");
}

fn dblclick_eid(ui: kui_ui::Ui&, id: u64) -> bool {
    let b = ui.bounds_of(id);
    if b.size.width <= 0.0 && b.size.height <= 0.0 { return false; }
    let c = kui_ui::center(b);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: c.x, y: c.y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: c.x, y: c.y, button: 1, clicks: 2, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: c.x, y: c.y, button: 1, clicks: 2, .. }, "");
    true
}

fn click_point(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: x, y: y, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: x, y: y, button: 1, clicks: 1, .. }, "");
}

// 1. Inset & Flat layouts on Desktop (1280x760), Medium (<860px), and Mobile (390x760)
fn test_inset_and_flat_desktop_medium_and_mobile_drawer() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    // --- Inset Desktop (1280x760) ---
    var sh = kui::app_shell_new("inset-sh", kui::AppShellLayout.Inset);
    let base = kui_ui::eid_hash("inset-sh");
    assert(abs(sh.sidebar_width - 272.0) < 0.1 && abs(sh.panel_width - 360.0) < 0.1);

    shell_frame(sh, ui, dl, 1280.0, 760.0);
    shell_frame(sh, ui, dl, 1280.0, 760.0);
    assert(abs(ui.bounds_of(kui_ui::eid_child(base, "side-pane")).size.width - 272.0) < 0.5);
    assert(abs(ui.bounds_of(kui_ui::eid_child(base, "work-pane")).size.width - 360.0) < 0.5);
    assert(kui_ui::drawlist_has_text(dl, "Acme"));
    assert(kui_ui::drawlist_has_text(dl, "New chat"));
    assert(kui_ui::drawlist_has_text(dl, "Your page goes here"));
    assert(kui_ui::drawlist_has_text(dl, "New tab"));

    // --- Inset Medium (800x760 < 860): right work area collapses while inline sidebar remains ---
    shell_frame(sh, ui, dl, 800.0, 760.0);
    kui_ui::advance_test_clock(0.35);
    shell_frame(sh, ui, dl, 800.0, 760.0);
    assert(has_node_eid(ui, kui_ui::eid_child(base, "side-pane")));
    assert(!has_node_eid(ui, kui_ui::eid_child(base, "work-pane")));
    assert(!kui_ui::drawlist_has_text(dl, "Suggested"));

    // --- Inset Mobile (390x760 < 680): inline sidebar hidden, mobile-open opens drawer, Escape/scrim closes ---
    shell_frame(sh, ui, dl, 390.0, 760.0);
    assert(!has_node_eid(ui, kui_ui::eid_child(base, "side-pane")));
    assert(has_node_eid(ui, kui_ui::eid_child(base, "mobile-open")));
    assert(!sh.mobile_side_open);

    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "mobile-open")));
    shell_frame(sh, ui, dl, 390.0, 760.0);
    kui_ui::advance_test_clock(0.30);
    shell_frame(sh, ui, dl, 390.0, 760.0);
    assert(sh.mobile_side_open);
    assert(has_node_eid(ui, kui_ui::eid_child(base, "drawer-body")));
    assert(has_node_eid(ui, kui_ui::eid_child(base, "mobile-scrim")));
    assert(kui_ui::drawlist_has_text(dl, "Q3 Campaign"));

    // Clicking inside the drawer does not close it (only scrim / toggle / nav / Escape closes)
    let dr_b = ui.bounds_of(kui_ui::eid_child(base, "drawer-body"));
    click_point(ui, dr_b.origin.x + 80.0, dr_b.origin.y + 420.0);
    shell_frame(sh, ui, dl, 390.0, 760.0);
    assert(sh.mobile_side_open);

    // Escape closes mobile drawer
    kui_ui::press_key(ui, "Escape");
    shell_frame(sh, ui, dl, 390.0, 760.0);
    assert(!sh.mobile_side_open);
    // Mid-close fade: scrim backdrop is non-interactive (no eid) while drawer slides out
    kui_ui::advance_test_clock(0.06);
    shell_frame(sh, ui, dl, 390.0, 760.0);
    assert(!has_node_eid(ui, kui_ui::eid_child(base, "mobile-scrim")));

    // --- Flat Desktop (1280x760) & Mobile (390x760) ---
    var fsh = kui::app_shell_flat_new("flat-sh")
        .app_shell_flat_with_workspace("Kense");
    let fbase = kui_ui::eid_hash("flat-sh");

    flat_frame(fsh, ui, dl, 1280.0, 760.0);
    flat_frame(fsh, ui, dl, 1280.0, 760.0);
    assert(abs(ui.bounds_of(kui_ui::eid_child(fbase, "flat-top-bar")).size.height - 48.0) < 0.5);
    assert(abs(ui.bounds_of(kui_ui::eid_child(fbase, "flat-left-bar")).size.width - 272.0) < 0.5);
    assert(kui_ui::drawlist_has_text(dl, "Kense"));
    assert(has_node_eid(ui, kui_ui::eid_child(fbase, "work-pane")));

    // Verify accessible Share & More buttons in Flat 48px top bar
    let share_idx = kui_ui::find_node_by_aria_label(ui, "Share");
    let more_idx = kui_ui::find_node_by_aria_label(ui, "More");
    assert(share_idx >= 0 && ui.nodes[share_idx].eid == kui_ui::eid_child(fbase, "flat-share"));
    assert(ui.nodes[share_idx].style.role == kgpui::Role.Button && ui.nodes[share_idx].style.tab_index == 0);
    assert(more_idx >= 0 && ui.nodes[more_idx].eid == kui_ui::eid_child(fbase, "flat-more"));
    assert(ui.nodes[more_idx].style.role == kgpui::Role.Button && ui.nodes[more_idx].style.tab_index == 0);

    // Flat Mobile (390x760): top bar left cell collapses to 48px mobile toggle, work area hidden
    flat_frame(fsh, ui, dl, 390.0, 760.0);
    assert(abs(ui.bounds_of(kui_ui::eid_child(fbase, "flat-left-bar")).size.width - 48.0) < 0.5);
    assert(!has_node_eid(ui, kui_ui::eid_child(fbase, "work-pane")));
    assert(!has_node_eid(ui, kui_ui::eid_child(fbase, "side-pane")));
    assert(has_node_eid(ui, kui_ui::eid_child(fbase, "mobile-open")));

    // Clicking flat 48px mobile toggle opens the slide-out drawer!
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(fbase, "mobile-open")));
    flat_frame(fsh, ui, dl, 390.0, 760.0);
    kui_ui::advance_test_clock(0.30);
    flat_frame(fsh, ui, dl, 390.0, 760.0);
    assert(kui::app_shell_flat_shell(fsh).mobile_side_open);
    assert(has_node_eid(ui, kui_ui::eid_child(fbase, "drawer-body")));
    // Clicking mobile scrim closes the flat mobile drawer
    click_point(ui, 380.0, 400.0);
    flat_frame(fsh, ui, dl, 390.0, 760.0);
    assert(!kui::app_shell_flat_shell(fsh).mobile_side_open);
}

// 2. Settings preset (`← Settings` back_label emitting AppShellEvent.Back) & ShellNavItem.unread 6px blue dot
fn test_settings_preset_back_label_and_unread_dot() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    // Inset Settings preset
    var sh = kui::app_shell_new("set-inset").app_shell_with_preset(kui::AppShellPreset.Settings);
    let base = kui_ui::eid_hash("set-inset");
    assert(sh.back_label == "Settings" && !sh.side_cards && !sh.has_work_area && !sh.panel_open);

    shell_frame(sh, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Settings"));
    assert(kui_ui::drawlist_has_text(dl, "Personal"));
    assert(kui_ui::drawlist_has_text(dl, "Profile"));
    assert(has_node_eid(ui, kui_ui::eid_child(base, "back-btn")));
    assert(!has_node_eid(ui, kui_ui::eid_child(base, "ws-btn")));
    assert(!has_node_eid(ui, kui_ui::eid_child(base, "work-pane")));

    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "back-btn")));
    shell_frame(sh, ui, dl, 1280.0, 760.0);
    assert(sh.last_event == kui::AppShellEvent.Back);
    assert(sh.last_event_arg[..] == "Settings");

    // Flat Settings preset via app_shell_flat_with_preset applies preset fields while keeping Flat layout!
    var fsh = kui::app_shell_flat_new("set-flat").app_shell_flat_with_preset(kui::AppShellPreset.Settings);
    let fbase = kui_ui::eid_hash("set-flat");
    {
        let inner .= kui::app_shell_flat_shell(fsh);
        assert(inner.layout == kui::AppShellLayout.Flat);
        assert(inner.back_label == "Settings" && !inner.side_cards && !inner.has_work_area && !inner.panel_open);
    }
    flat_frame(fsh, ui, dl, 1280.0, 760.0);
    assert(has_node_eid(ui, kui_ui::eid_child(fbase, "back-btn")));
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(fbase, "back-btn")));
    flat_frame(fsh, ui, dl, 1280.0, 760.0);
    assert(kui::app_shell_flat_shell(fsh).last_event == kui::AppShellEvent.Back);

    // Custom bound ShellNavItem with unread: true renders a 6x6px p.blue dot
    var bsh = kui::app_shell_new("unread-sh").app_shell_with_work_area(false, false);
    let ubase = kui_ui::eid_hash("unread-sh");
    let items: kui::ShellNavItem[2] = [
        kui::ShellNavItem { id: "home", label: "Home", icon: kui::ProIcon.Home },
        kui::ShellNavItem { id: "alerts", label: "Alerts", icon: kui::ProIcon.Bell, unread: true },
    ];
    let groups: kui::ShellNavGroup[1] = [
        kui::ShellNavGroup { heading: "", start_idx: 0, count: 2 },
    ];
    ui.begin_frame(1280.0, 760.0);
    let page = kui_ui::div(ui).size_full();
    let el = bsh.app_shell_page(ui, page, true, ubase, "Acme", "Alex Morgan", "alex@acme.ai", items, groups);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();

    let dot_id = kui_ui::eid_index(ubase, 160 + 1);
    assert(!has_node_eid(ui, kui_ui::eid_index(ubase, 160 + 0)));
    assert(has_node_eid(ui, dot_id));
    let db = ui.bounds_of(dot_id);
    assert(abs(db.size.width - 6.0) < 0.1 && abs(db.size.height - 6.0) < 0.1);
    let p = kui::pro_palette();
    var found_blue_dot = false;
    for q in dl.quads {
        if abs(q.rect.origin.x - db.origin.x) < 0.5 && abs(q.rect.origin.y - db.origin.y) < 0.5
            && abs(q.rect.size.width - 6.0) < 0.5 && kui_ui::hsla_eq(q.fill, p.blue)
        {
            found_blue_dot = true;
            break;
        }
    }
    assert(found_blue_dot);
}

// 3. ⌘K Command Palette shortcut, live filtering via cmd_editor, inside-click not closing, Escape closing
fn test_command_palette_shortcut_live_filter_and_dismiss() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var sh = kui::app_shell_new("cmd-sh");
    let base = kui_ui::eid_hash("cmd-sh");
    shell_frame(sh, ui, dl);
    assert(!sh.cmd_open);

    // Cmd+K opens Command Palette and focuses cmd_editor
    kui_ui::press_key(ui, "k", false, false, true);
    shell_frame(sh, ui, dl);
    kui_ui::advance_test_clock(0.30);
    shell_frame(sh, ui, dl);
    assert(sh.cmd_open);
    assert(ui.is_focused(sh.cmd_editor.id));
    assert(has_node_eid(ui, kui_ui::eid_child(base, "cmd-card")));
    assert(has_node_eid(ui, kui_ui::eid_child(base, "cmd-backdrop")));

    // Type "brand" -> live filters down to only "Brand assets" (nav index 4)
    kui_ui::type_text(ui, "brand");
    shell_frame(sh, ui, dl);
    assert(sh.cmd_editor.value[..] == "brand");
    assert(has_node_eid(ui, kui_ui::eid_index(base, 350 + 4)));
    assert(!has_node_eid(ui, kui_ui::eid_index(base, 350 + 0)));
    assert(!has_node_eid(ui, kui_ui::eid_index(base, 350 + 3)));

    // Clicking inside the modal card (top-right ESC/header area) MUST NOT close the palette
    let card_b = ui.bounds_of(kui_ui::eid_child(base, "cmd-card"));
    click_point(ui, card_b.origin.x + card_b.size.width - 24.0, card_b.origin.y + 20.0);
    shell_frame(sh, ui, dl);
    assert(sh.cmd_open);

    // Escape closes Command Palette (and mid-close backdrop is non-interactive)
    kui_ui::press_key(ui, "Escape");
    shell_frame(sh, ui, dl);
    assert(!sh.cmd_open);
    kui_ui::advance_test_clock(0.05);
    shell_frame(sh, ui, dl);
    assert(!has_node_eid(ui, kui_ui::eid_child(base, "cmd-backdrop")));
    kui_ui::advance_test_clock(0.20);
    shell_frame(sh, ui, dl);

    // Ctrl+K also opens Command Palette; typing "hiring" + Return navigates & emits Navigate("Hiring")
    kui_ui::press_key(ui, "K", false, true, false);
    shell_frame(sh, ui, dl);
    kui_ui::advance_test_clock(0.30);
    shell_frame(sh, ui, dl);
    assert(sh.cmd_open && sh.cmd_editor.value.len == 0);
    kui_ui::type_text(ui, "hiring");
    shell_frame(sh, ui, dl);
    kui_ui::press_key(ui, "Return");
    shell_frame(sh, ui, dl);
    assert(!sh.cmd_open && sh.active_nav == 5);
    assert(sh.last_event == kui::AppShellEvent.Navigate && sh.last_event_arg[..] == "Hiring");

    // Backdrop click outside card closes Command Palette
    kui_ui::press_key(ui, "k", false, false, true);
    shell_frame(sh, ui, dl);
    kui_ui::advance_test_clock(0.30);
    shell_frame(sh, ui, dl);
    assert(sh.cmd_open);
    click_point(ui, 20.0, 20.0);
    shell_frame(sh, ui, dl);
    assert(!sh.cmd_open);
}

// 4. NewTab real url_editor, opening Terminal/Browser/Notes/Documents/Sheet tabs, switching & closing
fn test_work_area_url_editor_tabs_and_sheet_color() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var sh = kui::app_shell_new("work-sh");
    let base = kui_ui::eid_hash("work-sh");
    shell_frame(sh, ui, dl);
    shell_frame(sh, ui, dl);
    assert(sh.tab_count == 1 && sh.tab_slots[0] == 0);

    // Type custom URL in NewTab url_editor and press Return -> opens Browser tab with typed URL
    ui.set_focus(sh.url_editor.id, false);
    kui_ui::type_text(ui, "kui.dev/shell");
    shell_frame(sh, ui, dl);
    assert(sh.url_editor.value[..] == "kui.dev/shell");
    kui_ui::press_key(ui, "Return");
    shell_frame(sh, ui, dl);
    assert(sh.tab_count == 1 && sh.tab_slots[0] == 2);
    assert(sh.browser_url[..] == "https://kui.dev/shell");
    assert(sh.last_event == kui::AppShellEvent.OpenTool && sh.last_event_arg[..] == "browser");
    assert(kui_ui::drawlist_has_text(dl, "https://kui.dev/shell"));

    // Open New tab -> click Terminal
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "wtab-plus")));
    shell_frame(sh, ui, dl);
    assert(sh.tab_count == 2 && sh.active_tab == 1 && sh.tab_slots[1] == 0);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(base, 400)));
    shell_frame(sh, ui, dl);
    assert(sh.tab_slots[1] == 1 && sh.last_event == kui::AppShellEvent.OpenTool && sh.last_event_arg[..] == "terminal");
    assert(kui_ui::drawlist_has_text(dl, "$ cargo test -p kense-kui"));

    // Open New tab -> click Notes
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "wtab-plus")));
    shell_frame(sh, ui, dl);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(base, 402)));
    shell_frame(sh, ui, dl);
    assert(sh.tab_count == 3 && sh.tab_slots[2] == 3);
    assert(kui_ui::drawlist_has_text(dl, "Scratchpad"));

    // Open New tab -> click GEO Document
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "wtab-plus")));
    shell_frame(sh, ui, dl);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(base, 420)));
    shell_frame(sh, ui, dl);
    assert(sh.tab_count == 4 && sh.tab_slots[3] == 4);
    assert(kui_ui::drawlist_has_text(dl, "arxiv.org"));

    // Open New tab -> click Q3 launch budget Sheet & check Delta column uses p.text
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "wtab-plus")));
    shell_frame(sh, ui, dl);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(base, 423)));
    shell_frame(sh, ui, dl);
    assert(sh.tab_count == 5 && sh.tab_slots[4] == 7);
    assert(kui_ui::drawlist_has_text(dl, "sheets.google.com"));
    let p = kui::pro_palette();
    var delta_uses_text = false;
    for tc in dl.texts {
        if dl.text_slice(tc) == "-$1,350" {
            delta_uses_text = kui_ui::hsla_eq(tc.color, p.text);
        }
    }
    assert(delta_uses_text);

    // Switch back to tab 0 (Browser)
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(base, 300)));
    shell_frame(sh, ui, dl);
    assert(sh.active_tab == 0 && kui_ui::drawlist_has_text(dl, "https://kui.dev/shell"));

    // Close all 5 tabs -> closing final tab folds work area & emits PanelOpen("false")
    for _ in 0..5 {
        assert(kui_ui::click_eid(ui, kui_ui::eid_index(base, 320)));
        shell_frame(sh, ui, dl);
    }
    assert(!sh.panel_open && sh.tab_count == 1 && sh.tab_slots[0] == 0);
    assert(sh.last_event == kui::AppShellEvent.PanelOpen && sh.last_event_arg[..] == "false");

    // Reopen work area button restores panel_open
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "reopen-panel")));
    shell_frame(sh, ui, dl);
    assert(sh.panel_open && sh.last_event == kui::AppShellEvent.PanelOpen && sh.last_event_arg[..] == "true");
}

// 5. Left & right drag resizers + double-click reset + 48px icon rail + Getting Started fold & strikethrough + menus
fn test_resizers_rail_fold_strikethrough_and_menus() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var sh = kui::app_shell_new("resize-sh");
    let base = kui_ui::eid_hash("resize-sh");
    shell_frame(sh, ui, dl, 1280.0, 760.0);
    shell_frame(sh, ui, dl, 1280.0, 760.0);

    // Left resizer drag (+48px -> 320px) & double-click reset (272px)
    let left_h = kui_ui::eid_child(base, "side-size");
    let lb = ui.bounds_of(left_h);
    assert(abs(lb.size.width - 6.0) < 0.5);
    drag_between(ui, lb.origin.x + 3.0, 300.0, lb.origin.x + 51.0, 300.0);
    shell_frame(sh, ui, dl, 1280.0, 760.0);
    assert(abs(sh.sidebar_width - 320.0) < 1.0);
    assert(abs(ui.bounds_of(kui_ui::eid_child(base, "side-pane")).size.width - 320.0) < 1.0);
    assert(dblclick_eid(ui, left_h));
    shell_frame(sh, ui, dl, 1280.0, 760.0);
    assert(abs(sh.sidebar_width - 272.0) < 0.5);

    // Right resizer drag (-60px -> wider 420px) & double-click reset (360px)
    let right_h = kui_ui::eid_child(base, "panel-size");
    let rb = ui.bounds_of(right_h);
    assert(abs(rb.size.width - 6.0) < 0.5);
    drag_between(ui, rb.origin.x + 3.0, 300.0, rb.origin.x - 57.0, 300.0);
    shell_frame(sh, ui, dl, 1280.0, 760.0);
    assert(abs(sh.panel_width - 420.0) < 1.0);
    assert(abs(ui.bounds_of(kui_ui::eid_child(base, "work-pane")).size.width - 420.0) < 1.0);
    assert(dblclick_eid(ui, right_h));
    shell_frame(sh, ui, dl, 1280.0, 760.0);
    assert(abs(sh.panel_width - 360.0) < 0.5);

    // Collapsible 48px icon rail & expand back to 272px
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "toggle-side")));
    shell_frame(sh, ui, dl, 1280.0, 760.0);
    assert(sh.sidebar_collapsed && sh.last_event == kui::AppShellEvent.SidebarCollapsed);
    kui_ui::advance_test_clock(0.35);
    shell_frame(sh, ui, dl, 1280.0, 760.0);
    assert(abs(ui.bounds_of(kui_ui::eid_child(base, "side-pane")).size.width - 48.0) < 0.5);
    assert(has_node_eid(ui, kui_ui::eid_child(base, "expand-rail")));
    assert(!has_node_eid(ui, left_h));

    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "expand-rail")));
    shell_frame(sh, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.08);
    shell_frame(sh, ui, dl, 1280.0, 760.0);
    let mid_expand_w = ui.bounds_of(kui_ui::eid_child(base, "side-pane")).size.width;
    assert(mid_expand_w > 60.0 && mid_expand_w < 260.0);
    kui_ui::advance_test_clock(0.50);
    shell_frame(sh, ui, dl, 1280.0, 760.0);
    assert(!sh.sidebar_collapsed);
    assert(abs(ui.bounds_of(kui_ui::eid_child(base, "side-pane")).size.width - 272.0) < 0.5);

    // Getting Started fold animation + checked item strikethrough line
    assert(!sh.guide_open);
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "guide-head")));
    shell_frame(sh, ui, dl, 1280.0, 760.0);
    assert(sh.guide_open);
    kui_ui::advance_test_clock(0.06);
    shell_frame(sh, ui, dl, 1280.0, 760.0);
    let mid_fold_h = ui.bounds_of(kui_ui::eid_child(base, "guide-fold")).size.height;
    assert(mid_fold_h > 0.0);
    kui_ui::advance_test_clock(0.35);
    shell_frame(sh, ui, dl, 1280.0, 760.0);
    // Step 0 ("Create workspace") is checked initially -> has 1px strikethrough bar; Step 1 does not
    let strike0 = ui.bounds_of(kui_ui::eid_index(base, 210));
    assert(strike0.size.width > 40.0 && abs(strike0.size.height - 1.0) < 0.1);
    assert(!has_node_eid(ui, kui_ui::eid_index(base, 211)));
    // Toggle Step 1 -> 50% done & strike line appears on Step 1
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(base, 201)));
    shell_frame(sh, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "50% done ·"));
    assert(has_node_eid(ui, kui_ui::eid_index(base, 211)));

    // Workspace popover opens (230px wide) & Escape closes it
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "ws-btn")));
    shell_frame(sh, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.25);
    shell_frame(sh, ui, dl, 1280.0, 760.0);
    assert(sh.ws_menu_open);
    assert(abs(ui.bounds_of(kui_ui::eid_child(base, "ws-popover")).size.width - 230.0) < 0.5);
    kui_ui::press_key(ui, "Escape");
    shell_frame(sh, ui, dl, 1280.0, 760.0);
    assert(!sh.ws_menu_open);

    // User menu folds open & Escape closes it
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "user-btn")));
    shell_frame(sh, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.30);
    shell_frame(sh, ui, dl, 1280.0, 760.0);
    assert(sh.user_menu_open && has_node_eid(ui, kui_ui::eid_child(base, "um-fold")));
    kui_ui::press_key(ui, "Escape");
    shell_frame(sh, ui, dl, 1280.0, 760.0);
    assert(!sh.user_menu_open);
}

// 6. Session isolation across preview slots, reduced motion stability, and pro_chrome additions
fn test_session_isolation_reduced_motion_and_pro_chrome() {
    var ui_a = kui_ui::Ui { preview_slot: 0, .. };
    var ui_b = kui_ui::Ui { preview_slot: 1, .. };
    var dl_a = kui_ui::DrawList { .. };
    var dl_b = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui_a);
    kui::init(ui_b);
    ui_a.reduced_motion = true;
    ui_b.reduced_motion = true;

    let inset_base = kui_ui::eid_hash("app-shell");
    demo_frame(ui_a, dl_a, false, 1280.0, 760.0);
    demo_frame(ui_a, dl_a, false, 1280.0, 760.0);
    // Settled reduced-motion frame must not request infinite animation frames
    assert(!ui_a.needs_redraw);

    demo_frame(ui_b, dl_b, false, 1280.0, 760.0);
    demo_frame(ui_b, dl_b, false, 1280.0, 760.0);
    assert(!ui_b.needs_redraw);

    // Mutate session A (collapse sidebar + open Terminal tab + open ⌘K)
    assert(kui_ui::click_eid(ui_a, kui_ui::eid_child(inset_base, "toggle-side")));
    demo_frame(ui_a, dl_a, false, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui_a, kui_ui::eid_index(inset_base, 400)));
    demo_frame(ui_a, dl_a, false, 1280.0, 760.0);
    assert(abs(ui_a.bounds_of(kui_ui::eid_child(inset_base, "side-pane")).size.width - 48.0) < 0.5);
    assert(kui_ui::drawlist_has_text(dl_a, "$ cargo test -p kense-kui"));

    // Session B remains completely isolated (272px expanded sidebar, New tab still showing)
    demo_frame(ui_b, dl_b, false, 1280.0, 760.0);
    assert(abs(ui_b.bounds_of(kui_ui::eid_child(inset_base, "side-pane")).size.width - 272.0) < 0.5);
    assert(!kui_ui::drawlist_has_text(dl_b, "$ cargo test -p kense-kui"));
    assert(kui_ui::drawlist_has_text(dl_b, "Suggested"));

    // Flat demo session also settles cleanly under reduced motion
    var ui_f = kui_ui::Ui { preview_slot: 2, .. };
    var dl_f = kui_ui::DrawList { .. };
    kui::init(ui_f);
    ui_f.reduced_motion = true;
    demo_frame(ui_f, dl_f, true, 1280.0, 760.0);
    demo_frame(ui_f, dl_f, true, 1280.0, 760.0);
    assert(!ui_f.needs_redraw);

    // Verify pro_underline_indicator and pro_skeleton_bar_shimmer
    var ui_c = kui_ui::Ui { .. };
    var dl_c = kui_ui::DrawList { .. };
    kui::init(ui_c);
    let strip_id = kui_ui::eid_hash("tab-strip");
    let t0 = kui_ui::eid_hash("tab-0");
    let t1 = kui_ui::eid_hash("tab-1");
    let p = kui::pro_palette();

    // Frame 1 & 2 with reduced motion off: shimmer alpha matches 0.42 + 0.26 * abs(sin(0.25 * TAU)) = 0.68
    ui_c.reduced_motion = false;
    for step in 0..2 {
        ui_c.begin_frame(400.0, 120.0);
        let sel = if step == 0 { t0 } else { t1 };
        let tabs = kui_ui::div(ui_c)
            .id_u64(strip_id).relative().w(240.0).h(36.0).flex_row().items_center().gap(12.0)
            .child(kui::pro_underline_indicator(ui_c, strip_id, sel, 2.0, p.blue))
            .child(kui_ui::div(ui_c).id_u64(t0).w(60.0).h(36.0))
            .child(kui_ui::div(ui_c).id_u64(t1).w(80.0).h(36.0));
        let skel = kui::pro_skeleton_bar_shimmer(ui_c, 120.0, 14.0, 4.0, 0.25);
        let root = kui_ui::div(ui_c).size_full().flex_col().gap(8.0).child(tabs).child(skel);
        kui_ui::finish_frame(ui_c, dl_c, root.idx);
        ui_c.clear_events();
    }
    var found_uline = false;
    var found_shimmer_active = false;
    for q in dl_c.quads {
        if abs(q.rect.size.height - 2.0) < 0.1 && q.rect.size.width > 50.0 && kui_ui::hsla_eq(q.fill, p.blue) {
            found_uline = true;
        }
        if abs(q.rect.size.width - 120.0) < 0.5 && abs(q.rect.size.height - 14.0) < 0.5 {
            assert(abs(q.fill.a - p.chip_hover.opacity(0.68).a) < 0.01);
            found_shimmer_active = true;
        }
    }
    assert(found_uline && found_shimmer_active);

    // Under reduced motion, shimmer clamps to static 0.55 pulse
    ui_c.reduced_motion = true;
    ui_c.begin_frame(400.0, 120.0);
    let skel_rm = kui::pro_skeleton_bar_shimmer(ui_c, 120.0, 14.0, 4.0, 0.25);
    let root_rm = kui_ui::div(ui_c).size_full().child(skel_rm);
    kui_ui::finish_frame(ui_c, dl_c, root_rm.idx);
    var found_shimmer_rm = false;
    for q in dl_c.quads {
        if abs(q.rect.size.width - 120.0) < 0.5 && abs(q.rect.size.height - 14.0) < 0.5 {
            assert(abs(q.fill.a - p.chip_hover.opacity(0.55).a) < 0.01);
            found_shimmer_rm = true;
        }
    }
    assert(found_shimmer_rm);
}
