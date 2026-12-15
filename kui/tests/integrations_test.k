// Comprehensive parity tests for KUI Pro `integrations` (`IntegrationsScreen`):
//   1. Port of Rust unit test 1: `filter_by_status_and_search_query` (+ category slug, case-insensitive, whitespace)
//   2. Port of Rust unit test 2: `collapsed_section_summary_formatting` (+ 0/1/2/3+ dynamic edge cases)
//   3. Live persistent `search_ed` filtering, clear `x` button, and `"Show all integrations"` empty-filter reset CTA
//   4. Request popover (`Role.Dialog`, `w(276)`, `shadow_md()`, `pro_phase` + `pro_fold`, click-outside scrim,
//      empty-input rejection, `Return` submit, `Escape` dismiss, clears input & echoes `"Request submitted: ..."`)
//   5. Per-item isolated OAuth scopes, zero duplicate visible switch labels (`pro_switch_aria`), connection toggles
//      (row button vs inspector switch vs CTA), webhook `Ping`, and auto-expiring floating toast
//   6. Dynamic `"and N more"` `pro_fold` expansion & `"Show fewer"` collapse
//   7. Keyboard shortcuts (`/`, `Down`/`j`, `Up`/`k`, `Return`/`i`, `Space`, `Escape` chain, editor typing safety)
//   8. Loading skeletons (`loading` wins over `empty`), `"No integrations yet"` + `"Request integration"` empty CTA,
//      and all builders (`with_standalone`, `with_workspace`, `with_user`, `with_loading`, `with_empty`, `with_filter`, `with_items`)
//   9. Unboxed multicolor brand logos (Figma `38:57` viewBox, GitHub/Typeform dark borders)
//  10. AppShell Chat preset (`Integrations` active, `Projects`, `side_cards`, user footer), `340px` inset inspector,
//      breakpoints (`<860px` inspector collapse, `<700px` 1-col, `<680px` mobile drawer, `<560px` compact),
//      Chinese i18n, and `preview_slot` session isolation in `demo(ui)`.

import std;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.integrations;

fn int_frame(
    s: kui_integrations::IntegrationsScreen&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 860.0,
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
    h: f32 = 860.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_integrations::demo(ui);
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

fn find_node_eid(ui: const kui_ui::Ui&, id: u64) -> i64 {
    for i in 0..ui.nodes.len {
        if ui.nodes[i].eid == id { return i; }
    }
    -1
}

fn click_point(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: x, y: y, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: x, y: y, button: 1, clicks: 1, .. }, "");
}

// 1. Direct port of Rust unit test 1: `filter_by_status_and_search_query`
fn test_filter_by_status_and_search_query() {
    let items = kui_integrations::default_integrations();
    assert(items.len == 22);

    let connected = kui_integrations::filter_integrations(items, kui_integrations::IntegrationFilter.Connected, "");
    assert(connected.len == 1);
    assert(items[connected[0]].id == "slack");

    let available = kui_integrations::filter_integrations(items, kui_integrations::IntegrationFilter.Available, "");
    assert(available.len == 21);

    let pull_requests = kui_integrations::filter_integrations(items, kui_integrations::IntegrationFilter.All, "pull requests");
    assert(pull_requests.len == 1);
    assert(items[pull_requests[0]].id == "github");

    // Category slug search + case-insensitive + whitespace trimming
    let google_cat = kui_integrations::filter_integrations(items, kui_integrations::IntegrationFilter.All, "  GOOGLE ");
    assert(google_cat.len == 3);
    assert(items[google_cat[0]].id == "google-drive");
    assert(items[google_cat[1]].id == "google-calendar");
    assert(items[google_cat[2]].id == "google-analytics");

    let comm_cat = kui_integrations::filter_integrations(items, kui_integrations::IntegrationFilter.All, "communication");
    assert(comm_cat.len == 9);
}

