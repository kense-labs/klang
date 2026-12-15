// Comprehensive 100% parity unit test suite for KUI Pro `onboarding-website` (`OnboardingWebsiteScreen`):
//   - All 3 upstream Rust unit tests (normalize_domain, is_valid_domain, chip add/dedup/validate/remove)
//   - Edge cases: 253-char max len, 63-char label max, punycode `xn--` TLD, whitespace/userinfo/port stripping,
//     derive_brand_title (incl. `developer.`), infer_source_kind, domain_page_estimate, dynamic 16-domain cap
//   - All builders & mutators (with_email/placeholder, with_product, with_layout Inset/Flat, with_step,
//     with_show_back, with_domains, with_auto_focus, with_auto_type, with_loading/set_loading, with_empty/set_empty)
//   - Desktop (1280x760), Compact-sidebar (1120x760), and Mobile (390x760) responsive layout + zero invented pills
//   - Same-frame live update (zero 1-frame stale bug) across chips, crawl card, Knowledge table, and Q&A citation
//   - Persistent `kui::Editor` (Left/Right/Home/End/middle-edit/Cmd+A) + comma/space delimiter stripping
//   - Keyboard shortcuts (`/` focus, `Backspace` pop chip vs delete char, `Escape` dismiss error, `Return`/`Enter`)
//   - Loading skeleton, Empty state CTA, Chinese localization, motion/reduced-motion, timed toast, & session isolation

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.onboarding_website;

