// Comprehensive parity tests for KUI Pro `integration-picker` (IntegrationPicker):
//   1. Port of Rust unit test 1: `partitions_connected_and_available_services_cleanly`
//      + ZH defaults, Google Calendar app_mark, ConnectionTarget title/subtitle, PickerService builders
//   2. Port of Rust unit test 2: `toggles_workspace_and_personal_scopes_independently`
//      + `toggle_selected_primary`, typed `IntegrationPickerEvent` payloads
//   3. Native K keyboard navigation & shortcuts (`"Up"`, `"Down"`, `"Left"`, `"Return"`, `"Escape"`, `Cmd+/`)
//      + real `input_line` typing, filtering, cursor left without Back, Escape clear vs Closed
//   4. Pointer interactions: Back & Explore button clicks (events + toast feedback), left-list row clicks,
//      same-frame Workspace/Personal switch & Connect/Disconnect button toggles (zero 1-frame stale bugs,
//      zero switch double-flip, zero duplicate visible switch labels)
//   5. Custom services count (dynamic footer count NOT hardcoded 10!), dynamic capabilities list (3+ items),
//      `with_app_name`, `with_selected`, `with_back_button`, and ZH language sync preserving connection states
//   6. `loading` shimmer skeleton (RAF gated on `!reduced`), `empty` state (EN/ZH), and reduced motion quietness
//   7. Motion primitives: concentric rings + 2.8s pulse (measured banner width, respects `rm`),
//      gliding `pro_pill_indicator`, `pro_view_transition`, `pro_check_draw`, `pro_swap_label`
//   8. Responsive layout: Desktop 1280 (`max_w 660`, `h 396`, left `236`, banner + caps + hints),
//      boxed narrow container (`< 560` -> stacked via `bounds_of`), Mobile 390 (`h 520`, `max_h 180`,
//      no banner/caps/hints, zero overflow), Google Calendar full-color artwork, and `demo(ui)` session isolation.

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.integration_picker;