// 2. Direct port of Rust unit test 2: `collapsed_section_summary_formatting`
fn test_collapsed_section_summary_formatting() {
    let items = kui_integrations::default_integrations();

    var popular_hidden: i64[..32] = [];
    var comm_hidden: i64[..32] = [];
    for i in 0..items.len {
        if items[i].category == kui_integrations::IntegrationCategory.Popular && items[i].collapsed_by_default {
            popular_hidden.push(i);
        }
        if items[i].category == kui_integrations::IntegrationCategory.Communication && items[i].collapsed_by_default {
            comm_hidden.push(i);
        }
    }
    assert(popular_hidden.len == 4);
    assert(comm_hidden.len == 3);

    assert(kui_integrations::format_more_label_for_indices(items, popular_hidden, "more") == "Stripe, Zapier and 2 more");
    assert(kui_integrations::format_more_label_for_indices(items, comm_hidden, "more") == "Mixpanel, Make and 1 more");

    // Direct `format_more_label` coverage for 0, 1, 2, 3, and 4 names
    let empty_names: (const u8[:])[0] = [];
    let one_name: (const u8[:])[1] = ["Stripe"];
    let two_names: (const u8[:])[2] = ["Stripe", "Zapier"];
    let three_names: (const u8[:])[3] = ["Mixpanel", "Make", "Miro"];
    let four_names: (const u8[:])[4] = ["Stripe", "Zapier", "Airtable", "Jira"];
    assert(kui_integrations::format_more_label(empty_names, "more") == "");
    assert(kui_integrations::format_more_label(one_name, "more") == "Stripe");
    assert(kui_integrations::format_more_label(two_names, "more") == "Stripe and Zapier");
    assert(kui_integrations::format_more_label(three_names, "more") == "Mixpanel, Make and 1 more");
    assert(kui_integrations::format_more_label(four_names, "more") == "Stripe, Zapier and 2 more");
}

// 3. Real persistent `search_ed`, clear `x`, filter tabs, and `"Show all integrations"` reset CTA
fn test_search_clear_and_reset_cta() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_integrations::new("int-search");
    let base = kui_ui::eid_hash("int-search");
    int_frame(s, ui, dl);
    int_frame(s, ui, dl);

    assert(kui_ui::drawlist_has_text(dl, "Integrations"));
    assert(kui_ui::drawlist_has_text(dl, "Slack"));
    assert(kui_ui::drawlist_has_text(dl, "Google Drive"));
    assert(!has_node_eid(ui, kui_integrations::key(base, "clear-search")));

    // Focus search box and type "pull requests" -> filters to GitHub only, shows clear-search X
    assert(kui_ui::click_eid(ui, kui_integrations::key(base, "search-box")));
    int_frame(s, ui, dl);
    assert(ui.is_focused(s.search_ed.id));

    kui_ui::type_text(ui, "pull requests");
    int_frame(s, ui, dl);
    assert(s.search_ed.value == "pull requests");
    assert(has_node_eid(ui, kui_integrations::key(base, "clear-search")));
    assert(has_node_eid(ui, kui_integrations::row_eid(base, "github")));
    assert(!has_node_eid(ui, kui_integrations::row_eid(base, "slack")));
    assert(!kui_ui::drawlist_has_text(dl, "Google"));

    // Clear search via `x` button restores all sections
    assert(kui_ui::click_eid(ui, kui_integrations::key(base, "clear-search")));
    int_frame(s, ui, dl);
    assert(s.search_ed.value == "");
    assert(!has_node_eid(ui, kui_integrations::key(base, "clear-search")));
    assert(has_node_eid(ui, kui_integrations::row_eid(base, "slack")));
    assert(kui_ui::drawlist_has_text(dl, "Google"));

    // Search for a collapsed-by-default item ("stripe") surfaces it immediately without needing expand!
    ui.set_focus(s.search_ed.id, false);
    kui_ui::type_text(ui, "stripe");
    int_frame(s, ui, dl);
    assert(has_node_eid(ui, kui_integrations::row_eid(base, "stripe")));

    // Switch to Connected filter while searching "stripe" -> zero matches -> `"Show all integrations"` CTA
    assert(kui_ui::click_eid(ui, kui_integrations::tab_eid(base, kui_integrations::IntegrationFilter.Connected)));
    int_frame(s, ui, dl);
    assert(s.filter() == kui_integrations::IntegrationFilter.Connected);
    assert(s.events().len == 1);
    let flt_ev_ok = match s.events()[0] {
        FilterChanged fc => fc.filter == kui_integrations::IntegrationFilter.Connected,
        _ => false,
    };
    assert(flt_ev_ok);
    assert(kui_ui::drawlist_has_text(dl, "No matching integrations"));
    assert(has_node_eid(ui, kui_integrations::key(base, "clear-empty-flt")));

    // Click `"Show all integrations"` resets both filter=All and search=""
    assert(kui_ui::click_eid(ui, kui_integrations::key(base, "clear-empty-flt")));
    int_frame(s, ui, dl);
    assert(s.filter() == kui_integrations::IntegrationFilter.All);
    assert(s.search_ed.value == "");
    assert(has_node_eid(ui, kui_integrations::row_eid(base, "slack")));
    assert(has_node_eid(ui, kui_integrations::row_eid(base, "notion")));
}

