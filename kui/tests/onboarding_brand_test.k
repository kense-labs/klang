// Comprehensive 1:1 parity test suite for KUI Pro `onboarding-brand` (`OnboardingBrandScreen`):
//   1. Upstream Rust unit tests (`extract_brand_name` + chip add/dedup/remove/submit in order)
//   2. Builders, runtime setters, dynamic 16-name capacity, and hex parser
//   3. Multi-entry ASCII `,` AND fullwidth `，` comma splitting preserving tail text + persistent Editor
//   4. Zero 1-frame stale render, NO invented suggestion chips, disabled buttons have NO cursor_pointer
//   5. Empty-names skeleton preview, live draft primary & alias preview, and `+extra` overflow pill (>3 aliases)
//   6. Specimen mode switching (Card/Chat/Email) from left toolbar & right preview tabs + Accent swatches + custom hex Editor
//   7. Keyboard shortcuts (Backspace pops chip, Enter adds/submits, Escape closes swatches) + header/footer events & timed toast
//   8. Desktop (1280px, 232px side), Compact-Side (1080px <= 1120px, 52px side), Flat layout, Mobile (390px), Dark + Chinese
//   9. Motion (420ms -92 -> -128 vertical glide, auto_type, springs, folds, timed toast) vs reduced_motion / disabled_motion
//  10. Loading shimmer skeleton, Empty state CTA restore, and session-isolated demo() via previews[16] + begin_demo

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.onboarding_brand;

