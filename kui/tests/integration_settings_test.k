// Comprehensive parity tests for KUI Pro `integration-settings` (IntegrationSettings):
//   1. Direct port of Rust unit test 1: `site_address_validator_accepts_domains_and_rejects_malformed_hosts`
//   2. Direct port of Rust unit test 2: `editing_fields_triggers_dirty_bar_validation_discard_and_save`
//      + Save re-masks API key + typed `IntegrationSettingsEvent` payloads
//   3. All 9 builders, all 13 domain methods, custom dynamic `time_zones` (> 9), deterministic key format
//   4. Visual layout & chrome parity (40x40 rounded(10) provider tile, 15px title, rounded(5) badge,
//      monochrome 34x20 switch with zero duplicate labels, 3 border_t_1 sections, unified h=36 API key bar,
//      Site address icon+text status & trailing 15px icon, full invalid hint)
//   5. Real `kui::input_line` editors (API key reveal/mask/save re-mask, URL https:///http:// live stripping,
//      trim on submit/blur, Escape revert), real clipboard copy, and Copy/Save-only toast (NO toast on Regenerate)
//   6. Floating Timezone popover ABOVE trigger (`bottom(58)`), zero layout shift, search `"Search time zones..."`,
//      `max_h(184)` scrollable list, Escape & outside-click dismissal, same-frame selection
//   7. Full `pro_chrome` motion (`pro_fold` master switch & new-key notice, `pro_presence` dirty bar,
//      popover presence, `pro_swap_label`, `pro_check_draw`) + reduced motion (ZERO RAF spin!)
//   8. Loading skeleton (40x40 avatar + 2-line header), Empty state inside card wrapper (`Connect Shopify store`),
//      Desktop 1280 / Mobile 390 / Boxed <420 container layout, Dark/Light & ZH i18n, and `demo(ui)` session isolation.

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.integration_settings;

fn is_frame(
    s: kui_integration_settings::IntegrationSettings&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = s.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn is_boxed_frame(
    s: kui_integration_settings::IntegrationSettings&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    box_w: f32,
    vp_w: f32 = 1280.0,
    vp_h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(vp_w, vp_h);
    let el = s.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_start()
        .child(kui_ui::div(ui).w(box_w).flex_col().child(el));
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
    let el = kui_integration_settings::demo(ui);
    let root = kui_ui::div(ui).size_full().flex_col().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn find_node_idx(ui: const kui_ui::Ui&, id: u64) -> i64 {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        if ui.nodes[idx].eid == id { return idx; }
        idx += 1;
    }
    -1
}

fn has_node_eid(ui: const kui_ui::Ui&, id: u64) -> bool {
    find_node_idx(ui, id) >= 0
}

fn click_eid(ui: kui_ui::Ui&, id: u64) {
    let b = ui.bounds_of(id);
    assert(b.size.width > 0.5 && b.size.height > 0.5);
    let cx = b.origin.x + b.size.width * 0.5;
    let cy = b.origin.y + b.size.height * 0.5;
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: cx, y: cy, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: cx, y: cy, button: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: cx, y: cy, button: 1, .. }, "");
}

fn click_xy(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: x, y: y, button: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: x, y: y, button: 1, .. }, "");
}

fn press_key(ui: kui_ui::Ui&, name: const u8[:], ctrl: bool = false, meta: bool = false) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, ctrl: ctrl, meta: meta, .. }, name);
}

fn type_ascii(ui: kui_ui::Ui&, text: const u8[:]) {
    var idx: i64 = 0;
    while idx < text.len {
        ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.TextInput, codepoint: text[idx], .. }, "");
        idx += 1;
    }
}

fn count_text_nodes_matching(ui: const kui_ui::Ui&, needle: const u8[:]) -> i64 {
    var hits: i64 = 0;
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        if ui.nodes[idx].payload == kui_ui::NodePayloadKind.Text && ui.nodes[idx].data_len > 0 {
            let txt = ui.node_str(ui.nodes[idx].data_offset, ui.nodes[idx].data_len);
            if txt == needle { hits += 1; }
        }
        idx += 1;
    }
    hits
}

fn has_svg_containing(ui: const kui_ui::Ui&, needle: const u8[:]) -> bool {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        if ui.nodes[idx].payload == kui_ui::NodePayloadKind.Svg && ui.nodes[idx].data_len > 0 {
            let frag = ui.node_str(ui.nodes[idx].data_offset, ui.nodes[idx].data_len);
            if find(frag, needle) >= 0 { return true; }
        }
        idx += 1;
    }
    false
}