// 4. Request popover: Role.Dialog, w(276), shadow_md, click-outside scrim, empty validation, Return submit & Escape close
fn test_request_dialog_validation_submit_and_dismiss() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_integrations::new("int-req");
    let base = kui_ui::eid_hash("int-req");
    int_frame(s, ui, dl);

    // Open Request popover via `+ Request` button
    assert(kui_ui::click_eid(ui, kui_integrations::key(base, "req-btn")));
    int_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    int_frame(s, ui, dl);
    assert(s.request_open);
    assert(ui.is_focused(s.request_ed.id));

    let pop_idx = find_node_eid(ui, kui_integrations::key(base, "request-popover"));
    assert(pop_idx >= 0);
    assert(ui.nodes[pop_idx].style.role == kgpui::Role.Dialog);
    assert(ui.nodes[pop_idx].style.has_shadow);
    assert(abs(ui.bounds_of(kui_integrations::key(base, "request-popover")).size.width - 276.0) < 1.0);
    assert(has_node_eid(ui, kui_integrations::key(base, "req-scrim")));

    // Empty / whitespace submission is rejected (stays open, no event, no toast)
    kui_ui::type_text(ui, "   ");
    int_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_integrations::key(base, "req-submit")));
    int_frame(s, ui, dl);
    assert(s.request_open);
    assert(s.events().len == 0);
    assert(s.toast_msg.len == 0);

    // Clicking inside the dialog box (not on Cancel/Send) does NOT close via scrim
    let pop_b = ui.bounds_of(kui_integrations::key(base, "request-popover"));
    click_point(ui, pop_b.origin.x + 20.0, pop_b.origin.y + 18.0);
    int_frame(s, ui, dl);
    assert(s.request_open);

    // Clicking outside the dialog box (to the left of the right-aligned dialog) closes via scrim!
    click_point(ui, pop_b.origin.x - 40.0, pop_b.origin.y + 20.0);
    int_frame(s, ui, dl);
    assert(!s.request_open);
    // Scrim immediately stops intercepting clicks during close fade
    kui_ui::advance_test_clock(0.05);
    int_frame(s, ui, dl);
    assert(!has_node_eid(ui, kui_integrations::key(base, "req-scrim")));
    kui_ui::advance_test_clock(0.20);
    int_frame(s, ui, dl);

    // Re-open, type "Snowflake", submit via Return -> clears input, closes dialog, emits IntegrationRequested, echoes toast
    kui::set_text(s.request_ed, "");
    assert(kui_ui::click_eid(ui, kui_integrations::key(base, "req-btn")));
    int_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    int_frame(s, ui, dl);
    assert(s.request_open && ui.is_focused(s.request_ed.id));

    kui_ui::type_text(ui, "Snowflake");
    int_frame(s, ui, dl);
    assert(s.request_ed.value == "Snowflake");

    kui_ui::press_key(ui, "Return");
    int_frame(s, ui, dl);
    assert(!s.request_open);
    assert(s.request_ed.value == "");
    assert(s.toast_msg == "Request submitted: Snowflake");
    assert(s.events().len == 1);
    let req_ok = match s.events()[0] {
        IntegrationRequested r => r.request == "Snowflake",
        _ => false,
    };
    assert(req_ok);
    kui_ui::advance_test_clock(0.25);
    int_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Request submitted: Snowflake"));

    // Re-open and dismiss with Escape
    assert(kui_ui::click_eid(ui, kui_integrations::key(base, "req-btn")));
    int_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    int_frame(s, ui, dl);
    assert(s.request_open);
    kui_ui::press_key(ui, "Escape");
    int_frame(s, ui, dl);
    assert(!s.request_open);
}