fn ob_frame(s: kui_onboarding_brand::OnboardingBrandScreen&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, w: f32 = 1280.0, h: f32 = 760.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_onboarding_brand::render(s, ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn demo_frame(ui: kui_ui::Ui&, dl: kui_ui::DrawList&, w: f32 = 1280.0, h: f32 = 760.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_onboarding_brand::demo(ui);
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

fn find_node_idx_by_eid(ui: const kui_ui::Ui&, id: u64) -> i64 {
    for i in 0..ui.nodes.len {
        if ui.nodes[i].eid == id { return i; }
    }
    -1
}

fn count_drawlist_text(dl: const kui_ui::DrawList&, exact: const u8[:]) -> i64 {
    var count: i64 = 0;
    for cmd in dl.texts {
        if dl.text_slice(cmd) == exact { count += 1; }
    }
    count
}

// 1. Upstream Rust Unit Test 1: brand_extraction_normalizes_domains_and_subdomains
fn test_upstream_brand_extraction_normalizes_domains_and_subdomains() {
    assert(kui_onboarding_brand::extract_brand_name("northwind.com")[..] == "Northwind");
    assert(kui_onboarding_brand::extract_brand_name("https://docs.fieldwork.io/getting-started")[..] == "Fieldwork");
    assert(kui_onboarding_brand::extract_brand_name("www.acme-cloud.co.uk")[..] == "Acme Cloud");
    assert(kui_onboarding_brand::extract_brand_name("   ")[..] == "Workspace");

    // Additional normalization cases
    assert(kui_onboarding_brand::extract_brand_name("https://help.northwind.com")[..] == "Northwind");
    assert(kui_onboarding_brand::extract_brand_name("http://support.kense_labs.ai:8080/docs?a=1#top")[..] == "Kense Labs");
    assert(kui_onboarding_brand::extract_brand_name("app.fieldwork.io")[..] == "Fieldwork");
    assert(kui_onboarding_brand::extract_brand_name("api.co")[..] == "Api");
    assert(kui_onboarding_brand::extract_brand_name("..solo..")[..] == "Solo");
    assert(kui_onboarding_brand::extract_brand_name("---")[..] == "Workspace");
}

// 2. Upstream Rust Unit Test 2: chip_addition_deduplicates_removes_and_submits_in_order
fn test_upstream_chip_addition_deduplicates_removes_and_submits_in_order() {
    var screen = kui_onboarding_brand::new("test-obw-brand")
        .with_domain("https://help.northwind.com");

    assert(screen.names_count() == 1);
    let p0, ok0 = screen.primary_name();
    assert(ok0 && p0 == "Northwind");

    // Duplicate (case-insensitive) is rejected
    assert(!screen.add_name("northwind"));
    assert(screen.names_count() == 1);
    assert(screen.error_kind == kui_onboarding_brand::BrandErrorKind.AlreadyAdded);

    // Comma-separated short forms append in order
    assert(screen.add_name("Northwind Co., NW"));
    assert(screen.names_count() == 3);
    assert(screen.name_at(0) == "Northwind");
    assert(screen.name_at(1) == "Northwind Co.");
    assert(screen.name_at(2) == "NW");

    // Removing middle chip preserves primary and trailing alias
    assert(screen.remove_name(1));
    assert(screen.names_count() == 2);
    assert(screen.name_at(0) == "Northwind");
    assert(screen.name_at(1) == "NW");

    // Submit emits OnboardingBrandEvent.Continue with ordered names ["Northwind", "NW"]
    assert(screen.submit());
    var found_continue = false;
    for ev in screen.events {
        match ev {
            Continue c => {
                if c.names.len == 2 && c.names[0][..] == "Northwind" && c.names[1][..] == "NW" {
                    found_continue = true;
                }
            },
            _ => {},
        }
    }
    assert(found_continue);

    // Out-of-bounds remove returns false safely
    assert(!screen.remove_name(-1));
    assert(!screen.remove_name(99));
}

// 3. Builders, runtime setters, dynamic 16-name capacity, and hex parser
fn test_builders_capacity_and_hex_parser() {
    let seed: (const u8[:])[3] = ["Alpha", "   ", "Alpha Co."];
    var s = kui_onboarding_brand::new("ob-build")
        .with_default_names(seed)
        .with_domain("ignored-after-explicit.com")
        .with_email("mina@alpha.io")
        .with_product("Kense")
        .with_layout(kui::AppShellLayout.Flat)
        .with_step(3, 5)
        .with_show_back(false)
        .with_auto_focus(true)
        .with_auto_type("AL")
        .with_brand_color(kui_ui::rgb(0x635bff))
        .with_color_swatches(true)
        .with_loading(true)
        .with_empty(true);

    // explicit_names prevented with_domain from overwriting names, whitespace entry filtered
    assert(s.names_count() == 2);
    assert(s.name_at(0) == "Alpha");
    assert(s.name_at(1) == "Alpha Co.");
    assert(s.domain[..] == "ignored-after-explicit.com");
    assert(s.email[..] == "mina@alpha.io");
    assert(s.product[..] == "Kense");
    assert(s.layout == kui::AppShellLayout.Flat);
    assert(s.step == 3 && s.steps == 5);
    assert(!s.show_back && s.auto_focus && s.auto_type[..] == "AL");
    assert(s.has_brand_color && s.show_color_swatches && s.palette_open);
    assert(s.is_loading() && s.is_empty());

    s.set_loading(false);
    s.set_empty(false);
    assert(!s.is_loading() && !s.is_empty());

    // Step clamps: step >= 1, steps >= step
    let s_clamp = kui_onboarding_brand::new("ob-clamp").with_step(0, 0);
    assert(s_clamp.step == 1 && s_clamp.steps == 1);

    // Dynamic capacity up to 16 brand names
    var cap = kui_onboarding_brand::new("ob-cap");
    for i in 1..20 {
        let _ = cap.add_name(str("Alias-", i));
    }
    assert(cap.names_count() == 16);
    assert(cap.name_at(0) == "Northwind");
    assert(cap.name_at(15) == "Alias-15");

    // Hex parser
    let h1, ok1 = kui_onboarding_brand::parse_hex_color("#0190fe");
    assert(ok1 && h1 == 0x0190fe);
    let h2, ok2 = kui_onboarding_brand::parse_hex_color("  2563EB ");
    assert(ok2 && h2 == 0x2563eb);
    let h3, ok3 = kui_onboarding_brand::parse_hex_color("#f0a");
    assert(ok3 && h3 == 0xff00aa);
    let _, bad1 = kui_onboarding_brand::parse_hex_color("#12345");
    assert(!bad1);
    let _, bad2 = kui_onboarding_brand::parse_hex_color("ZZZZZZ");
    assert(!bad2);
    assert(kui_onboarding_brand::format_hex_upper(0x0190fe)[..] == "#0190FE");
}

// 4. Multi-comma splitting (ASCII `,` & fullwidth `，`), persistent Editor cursor, zero 1-frame lag,
//    NO invented suggestion chips, and NO cursor_pointer on disabled buttons
fn test_comma_splitting_persistent_editor_zero_stale_and_disabled_buttons() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_onboarding_brand::new("ob-edit");
    let base = kui_ui::eid_hash("ob-edit");
    let add_id = kui_ui::eid_child(base, "add-name");
    let go_id = kui_ui::eid_child(base, "continue");

    ob_frame(s, ui, dl, 1280.0, 760.0);

    // Must NOT contain invented suggestion chips from old K port
    assert(!kui_ui::drawlist_has_text(dl, "NW"));
    assert(!kui_ui::drawlist_has_text(dl, "Northwind Co."));
    assert(kui_ui::drawlist_has_text(dl, "Northwind"));
    assert(kui_ui::drawlist_has_text(dl, "Add a short form"));

    // Disabled `+` button must NOT have cursor_pointer or tab stop; enabled `->` button MUST have them
    let add_idx = find_node_idx_by_eid(ui, add_id);
    let go_idx = find_node_idx_by_eid(ui, go_id);
    assert(add_idx >= 0 && ui.nodes[add_idx].style.disabled);
    assert(ui.nodes[add_idx].style.tab_index == -1);
    assert(ui.nodes[add_idx].style.cursor != kgpui::CursorStyle.PointingHand);
    assert(go_idx >= 0 && !ui.nodes[go_idx].style.disabled);
    assert(ui.nodes[go_idx].style.tab_index == 0);
    assert(ui.nodes[go_idx].style.cursor == kgpui::CursorStyle.PointingHand);

    // Focus persistent name_editor and verify mid-string cursor editing persists across frames
    ui.set_focus(s.name_editor.id, false);
    kui_ui::type_text(ui, "NWCo");
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.name_editor.value[..] == "NWCo");
    assert(s.name_editor.cursor == 4);

    // Move cursor left twice and insert a space -> "NW Co"
    kui_ui::press_key(ui, "Left");
    kui_ui::press_key(ui, "Left");
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.name_editor.cursor == 2);
    kui_ui::type_text(ui, " ");
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.name_editor.value[..] == "NW Co");

    // Enabled `+` button now has cursor_pointer and commits on the EXACT SAME frame (zero 1-frame stale lag!)
    let add_idx2 = find_node_idx_by_eid(ui, add_id);
    assert(add_idx2 >= 0 && !ui.nodes[add_idx2].style.disabled);
    assert(ui.nodes[add_idx2].style.cursor == kgpui::CursorStyle.PointingHand);

    assert(kui_ui::click_eid(ui, add_id));
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.names_count() == 2 && s.name_at(1) == "NW Co");
    assert(s.name_editor.value.len == 0);
    assert(kui_ui::drawlist_has_text(dl, "NW Co"));
    assert(kui_ui::drawlist_has_text(dl, "Also answers to"));
    assert(kui_ui::drawlist_has_text(dl, "2 names · Northwind"));

    // Multi-entry ASCII `,` AND fullwidth `，` comma splitting preserving tail text!
    ui.set_focus(s.name_editor.id, false);
    kui_ui::type_text(ui, "NW, Northwind Labs，NWL,   tail");
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.names_count() == 5);
    assert(s.name_at(2) == "NW");
    assert(s.name_at(3) == "Northwind Labs");
    assert(s.name_at(4) == "NWL");
    assert(s.name_editor.value[..] == "tail");

    // Clicking chip remove (`x`) immediately updates DrawList on the exact same frame!
    assert(kui_ui::click_eid(ui, kui_onboarding_brand::rm_chip_eid(base, 1)));
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.names_count() == 4);
    assert(!kui_ui::drawlist_has_text(dl, "NW Co"));
}