// 1. Direct port of Rust unit test 1: `site_address_validator_accepts_domains_and_rejects_malformed_hosts`
fn test_site_address_validator() {
    assert(kui_integration_settings::is_valid_site_address("lumen-studio.com"));
    assert(kui_integration_settings::is_valid_site_address("https://shop.kense.dev/webhooks"));
    assert(kui_integration_settings::is_valid_site_address("http://api.kense.dev/v1/"));
    assert(kui_integration_settings::is_valid_site_address("  sub-1.example.co.uk  "));

    assert(!kui_integration_settings::is_valid_site_address(""));
    assert(!kui_integration_settings::is_valid_site_address("localhost"));
    assert(!kui_integration_settings::is_valid_site_address("bad domain.com"));
    assert(!kui_integration_settings::is_valid_site_address("-invalid.com"));
    assert(!kui_integration_settings::is_valid_site_address("invalid-.com"));
    assert(!kui_integration_settings::is_valid_site_address(".leading.com"));
    assert(!kui_integration_settings::is_valid_site_address("trailing.com."));
    assert(!kui_integration_settings::is_valid_site_address("double..dot.com"));
    assert(!kui_integration_settings::is_valid_site_address("host.123"));
    assert(!kui_integration_settings::is_valid_site_address("a.b"));
}

// 2. Direct port of Rust unit test 2: `editing_fields_triggers_dirty_bar_validation_discard_and_save`
//    + Save re-masks API key + typed IntegrationSettingsEvent payloads
fn test_editing_dirty_validation_discard_and_save() {
    kui_ui::set_test_clock(true, 2.0);
    defer kui_ui::set_test_clock(false);

    var card = kui_integration_settings::new("test-integration-settings");
    assert(!card.is_dirty());
    assert(card.is_url_valid());
    assert(!card.can_save());

    // Invalid URL marks card dirty, blocks save, allows discard
    card.set_site_url("not a domain");
    assert(card.is_dirty());
    assert(!card.is_url_valid());
    assert(!card.can_save());
    assert(!card.save_changes());

    assert(card.discard_changes());
    assert(!card.is_dirty());
    assert(card.draft_values().site_url == "lumen-studio.com");

    // Regenerate key + pick timezone + valid URL -> save commits cleanly & re-masks API key
    card.generate_new_key();
    assert(card.key_revealed);
    assert(!card.key_editor.masked);
    assert(card.key_just_generated);
    // Regenerate must NOT fire a toast (matches Rust!)
    assert(card.toast_msg.len == 0);

    card.select_time_zone("(GMT +09:00) Tokyo");
    card.set_site_url("store.kense.dev");
    assert(card.can_save());
    assert(card.save_changes());
    assert(!card.is_dirty());
    assert(card.saved_values().site_url == "store.kense.dev");
    assert(card.saved_values().time_zone == "(GMT +09:00) Tokyo");
    assert(card.saved_values().api_key == card.draft_values().api_key);
    // Save re-masks API key (Rust line 395 parity!)
    assert(!card.key_revealed);
    assert(card.key_editor.masked);
    assert(!card.key_just_generated);
    assert(card.toast_msg == "Integration settings saved");

    // Verify typed event payloads: Discarded, KeyGenerated, Saved
    let evs = card.take_events();
    assert(evs.len == 3);
    let ok0 = match evs[0] { Discarded ev => ev.values.site_url == "lumen-studio.com", _ => false };
    let ok1 = match evs[1] { KeyGenerated ev => ev.key.len == 32 && ev.key[0] == 's' && ev.key[1] == 'k', _ => false };
    let ok2 = match evs[2] { Saved ev => ev.values.site_url == "store.kense.dev" && ev.values.time_zone == "(GMT +09:00) Tokyo", _ => false };
    assert(ok0 && ok1 && ok2);
    assert(card.events().len == 0);
}

// 3. All 9 Builders, All 13 Domain Methods, Custom Time Zones (>9), Disabled-Saves-Invalid-URL
fn test_builders_domain_methods_and_custom_time_zones() {
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    let custom_zones: (const u8[:])[12] = [
        "(GMT -10:00) Honolulu",
        "(GMT -08:00) Los Angeles",
        "(GMT -06:00) Chicago",
        "(GMT -05:00) Toronto",
        "(GMT -03:00) Sao Paulo",
        "(GMT +00:00) Reykjavik",
        "(GMT +01:00) Zurich",
        "(GMT +02:00) Helsinki",
        "(GMT +04:00) Dubai",
        "(GMT +05:30) Mumbai",
        "(GMT +09:00) Seoul",
        "(GMT +12:00) Auckland",
    ];
    let init_vals = kui_integration_settings::integration_values_new(
        true,
        "sk_live_custom_000111222333",
        "billing.acme.dev",
        "(GMT +01:00) Zurich",
    );

    var s = kui_integration_settings::new("stripe-int")
        .with_provider("stripe")
        .with_name("Stripe billing")
        .with_count(42)
        .with_meta("Synced 2 minutes ago")
        .with_site_hint("Primary webhook endpoint domain")
        .with_values(init_vals)
        .with_time_zones(custom_zones)
        .with_loading(false)
        .with_empty(false);

    assert(s.provider == "stripe");
    assert(s.name == "Stripe billing");
    assert(s.has_count && s.count == 42);
    assert(s.meta == "Synced 2 minutes ago");
    assert(s.site_hint == "Primary webhook endpoint domain");
    assert(s.saved_values().api_key == "sk_live_custom_000111222333");
    assert(s.draft_values().site_url == "billing.acme.dev");
    assert(s.time_zones().len == 12);
    assert(s.time_zones()[11] == "(GMT +12:00) Auckland");

    // Clear count badge via with_count(..., false)
    let no_cnt = kui_integration_settings::new("no-cnt").with_count(0, false);
    assert(!no_cnt.has_count);

    // Toggle reveal & copy & toggle enabled
    s.toggle_key_reveal();
    assert(s.key_revealed && !s.key_editor.masked);
    s.toggle_key_reveal();
    assert(!s.key_revealed && s.key_editor.masked);

    s.copy_api_key();
    assert(s.toast_msg == "API key copied to clipboard");

    // Disabled integration can save even if URL is invalid (matches Rust `can_save`)
    s.set_site_url("bad url");
    assert(!s.can_save());
    s.toggle_enabled();
    assert(!s.draft_values().enabled);
    assert(s.can_save());
    assert(s.save_changes());
    assert(!s.saved_values().enabled);

    let evs = s.take_events();
    assert(evs.len == 3);
    let ok_copy = match evs[0] { KeyCopied ev => ev.key == "sk_live_custom_000111222333", _ => false };
    let ok_tog = match evs[1] { Toggled ev => !ev.enabled, _ => false };
    let ok_sav = match evs[2] { Saved ev => !ev.values.enabled, _ => false };
    assert(ok_copy && ok_tog && ok_sav);
}