fn obw_frame(
    s: kui_onboarding_website::OnboardingWebsiteScreen&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_onboarding_website::render(s, ui);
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
    let el = kui_onboarding_website::demo(ui);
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

fn has_text_node(ui: const kui_ui::Ui&, needle: const u8[:]) -> bool {
    for n in ui.nodes {
        if n.payload == kui_ui::NodePayloadKind.Text && n.data_len > 0 {
            let s = ui.node_str(n.data_offset, n.data_len);
            if find(s, needle) >= 0 { return true; }
        }
    }
    false
}

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

// 1. Upstream Rust Test #1: `domain_normalization_strips_scheme_www_port_and_paths`
fn test_domain_normalization_strips_scheme_www_port_and_paths() {
    assert(
        kui_onboarding_website::normalize_domain("  HTTPS://www.Northwind.com:8443/docs/getting-started?tab=1#top ")[..]
        == "northwind.com"
    );
    assert(
        kui_onboarding_website::normalize_domain("http://docs.northwind.com/api/v2,")[..]
        == "docs.northwind.com"
    );
    assert(
        kui_onboarding_website::normalize_domain("www.help.acme.co.uk.")[..]
        == "help.acme.co.uk"
    );
    // Additional edge cases: userinfo with scheme vs raw email without scheme, semicolons, tabs, trailing dots
    assert(
        kui_onboarding_website::normalize_domain("https://user:pass@www.Example.org:443/path#frag")[..]
        == "example.org"
    );
    assert(
        kui_onboarding_website::normalize_domain("alex@northwind.com")[..]
        == "alex@northwind.com"
    );
    assert(
        kui_onboarding_website::normalize_domain("\t ; https://developer.northwind.com/ ; \n")[..]
        == "developer.northwind.com"
    );
    assert(kui_onboarding_website::normalize_domain("  ,;  ").len == 0);
}

// 2. Upstream Rust Test #2: `domain_validation_rejects_partial_or_malformed_hosts` + RFC/punycode/brand helpers
fn test_domain_validation_and_helpers() {
    assert(kui_onboarding_website::is_valid_domain("northwind.com"));
    assert(kui_onboarding_website::is_valid_domain("docs.northwind.co.uk"));
    assert(!kui_onboarding_website::is_valid_domain("northwin"));
    assert(!kui_onboarding_website::is_valid_domain("northwind.c"));
    assert(!kui_onboarding_website::is_valid_domain("-bad.com"));
    assert(!kui_onboarding_website::is_valid_domain("alex@northwind.com"));
    assert(!kui_onboarding_website::is_valid_domain("not a domain"));

    // Punycode `xn--` TLD support, whitespace rejection, label <= 63, hostname <= 253
    assert(kui_onboarding_website::is_valid_domain("example.xn--p1ai"));
    assert(kui_onboarding_website::is_valid_domain("sub.example.xn--fiqs8s"));
    assert(!kui_onboarding_website::is_valid_domain("example.xn--a"));
    assert(!kui_onboarding_website::is_valid_domain("example.xn---"));
    assert(!kui_onboarding_website::is_valid_domain("bad-.com"));
    assert(!kui_onboarding_website::is_valid_domain("a..b.com"));
    assert(!kui_onboarding_website::is_valid_domain("tab\t.com"));
    assert(!kui_onboarding_website::is_valid_domain("line\n.com"));
    assert(!kui_onboarding_website::is_valid_domain("host:8080"));
    assert(!kui_onboarding_website::is_valid_domain("host/path"));

    // 63-byte label passes; 64-byte label fails
    var lbl63: u8[..80] = [];
    for _ in 0..63 { lbl63.push('a'); }
    lbl63.append(".com");
    assert(kui_onboarding_website::is_valid_domain(lbl63));
    var lbl64: u8[..80] = [];
    for _ in 0..64 { lbl64.push('a'); }
    lbl64.append(".com");
    assert(!kui_onboarding_website::is_valid_domain(lbl64));

    // 253-byte hostname passes; 254-byte hostname fails
    var host253: u8[..260] = [];
    for _ in 0..4 {
        for _ in 0..60 { host253.push('a'); }
        host253.push('.');
    }
    // 4 * 61 = 244 bytes so far; append "aaaaa.com" (9 bytes) -> 253 bytes
    host253.append("aaaaa.com");
    assert(host253.len == 253);
    assert(kui_onboarding_website::is_valid_domain(host253));

    var host254: u8[..260] = [];
    host254.append("a");
    host254.append(host253);
    assert(host254.len == 254);
    assert(!kui_onboarding_website::is_valid_domain(host254));

    // `derive_brand_title` including `developer.` prefix
    assert(kui_onboarding_website::derive_brand_title("northwind.com")[..] == "Northwind");
    assert(kui_onboarding_website::derive_brand_title("docs.northwind.com")[..] == "Northwind");
    assert(kui_onboarding_website::derive_brand_title("developer.acme.io")[..] == "Acme");
    assert(kui_onboarding_website::derive_brand_title("help.lumen.ai")[..] == "Lumen");
    assert(kui_onboarding_website::derive_brand_title("support.kense.dev")[..] == "Kense");
    assert(kui_onboarding_website::derive_brand_title("")[..] == "Workspace");

    // `domain_page_estimate` deterministic range [24, 163]
    let p1 = kui_onboarding_website::domain_page_estimate("northwind.com");
    let p2 = kui_onboarding_website::domain_page_estimate("northwind.com");
    assert(p1 == p2 && p1 >= 24 && p1 < 164);
}

// 3. Upstream Rust Test #3: `chip_addition_deduplication_validation_and_removal_work` + events & 16-domain capacity
fn test_chip_addition_deduplication_validation_and_removal() {
    var s = kui_onboarding_website::new("test-obw");

    // Invalid domain sets error message and leaves chips empty.
    let _, ok_bad = s.try_add_domain("northwind.c");
    assert(!ok_bad);
    assert(s.has_invalid_message());
    assert(s.invalid_message() == "Enter a valid domain like northwind.com or docs.northwind.com");
    assert(s.domains().len == 0);

    // Valid URL normalizes, clears error, adds chip, and emits DomainAdded + DomainsChanged.
    let first, ok1 = s.try_add_domain("https://www.Northwind.com/pricing");
    assert(ok1);
    assert(first[..] == "northwind.com");
    assert(!s.has_invalid_message());
    assert(s.events.len == 2);
    match s.events[0] {
        DomainAdded d => { assert(d.domain[..] == "northwind.com"); },
        _ => { assert(false); },
    }
    match s.events[1] {
        DomainsChanged dc => { assert(dc.count == 1 && dc.domains_csv[..] == "northwind.com"); },
        _ => { assert(false); },
    }

    // Duplicate domain is idempotent (no new event); subdomain adds a second chip.
    let dup_val, ok_dup = s.try_add_domain("NORTHWIND.COM");
    assert(ok_dup && dup_val[..] == "northwind.com");
    assert(s.events.len == 2);
    let _, ok2 = s.try_add_domain("https://docs.northwind.com/reference");
    assert(ok2);
    assert(s.domains().len == 2);
    assert(s.domains()[0][..] == "northwind.com");
    assert(s.domains()[1][..] == "docs.northwind.com");

    // Backspace-equivalent pop removes the last chip first.
    let popped, ok_pop = s.pop_last_domain();
    assert(ok_pop && popped[..] == "docs.northwind.com");
    assert(s.domains().len == 1);
    assert(s.domains()[0][..] == "northwind.com");

    // Submitting with a valid chip succeeds and emits Continue.
    s.clear_events();
    assert(s.submit_continue());
    assert(s.events.len == 1);
    match s.events[0] {
        Continue c => { assert(c.count == 1 && c.domains_csv[..] == "northwind.com"); },
        _ => { assert(false); },
    }

    // Removing index 0 empties the list; submitting empty fails with error.
    let rem0, ok_rm = s.remove_domain(0);
    assert(ok_rm && rem0[..] == "northwind.com");
    assert(s.domains().len == 0);
    assert(!s.submit_continue());
    assert(s.invalid_message() == "Add your company website domain to continue.");

    // Dynamic list holds up to 16 unique domains cleanly.
    for i in 0..16 {
        let _, ok_i = s.try_add_domain(str("site", i, ".example.com"));
        assert(ok_i);
    }
    assert(s.domains().len == 16);
    let _, ok_17 = s.try_add_domain("site16.example.com");
    assert(!ok_17);
    assert(s.domains().len == 16);
}

// 4. Builders, email-derived placeholder, layout modes, loading/empty mutators
fn test_builders_and_email_placeholder() {
    let seed: (const u8[:])[4] = [
        "https://www.Acme.io/docs",
        "ACME.IO",
        "not-valid",
        "developer.acme.io",
    ];
    var s = kui_onboarding_website::new("obw-b")
        .with_email("mina@acme.io")
        .with_product("Kense")
        .with_layout(kui_onboarding_website::OnboardingWebsiteLayout.Flat)
        .with_step(3, 5)
        .with_show_back(true)
        .with_domains(seed)
        .with_auto_focus(true)
        .with_auto_type("docs.acme.io")
        .with_loading(true)
        .with_empty(true);

    assert(s.email[..] == "mina@acme.io");
    assert(s.product[..] == "Kense");
    assert(s.layout == kui_onboarding_website::OnboardingWebsiteLayout.Flat);
    assert(s.step == 3 && s.steps == 5);
    assert(s.show_back);
    assert(s.domains().len == 2);
    assert(s.domains()[0][..] == "acme.io");
    assert(s.domains()[1][..] == "developer.acme.io");
    assert(s.placeholder_domain()[..] == "acme.io");
    assert(s.auto_focus && s.auto_type[..] == "docs.acme.io");
    assert(s.is_loading() && s.is_empty());

    s.set_loading(false);
    s.set_empty(false);
    assert(!s.is_loading() && !s.is_empty());

    // Invalid email host falls back to "northwind.com" placeholder
    let fallback = kui_onboarding_website::new("obw-fb").with_email("local-user");
    assert(fallback.placeholder_domain()[..] == "northwind.com");
}

// 5. Desktop (1280x760), Compact-sidebar (1120x760), Flat layout, and Mobile (390x760) + NO invented suggestion pills
fn test_desktop_compact_flat_and_mobile_layouts() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_onboarding_website::new("obw-layout");
    let base = kui_ui::eid_hash("obw-layout");

    // --- Desktop (1280x760) ---
    obw_frame(s, ui, dl, 1280.0, 760.0);
    obw_frame(s, ui, dl, 1280.0, 760.0);

    // Top bar (56px), Footer (48px), Split 50/50, 232px sidebar, vertical glide (-620px)
    let top_b = ui.bounds_of(key(base, "top-bar"));
    let foot_b = ui.bounds_of(key(base, "footer"));
    let left_b = ui.bounds_of(key(base, "left-main"));
    let prev_b = ui.bounds_of(key(base, "preview-layer"));
    let side_b = ui.bounds_of(key(base, "preview-side"));
    let win_b = ui.bounds_of(key(base, "preview-win"));

    assert(abs(top_b.size.height - 56.0) < 0.5);
    assert(abs(foot_b.size.height - 48.0) < 0.5);
    assert(abs(left_b.size.width - 640.0) < 1.0);
    assert(abs(prev_b.origin.x - 640.0) < 1.0 && abs(prev_b.size.width - 640.0) < 1.0);
    assert(abs(side_b.size.width - 232.0) < 0.5);
    // Vertical glide shifts preview-win upward by -620px from preview-layer content top (56 + 24 = 80)
    assert(abs(win_b.origin.y - (80.0 - 620.0)) < 1.5);

    // Rust parity copy present; ZERO invented suggestion pills (`docs.northwind.com` / `help.northwind.com` must NOT appear)
    assert(kui_ui::drawlist_has_text(dl, "Lumen"));
    assert(kui_ui::drawlist_has_text(dl, "Logged in as"));
    assert(kui_ui::drawlist_has_text(dl, "alex@northwind.com"));
    assert(kui_ui::drawlist_has_text(dl, "Log out"));
    assert(kui_ui::drawlist_has_text(dl, "What's your company's website?"));
    assert(kui_ui::drawlist_has_text(dl, "northwind.com")); // email-derived placeholder
    assert(kui_ui::drawlist_has_text(dl, "Can I change my plan mid-month?"));
    assert(kui_ui::drawlist_has_text(dl, "© 2026 Lumen"));
    assert(!kui_ui::drawlist_has_text(dl, "docs.northwind.com"));
    assert(!kui_ui::drawlist_has_text(dl, "help.northwind.com"));
    assert(!has_node_eid(ui, key(base, "top-back")));

    // Accessibility roles & reserved hint slot
    let ed_n = kui_ui::find_node_by_aria_label(ui, "Website or docs domain");
    assert(ed_n >= 0 && ui.nodes[ed_n].style.role == kgpui::Role.TextInput && ui.nodes[ed_n].style.tab_index == 0);
    let add_n = kui_ui::find_node_by_aria_label(ui, "Add domain");
    assert(add_n >= 0 && ui.nodes[add_n].style.role == kgpui::Role.Button);
    let go_n = kui_ui::find_node_by_aria_label(ui, "Continue");
    assert(go_n >= 0 && ui.nodes[go_n].style.role == kgpui::Role.Button);
    let hint_b = ui.bounds_of(key(base, "hint-slot"));
    assert(hint_b.size.height >= 16.0);

    // --- Compact sidebar breakpoint (1120px <= 1180px) ---
    obw_frame(s, ui, dl, 1120.0, 760.0);
    obw_frame(s, ui, dl, 1120.0, 760.0);
    assert(abs(ui.bounds_of(key(base, "preview-side")).size.width - 52.0) < 0.5);

    // --- Flat layout framing ---
    var flat = kui_onboarding_website::new("obw-flat")
        .with_layout(kui_onboarding_website::OnboardingWebsiteLayout.Flat)
        .with_show_back(true)
        .with_email("sam@cobalt.dev")
        .with_product("Cobalt");
    let fbase = kui_ui::eid_hash("obw-flat");
    obw_frame(flat, ui, dl, 1280.0, 760.0);
    assert(has_node_eid(ui, key(fbase, "top-back")));
    assert(kui_ui::drawlist_has_text(dl, "Back"));
    assert(kui_ui::drawlist_has_text(dl, "sam@cobalt.dev"));
    assert(kui_ui::drawlist_has_text(dl, "cobalt.dev"));
    assert(kui_ui::drawlist_has_text(dl, "© 2026 Cobalt"));
    // Inset body column has 1px win border + 8px top margin (= +9px), while Flat has 1px win border only (+1px)
    let inset_dy = ui.bounds_of(key(base, "preview-body")).origin.y - ui.bounds_of(key(base, "preview-win")).origin.y;
    let flat_dy = ui.bounds_of(key(fbase, "preview-body")).origin.y - ui.bounds_of(key(fbase, "preview-win")).origin.y;
    assert(abs(inset_dy - 9.0) < 0.5);
    assert(abs(flat_dy - 1.0) < 0.5);

    // --- Mobile (390x760 < 740px) in dark mode ---
    ui.dark_mode = true;
    obw_frame(s, ui, dl, 390.0, 760.0);
    obw_frame(s, ui, dl, 390.0, 760.0);
    assert(!has_node_eid(ui, key(base, "preview-layer")));
    assert(!kui_ui::drawlist_has_text(dl, "Logged in as"));
    assert(kui_ui::drawlist_has_text(dl, "Log out"));
    let mob_in = ui.bounds_of(key(base, "input-box"));
    assert(mob_in.origin.x >= 19.0 && mob_in.origin.x + mob_in.size.width <= 371.0);
    let mob_root_idx = kui_ui::find_node_by_id(ui, "obw-layout");
    assert(mob_root_idx >= 0 && kui_ui::to_hex_rgb(ui.nodes[mob_root_idx].style.bg) == 0x0f0f10);
    ui.dark_mode = false;
}