fn ip_frame(
    ip: kui_integration_picker::IntegrationPicker&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 800.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = ip.render(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn ip_boxed_frame(
    ip: kui_integration_picker::IntegrationPicker&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    box_w: f32,
    vp_w: f32 = 1280.0,
    vp_h: f32 = 800.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(vp_w, vp_h);
    let el = ip.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_start()
        .child(kui_ui::div(ui).w(box_w).flex_col().child(el));
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn demo_frame(
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 800.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_integration_picker::demo(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn push_key(ui: kui_ui::Ui&, key_name: const u8[:], meta: bool = false, ctrl: bool = false) {
    ui.push_event_key(
        kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, meta: meta, ctrl: ctrl, .. },
        key_name,
    );
}

fn push_text(ui: kui_ui::Ui&, text: const u8[:]) {
    var i: i64 = 0;
    while i < text.len {
        ui.push_event_key(
            kui_ui::UiEvent { kind: kui_ui::UiEventKind.TextInput, codepoint: text[i], .. },
            "",
        );
        i += 1;
    }
}

fn has_node_eid(ui: const kui_ui::Ui&, id: u64) -> bool {
    var i: i64 = 0;
    while i < ui.nodes.len {
        if ui.nodes[i].eid == id { return true; }
        i += 1;
    }
    false
}

fn find_node_idx(ui: const kui_ui::Ui&, id: u64) -> i64 {
    var i: i64 = 0;
    while i < ui.nodes.len {
        if ui.nodes[i].eid == id { return i; }
        i += 1;
    }
    -1
}

fn count_drawlist_exact_text(dl: const kui_ui::DrawList&, exact: const u8[:]) -> i64 {
    var count: i64 = 0;
    var i: i64 = 0;
    while i < dl.texts.len {
        let cmd = dl.texts[i];
        if dl.text_slice(cmd) == exact { count += 1; }
        i += 1;
    }
    count
}

// 1. Direct port of Rust `partitions_connected_and_available_services_cleanly`
//    + ZH defaults, Google Calendar app_mark, ConnectionTarget & PickerService builders
fn test_partitions_connected_and_available_services_cleanly() {
    let services = kui_integration_picker::default_picker_services(false);
    assert(services.len == 10);

    let conn, avail = kui_integration_picker::partition_services(services, "");
    assert(conn.len == 3);
    assert(avail.len == 7);
    assert(services[conn[0]].id == "linear");
    assert(services[conn[1]].id == "slack");
    assert(services[conn[2]].id == "github");

    let conn_q, avail_q = kui_integration_picker::partition_services(services, "payments");
    assert(conn_q.len == 0);
    assert(avail_q.len == 1);
    assert(services[avail_q[0]].id == "stripe");

    // Case-insensitive + whitespace-trimmed domain/description match
    let conn_dom, avail_dom = kui_integration_picker::partition_services(services, "  CALENDAR.GOOGLE.COM ");
    assert(conn_dom.len == 0);
    assert(avail_dom.len == 1);
    assert(services[avail_dom[0]].id == "google-calendar");
    assert(services[avail_dom[0]].app_mark == "google calendar");

    // Chinese defaults also have 10 services (3 connected, 7 available)
    let zh_services = kui_integration_picker::default_picker_services(true);
    assert(zh_services.len == 10);
    let zh_conn, zh_avail = kui_integration_picker::partition_services(zh_services, "");
    assert(zh_conn.len == 3);
    assert(zh_avail.len == 7);
    assert(zh_services[7].app_mark == "google calendar");

    // ConnectionTarget localized title & subtitle
    var ui = kui_ui::Ui { .. };
    ui.chinese = false;
    assert(kui_integration_picker::ConnectionTarget.Workspace.title(ui) == "Workspace");
    assert(kui_integration_picker::ConnectionTarget.Workspace.subtitle(ui) == "Shared with workspace");
    assert(kui_integration_picker::ConnectionTarget.Personal.title(ui) == "Personal");
    assert(kui_integration_picker::ConnectionTarget.Personal.subtitle(ui) == "Only visible to you");
    ui.chinese = true;
    assert(kui_integration_picker::ConnectionTarget.Workspace.title(ui) == "团队工作区");
    assert(kui_integration_picker::ConnectionTarget.Workspace.subtitle(ui) == "全员共享授权");
    assert(kui_integration_picker::ConnectionTarget.Personal.title(ui) == "个人账号");
    assert(kui_integration_picker::ConnectionTarget.Personal.subtitle(ui) == "仅对你本人可见");

    // PickerService builders with dynamic capabilities list (3 items)
    let custom_caps: (const u8[:])[3] = [
        "Stream warehouse metrics",
        "Auto-reconcile billing runs",
        "Trigger incident webhooks",
    ];
    let svc = kui_integration_picker::picker_service_new(
        "snowflake",
        "Snowflake",
        "snowflake.com",
        "Data warehouse",
        "Query curated analytical views inside agent threads.",
    )
    .with_app_mark("supabase")
    .with_scopes("warehouse:query", "views:read")
    .with_capabilities(custom_caps)
    .with_connections(false, true);
    assert(svc.id == "snowflake");
    assert(svc.app_mark == "supabase");
    assert(svc.workspace_scopes == "warehouse:query");
    assert(svc.personal_scopes == "views:read");
    assert(svc.capabilities.len == 3);
    assert(svc.capabilities[2] == "Trigger incident webhooks");
    assert(!svc.workspace_connected);
    assert(svc.personal_connected);
    assert(svc.is_connected());
}

// 2. Direct port of Rust `toggles_workspace_and_personal_scopes_independently`
//    + `toggle_selected_primary` & typed event payloads
fn test_toggles_workspace_and_personal_scopes_independently() {
    var ip = kui_integration_picker::new("ip-test");
    assert(ip.connected_count() == 3);
    assert(ip.selected_id() == "linear");

    ip.toggle_target("notion", kui_integration_picker::ConnectionTarget.Personal);
    assert(ip.connected_count() == 4);

    let svcs = ip.services();
    var found_notion = false;
    var i: i64 = 0;
    while i < svcs.len {
        if svcs[i].id == "notion" {
            found_notion = true;
            assert(!svcs[i].workspace_connected);
            assert(svcs[i].personal_connected);
            assert(svcs[i].is_connected());
        }
        i += 1;
    }
    assert(found_notion);

    // Typed ConnectionToggled event payload verified
    let evs = ip.events();
    assert(evs.len == 1);
    let ev_ok = match evs[0] {
        ConnectionToggled ev => ev.id == "notion"
            && ev.target == kui_integration_picker::ConnectionTarget.Personal
            && ev.connected,
        _ => false,
    };
    assert(ev_ok);

    // toggle_selected_primary disconnects BOTH workspace & personal on Linear (4 -> 3)
    ip.clear_events();
    ip.toggle_selected_primary();
    assert(ip.connected_count() == 3);
    assert(!ip.services()[0].workspace_connected);
    assert(!ip.services()[0].personal_connected);
    assert(!ip.services()[0].is_connected());
    assert(ip.events().len == 1);
    let disconn_ok = match ip.events()[0] {
        ConnectionToggled ev => ev.id == "linear"
            && ev.target == kui_integration_picker::ConnectionTarget.Workspace
            && !ev.connected,
        _ => false,
    };
    assert(disconn_ok);

    // toggle_selected_primary again reconnects Workspace (3 -> 4)
    ip.toggle_selected_primary();
    assert(ip.connected_count() == 4);
    assert(ip.services()[0].workspace_connected);
    assert(!ip.services()[0].personal_connected);
}

// 3. Native K keyboard shortcuts: Up, Down, Left, Return, Escape, Cmd+/, and real input_line typing
fn test_native_keyboard_shortcuts_and_search_input() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var ip = kui_integration_picker::new("ip-kbd");
    let base = kui_integration_picker::root_eid("ip-kbd");
    let se = kui_integration_picker::search_eid(base);

    ip_frame(ip, ui, dl);
    assert(ip.selected_id() == "linear");
    assert(kui_ui::drawlist_has_text(dl, "Kense + Linear"));
    assert(kui_ui::drawlist_has_text(dl, "3 of 10 connected"));

    // Native "Down" moves selection Linear -> Slack and updates right pane on SAME frame
    ip.clear_events();
    push_key(ui, "Down");
    ip_frame(ip, ui, dl);
    assert(ip.selected_id() == "slack");
    assert(kui_ui::drawlist_has_text(dl, "Kense + Slack"));
    assert(ip.events().len == 1);
    let sel_slack = match ip.events()[0] {
        Selected ev => ev.id == "slack",
        _ => false,
    };
    assert(sel_slack);

    // Native "Up" moves Slack -> Linear, then wraps Linear -> Supabase (last visible item)
    push_key(ui, "Up");
    ip_frame(ip, ui, dl);
    assert(ip.selected_id() == "linear");

    push_key(ui, "Up");
    ip_frame(ip, ui, dl);
    assert(ip.selected_id() == "supabase");
    assert(kui_ui::drawlist_has_text(dl, "Kense + Supabase"));

    // Native "Return" connects Supabase on the SAME frame (3 -> 4 of 10 connected)
    ip.clear_events();
    push_key(ui, "Return");
    ip_frame(ip, ui, dl);
    assert(ip.connected_count() == 4);
    assert(kui_ui::drawlist_has_text(dl, "4 of 10 connected"));
    assert(kui_ui::drawlist_has_text(dl, "Active"));

    // Native "Left" with empty query and show_back == true emits Back + feedback toast
    ip.clear_events();
    push_key(ui, "Left");
    ip_frame(ip, ui, dl);
    var got_back = false;
    if ip.events().len == 1 {
        match ip.events()[0] {
            Back => { got_back = true; },
            _ => {},
        }
    }
    assert(got_back);
    assert(kui_ui::drawlist_has_text(dl, "Returned to command menu"));

    // Cmd+/ focuses search_eid
    push_key(ui, "/", true, false);
    ip_frame(ip, ui, dl);
    assert(ui.is_focused(se));

    // Typing "payments" filters to Stripe and auto-selects Stripe on SAME frame
    push_text(ui, "payments");
    ip_frame(ip, ui, dl);
    assert(ip.query() == "payments");
    assert(ip.selected_id() == "stripe");
    assert(kui_ui::drawlist_has_text(dl, "Kense + Stripe"));
    assert(!kui_ui::drawlist_has_text(dl, "Slack"));

    // Native "Left" while query is NON-empty moves caret left, does NOT emit Back!
    ip.clear_events();
    let cur_before = ip.editor.cursor;
    push_key(ui, "Left");
    ip_frame(ip, ui, dl);
    assert(ip.editor.cursor == cur_before - 1);
    assert(ip.events().len == 0);

    // Native "Return" while focused in search editor connects Stripe on SAME frame (4 -> 5)
    ip.clear_events();
    push_key(ui, "Return");
    ip_frame(ip, ui, dl);
    assert(ip.connected_count() == 5);
    assert(kui_ui::drawlist_has_text(dl, "5 of 10 connected"));

    // Native "Escape" when query is non-empty clears search and restores all 10 services on SAME frame!
    ip.clear_events();
    push_key(ui, "Escape");
    ip_frame(ip, ui, dl);
    assert(ip.query().len == 0);
    assert(kui_ui::drawlist_has_text(dl, "Linear"));
    assert(kui_ui::drawlist_has_text(dl, "Slack"));
    assert(ip.events().len == 0); // did NOT emit Closed while clearing query

    // Second "Escape" when query IS empty emits Closed!
    push_key(ui, "Escape");
    ip_frame(ip, ui, dl);
    var got_closed = false;
    if ip.events().len == 1 {
        match ip.events()[0] {
            Closed => { got_closed = true; },
            _ => {},
        }
    }
    assert(got_closed);

    // "Left" does NOT emit Back when show_back == false
    var ip_noback = kui_integration_picker::new("ip-noback").with_back_button(false);
    ip_frame(ip_noback, ui, dl);
    ip_noback.clear_events();
    push_key(ui, "Left");
    ip_frame(ip_noback, ui, dl);
    assert(ip_noback.events().len == 0);
}

// 4. Back & Explore button clicks + same-frame switch & Connect/Disconnect toggles
fn test_button_clicks_and_same_frame_switch_toggles() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 2.0);
    defer kui_ui::set_test_clock(false);

    var ip = kui_integration_picker::new("ip-clicks");
    let base = kui_integration_picker::root_eid("ip-clicks");

    ip_frame(ip, ui, dl);
    ip_frame(ip, ui, dl);

    // Verify ZERO duplicate visible switch labels inside scope tiles ("Workspace" / "Personal" once each!)
    assert(count_drawlist_exact_text(dl, "Workspace") == 1);
    assert(count_drawlist_exact_text(dl, "Personal") == 1);
    assert(count_drawlist_exact_text(dl, "Workspace Linear") == 0);
    assert(count_drawlist_exact_text(dl, "Personal Linear") == 0);

    // Click Back button -> emits Back + toast feedback on SAME frame
    ip.clear_events();
    assert(kui_ui::click_eid(ui, kui_integration_picker::back_eid(base)));
    ip_frame(ip, ui, dl);
    var back_ev = false;
    if ip.events().len == 1 {
        match ip.events()[0] {
            Back => { back_ev = true; },
            _ => {},
        }
    }
    assert(back_ev);
    assert(kui_ui::drawlist_has_text(dl, "Returned to command menu"));

    // Click Explore button on Linear -> emits Explore { id: "linear" } + toast feedback on SAME frame
    ip.clear_events();
    assert(kui_ui::click_eid(ui, kui_integration_picker::explore_eid(base, "linear")));
    ip_frame(ip, ui, dl);
    assert(ip.events().len == 1);
    let explore_ev = match ip.events()[0] {
        Explore ev => ev.id == "linear",
        _ => false,
    };
    assert(explore_ev);
    assert(kui_ui::drawlist_has_text(dl, "Opening Linear integration"));

    // Click Notion row in left pane -> selects Notion on SAME frame
    ip.clear_events();
    assert(kui_ui::click_eid(ui, kui_integration_picker::row_eid(base, "notion")));
    ip_frame(ip, ui, dl);
    assert(ip.selected_id() == "notion");
    assert(kui_ui::drawlist_has_text(dl, "Kense + Notion"));
    assert(!kui_ui::drawlist_has_text(dl, "Active"));
    assert(count_drawlist_exact_text(dl, "Not connected") == 2);

    // Click Workspace monochrome switch on Notion -> connects on SAME frame (ZERO 1-frame stale bug & ZERO double-flip!)
    ip.clear_events();
    let notion_ws_sw = kui_integration_picker::switch_eid("ip-clicks", "notion", kui_integration_picker::ConnectionTarget.Workspace);
    assert(kui_ui::click_eid(ui, notion_ws_sw));
    ip_frame(ip, ui, dl);
    assert(ip.connected_count() == 4);
    assert(kui_ui::drawlist_has_text(dl, "4 of 10 connected"));
    assert(kui_ui::drawlist_has_text(dl, "Active"));
    assert(count_drawlist_exact_text(dl, "Connected") == 1);
    assert(count_drawlist_exact_text(dl, "Not connected") == 1);
    assert(count_drawlist_exact_text(dl, "Disconnect") == 1);
    assert(count_drawlist_exact_text(dl, "Connect") == 1);
    // Verify switch node's checked semantic state is true on the VERY SAME frame (not double-flipped!)
    let sw_idx = find_node_idx(ui, notion_ws_sw);
    assert(sw_idx >= 0 && ui.nodes[sw_idx].style.checked);

    // Click Personal "Connect" action button on Notion -> connects Personal on SAME frame
    let notion_ps_act = kui_integration_picker::tile_action_eid(base, "notion", kui_integration_picker::ConnectionTarget.Personal);
    assert(kui_ui::click_eid(ui, notion_ps_act));
    ip_frame(ip, ui, dl);
    assert(count_drawlist_exact_text(dl, "Connected") == 2);
    assert(count_drawlist_exact_text(dl, "Disconnect") == 2);
    assert(ip.connected_count() == 4);
}

// 5. Custom services count (NOT hardcoded 10!), dynamic capabilities, builders & ZH language sync
fn test_custom_services_builders_and_language_sync() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    let caps3: (const u8[:])[3] = [
        "Capability Alpha",
        "Capability Beta",
        "Capability Gamma",
    ];
    let custom_svcs: kui_integration_picker::PickerService[3] = [
        kui_integration_picker::picker_service_new("svc-a", "Alpha", "alpha.dev", "CI", "Alpha builds.")
            .with_connections(true, false),
        kui_integration_picker::picker_service_new("svc-b", "Beta", "beta.dev", "Docs", "Beta knowledge base.")
            .with_scopes("docs:read", "notes:write")
            .with_capabilities(caps3),
        kui_integration_picker::picker_service_new("svc-c", "Gamma", "gamma.dev", "Analytics", "Gamma charts."),
    ];

    var ip = kui_integration_picker::new("ip-custom")
        .with_app_name("Acme")
        .with_services(custom_svcs)
        .with_selected("svc-b")
        .with_back_button(false);
    let base = kui_integration_picker::root_eid("ip-custom");

    ip_frame(ip, ui, dl);
    assert(ip.services().len == 3);
    assert(ip.connected_count() == 1);
    assert(ip.selected_id() == "svc-b");
    assert(kui_ui::drawlist_has_text(dl, "Acme + Beta"));
    assert(kui_ui::drawlist_has_text(dl, "1 of 3 connected"));
    assert(!kui_ui::drawlist_has_text(dl, "of 10"));
    assert(kui_ui::drawlist_has_text(dl, "Capability Alpha"));
    assert(kui_ui::drawlist_has_text(dl, "Capability Beta"));
    assert(kui_ui::drawlist_has_text(dl, "Capability Gamma"));
    assert(!has_node_eid(ui, kui_integration_picker::back_eid(base)));

    // Switching to ZH keeps custom services untouched while localizing chrome/footer count
    ui.chinese = true;
    ip_frame(ip, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Acme + Beta"));
    assert(kui_ui::drawlist_has_text(dl, "已连接 1 / 3 项"));

    // Default picker switches to ZH while preserving live connection mutations
    ui.chinese = false;
    var ip_def = kui_integration_picker::new("ip-i18n");
    ip_def.toggle_target("stripe", kui_integration_picker::ConnectionTarget.Workspace);
    assert(ip_def.connected_count() == 4);
    ui.chinese = true;
    ip_frame(ip_def, ui, dl);
    assert(ip_def.connected_count() == 4);
    assert(kui_ui::drawlist_has_text(dl, "已连接 4 / 10 项"));
    assert(kui_ui::drawlist_has_text(dl, "团队工作区"));
    assert(kui_ui::drawlist_has_text(dl, "个人账号"));
}

// 6. Loading skeleton shimmer, empty state & reduced motion quietness
fn test_loading_empty_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    // Loading state with motion enabled -> requests animation frame for shimmer sweep
    var ip_load = kui_integration_picker::new("ip-load").with_loading(true);
    ui.reduced_motion = false;
    ip_frame(ip_load, ui, dl);
    ip_frame(ip_load, ui, dl);
    assert(ui.needs_redraw);
    assert(!kui_ui::drawlist_has_text(dl, "Kense + Linear"));

    // Loading state under reduced motion -> NO RAF after initial bounds settle
    ui.reduced_motion = true;
    ip_frame(ip_load, ui, dl);
    assert(!ui.needs_redraw);

    // Empty state EN & ZH
    var ip_empty = kui_integration_picker::new("ip-empty").with_empty(true);
    ui.chinese = false;
    ip_frame(ip_empty, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "No integrations available"));
    ui.chinese = true;
    ip_frame(ip_empty, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "暂无可用集成"));

    // Active connected service under reduced motion -> settled frame has needs_redraw == false
    ui.chinese = false;
    var ip_rm = kui_integration_picker::new("ip-rm");
    ui.reduced_motion = true;
    ip_frame(ip_rm, ui, dl);
    ip_frame(ip_rm, ui, dl); // bounds settled
    assert(!ui.needs_redraw);

    // Global disabled_motion also suppresses pulse & transition RAF
    ui.reduced_motion = false;
    kui::theme_global_mut().reduced_motion = true;
    defer { kui::theme_global_mut().reduced_motion = false; }
    ip_frame(ip_rm, ui, dl);
    assert(!ui.needs_redraw);
}