// 4. Visual Layout & Chrome Parity (`b6_integration_settings_rust_desk.png`)
fn test_visual_layout_and_chrome_parity() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::init(ui);
    kui::sync_theme_to_ui(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);
    defer kui::reset_theme();

    var s = kui_integration_settings::new("vis-card");
    let base = kui_ui::eid_hash("vis-card");
    is_frame(s, ui, dl, 1280.0, 760.0);
    is_frame(s, ui, dl, 1280.0, 760.0);

    // Provider tile: 40x40, rounded(10.0)
    let tile_b = ui.bounds_of(kui_integration_settings::provider_tile_eid(base));
    assert(abs(tile_b.size.width - 40.0) < 0.5 && abs(tile_b.size.height - 40.0) < 0.5);
    let tile_idx = find_node_idx(ui, kui_integration_settings::provider_tile_eid(base));
    assert(tile_idx >= 0 && abs(ui.nodes[tile_idx].style.corners.top_left - 10.0) < 0.1);
    assert(has_svg_containing(ui, "#95BF47")); // Shopify bag SVG

    // Count badge: rounded(5.0), 18px high
    let badge_idx = find_node_idx(ui, kui_integration_settings::count_badge_eid(base));
    assert(badge_idx >= 0);
    assert(abs(ui.nodes[badge_idx].style.corners.top_left - 5.0) < 0.1);

    // Monochrome 34x20 switch with ZERO duplicate visible labels
    let sw_eid = kui_integration_settings::master_switch_eid("vis-card");
    let sw_b = ui.bounds_of(sw_eid);
    assert(abs(sw_b.size.width - 34.0) < 0.5 && abs(sw_b.size.height - 20.0) < 0.5);
    assert(count_text_nodes_matching(ui, "Shopify store sync") == 0);
    assert(count_text_nodes_matching(ui, "Shopify store") == 1);

    // 3 full-width border_t_1() sections
    let ksec = find_node_idx(ui, kui_integration_settings::key_section_eid(base));
    let usec = find_node_idx(ui, kui_integration_settings::url_section_eid(base));
    let tsec = find_node_idx(ui, kui_integration_settings::tz_section_eid(base));
    assert(ksec >= 0 && ui.nodes[ksec].style.border_widths.top == 1.0);
    assert(usec >= 0 && ui.nodes[usec].style.border_widths.top == 1.0);
    assert(tsec >= 0 && ui.nodes[tsec].style.border_widths.top == 1.0);

    // ONE unified h(36.0) rounded(8.0) API key bar containing input + reveal(28) + Copy(28) + Regenerate(28)
    let kbar_idx = find_node_idx(ui, kui_integration_settings::key_bar_eid(base));
    let kbar_b = ui.bounds_of(kui_integration_settings::key_bar_eid(base));
    assert(kbar_idx >= 0 && abs(ui.nodes[kbar_idx].style.corners.top_left - 8.0) < 0.1);
    assert(abs(kbar_b.size.height - 36.0) < 0.5);

    let rev_b = ui.bounds_of(kui_integration_settings::key_reveal_eid(base));
    let cpy_b = ui.bounds_of(kui_integration_settings::key_copy_eid(base));
    let reg_b = ui.bounds_of(kui_integration_settings::key_regen_eid(base));
    assert(abs(rev_b.size.width - 28.0) < 0.5 && abs(rev_b.size.height - 28.0) < 0.5);
    assert(abs(cpy_b.size.height - 28.0) < 1.5);
    assert(abs(reg_b.size.height - 28.0) < 1.5);
    // All 3 controls live inside the unified key bar horizontally
    assert(rev_b.origin.x >= kbar_b.origin.x && reg_b.origin.x + reg_b.size.width <= kbar_b.origin.x + kbar_b.size.width + 0.5);
    assert(rev_b.origin.y >= kbar_b.origin.y && rev_b.origin.y + rev_b.size.height <= kbar_b.origin.y + kbar_b.size.height + 0.5);
    // Unified bar has 4 children: key_ed_el, reveal_btn, copy_btn, regen_btn (NO leading KeyLock icon!)
    assert(ui.nodes[kbar_idx].child_count == 4);

    // Site address: status text & trailing 15px icon inside url bar
    assert(kui_ui::drawlist_has_text(dl, "Verified format"));
    assert(kui_ui::drawlist_has_text(dl, "https://"));
    assert(kui_ui::drawlist_has_text(dl, "lumen-studio.com"));
    assert(has_node_eid(ui, kui_integration_settings::url_trail_icon_eid(base)));

    // Paused subtitle stays p.muted (NOT amber!) and crossfades via pro_swap_label
    let p_dark = kui::pro_palette();
    click_eid(ui, sw_eid);
    is_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.draft_values().enabled);
    assert(ui.needs_redraw); // pro_swap_label + pro_fold animating
    kui_ui::set_test_clock(true, 1.25);
    is_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Sync paused — webhooks and scheduled imports are stopped"));
    // Verify meta label color is p.muted (not amber_ink)
    var found_paused_muted = false;
    var ni: i64 = 0;
    while ni < ui.nodes.len {
        if ui.nodes[ni].payload == kui_ui::NodePayloadKind.Text && ui.nodes[ni].data_len > 0 {
            let txt = ui.node_str(ui.nodes[ni].data_offset, ui.nodes[ni].data_len);
            if txt == "Sync paused — webhooks and scheduled imports are stopped" {
                let col = ui.nodes[ni].style.text_color;
                if abs(col.a - p_dark.muted.a) < 0.02 && abs(col.s - p_dark.muted.s) < 0.02 {
                    found_paused_muted = true;
                }
            }
        }
        ni += 1;
    }
    assert(found_paused_muted);
}