// 5. Empty-names skeleton preview, live draft alias preview, and `+extra` overflow pill (>3 aliases)
fn test_empty_names_skeleton_live_draft_and_overflow_pill() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_onboarding_brand::new("ob-empty-pv");
    let base = kui_ui::eid_hash("ob-empty-pv");
    let go_id = kui_ui::eid_child(base, "continue");

    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Northwind Assistant"));

    // Remove the only chip -> preview MUST switch to skeleton placeholders (NOT fallback to "Northwind")!
    assert(kui_ui::click_eid(ui, kui_onboarding_brand::rm_chip_eid(base, 0)));
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.names_count() == 0);
    let _, has_p = s.primary_name();
    assert(!has_p);
    // Input placeholder switches from "Add a short form" to extracted domain brand ("Northwind"),
    // while chips are empty and preview MUST show skeleton placeholders (NOT "Northwind Assistant" or greeting)!
    assert(!has_node_eid(ui, kui_onboarding_brand::rm_chip_eid(base, 0)));
    assert(!kui_ui::drawlist_has_text(dl, "Add a short form"));
    assert(kui_ui::find_node_by_aria_label(ui, "Northwind") >= 0);
    assert(count_drawlist_text(dl, "Northwind") == 1);
    assert(!kui_ui::drawlist_has_text(dl, "Northwind Assistant"));
    assert(!kui_ui::drawlist_has_text(dl, "Hi, I'm the Northwind assistant – ask me anything about our products, plans or your account."));

    // Continue button MUST now be disabled with NO cursor_pointer
    let go_idx = find_node_idx_by_eid(ui, go_id);
    assert(go_idx >= 0 && ui.nodes[go_idx].style.disabled);
    assert(ui.nodes[go_idx].style.cursor != kgpui::CursorStyle.PointingHand);
    assert(ui.nodes[go_idx].style.tab_index == -1);

    // Pressing Enter while empty shows validation error hint
    ui.set_focus(s.name_editor.id, false);
    kui_ui::press_key(ui, "Return");
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.error_kind == kui_onboarding_brand::BrandErrorKind.EmptyContinue);
    assert(kui_ui::drawlist_has_text(dl, "Enter your company name to continue."));

    // Typing a live draft while names is empty updates primary preview immediately!
    kui_ui::type_text(ui, "Fieldwork");
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.error_kind == kui_onboarding_brand::BrandErrorKind.None);
    assert(kui_ui::drawlist_has_text(dl, "Fieldwork Assistant"));
    assert(kui_ui::drawlist_has_text(dl, "Hi, I'm the Fieldwork assistant – ask me anything about our products, plans or your account."));

    // Commit "Fieldwork" via Enter, then type live draft alias "FW" without committing -> preview shows "Also answers to" + "FW"
    kui_ui::press_key(ui, "Return");
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.names_count() == 1 && s.name_at(0) == "Fieldwork");

    kui_ui::type_text(ui, "FW");
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Also answers to"));
    assert(kui_ui::drawlist_has_text(dl, "FW"));

    // Add 4 more aliases (5 aliases total including live draft or committed) -> shows 3 pills + "+2" overflow pill!
    s.name_editor.set_text("");
    assert(s.add_name("FW, Fieldwork Co., FWC, FW Labs, FW Cloud"));
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.names_count() == 6);
    assert(kui_ui::drawlist_has_text(dl, "FW"));
    assert(kui_ui::drawlist_has_text(dl, "Fieldwork Co."));
    assert(kui_ui::drawlist_has_text(dl, "FWC"));
    assert(kui_ui::drawlist_has_text(dl, "+2"));
    assert(kui_ui::drawlist_has_text(dl, "6 names · Fieldwork"));
}