// 6. Zero 1-frame stale render bug + persistent Editor + comma/space delimiter + live Knowledge table & Q&A update
fn test_same_frame_live_preview_and_persistent_editor() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_onboarding_website::new("obw-live");
    let base = kui_ui::eid_hash("obw-live");
    obw_frame(s, ui, dl, 1280.0, 760.0);

    // Focus persistent editor and test Left/Right/middle-edit across frames!
    ui.set_focus(s.domain_editor.id, false);
    kui_ui::type_text(ui, "north.com");
    obw_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.domain_editor.value[..] == "north.com");
    assert(s.domain_editor.cursor == 9);

    // Move cursor left 4 times (before ".com") and insert "wind" -> "northwind.com"
    kui_ui::press_key(ui, "Left");
    kui_ui::press_key(ui, "Left");
    kui_ui::press_key(ui, "Left");
    kui_ui::press_key(ui, "Left");
    obw_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.domain_editor.cursor == 5);
    kui_ui::type_text(ui, "wind");
    obw_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.domain_editor.value[..] == "northwind.com");

    // Click `+` button -> MUST update chip, crawl card, Knowledge table, AND Q&A citation on the VERY SAME frame!
    assert(kui_ui::click_eid(ui, key(base, "add-domain")));
    obw_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.domains().len == 1 && s.domains()[0][..] == "northwind.com");
    assert(s.domain_editor.value.len == 0);
    assert(kui_ui::drawlist_has_text(dl, "Knowledge"));
    assert(kui_ui::drawlist_has_text(dl, "Website"));
    assert(kui_ui::drawlist_has_text(dl, "Scanned 1 source"));
    assert(kui_ui::drawlist_has_text(dl, "Northwind Assistant"));
    assert(has_text_node(ui, "northwind.com/pricing"));
    assert(has_text_node(ui, "Sources"));
    assert(has_text_node(ui, "Indexing"));
    assert(kui_ui::drawlist_has_text(dl, "Add another domain or press Enter to continue"));

    // Tall desktop viewport exposes the Q&A footer citation pill inside the visible DrawList too
    obw_frame(s, ui, dl, 1280.0, 860.0);
    assert(kui_ui::drawlist_has_text(dl, "northwind.com/pricing"));
    obw_frame(s, ui, dl, 1280.0, 760.0);

    // Type invalid token + space -> strips trailing space while showing error (parity with Rust .rs:611)
    ui.set_focus(s.domain_editor.id, false);
    kui_ui::type_text(ui, "badhost ");
    obw_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.domain_editor.value[..] == "badhost");
    assert(s.has_invalid_message());
    assert(kui_ui::drawlist_has_text(dl, "Enter a valid domain"));

    // Ctrl+A + replace with valid docs domain + comma -> commits second chip on the same frame!
    kui_ui::press_key(ui, "a", false, true);
    kui_ui::type_text(ui, "docs.northwind.com,");
    obw_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.has_invalid_message());
    assert(s.domain_editor.value.len == 0);
    assert(s.domains().len == 2 && s.domains()[1][..] == "docs.northwind.com");
    assert(kui_ui::drawlist_has_text(dl, "Docs"));
    assert(kui_ui::drawlist_has_text(dl, "Scanned 2 sources"));
    // Vertical glide advances by -6px per domain (2 domains -> -632px)
    assert(abs(ui.bounds_of(key(base, "preview-win")).origin.y - (80.0 - 632.0)) < 1.5);

    // Click remove on chip 1 (`docs.northwind.com`) -> removed on the VERY SAME frame!
    let rm1 = kui_ui::eid_index(key(base, "rm-dom"), 1);
    assert(kui_ui::click_eid(ui, rm1));
    obw_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.domains().len == 1);
    assert(!kui_ui::drawlist_has_text(dl, "docs.northwind.com"));
    assert(kui_ui::drawlist_has_text(dl, "Scanned 1 source"));

    // Toggle crawl details fold button collapses extracted facts
    assert(s.crawl_details_open);
    assert(kui_ui::click_eid(ui, key(base, "crawl-fold-btn")));
    obw_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.crawl_details_open);
    assert(!has_node_eid(ui, key(base, "extracted-facts-fold")));
}