// 5. Per-item isolated scopes, zero duplicate switch labels, connection toggles, webhook Ping, and timed toast expiry
fn test_per_item_scopes_zero_duplicate_switch_labels_and_inspector() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_integrations::new("int-insp");
    let base = kui_ui::eid_hash("int-insp");
    let shell_base = kui_integrations::key(base, "shell");
    int_frame(s, ui, dl);
    int_frame(s, ui, dl);

    // Clicking Notion's connect `+` button toggles connection WITHOUT opening inspector!
    assert(!s.items()[1].connected);
    assert(kui_ui::click_eid(ui, kui_integrations::conn_eid(base, "notion")));
    int_frame(s, ui, dl);
    assert(s.items()[1].connected);
    assert(s.selected_id.len == 0);
    assert(!s.shell().panel_open);
    assert(s.toast_msg == "Connected Notion");
    assert(s.events().len == 1);
    let tog_ok = match s.events()[0] {
        ConnectionToggled ct => ct.id == "notion" && ct.connected,
        _ => false,
    };
    assert(tog_ok);

    // Toast auto-expires cleanly after >2.60s
    kui_ui::advance_test_clock(2.70);
    int_frame(s, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "Connected Notion"));

    // Click Slack row -> opens 340px rounded inset inspector panel
    assert(kui_ui::click_eid(ui, kui_integrations::row_eid(base, "slack")));
    int_frame(s, ui, dl);
    assert(s.selected_id == "slack");
    assert(s.shell().panel_open);
    assert(s.events().len == 1);
    let sel_ok = match s.events()[0] {
        Selected sl => sl.id == "slack",
        _ => false,
    };
    assert(sel_ok);
    kui_ui::advance_test_clock(0.32);
    int_frame(s, ui, dl);

    assert(kui_ui::drawlist_has_text(dl, "channels:read"));
    assert(kui_ui::drawlist_has_text(dl, "chat:write"));
    assert(kui_ui::drawlist_has_text(dl, "commands"));
    assert(kui_ui::drawlist_has_text(dl, "3/3"));
    assert(kui_ui::drawlist_has_text(dl, "alex@acme.ai"));
    assert(kui_ui::drawlist_has_text(dl, "Synced 2m ago"));

    // CRITICAL: verify ZERO duplicate visible labels (`scope0`, `scope1`, `scope2`) on switches,
    // and verify switches have Role.Switch + proper accessible aria_label!
    assert(!kui_ui::drawlist_has_text(dl, "scope0"));
    assert(!kui_ui::drawlist_has_text(dl, "scope1"));
    assert(!kui_ui::drawlist_has_text(dl, "scope2"));
    let conn_sw_idx = find_node_eid(ui, kui_integrations::insp_switch_eid("int-insp", "slack"));
    assert(conn_sw_idx >= 0 && ui.nodes[conn_sw_idx].style.role == kgpui::Role.Switch);
    assert(ui.nodes[conn_sw_idx].child_count == 1); // ONLY knob child — no visible label text node!
    let sc0_idx = find_node_eid(ui, kui_integrations::scope_switch_eid("int-insp", "slack", 0));
    assert(sc0_idx >= 0 && ui.nodes[sc0_idx].style.role == kgpui::Role.Switch);
    assert(ui.nodes[sc0_idx].child_count == 1); // ONLY knob child — no visible "scope0" text node!
    assert(kui_ui::find_node_by_aria_label(ui, "Toggle Slack") == conn_sw_idx);
    assert(kui_ui::find_node_by_aria_label(ui, "Scope channels:read") == sc0_idx);

    // Toggle Slack scope 0 off -> Slack goes to 2/3 and emits ScopeToggled
    assert(kui_ui::click_eid(ui, kui_integrations::scope_switch_eid("int-insp", "slack", 0)));
    int_frame(s, ui, dl);
    assert(!s.items()[0].scopes[0].enabled);
    assert(s.items()[0].scopes[1].enabled);
    assert(s.items()[0].scopes[2].enabled);
    assert(kui_ui::drawlist_has_text(dl, "2/3"));
    assert(s.events().len == 1);
    let sc_ev_ok = match s.events()[0] {
        ScopeToggled st => st.id == "slack" && st.scope == "channels:read" && !st.enabled,
        _ => false,
    };
    assert(sc_ev_ok);

    // Switch inspector to Notion -> Notion scopes remain completely isolated at 3/3!
    assert(kui_ui::click_eid(ui, kui_integrations::row_eid(base, "notion")));
    int_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    int_frame(s, ui, dl);
    assert(s.selected_id == "notion");
    assert(s.items()[1].scopes[0].enabled && s.items()[1].scopes[1].enabled && s.items()[1].scopes[2].enabled);
    assert(kui_ui::drawlist_has_text(dl, "records:read"));
    assert(kui_ui::drawlist_has_text(dl, "3/3"));
    assert(!kui_ui::drawlist_has_text(dl, "scope0"));

    // Test Webhook Ping button emits WebhookTested and shows toast
    assert(kui_ui::click_eid(ui, kui_integrations::key(base, "test-webhook")));
    int_frame(s, ui, dl);
    assert(s.toast_msg == "Webhook ping 200 OK (42ms)");
    assert(s.events().len == 1);
    let wh_ok = match s.events()[0] {
        WebhookTested w => w.id == "notion",
        _ => false,
    };
    assert(wh_ok);
    kui_ui::advance_test_clock(0.25);
    int_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Webhook ping 200 OK (42ms)"));

    // Toggle Notion disconnected via inspector connection switch
    assert(kui_ui::click_eid(ui, kui_integrations::insp_switch_eid("int-insp", "notion")));
    int_frame(s, ui, dl);
    assert(!s.items()[1].connected);
    assert(kui_ui::drawlist_has_text(dl, "Authorize OAuth 2.0 access"));
    assert(kui_ui::drawlist_has_text(dl, "No active webhook deliveries"));

    // Re-connect Notion via primary inspector CTA button
    assert(kui_ui::click_eid(ui, kui_integrations::key(base, "insp-conn-action")));
    int_frame(s, ui, dl);
    assert(s.items()[1].connected);

    // Switch back to Slack -> Slack STILL remembers scope 0 = false (2/3)!
    assert(kui_ui::click_eid(ui, kui_integrations::row_eid(base, "slack")));
    int_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    int_frame(s, ui, dl);
    assert(!s.items()[0].scopes[0].enabled);
    assert(kui_ui::drawlist_has_text(dl, "2/3"));

    // Close inspector via AppShell `fold-panel` button clears selected_id
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(shell_base, "fold-panel")));
    int_frame(s, ui, dl);
    assert(s.selected_id.len == 0);
    assert(!s.shell().panel_open);
}