// 5. Real Editors, URL Scheme Stripping, Trim, Escape Revert, Clipboard Copy, Save Re-Mask & Toast Policy
fn test_editors_clipboard_save_remask_and_toast_policy() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_integration_settings::new("ed-card");
    let base = kui_ui::eid_hash("ed-card");
    is_frame(s, ui, dl, 1280.0, 760.0);
    is_frame(s, ui, dl, 1280.0, 760.0);

    // 5a. Initially API key is masked (does NOT draw plaintext key)
    assert(s.key_editor.masked);
    assert(!kui_ui::drawlist_has_text(dl, "sk_demo_9f8a4c2d1e7b6035a9c4e210"));

    // Click Eye reveal button -> reveals plaintext in the SAME frame
    click_eid(ui, kui_integration_settings::key_reveal_eid(base));
    is_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.key_revealed && !s.key_editor.masked);
    assert(kui_ui::drawlist_has_text(dl, "sk_demo_9f8a4c2d1e7b6035a9c4e210"));

    // 5b. Click Copy button -> writes real clipboard immediately, swaps to "Copied" & shows floating toast
    click_eid(ui, kui_integration_settings::key_copy_eid(base));
    is_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui::clipboard_read(ui) == "sk_demo_9f8a4c2d1e7b6035a9c4e210");
    assert(ui.needs_redraw);
    kui_ui::set_test_clock(true, 1.25);
    is_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Copied"));
    assert(kui_ui::drawlist_has_text(dl, "API key copied to clipboard"));

    // Advance past toast (2.6s) & copied window (1.8s) + swap animation (0.18s)
    kui_ui::set_test_clock(true, 5.0);
    is_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::set_test_clock(true, 5.25);
    is_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Copy"));
    assert(!kui_ui::drawlist_has_text(dl, "API key copied to clipboard"));

    // 5c. Click Regenerate -> generates new key, reveals, unfolds notice, swaps to "Regenerated", NO toast!
    let old_key = s.draft_values().api_key;
    s.toast_msg.resize(0);
    click_eid(ui, kui_integration_settings::key_regen_eid(base));
    is_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.draft_values().api_key != old_key);
    assert(s.key_revealed && !s.key_editor.masked);
    assert(s.key_just_generated);
    assert(s.toast_msg.len == 0); // ZERO toast on Regenerate!

    // Let pro_fold, pro_swap_label & dirty bar settle
    kui_ui::set_test_clock(true, 5.65);
    is_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Regenerated"));
    assert(kui_ui::drawlist_has_text(dl, "New key generated — copy it now and save changes to activate."));

    // 5d. Click Save -> commits new key, RE-MASKS API key, hides new-key notice, fires Save toast!
    click_eid(ui, kui_integration_settings::save_btn_eid(base));
    is_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.is_dirty());
    assert(!s.key_revealed && s.key_editor.masked);
    assert(!s.key_just_generated);
    assert(!kui_ui::drawlist_has_text(dl, s.saved_values().api_key));
    kui_ui::set_test_clock(true, 5.95);
    is_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Integration settings saved"));

    // 5e. URL editor: strips leading `https://` and `http://` live (NEVER renders `https://https://...`)
    ui.set_focus(s.url_editor.id);
    is_frame(s, ui, dl, 1280.0, 760.0);
    press_key(ui, "a", true, false);
    type_ascii(ui, "https://a.com");
    is_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.draft_values().site_url == "a.com");
    assert(s.url_editor.text_value() == "a.com");
    assert(!kui_ui::drawlist_has_text(dl, "https://a.com"));
    assert(kui_ui::drawlist_has_text(dl, "a.com"));

    press_key(ui, "a", true, false);
    type_ascii(ui, "http://shop.kense.dev");
    is_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.draft_values().site_url == "shop.kense.dev");
    assert(s.url_editor.text_value() == "shop.kense.dev");

    // 5f. URL editor: Escape reverts immediately to saved.site_url
    press_key(ui, "a", true, false);
    type_ascii(ui, "not valid url");
    kui_ui::set_test_clock(true, 6.25);
    is_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.is_url_valid());
    assert(kui_ui::drawlist_has_text(dl, "Invalid domain"));
    assert(kui_ui::drawlist_has_text(dl, "Enter a valid domain name such as lumen-studio.com (no spaces or protocol)."));
    assert(kui_ui::drawlist_has_text(dl, "Fix invalid site address to save"));

    press_key(ui, "Escape");
    is_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.draft_values().site_url == "lumen-studio.com");
    assert(s.url_editor.text_value() == "lumen-studio.com");
    assert(!s.is_dirty());
    assert(s.is_url_valid());

    // 5g. URL editor: trim whitespace on Return (Submit) and Blur
    ui.set_focus(s.url_editor.id);
    is_frame(s, ui, dl, 1280.0, 760.0);
    press_key(ui, "a", true, false);
    type_ascii(ui, "  trimmed.kense.dev  ");
    is_frame(s, ui, dl, 1280.0, 760.0);
    press_key(ui, "Return");
    is_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.draft_values().site_url == "trimmed.kense.dev");
    assert(s.url_editor.text_value() == "trimmed.kense.dev");

    // Blur trim check
    ui.set_focus(s.url_editor.id);
    is_frame(s, ui, dl, 1280.0, 760.0);
    press_key(ui, "a", true, false);
    type_ascii(ui, "  blurred.kense.dev  ");
    is_frame(s, ui, dl, 1280.0, 760.0);
    ui.set_focus(base);
    is_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.draft_values().site_url == "blurred.kense.dev");
    assert(s.url_editor.text_value() == "blurred.kense.dev");

    // Empty URL shows placeholder "yourstore.com"
    ui.set_focus(s.url_editor.id);
    is_frame(s, ui, dl, 1280.0, 760.0);
    press_key(ui, "a", true, false);
    press_key(ui, "Backspace");
    is_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "yourstore.com"));

    // 5h. Live API key editor typing + Submit trims + UI Discard button restores saved state cleanly
    ui.set_focus(s.key_editor.id);
    is_frame(s, ui, dl, 1280.0, 760.0);
    press_key(ui, "a", true, false);
    type_ascii(ui, "  sk_live_manual_abc123  ");
    is_frame(s, ui, dl, 1280.0, 760.0);
    press_key(ui, "Return");
    kui_ui::set_test_clock(true, 6.60);
    is_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.draft_values().api_key == "sk_live_manual_abc123");
    assert(s.is_dirty());

    click_eid(ui, kui_integration_settings::discard_btn_eid(base));
    is_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.is_dirty());
    assert(s.draft_values().api_key == s.saved_values().api_key);
    assert(s.draft_values().site_url == "lumen-studio.com");
}