// 7. Keyboard shortcuts (`/`, `Backspace` chip pop vs char delete, `Escape`, `Return`/`Enter`) & Chrome events + Toast
fn test_keyboard_shortcuts_and_chrome_events() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 5.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_onboarding_website::new("obw-keys").with_show_back(true);
    let base = kui_ui::eid_hash("obw-keys");
    obw_frame(s, ui, dl, 1280.0, 760.0);
    assert(!ui.is_focused(s.domain_editor.id));

    // `/` focuses blurred domain editor without typing `/` into it
    kui_ui::press_key(ui, "/");
    obw_frame(s, ui, dl, 1280.0, 760.0);
    assert(ui.is_focused(s.domain_editor.id));
    assert(s.domain_editor.value.len == 0);

    // Pressing Return on empty editor with 0 domains shows validation error
    kui_ui::press_key(ui, "Return");
    obw_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.has_invalid_message());
    assert(kui_ui::drawlist_has_text(dl, "Add your company website domain to continue."));

    // Escape dismisses error while focused
    kui_ui::press_key(ui, "Escape");
    obw_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.has_invalid_message());

    // Type domain and press Return -> commits chip
    kui_ui::type_text(ui, "help.northwind.com");
    kui_ui::press_key(ui, "Return");
    obw_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.domains().len == 1 && s.domains()[0][..] == "help.northwind.com");
    assert(kui_ui::drawlist_has_text(dl, "Help center"));

    // Type "a" then Backspace -> deletes "a" ONLY, must NOT pop chip!
    kui_ui::type_text(ui, "a");
    obw_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.domain_editor.value[..] == "a");
    kui_ui::press_key(ui, "Backspace");
    obw_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.domain_editor.value.len == 0);
    assert(s.domains().len == 1);

    // Backspace on ALREADY empty focused editor -> pops last chip!
    kui_ui::press_key(ui, "Backspace");
    obw_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.domains().len == 0);

    // Escape dismisses error even when editor is blurred
    let _, _ = s.try_add_domain("bad");
    ui.clear_focus();
    obw_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.has_invalid_message());
    kui_ui::press_key(ui, "Escape");
    obw_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.has_invalid_message());

    // Add domain + click Continue -> emits Continue + shows timed toast
    let _, _ = s.try_add_domain("northwind.com");
    s.clear_events();
    obw_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui, key(base, "continue-btn")));
    obw_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.events.len == 1);
    match s.events[0] {
        Continue c => { assert(c.count == 1 && c.domains_csv[..] == "northwind.com"); },
        _ => { assert(false); },
    }
    assert(kui_ui::drawlist_has_text(dl, "Domains saved"));

    // Chrome buttons: Back, Log out, Terms, Privacy emit exact events
    s.clear_events();
    assert(kui_ui::click_eid(ui, key(base, "top-back")));
    obw_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui, key(base, "logout-btn")));
    obw_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui, key(base, "foot-terms")));
    obw_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui, key(base, "foot-privacy")));
    obw_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.events.len == 4);
    match s.events[0] { Back => {}, _ => { assert(false); } }
    match s.events[1] { Logout => {}, _ => { assert(false); } }
    match s.events[2] { OpenLegal l => { assert(l.title[..] == "Terms"); }, _ => { assert(false); } }
    match s.events[3] { OpenLegal l => { assert(l.title[..] == "Privacy"); }, _ => { assert(false); } }
}