// 6. Specimen mode switching (Card / Chat / Email) + Accent swatches + Custom Hex Editor + Escape
fn test_specimen_modes_accent_swatches_and_custom_hex() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_onboarding_brand::new("ob-style");
    let _ = s.add_name("NW");
    s.clear_events();
    let base = kui_ui::eid_hash("ob-style");

    // Two frames so pro_pill_indicator measures surface & selected tab bounds
    ob_frame(s, ui, dl, 1280.0, 760.0);
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.specimen_mode == kui_onboarding_brand::BrandSpecimenMode.Card);
    assert(kui_ui::drawlist_has_text(dl, "Northwind Assistant"));

    // Switch to Chat via left toolbar mode tab
    assert(kui_ui::click_eid(ui, kui_onboarding_brand::mode_tab_eid(base, 1)));
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.specimen_mode == kui_onboarding_brand::BrandSpecimenMode.Chat);
    assert(kui_ui::drawlist_has_text(dl, "Does NW include team SSO?"));
    assert(kui_ui::drawlist_has_text(dl, "Yes — Northwind Business includes SAML SSO and SCIM out of the box."));

    // Switch to Email via left toolbar mode tab
    assert(kui_ui::click_eid(ui, kui_onboarding_brand::mode_tab_eid(base, 2)));
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.specimen_mode == kui_onboarding_brand::BrandSpecimenMode.Email);
    assert(kui_ui::drawlist_has_text(dl, "Northwind Support"));
    assert(kui_ui::drawlist_has_text(dl, "support@northwind.com"));

    // Switch back to Card via mode tab 0
    assert(kui_ui::click_eid(ui, kui_onboarding_brand::mode_tab_eid(base, 0)));
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.specimen_mode == kui_onboarding_brand::BrandSpecimenMode.Card);

    // Open Accent swatch picker
    assert(!s.palette_open);
    assert(!has_node_eid(ui, kui_ui::eid_child(base, "swatch-default")));
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "brand-kit-toggle")));
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.palette_open);
    assert(has_node_eid(ui, kui_ui::eid_child(base, "swatch-default")));
    assert(has_node_eid(ui, kui_onboarding_brand::swatch_eid(base, 0)));

    // Select Sky swatch (0x0190fe)
    assert(kui_ui::click_eid(ui, kui_onboarding_brand::swatch_eid(base, 0)));
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.has_brand_color && s.has_swatch_hex && s.brand_swatch_hex == 0x0190fe);
    var saw_sky = false;
    for ev in s.events {
        match ev {
            BrandColorChanged bc => { if bc.has_color && bc.hex == 0x0190fe { saw_sky = true; } },
            _ => {},
        }
    }
    assert(saw_sky);

    // Open #Hex custom fold
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "swatch-hex-btn")));
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.custom_hex_open);
    assert(kui_ui::drawlist_has_text(dl, "Token"));
    assert(kui_ui::drawlist_has_text(dl, "#0190FE"));
    assert(kui_ui::drawlist_has_text(dl, "#0F766E"));
    assert(kui_ui::drawlist_has_text(dl, "#C2410C"));

    // Click preset #0F766E
    assert(kui_ui::click_eid(ui, kui_onboarding_brand::preset_hex_eid(base, 0)));
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.brand_swatch_hex == 0x0f766e);
    assert(s.hex_editor.value[..] == "#0F766E");

    // Type invalid hex into persistent hex_editor and submit -> shows InvalidHex error
    ui.set_focus(s.hex_editor.id, false);
    s.hex_editor.set_text("badhex");
    kui_ui::press_key(ui, "Return");
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.error_kind == kui_onboarding_brand::BrandErrorKind.InvalidHex);
    assert(kui_ui::drawlist_has_text(dl, "Enter a 6-digit hex color like #2563EB."));

    // Type valid custom hex "#2563EB" and click Apply -> updates active token & emits BrandColorChanged
    s.hex_editor.set_text("#2563EB");
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "hex-apply")));
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.error_kind == kui_onboarding_brand::BrandErrorKind.None);
    assert(s.has_brand_color && s.brand_swatch_hex == 0x2563eb);
    assert(kui_ui::drawlist_has_text(dl, "#2563EB"));

    // Reset to monochrome swatch
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "swatch-default")));
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.has_brand_color && !s.has_swatch_hex);
    assert(kui_ui::drawlist_has_text(dl, "#171717 · Monochrome"));

    // Escape closes swatch picker and custom hex fold!
    kui_ui::press_key(ui, "Escape");
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.palette_open && !s.show_color_swatches && !s.custom_hex_open);
    assert(!has_node_eid(ui, kui_ui::eid_child(base, "swatch-default")));
}