// 6. Floating Timezone Popover ABOVE Trigger, Search, Max-H Scroll, Escape & Outside Click
fn test_floating_timezone_popover_search_and_scroll() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_integration_settings::new("tz-card");
    let base = kui_ui::eid_hash("tz-card");
    is_frame(s, ui, dl, 1280.0, 760.0);
    is_frame(s, ui, dl, 1280.0, 760.0);

    let card_h0 = ui.bounds_of(kui_integration_settings::card_eid(base)).size.height;
    let trig_b0 = ui.bounds_of(kui_integration_settings::tz_btn_eid(base));

    // Open timezone popover -> floats ABOVE trigger, ZERO layout shift!
    click_eid(ui, kui_integration_settings::tz_btn_eid(base));
    is_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.tz_open);
    assert(ui.is_focused(s.tz_search_editor.id));
    assert(ui.needs_redraw); // pro_popover_presence animating 0 -> 1 over 0.20s
    kui_ui::set_test_clock(true, 1.3);
    is_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Search time zones..."));

    let card_h1 = ui.bounds_of(kui_integration_settings::card_eid(base)).size.height;
    assert(abs(card_h1 - card_h0) < 0.5); // ZERO layout shift!

    let pop_b = ui.bounds_of(kui_integration_settings::tz_pop_eid(base));
    assert(pop_b.size.width > 200.0 && pop_b.size.height > 100.0);
    // Floating ABOVE trigger (`bottom(58.0)` places popover bottom above trigger top!)
    assert(pop_b.origin.y + pop_b.size.height <= trig_b0.origin.y + 1.0);

    // Scrollable list has max_h <= 184.5 and overflow_y_scroll
    let scroll_idx = find_node_idx(ui, kui_integration_settings::tz_scroll_eid(base));
    let scroll_b = ui.bounds_of(kui_integration_settings::tz_scroll_eid(base));
    assert(scroll_idx >= 0 && ui.nodes[scroll_idx].style.overflow_y == kui_ui::Overflow.Scroll);
    assert(scroll_b.size.height <= 184.5);

    // Search filters live ("tokyo" -> only Tokyo; "zzz" -> No matching time zones)
    type_ascii(ui, "tokyo");
    is_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "(GMT +09:00) Tokyo"));
    assert(!kui_ui::drawlist_has_text(dl, "(GMT +00:00) London"));

    // Click Tokyo option -> updates draft & closes popover in the SAME frame!
    click_eid(ui, kui_integration_settings::tz_opt_eid(base, 7));
    is_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.tz_open);
    assert(s.draft_values().time_zone == "(GMT +09:00) Tokyo");
    assert(s.is_dirty());

    // Reopen -> test empty search message & Escape dismissal
    kui_ui::set_test_clock(true, 1.7);
    is_frame(s, ui, dl, 1280.0, 760.0);
    click_eid(ui, kui_integration_settings::tz_btn_eid(base));
    is_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::set_test_clock(true, 2.0);
    is_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.tz_open);

    press_key(ui, "a", true, false);
    type_ascii(ui, "atlantis");
    is_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "No matching time zones"));

    press_key(ui, "Escape");
    is_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.tz_open);

    // Reopen -> click outside dismisses popover
    kui_ui::set_test_clock(true, 2.3);
    is_frame(s, ui, dl, 1280.0, 760.0);
    click_eid(ui, kui_integration_settings::tz_btn_eid(base));
    is_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::set_test_clock(true, 2.6);
    is_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.tz_open);

    click_xy(ui, 12.0, 12.0);
    is_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.tz_open);

    // 6b. Custom 12-zone list inside scrollable popover (`max_h <= 184`) + search & select custom zone
    let custom_zones: (const u8[:])[12] = [
        "(GMT -10:00) Honolulu",
        "(GMT -08:00) Los Angeles",
        "(GMT -06:00) Chicago",
        "(GMT -05:00) Toronto",
        "(GMT -03:00) Sao Paulo",
        "(GMT +00:00) Reykjavik",
        "(GMT +01:00) Zurich",
        "(GMT +02:00) Helsinki",
        "(GMT +04:00) Dubai",
        "(GMT +05:30) Mumbai",
        "(GMT +09:00) Seoul",
        "(GMT +12:00) Auckland",
    ];
    var custom_s = kui_integration_settings::new("tz-custom")
        .with_provider("stripe")
        .with_time_zones(custom_zones);
    let cbase = kui_ui::eid_hash("tz-custom");
    kui_ui::set_test_clock(true, 3.0);
    is_frame(custom_s, ui, dl, 1280.0, 760.0);
    let stripe_tile = ui.bounds_of(kui_integration_settings::provider_tile_eid(cbase));
    assert(abs(stripe_tile.size.width - 40.0) < 0.5 && abs(stripe_tile.size.height - 40.0) < 0.5);

    click_eid(ui, kui_integration_settings::tz_btn_eid(cbase));
    is_frame(custom_s, ui, dl, 1280.0, 760.0);
    kui_ui::set_test_clock(true, 3.3);
    is_frame(custom_s, ui, dl, 1280.0, 760.0);
    let cscroll_b = ui.bounds_of(kui_integration_settings::tz_scroll_eid(cbase));
    assert(cscroll_b.size.height <= 184.5 && cscroll_b.size.height > 150.0);

    type_ascii(ui, "auckland");
    is_frame(custom_s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "(GMT +12:00) Auckland"));
    click_eid(ui, kui_integration_settings::tz_opt_eid(cbase, 11));
    is_frame(custom_s, ui, dl, 1280.0, 760.0);
    assert(!custom_s.tz_open);
    assert(custom_s.draft_values().time_zone == "(GMT +12:00) Auckland");
}