// 7. Motion primitives: concentric pulse, gliding pro_pill_indicator, pro_view_transition, check_draw, swap_label
fn test_motion_primitives_and_pulse_canvas() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var ip = kui_integration_picker::new("ip-motion");
    let base = kui_integration_picker::root_eid("ip-motion");

    // Frame 1 + 2: settle layout bounds (including banner_eid & pill surface)
    ip_frame(ip, ui, dl);
    ip_frame(ip, ui, dl);
    assert(ui.bounds_of(kui_integration_picker::banner_eid(base)).size.width > 300.0);
    // Linear is connected and motion is enabled -> 2.8s pulse keeps requesting RAF
    assert(ui.needs_redraw);
    let verts_with_pulse = ui.custom_verts.len;

    // Compare custom vertices with reduced motion (no 4th pulsing ring!)
    ui.reduced_motion = true;
    ip_frame(ip, ui, dl);
    let verts_no_pulse = ui.custom_verts.len;
    assert(verts_with_pulse > verts_no_pulse);

    // Switch to Notion (disconnected) with motion enabled -> transitions animate then settle to quiet!
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 2.0);
    assert(kui_ui::click_eid(ui, kui_integration_picker::row_eid(base, "notion")));
    ip_frame(ip, ui, dl);
    assert(ui.needs_redraw); // pro_pill_indicator + pro_view_transition animating!

    // Mid-transition at +0.05s: detail view transition still active
    kui_ui::advance_test_clock(0.05);
    ip_frame(ip, ui, dl);
    assert(ui.needs_redraw);

    // Settle after +1.0s: disconnected service has no pulse, pill & view transition finished -> quiet!
    kui_ui::advance_test_clock(1.0);
    ip_frame(ip, ui, dl);
    assert(!ui.needs_redraw);

    // Toggle Workspace ON on Notion -> triggers spring tile, check_draw, swap_label, and active pulse!
    let ws_sw = kui_integration_picker::switch_eid("ip-motion", "notion", kui_integration_picker::ConnectionTarget.Workspace);
    assert(kui_ui::click_eid(ui, ws_sw));
    ip_frame(ip, ui, dl);
    assert(ui.needs_redraw);
    assert(ip.connected_count() == 4);
}