// 7. Keyboard shortcuts (Backspace pop chip, Enter add/submit) + Top Bar / Footer events + Timed Toast
fn test_keyboard_shortcuts_and_chrome_events() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 100.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_onboarding_brand::new("ob-keys");
    let _ = s.add_name("NW");
    s.clear_events();
    let base = kui_ui::eid_hash("ob-keys");

    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.names_count() == 2);

    // Backspace on empty name input pops last brand chip ("NW")
    ui.set_focus(s.name_editor.id, false);
    kui_ui::press_key(ui, "Backspace");
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.names_count() == 1 && s.name_at(0) == "Northwind");

    // Type "NWC" and press Enter -> adds chip
    kui_ui::type_text(ui, "NWC");
    kui_ui::press_key(ui, "Return");
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.names_count() == 2 && s.name_at(1) == "NWC");
    assert(s.name_editor.value.len == 0);

    // Press Enter on empty input -> submits and shows timed toast
    kui_ui::press_key(ui, "Return");
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Brand identity saved — continuing to tone setup"));

    // After 2.7s toast expires cleanly
    kui_ui::advance_test_clock(2.7);
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(!kui_ui::drawlist_has_text(dl, "Brand identity saved — continuing to tone setup"));

    // Top bar Back, Log out, Footer Terms & Privacy events
    s.clear_events();
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "back")));
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "logout")));
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "terms")));
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "privacy")));
    ob_frame(s, ui, dl, 1280.0, 760.0);

    var saw_back = false;
    var saw_logout = false;
    var saw_terms = false;
    var saw_privacy = false;
    for ev in s.events {
        match ev {
            Back => { saw_back = true; },
            Logout => { saw_logout = true; },
            OpenLegal ol => {
                if ol.target[..] == "terms" { saw_terms = true; }
                if ol.target[..] == "privacy" { saw_privacy = true; }
            },
            _ => {},
        }
    }
    assert(saw_back && saw_logout && saw_terms && saw_privacy);
}