// 7. Motion (`pro_fold` master switch & new-key, `pro_presence` dirty bar) & Reduced Motion (ZERO RAF!)
fn test_motion_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);
    defer kui::reset_theme();

    var s = kui_integration_settings::new("mot-card");
    let base = kui_ui::eid_hash("mot-card");
    is_frame(s, ui, dl, 1280.0, 760.0);
    is_frame(s, ui, dl, 1280.0, 760.0);
    let open_card_h = ui.bounds_of(kui_integration_settings::card_eid(base)).size.height;
    assert(open_card_h > 300.0);

    // 7a. Toggle master switch OFF -> `pro_fold` collapses body & `pro_presence` expands dirty bar
    let sw_eid = kui_integration_settings::master_switch_eid("mot-card");
    click_eid(ui, sw_eid);
    is_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.draft_values().enabled);
    assert(ui.needs_redraw);

    // Mid-collapse (1.09s): body is partially folded & dirty bar is partially expanded (0 < h < 48)
    kui_ui::set_test_clock(true, 1.09);
    is_frame(s, ui, dl, 1280.0, 760.0);
    let mid_bar_h = ui.bounds_of(kui_integration_settings::dirty_bar_eid(base)).size.height;
    assert(mid_bar_h > 2.0 && mid_bar_h < 47.0);
    assert(ui.needs_redraw);

    // Settled (1.60s): body fully unmounted, card compact, dirty bar at 48px
    kui_ui::set_test_clock(true, 1.60);
    is_frame(s, ui, dl, 1280.0, 760.0);
    assert(!has_node_eid(ui, kui_integration_settings::key_section_eid(base)));
    let collapsed_h = ui.bounds_of(kui_integration_settings::card_eid(base)).size.height;
    assert(collapsed_h < open_card_h - 180.0);
    assert(abs(ui.bounds_of(kui_integration_settings::dirty_bar_eid(base)).size.height - 48.0) < 1.0);

    // 7b. Reduced Motion: ZERO RAF spin across switch toggle, regenerate, copy (with toast), save (with toast), popover!
    ui.reduced_motion = true;
    kui::theme_global_mut().reduced_motion = true;
    var rm_s = kui_integration_settings::new("rm-card");
    let rm_base = kui_ui::eid_hash("rm-card");
    let rm_sw = kui_integration_settings::master_switch_eid("rm-card");
    is_frame(rm_s, ui, dl, 1280.0, 760.0);
    assert(!ui.needs_redraw);

    // Switch OFF snaps immediately with ZERO RAF
    click_eid(ui, rm_sw);
    is_frame(rm_s, ui, dl, 1280.0, 760.0);
    assert(!rm_s.draft_values().enabled);
    assert(!has_node_eid(ui, kui_integration_settings::key_section_eid(rm_base)));
    assert(abs(ui.bounds_of(kui_integration_settings::dirty_bar_eid(rm_base)).size.height - 48.0) < 1.0);
    assert(!ui.needs_redraw);

    // Switch back ON snaps immediately with ZERO RAF
    click_eid(ui, rm_sw);
    is_frame(rm_s, ui, dl, 1280.0, 760.0);
    assert(rm_s.draft_values().enabled);
    assert(has_node_eid(ui, kui_integration_settings::key_section_eid(rm_base)));
    assert(!ui.needs_redraw);

    // Copy + Regenerate + Save all snap cleanly with ZERO RAF (even with active toast!)
    click_eid(ui, kui_integration_settings::key_copy_eid(rm_base));
    is_frame(rm_s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "API key copied to clipboard"));
    assert(!ui.needs_redraw);

    click_eid(ui, kui_integration_settings::key_regen_eid(rm_base));
    is_frame(rm_s, ui, dl, 1280.0, 760.0);
    assert(rm_s.key_just_generated);
    assert(!ui.needs_redraw);

    click_eid(ui, kui_integration_settings::save_btn_eid(rm_base));
    is_frame(rm_s, ui, dl, 1280.0, 760.0);
    assert(!rm_s.is_dirty());
    assert(!rm_s.key_revealed);
    assert(kui_ui::drawlist_has_text(dl, "Integration settings saved"));
    assert(!ui.needs_redraw);
}