// 8. Loading skeleton, Empty state CTA, auto_focus, auto_type, and Chinese localization
fn test_loading_empty_auto_type_and_localization() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    // Loading skeleton
    var s = kui_onboarding_website::new("obw-states").with_loading(true);
    let base = kui_ui::eid_hash("obw-states");
    obw_frame(s, ui, dl, 1280.0, 760.0);
    assert(has_node_eid(ui, key(base, "loading-skeleton")));
    assert(!has_node_eid(ui, key(base, "input-box")));

    // Empty state + "Add website" CTA exits empty state and focuses editor
    s.set_loading(false);
    s.set_empty(true);
    obw_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "No knowledge domains yet"));
    assert(kui_ui::drawlist_has_text(dl, "Add website"));
    assert(kui_ui::click_eid(ui, key(base, "empty-start")));
    obw_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.is_empty());
    assert(ui.is_focused(s.domain_editor.id));
    assert(has_node_eid(ui, key(base, "input-box")));

    // `auto_focus` + `auto_type` progression
    var at = kui_onboarding_website::new("obw-auto")
        .with_auto_focus(true)
        .with_auto_type("acme.io");
    obw_frame(at, ui, dl, 1280.0, 760.0);
    assert(ui.is_focused(at.domain_editor.id));
    kui_ui::advance_test_clock(0.22); // 220ms -> floor(220/70) = 3 chars ("acm")
    obw_frame(at, ui, dl, 1280.0, 760.0);
    assert(at.domain_editor.value[..] == "acm");
    kui_ui::advance_test_clock(0.40); // 620ms >= 7*70ms -> commits "acme.io" and clears editor
    obw_frame(at, ui, dl, 1280.0, 760.0);
    assert(at.domains().len == 1 && at.domains()[0][..] == "acme.io");
    assert(at.domain_editor.value.len == 0);

    // Chinese localization
    ui.chinese = true;
    obw_frame(at, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "您的公司网站是什么？"));
    assert(kui_ui::drawlist_has_text(dl, "退出登录"));
    assert(kui_ui::drawlist_has_text(dl, "知识库"));
    assert(kui_ui::drawlist_has_text(dl, "已扫描 1 个来源"));
    assert(kui_ui::drawlist_has_text(dl, "服务条款"));
    assert(kui_ui::drawlist_has_text(dl, "隐私政策"));
}