// 8. Responsive Desktop (1280px), Compact-Side (1080px <= 1120px), Flat layout, Mobile (390px), Dark & Chinese
fn test_responsive_desktop_compact_mobile_flat_dark_and_zh() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_onboarding_brand::new("ob-resp");
    let base = kui_ui::eid_hash("ob-resp");

    // --- Desktop (1280x760) ---
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(has_node_eid(ui, kui_ui::eid_child(base, "pv-pane")));
    assert(has_node_eid(ui, kui_ui::eid_child(base, "pv-tab-skel")));
    let side_b = ui.bounds_of(kui_ui::eid_child(base, "pv-side"));
    let spec_b = ui.bounds_of(kui_ui::eid_child(base, "pv-specimen"));
    let win_b = ui.bounds_of(kui_ui::eid_child(base, "pv-win"));
    let hint_b = ui.bounds_of(kui_ui::eid_child(base, "hint-slot"));
    assert(abs(side_b.size.width - 232.0) < 0.5);
    assert(abs(spec_b.size.height - 168.0) < 0.5);
    assert(hint_b.size.height >= 16.0);
    // Vertical glide settled at 56 + (24 - 128) = -48px
    assert(abs(win_b.origin.y - (-48.0)) < 1.0);
    assert(kui_ui::drawlist_has_text(dl, "Logged in as"));
    assert(kui_ui::drawlist_has_text(dl, "alex@northwind.com"));
    assert(kui_ui::drawlist_has_text(dl, "Your assistant"));
    assert(kui_ui::drawlist_has_text(dl, "Conversations"));
    assert(kui_ui::drawlist_has_text(dl, "Knowledge"));

    // Taller desktop viewport (1280x960) reveals full 4-col x 7-row Knowledge table row ("northwind.com" + "Learning")
    ob_frame(s, ui, dl, 1280.0, 960.0);
    assert(count_drawlist_text(dl, "northwind.com") == 1);
    assert(count_drawlist_text(dl, "Learning") == 1);

    // --- Compact-Side (1080x760 <= 1120px) ---
    ob_frame(s, ui, dl, 1080.0, 760.0);
    let compact_side_b = ui.bounds_of(kui_ui::eid_child(base, "pv-side"));
    assert(abs(compact_side_b.size.width - 52.0) < 0.5);

    // --- Flat Layout ---
    var s_flat = kui_onboarding_brand::new("ob-flat").with_layout(kui::AppShellLayout.Flat).with_show_back(false);
    let fbase = kui_ui::eid_hash("ob-flat");
    ob_frame(s_flat, ui, dl, 1280.0, 760.0);
    assert(has_node_eid(ui, kui_ui::eid_child(fbase, "pv-win")));
    assert(!has_node_eid(ui, kui_ui::eid_child(fbase, "back")));

    // --- Mobile (390x760 < 740px) + Dark + Chinese ---
    ui.dark_mode = true;
    ui.chinese = true;
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui);
    ob_frame(s, ui, dl, 390.0, 760.0);
    assert(!has_node_eid(ui, kui_ui::eid_child(base, "pv-pane")));
    assert(!kui_ui::drawlist_has_text(dl, "当前登录"));
    assert(kui_ui::drawlist_has_text(dl, "你的公司叫什么名字？"));
    assert(kui_ui::drawlist_has_text(dl, "品牌色"));
    assert(kui_ui::drawlist_has_text(dl, "返回"));
    assert(kui_ui::drawlist_has_text(dl, "退出登录"));
    let left_mob = ui.bounds_of(kui_ui::eid_child(base, "left-col"));
    assert(abs(left_mob.size.width - 390.0) < 1.0);

    kui::reset_theme();
}