// 6. Dynamic `"and N more"` pro_fold expansion & `"Show fewer"` collapse
fn test_category_overflow_fold_expansion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 30.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_integrations::new("int-fold");
    let base = kui_ui::eid_hash("int-fold");
    int_frame(s, ui, dl, 1280.0, 1400.0);

    // Popular & Communication collapsed items hidden initially behind dynamic `"and N more"` summaries
    assert(kui_ui::drawlist_has_text(dl, "Stripe, Zapier and 2 more"));
    assert(kui_ui::drawlist_has_text(dl, "Mixpanel, Make and 1 more"));
    assert(!has_node_eid(ui, kui_integrations::row_eid(base, "stripe")));
    assert(!has_node_eid(ui, kui_integrations::row_eid(base, "jira")));
    assert(!has_node_eid(ui, kui_integrations::row_eid(base, "mixpanel")));

    // Click Popular `"Stripe, Zapier and 2 more"` -> unfolds all 4 hidden items & shows `"Show fewer"`
    assert(kui_ui::click_eid(ui, kui_integrations::key(base, "more-popular")));
    int_frame(s, ui, dl, 1280.0, 1400.0);
    kui_ui::advance_test_clock(0.30);
    int_frame(s, ui, dl, 1280.0, 1400.0);
    assert(s.expanded_categories[0]);
    assert(has_node_eid(ui, kui_integrations::row_eid(base, "stripe")));
    assert(has_node_eid(ui, kui_integrations::row_eid(base, "zapier")));
    assert(has_node_eid(ui, kui_integrations::row_eid(base, "airtable")));
    assert(has_node_eid(ui, kui_integrations::row_eid(base, "jira")));
    assert(has_node_eid(ui, kui_integrations::key(base, "less-popular")));
    assert(kui_ui::drawlist_has_text(dl, "Show fewer"));

    // Click Communication `"Mixpanel, Make and 1 more"` -> unfolds Mixpanel, Make, Miro
    assert(kui_ui::click_eid(ui, kui_integrations::key(base, "more-communication")));
    int_frame(s, ui, dl, 1280.0, 1400.0);
    kui_ui::advance_test_clock(0.30);
    int_frame(s, ui, dl, 1280.0, 1400.0);
    assert(s.expanded_categories[2]);
    assert(has_node_eid(ui, kui_integrations::row_eid(base, "mixpanel")));
    assert(has_node_eid(ui, kui_integrations::row_eid(base, "make")));
    assert(has_node_eid(ui, kui_integrations::row_eid(base, "miro")));

    // Click Popular `"Show fewer"` -> folds back and restores summary disclosure
    assert(kui_ui::click_eid(ui, kui_integrations::key(base, "less-popular")));
    int_frame(s, ui, dl, 1280.0, 1400.0);
    kui_ui::advance_test_clock(0.45);
    int_frame(s, ui, dl, 1280.0, 1400.0);
    assert(!s.expanded_categories[0]);
    assert(!has_node_eid(ui, kui_integrations::row_eid(base, "stripe")));
    assert(kui_ui::drawlist_has_text(dl, "Stripe, Zapier and 2 more"));
}