// 8. Desktop 1280, Narrow Boxed Container, Mobile 390, Google Calendar artwork & Demo Session Isolation
fn test_responsive_layout_gcal_artwork_and_demo_isolation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var ip = kui_integration_picker::new("ip-resp");
    let base = kui_integration_picker::root_eid("ip-resp");

    // A. Desktop 1280x800
    ip_frame(ip, ui, dl, 1280.0, 800.0);
    ip_frame(ip, ui, dl, 1280.0, 800.0);
    let desk_card = ui.bounds_of(kui_integration_picker::card_eid(base));
    let desk_left = ui.bounds_of(kui_integration_picker::list_scroll_eid(base));
    assert(abs(desk_card.size.width - 660.0) < 1.0);
    assert(abs(desk_left.size.width - 236.0) < 1.0);
    assert(abs(desk_left.size.height - 396.0) < 1.0);
    assert(has_node_eid(ui, kui_integration_picker::banner_eid(base)));
    assert(kui_ui::drawlist_has_text(dl, "⌘/"));
    assert(kui_ui::drawlist_has_text(dl, "to move"));
    assert(kui_ui::drawlist_has_text(dl, "to switch"));
    assert(kui_ui::drawlist_has_text(dl, "Create prioritized issues directly from threads"));

    // B. Boxed narrow container (500px < 560px inside 1280px viewport) -> measures via bounds_of & stacks!
    ip_boxed_frame(ip, ui, dl, 500.0, 1280.0, 800.0);
    ip_boxed_frame(ip, ui, dl, 500.0, 1280.0, 800.0);
    let box_card = ui.bounds_of(kui_integration_picker::card_eid(base));
    assert(box_card.size.width < 560.0);
    assert(!has_node_eid(ui, kui_integration_picker::banner_eid(base)));
    assert(!kui_ui::drawlist_has_text(dl, "to move"));

    // C. Mobile 390x844 (dark mode matching b6_integration_picker_rust_mob.png)
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui);
    ip_frame(ip, ui, dl, 390.0, 844.0);
    ip_frame(ip, ui, dl, 390.0, 844.0);
    let mob_card = ui.bounds_of(kui_integration_picker::card_eid(base));
    let mob_left = ui.bounds_of(kui_integration_picker::list_scroll_eid(base));
    assert(mob_card.size.width <= 362.5 && mob_card.size.width >= 350.0);
    assert(mob_card.origin.x + mob_card.size.width <= 390.5);
    assert(mob_left.size.height <= 180.5 && mob_left.size.height > 80.0);
    assert(!has_node_eid(ui, kui_integration_picker::banner_eid(base)));
    assert(!kui_ui::drawlist_has_text(dl, "⌘/"));
    assert(!kui_ui::drawlist_has_text(dl, "to move"));
    assert(!kui_ui::drawlist_has_text(dl, "Create prioritized issues directly from threads"));

    // D. Google Calendar full-color artwork (from pro_icons.k, NOT generic blue Calendar icon)
    kui::theme_global_mut().set_mode(kui::ThemeMode.Light);
    kui::sync_theme_to_ui(ui);
    let gcal_svg = kui::pro_app_artwork("google calendar");
    assert(gcal_svg.len > 200);
    var ip_gcal = kui_integration_picker::new("ip-gcal").with_selected("google-calendar");
    ip_frame(ip_gcal, ui, dl, 1280.0, 800.0);
    assert(kui_ui::drawlist_has_text(dl, "Kense + Google Calendar"));
    assert(kui_ui::drawlist_has_text(dl, "calendar.google.com"));

    // E. Demo session isolation across preview_slot 0 vs preview_slot 1 + unique per-slot editor IDs
    var ui_a = kui_ui::Ui { .. };
    var dl_a = kui_ui::DrawList { .. };
    kui::init(ui_a);
    ui_a.preview_slot = 0;
    ui_a.reduced_motion = true;

    var ui_b = kui_ui::Ui { .. };
    var dl_b = kui_ui::DrawList { .. };
    kui::init(ui_b);
    ui_b.preview_slot = 1;
    ui_b.reduced_motion = true;

    demo_frame(ui_a, dl_a);
    demo_frame(ui_b, dl_b);

    let base_a = kui_integration_picker::root_eid("integration-picker");
    let base_b = kui_integration_picker::root_eid("integration-picker-1");
    let ed_a = kui_integration_picker::search_eid(base_a);
    let ed_b = kui_integration_picker::search_eid(base_b);
    assert(ed_a != ed_b);
    assert(has_node_eid(ui_a, ed_a));
    assert(has_node_eid(ui_b, ed_b));

    // Mutate slot 0: select Stripe & connect Workspace -> slot 1 stays untouched at Linear (3 of 10)!
    assert(kui_ui::click_eid(ui_a, kui_integration_picker::row_eid(base_a, "stripe")));
    demo_frame(ui_a, dl_a);
    assert(kui_ui::click_eid(ui_a, kui_integration_picker::switch_eid("integration-picker", "stripe", kui_integration_picker::ConnectionTarget.Workspace)));
    demo_frame(ui_a, dl_a);
    assert(kui_ui::drawlist_has_text(dl_a, "Kense + Stripe"));
    assert(kui_ui::drawlist_has_text(dl_a, "4 of 10 connected"));

    demo_frame(ui_b, dl_b);
    assert(kui_ui::drawlist_has_text(dl_b, "Kense + Linear"));
    assert(kui_ui::drawlist_has_text(dl_b, "3 of 10 connected"));

    // Fresh Ui on slot 0 (preview replay) resets slot 0 cleanly via begin_demo
    var ui_fresh = kui_ui::Ui { .. };
    var dl_fresh = kui_ui::DrawList { .. };
    kui::init(ui_fresh);
    ui_fresh.preview_slot = 0;
    ui_fresh.reduced_motion = true;
    demo_frame(ui_fresh, dl_fresh);
    assert(kui_ui::drawlist_has_text(dl_fresh, "Kense + Linear"));
    assert(kui_ui::drawlist_has_text(dl_fresh, "3 of 10 connected"));

    kui::reset_theme();
}