// 9. Motion (vertical glide -92 -> -128, auto_type, auto_focus) vs reduced_motion
fn test_motion_glide_auto_type_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 50.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_onboarding_brand::new("ob-mot")
        .with_auto_focus(true)
        .with_auto_type("North");
    let base = kui_ui::eid_hash("ob-mot");

    // Frame 1 at t=0ms: auto_focus focuses name_editor, glide starts at -92 -> win.y = 56 + (24 - 92) = -12px
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(ui.is_focused(s.name_editor.id));
    let y0 = ui.bounds_of(kui_ui::eid_child(base, "pv-win")).origin.y;
    assert(abs(y0 - (-12.0)) < 1.0);
    assert(ui.needs_redraw);
    assert(s.name_editor.value.len == 0);

    // At t=200ms (~3 chars typed at 65ms/char, glide midway between -12 and -48)
    kui_ui::advance_test_clock(0.20);
    ob_frame(s, ui, dl, 1280.0, 760.0);
    let y_mid = ui.bounds_of(kui_ui::eid_child(base, "pv-win")).origin.y;
    assert(y_mid < y0 && y_mid > -48.0);
    assert(s.name_editor.value[..] == "Nor");

    // At t=500ms: glide settled at -48px, auto_type complete ("North")
    kui_ui::advance_test_clock(0.30);
    ob_frame(s, ui, dl, 1280.0, 760.0);
    let y_end = ui.bounds_of(kui_ui::eid_child(base, "pv-win")).origin.y;
    assert(abs(y_end - (-48.0)) < 0.5);
    assert(s.name_editor.value[..] == "North");
    assert(s.auto_type_halted);

    // With reduced_motion = true: both glide and auto_type settle on frame 1 immediately!
    var ui_rm = kui_ui::Ui { .. };
    kui::init(ui_rm);
    ui_rm.reduced_motion = true;
    var s_rm = kui_onboarding_brand::new("ob-rm").with_auto_type("NW");
    let rm_base = kui_ui::eid_hash("ob-rm");
    ob_frame(s_rm, ui_rm, dl, 1280.0, 760.0);
    let y_rm = ui_rm.bounds_of(kui_ui::eid_child(rm_base, "pv-win")).origin.y;
    assert(abs(y_rm - (-48.0)) < 0.5);
    assert(s_rm.name_editor.value[..] == "NW");
    assert(s_rm.auto_type_halted);
}