// 7. Keyboard shortcuts: `/`, `Down`/`j`, `Up`/`k`, `Return`/`i`, `Space`, `Escape` chain, editor typing safety
fn test_keyboard_shortcuts_and_editor_isolation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_integrations::new("int-keys");
    let base = kui_ui::eid_hash("int-keys");
    int_frame(s, ui, dl);
    assert(s.focused_idx == 0);

    // `j` and `Down` move `focused_idx` down; `k` and `Up` move up
    kui_ui::press_key(ui, "j");
    int_frame(s, ui, dl);
    assert(s.focused_idx == 1);

    kui_ui::press_key(ui, "Down");
    int_frame(s, ui, dl);
    assert(s.focused_idx == 2);

    kui_ui::press_key(ui, "k");
    int_frame(s, ui, dl);
    assert(s.focused_idx == 1);

    // `Space` toggles connection on focused item (Notion = idx 1) WITHOUT opening inspector!
    assert(!s.items()[1].connected);
    kui_ui::press_key(ui, "Space");
    int_frame(s, ui, dl);
    assert(s.items()[1].connected);
    assert(s.selected_id.len == 0);

    // `Return` opens inspector on focused item (Notion)
    kui_ui::press_key(ui, "Return");
    int_frame(s, ui, dl);
    assert(s.selected_id == "notion");
    assert(s.shell().panel_open);

    // `Up` moves back to Slack (idx 0), `i` switches inspector to Slack
    kui_ui::press_key(ui, "Up");
    int_frame(s, ui, dl);
    assert(s.focused_idx == 0);
    kui_ui::type_text(ui, "i");
    int_frame(s, ui, dl);
    assert(s.selected_id == "slack");

    // Open Request popover while inspector is open; Escape chain closes Request first, then Inspector!
    assert(kui_ui::click_eid(ui, kui_integrations::key(base, "req-btn")));
    int_frame(s, ui, dl);
    assert(s.request_open && s.selected_id == "slack");

    kui_ui::press_key(ui, "Escape");
    int_frame(s, ui, dl);
    assert(!s.request_open && s.selected_id == "slack");

    kui_ui::press_key(ui, "Escape");
    int_frame(s, ui, dl);
    assert(s.selected_id.len == 0 && !s.shell().panel_open);

    // `/` focuses search editor without inserting "/" into the query; typing "jira" does NOT trigger `j`/`i` shortcuts!
    kui_ui::press_key(ui, "/");
    int_frame(s, ui, dl);
    assert(ui.is_focused(s.search_ed.id));
    assert(s.search_ed.value == "");

    kui_ui::type_text(ui, "jira");
    int_frame(s, ui, dl);
    assert(s.search_ed.value == "jira");
    assert(s.selected_id.len == 0);
    assert(has_node_eid(ui, kui_integrations::row_eid(base, "jira")));
}

// 8. Loading & Empty states (`loading` wins over `empty`) + all public builders
fn test_loading_empty_states_and_builders() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    let custom_items: kui_integrations::IntegrationItem[2] = [
        kui_integrations::item_new("custom-a", "Acme CRM", "Sync customer records.", kui_integrations::IntegrationCategory.Popular)
            .with_verified(true)
            .with_connected(true)
            .with_account("ops@northwind.io")
            .with_sync_status("Synced 10s ago · 100%"),
        kui_integrations::item_new("custom-b", "Warehouse", "Export analytics tables.", kui_integrations::IntegrationCategory.Google),
    ];

    var s = kui_integrations::new("int-build")
        .with_workspace("Northwind")
        .with_user("Maya Lin", "maya@northwind.io")
        .with_items(custom_items)
        .with_loading(true)
        .with_empty(true);
    let base = kui_ui::eid_hash("int-build");
    assert(s.is_loading() && s.is_empty());
    assert(s.items().len == 2);

    // Loading wins over empty!
    int_frame(s, ui, dl);
    assert(has_node_eid(ui, kui_integrations::key(base, "loading-skeleton")));
    assert(!has_node_eid(ui, kui_integrations::key(base, "empty-state")));
    assert(kui_ui::drawlist_has_text(dl, "Northwind"));
    assert(kui_ui::drawlist_has_text(dl, "Maya Lin"));

    // Turn off loading -> empty state shows `"No integrations yet"` + `"Request integration"` CTA
    s.set_loading(false);
    int_frame(s, ui, dl);
    assert(!has_node_eid(ui, kui_integrations::key(base, "loading-skeleton")));
    assert(has_node_eid(ui, kui_integrations::key(base, "empty-state")));
    assert(kui_ui::drawlist_has_text(dl, "No integrations yet"));
    assert(kui_ui::drawlist_has_text(dl, "Request integration"));

    // Empty CTA opens Request popover and focuses request_ed
    assert(kui_ui::click_eid(ui, kui_integrations::key(base, "empty-req")));
    int_frame(s, ui, dl);
    assert(s.request_open && ui.is_focused(s.request_ed.id));
    kui_ui::press_key(ui, "Escape");
    int_frame(s, ui, dl);

    // Turn off empty -> renders custom items with custom account & sync_status in inspector
    s.set_empty(false);
    int_frame(s, ui, dl);
    assert(has_node_eid(ui, kui_integrations::row_eid(base, "custom-a")));
    assert(has_node_eid(ui, kui_integrations::row_eid(base, "custom-b")));
    assert(kui_ui::click_eid(ui, kui_integrations::row_eid(base, "custom-a")));
    int_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "ops@northwind.io"));
    assert(kui_ui::drawlist_has_text(dl, "Synced 10s ago · 100%"));

    // Standalone mode mounts page directly without AppShell sidebar
    var solo = kui_integrations::new("int-solo").with_standalone(true);
    let solo_shell = kui_integrations::key(kui_ui::eid_hash("int-solo"), "shell");
    int_frame(solo, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Integrations"));
    assert(!has_node_eid(ui, kui_ui::eid_child(solo_shell, "side-pane")));
}