// 8. Loading Skeleton, Empty State, Responsive Layout (1280 / 390 / Boxed <420), i18n, and Demo Isolation
fn test_loading_empty_responsive_i18n_and_demo_isolation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);
    defer kui::reset_theme();

    // 8a. Loading skeleton: busy + 40x40 avatar + 2-line header
    var load_s = kui_integration_settings::new("load-card").with_loading(true);
    let load_base = kui_ui::eid_hash("load-card");
    is_frame(load_s, ui, dl, 1280.0, 760.0);
    let load_root = find_node_idx(ui, load_base);
    assert(load_root >= 0 && ui.nodes[load_root].style.busy);
    assert(has_node_eid(ui, kui_integration_settings::skel_header_eid(load_base)));
    let av_b = ui.bounds_of(kui_integration_settings::skel_avatar_eid(load_base));
    assert(abs(av_b.size.width - 40.0) < 0.5 && abs(av_b.size.height - 40.0) < 0.5);

    // 8b. Empty state inside 560px card wrapper + "Connect Shopify store" exits in SAME frame
    var emp_s = kui_integration_settings::new("emp-card").with_empty(true);
    let emp_base = kui_ui::eid_hash("emp-card");
    is_frame(emp_s, ui, dl, 1280.0, 760.0);
    let emp_card_b = ui.bounds_of(kui_integration_settings::card_eid(emp_base));
    assert(abs(emp_card_b.size.width - 560.0) < 2.0);
    assert(kui_ui::drawlist_has_text(dl, "No integration connected"));
    assert(kui_ui::drawlist_has_text(dl, "Connect Shopify store"));

    click_eid(ui, kui_integration_settings::empty_connect_eid(emp_base));
    is_frame(emp_s, ui, dl, 1280.0, 760.0);
    assert(!emp_s.empty);
    assert(kui_ui::drawlist_has_text(dl, "Shopify store"));

    // 8c. Desktop 1280 centered 560px card (`mx_auto` parity) & 16px section padding
    var resp_s = kui_integration_settings::new("resp-card");
    let resp_base = kui_ui::eid_hash("resp-card");
    is_frame(resp_s, ui, dl, 1280.0, 760.0);
    is_frame(resp_s, ui, dl, 1280.0, 760.0);
    let desk_b = ui.bounds_of(kui_integration_settings::card_eid(resp_base));
    assert(abs(desk_b.size.width - 560.0) < 2.0);
    let left_m = desk_b.origin.x;
    let right_m = 1280.0 - (desk_b.origin.x + desk_b.size.width);
    assert(abs(left_m - right_m) < 2.0);
    let desk_ksec = find_node_idx(ui, kui_integration_settings::key_section_eid(resp_base));
    assert(desk_ksec >= 0 && abs(ui.nodes[desk_ksec].style.padding.left - 16.0) < 0.1);

    // 8d. Mobile 390x844: fits within 390px, compact 14px padding, zero horizontal overflow
    is_frame(resp_s, ui, dl, 390.0, 844.0);
    is_frame(resp_s, ui, dl, 390.0, 844.0);
    let mob_b = ui.bounds_of(kui_integration_settings::card_eid(resp_base));
    assert(mob_b.size.width <= 390.5);
    let mob_ksec = find_node_idx(ui, kui_integration_settings::key_section_eid(resp_base));
    assert(mob_ksec >= 0 && abs(ui.nodes[mob_ksec].style.padding.left - 14.0) < 0.1);
    let mob_reg_b = ui.bounds_of(kui_integration_settings::key_regen_eid(resp_base));
    assert(mob_reg_b.origin.x + mob_reg_b.size.width <= 390.5);

    // 8e. Narrow boxed container (400px) inside 1280px triggers narrow (< 420) via `ui.bounds_of(base)`
    is_boxed_frame(resp_s, ui, dl, 400.0, 1280.0, 760.0);
    is_boxed_frame(resp_s, ui, dl, 400.0, 1280.0, 760.0);
    let box_ksec = find_node_idx(ui, kui_integration_settings::key_section_eid(resp_base));
    assert(box_ksec >= 0 && abs(ui.nodes[box_ksec].style.padding.left - 14.0) < 0.1);

    // 8f. Dark mode + ZH i18n
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui);
    ui.chinese = true;
    is_frame(resp_s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Shopify 店铺同步"));
    assert(kui_ui::drawlist_has_text(dl, "API 访问密钥"));
    assert(kui_ui::drawlist_has_text(dl, "站点域名地址"));
    assert(kui_ui::drawlist_has_text(dl, "同步时区"));
    assert(kui_ui::drawlist_has_text(dl, "域名格式有效"));
    kui::reset_theme();

    // 8g. Demo session isolation via `preview_slot` (`previews[16]` + unique per-slot editor IDs)
    var ui_a = kui_ui::Ui { .. };
    var dl_a = kui_ui::DrawList { .. };
    kui::init(ui_a);
    ui_a.preview_slot = 0;

    var ui_b = kui_ui::Ui { .. };
    var dl_b = kui_ui::DrawList { .. };
    kui::init(ui_b);
    ui_b.preview_slot = 1;

    demo_frame(ui_a, dl_a, 1280.0, 760.0);
    demo_frame(ui_b, dl_b, 1280.0, 760.0);
    assert(kui_integration_settings::previews[0].key_editor.id != kui_integration_settings::previews[1].key_editor.id);
    assert(kui_integration_settings::previews[0].url_editor.id != kui_integration_settings::previews[1].url_editor.id);
    assert(kui_integration_settings::previews[0].tz_search_editor.id != kui_integration_settings::previews[1].tz_search_editor.id);

    // Mutate slot 0 via Regenerate -> slot 1 must stay completely untouched!
    let base_a = kui_ui::eid_hash("integration-settings");
    click_eid(ui_a, kui_integration_settings::key_regen_eid(base_a));
    demo_frame(ui_a, dl_a, 1280.0, 760.0);
    demo_frame(ui_b, dl_b, 1280.0, 760.0);
    assert(kui_integration_settings::previews[0].is_dirty());
    assert(!kui_integration_settings::previews[1].is_dirty());
    assert(kui_integration_settings::previews[0].draft_values().api_key != kui_integration_settings::previews[1].draft_values().api_key);
}

fn main() {
    test_site_address_validator();
    test_editing_dirty_validation_discard_and_save();
    test_builders_domain_methods_and_custom_time_zones();
    test_visual_layout_and_chrome_parity();
    test_editors_clipboard_save_remask_and_toast_policy();
    test_floating_timezone_popover_search_and_scroll();
    test_motion_and_reduced_motion();
    test_loading_empty_responsive_i18n_and_demo_isolation();
    print("integration_settings_test: all 8 suites passed\n");
}