// 9. Motion springs (intro glide -548 -> -620, reduced motion bypass) & session-isolated `demo()`
fn test_motion_and_session_isolation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    // Active motion: intro glide begins at -548px at t=0 and reaches -620px at t>=0.95s
    var m = kui_onboarding_website::new("obw-motion");
    let mbase = kui_ui::eid_hash("obw-motion");
    obw_frame(m, ui, dl, 1280.0, 760.0);
    let y0 = ui.bounds_of(key(mbase, "preview-win")).origin.y;
    assert(abs(y0 - (80.0 - 548.0)) < 2.0);
    assert(ui.needs_redraw);

    kui_ui::advance_test_clock(1.10);
    obw_frame(m, ui, dl, 1280.0, 760.0);
    let y1 = ui.bounds_of(key(mbase, "preview-win")).origin.y;
    assert(abs(y1 - (80.0 - 620.0)) < 2.0);

    // Session-isolated `demo()` via `ui.preview_slot`: mutations in slot 0 must NOT leak to slot 1
    var ui0 = kui_ui::Ui { reduced_motion: true, preview_slot: 0, .. };
    var ui1 = kui_ui::Ui { reduced_motion: true, preview_slot: 1, .. };
    var dl0 = kui_ui::DrawList { .. };
    var dl1 = kui_ui::DrawList { .. };
    kui::init(ui0);
    kui::init(ui1);

    demo_frame(ui0, dl0, 1280.0, 760.0);
    demo_frame(ui1, dl1, 1280.0, 760.0);

    let dbase = kui_ui::eid_hash("onboarding-website");
    ui0.set_focus(key(dbase, "domain-editor"), false);
    kui_ui::type_text(ui0, "slot0.example.com,");
    demo_frame(ui0, dl0, 1280.0, 760.0);
    demo_frame(ui1, dl1, 1280.0, 760.0);

    assert(kui_ui::drawlist_has_text(dl0, "slot0.example.com"));
    assert(!kui_ui::drawlist_has_text(dl1, "slot0.example.com"));
}

fn main() {
    test_domain_normalization_strips_scheme_www_port_and_paths();
    test_domain_validation_and_helpers();
    test_chip_addition_deduplication_validation_and_removal();
    test_builders_and_email_placeholder();
    test_desktop_compact_flat_and_mobile_layouts();
    test_same_frame_live_preview_and_persistent_editor();
    test_keyboard_shortcuts_and_chrome_events();
    test_loading_empty_auto_type_and_localization();
    test_motion_and_session_isolation();
}