// 9. Exact unboxed multicolor logos, Figma 38:57 viewBox, GitHub/Typeform dark borders
fn test_unboxed_logos_figma_aspect_and_dark_borders() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_mode(kui::theme_global_mut(), kui::ThemeMode.Dark);
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_integrations::new("int-logos").with_standalone(true);
    let base = kui_ui::eid_hash("int-logos");
    int_frame(s, ui, dl, 1024.0, 900.0);
    int_frame(s, ui, dl, 1024.0, 900.0);

    // Bare unboxed marks (Slack, Notion, Figma, HubSpot, Drive, Calendar, Analytics, Dropbox) have transparent bg & 0 border
    let bare_ids: (const u8[:])[8] = [
        "slack", "notion", "figma", "hubspot",
        "google-drive", "google-calendar", "google-analytics", "dropbox",
    ];
    for bi in 0..bare_ids.len {
        let r_idx = find_node_eid(ui, kui_integrations::row_eid(base, bare_ids[bi]));
        assert(r_idx >= 0);
        let logo_idx = ui.nodes[r_idx].first_child;
        assert(logo_idx >= 0);
        assert(ui.nodes[logo_idx].style.bg.is_transparent());
        assert(ui.nodes[logo_idx].style.border_widths.top == 0.0);
    }

    // Figma SVG carries explicit `viewBox="0 0 38 57"` so aspect ratio is preserved & centered
    let fig_r = find_node_eid(ui, kui_integrations::row_eid(base, "figma"));
    let fig_svg = ui.nodes[ui.nodes[fig_r].first_child].first_child;
    assert(fig_svg >= 0 && ui.nodes[fig_svg].payload == kui_ui::NodePayloadKind.Svg);
    let fig_data = ui.node_str(ui.nodes[fig_svg].data_offset, ui.nodes[fig_svg].data_len);
    assert(kui::contains_ci(fig_data, "viewBox=\"0 0 38 57\""));

    // GitHub and Typeform tiles render dark-mode `p.line_strong` borders
    let dark_bordered: (const u8[:])[2] = ["github", "typeform"];
    for di in 0..dark_bordered.len {
        let r_idx = find_node_eid(ui, kui_integrations::row_eid(base, dark_bordered[di]));
        assert(r_idx >= 0);
        let tile_idx = ui.nodes[r_idx].first_child;
        assert(tile_idx >= 0);
        assert(!ui.nodes[tile_idx].style.bg.is_transparent());
        assert(ui.nodes[tile_idx].style.border_widths.top >= 1.0);
    }

    kui::reset_theme();
}