// 10. Loading shimmer skeleton, Empty state CTA restore, and session-isolated demo() via previews[16]
fn test_loading_empty_and_session_isolated_demo() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    // Loading state
    var s = kui_onboarding_brand::new("ob-states").with_loading(true);
    let base = kui_ui::eid_hash("ob-states");
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(has_node_eid(ui, kui_ui::eid_child(base, "loading-skeleton")));
    assert(!kui_ui::drawlist_has_text(dl, "What's your company called?"));

    // Empty state + CTA restore
    s.set_loading(false);
    s.set_empty(true);
    let _ = s.remove_name(0);
    assert(s.names_count() == 0);
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(has_node_eid(ui, kui_ui::eid_child(base, "empty-wrap")));
    assert(kui_ui::drawlist_has_text(dl, "No company name set"));
    assert(kui_ui::drawlist_has_text(dl, "Use domain suggestion"));

    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "empty-reset")));
    ob_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.is_empty());
    assert(s.names_count() == 1 && s.name_at(0) == "Northwind");
    assert(kui_ui::drawlist_has_text(dl, "What's your company called?"));

    // Session-isolated demo() across preview_slot 0 and preview_slot 1
    var ui_a = kui_ui::Ui { .. };
    var ui_b = kui_ui::Ui { .. };
    var dl_a = kui_ui::DrawList { .. };
    var dl_b = kui_ui::DrawList { .. };
    kui::init(ui_a);
    kui::init(ui_b);
    ui_a.reduced_motion = true;
    ui_b.reduced_motion = true;
    ui_a.preview_slot = 0;
    ui_b.preview_slot = 1;

    demo_frame(ui_a, dl_a, 1280.0, 760.0);
    demo_frame(ui_b, dl_b, 1280.0, 760.0);

    // Mutate session A (switch to Email mode & remove Northwind)
    let demo_base = kui_ui::eid_hash("onboarding-brand");
    assert(kui_ui::click_eid(ui_a, kui_onboarding_brand::mode_tab_eid(demo_base, 2)));
    demo_frame(ui_a, dl_a, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl_a, "Northwind Support"));

    // Session B remains completely unaffected in Card mode!
    demo_frame(ui_b, dl_b, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl_b, "Northwind Assistant"));
    assert(!kui_ui::drawlist_has_text(dl_b, "Northwind Support"));

    // Fresh Ui on slot 0 re-initializes cleanly via begin_demo
    var ui_fresh = kui_ui::Ui { .. };
    var dl_fresh = kui_ui::DrawList { .. };
    kui::init(ui_fresh);
    ui_fresh.reduced_motion = true;
    ui_fresh.preview_slot = 0;
    demo_frame(ui_fresh, dl_fresh, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl_fresh, "Northwind Assistant"));
}