// 10. Desktop/Medium/Mobile breakpoints, AppShell Chat preset, Chinese i18n, and `preview_slot` session isolation
fn test_breakpoints_app_shell_i18n_and_session_isolation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_integrations::new("int-resp");
    let base = kui_ui::eid_hash("int-resp");
    let shell_base = kui_integrations::key(base, "shell");

    // Desktop (1280x860): AppShell Chat preset with Projects + side_cards + Integrations active, 2-col grid (Slack & Notion share Y!)
    int_frame(s, ui, dl, 1280.0, 860.0);
    int_frame(s, ui, dl, 1280.0, 860.0);
    assert(s.shell().preset == kui::AppShellPreset.Chat);
    assert(s.shell().active_nav == 2);
    assert(kui_ui::drawlist_has_text(dl, "Projects"));
    assert(kui_ui::drawlist_has_text(dl, "Q3 Campaign"));
    assert(kui_ui::drawlist_has_text(dl, "Getting started"));
    assert(kui_ui::drawlist_has_text(dl, "Alex Morgan"));
    assert(has_node_eid(ui, kui_ui::eid_child(shell_base, "side-pane")));
    let sb_desktop = ui.bounds_of(kui_integrations::key(base, "search-box"));
    assert(abs(sb_desktop.size.width - 208.0) < 1.0);
    let slack_b = ui.bounds_of(kui_integrations::row_eid(base, "slack"));
    let notion_b = ui.bounds_of(kui_integrations::row_eid(base, "notion"));
    assert(abs(slack_b.origin.y - notion_b.origin.y) < 1.0);
    assert(notion_b.origin.x > slack_b.origin.x + 200.0);

    // Open inspector on Desktop -> inspector visible; shrink below 860px -> inspector collapses!
    assert(kui_ui::click_eid(ui, kui_integrations::row_eid(base, "slack")));
    int_frame(s, ui, dl, 1280.0, 860.0);
    assert(has_node_eid(ui, kui_ui::eid_child(shell_base, "custom-panel-scroll")));

    int_frame(s, ui, dl, 800.0, 860.0);
    int_frame(s, ui, dl, 800.0, 860.0);
    assert(!has_node_eid(ui, kui_ui::eid_child(shell_base, "custom-panel-scroll")));
    // At 800px with 272px sidebar, page_w ~518px < 700px -> single_col (Notion stacks below Slack!) and < 560px -> compact!
    let slack_med = ui.bounds_of(kui_integrations::row_eid(base, "slack"));
    let notion_med = ui.bounds_of(kui_integrations::row_eid(base, "notion"));
    assert(notion_med.origin.y > slack_med.origin.y + 40.0);

    // Mobile (390x844 < 680px & < 560px): sidebar hidden behind mobile-open drawer, compact search 164px, single column
    int_frame(s, ui, dl, 390.0, 844.0);
    int_frame(s, ui, dl, 390.0, 844.0);
    assert(!has_node_eid(ui, kui_ui::eid_child(shell_base, "side-pane")));
    assert(has_node_eid(ui, kui_ui::eid_child(shell_base, "mobile-open")));
    let sb_mob = ui.bounds_of(kui_integrations::key(base, "search-box"));
    assert(abs(sb_mob.size.width - 164.0) < 1.0);

    // Clicking mobile-open opens slide-out drawer
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(shell_base, "mobile-open")));
    int_frame(s, ui, dl, 390.0, 844.0);
    assert(s.shell().mobile_side_open);
    assert(has_node_eid(ui, kui_ui::eid_child(shell_base, "drawer-body")));

    // Clicking sidebar nav emits IntegrationsEvent.Navigate
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(shell_base, 100 + 1))); // Folders
    int_frame(s, ui, dl, 390.0, 844.0);
    assert(s.events().len == 1);
    let nav_ok = match s.events()[0] {
        Navigate nv => nv.label == "Folders",
        _ => false,
    };
    assert(nav_ok);

    // Chinese i18n check
    ui.chinese = true;
    int_frame(s, ui, dl, 1280.0, 860.0);
    assert(kui_ui::drawlist_has_text(dl, "集成"));
    assert(kui_ui::drawlist_has_text(dl, "申请集成"));
    assert(kui_ui::drawlist_has_text(dl, "常用推荐"));
    ui.chinese = false;

    // Session isolation across preview_slot 0 and 1 in `demo(ui)`
    var ui0 = kui_ui::Ui { reduced_motion: true, preview_slot: 0, .. };
    var ui1 = kui_ui::Ui { reduced_motion: true, preview_slot: 1, .. };
    var dl0 = kui_ui::DrawList { .. };
    var dl1 = kui_ui::DrawList { .. };
    kui::init(ui0);
    kui::init(ui1);

    let dbase = kui_ui::eid_hash("integrations");
    demo_frame(ui0, dl0);
    demo_frame(ui1, dl1);

    // Mutate slot 0: switch to Connected tab & open Slack inspector
    assert(kui_ui::click_eid(ui0, kui_integrations::tab_eid(dbase, kui_integrations::IntegrationFilter.Connected)));
    demo_frame(ui0, dl0);
    assert(!has_node_eid(ui0, kui_integrations::row_eid(dbase, "notion")));

    // Slot 1 remains untouched on All tab with Notion visible!
    demo_frame(ui1, dl1);
    assert(has_node_eid(ui1, kui_integrations::row_eid(dbase, "notion")));
}

fn main() {
    test_filter_by_status_and_search_query();
    test_collapsed_section_summary_formatting();
    test_search_clear_and_reset_cta();
    test_request_dialog_validation_submit_and_dismiss();
    test_per_item_scopes_zero_duplicate_switch_labels_and_inspector();
    test_category_overflow_fold_expansion();
    test_keyboard_shortcuts_and_editor_isolation();
    test_loading_empty_states_and_builders();
    test_unboxed_logos_figma_aspect_and_dark_borders();
    test_breakpoints_app_shell_i18n_and_session_isolation();
    print("integrations_test: all 10 tests passed\n");
}
