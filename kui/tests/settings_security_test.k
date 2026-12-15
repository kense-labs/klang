// Comprehensive 1:1 parity tests for KUI Pro `settings-security` (SettingsSecurityScreen):
//   1. Port of Rust `domain_and_cidr_validation_rules` (+ IPv4/IPv6/bare-IP/scheme/label/TLD edge cases)
//   2. Port of Rust `domain_verification_sso_lock_cidr_and_sign_out_workflow`
//   3. Dynamic 16-slot domains & IP allowlist ranges (with optional label badges, dedup, hover-reveal remove)
//   4. Monochrome `pro_switch_aria(..., use_blue: false)` zero duplicate labels + locked-switch 1-frame guard
//   5. Persistent `Editor`s (`domain_ed`, `range_ed`, `range_label_ed`, `meta_ed`), auto-focus, Return/Escape/Blur save
//   6. Real `clipboard_write` on Audience URI / ACS URL / DNS TXT + 1.8s expiry (even under `reduced_motion`)
//   7. Anchored floating `Session length` popover via `place_flyout`, keyboard nav (`Down`/`j`/`Up`/`k`/`Return`/`Escape`), outside click, & global `Escape` priority chain
//   8. Loading skeleton (`with_loading`/`set_loading`), empty state (`with_empty`/`set_empty`), standalone & custom user/workspace builders
//   9. `AppShellPreset.Settings`, desktop vs container-measured narrow (<600px) & mobile (390px) breakpoints, dark mode, Chinese i18n, & `preview_slot` session isolation.

import std;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.settings_security;

fn ss_frame(
    s: kui_settings_security::SettingsSecurityScreen&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 1850.0,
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
    h: f32 = 1400.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_settings_security::demo(ui);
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

fn count_exact_text(dl: const kui_ui::DrawList&, target: const u8[:]) -> i64 {
    var count: i64 = 0;
    for t in dl.texts {
        let lo: i64 = t.text_offset;
        let hi = lo + t.text_len;
        if lo >= 0 && hi <= dl.text_buf.len && dl.text_buf[lo..hi] == target {
            count += 1;
        }
    }
    count
}

fn node_opacity(ui: const kui_ui::Ui&, id: u64) -> f32 {
    for n in ui.nodes {
        if n.eid == id { return n.style.opacity; }
    }
    -1.0
}

fn node_checked(ui: const kui_ui::Ui&, id: u64) -> bool {
    for n in ui.nodes {
        if n.eid == id { return n.style.checked; }
    }
    false
}

// 1. Direct port of Rust `domain_and_cidr_validation_rules` + thorough edge cases
fn test_domain_and_cidr_validation_rules() {
    // Domain normalization & validation
    let d1, ok1 = kui_settings_security::normalize_and_validate_domain(" https://Acme.CO.uk/ ");
    assert(ok1 && d1 == "acme.co.uk");

    let d2, ok2 = kui_settings_security::normalize_and_validate_domain("http://@Sub-1.Example.ORG///");
    assert(ok2 && d2 == "sub-1.example.org");

    let d3, ok3 = kui_settings_security::normalize_and_validate_domain("@acme.com");
    assert(ok3 && d3 == "acme.com");

    let _, bad1 = kui_settings_security::normalize_and_validate_domain("localhost");
    assert(!bad1);
    let _, bad2 = kui_settings_security::normalize_and_validate_domain("-bad.com");
    assert(!bad2);
    let _, bad3 = kui_settings_security::normalize_and_validate_domain("bad-.com");
    assert(!bad3);
    let _, bad4 = kui_settings_security::normalize_and_validate_domain("bad..com");
    assert(!bad4);
    let _, bad5 = kui_settings_security::normalize_and_validate_domain(".acme.com");
    assert(!bad5);
    let _, bad6 = kui_settings_security::normalize_and_validate_domain("acme.com.");
    assert(!bad6);
    let _, bad7 = kui_settings_security::normalize_and_validate_domain("acme.c");
    assert(!bad7);
    let _, bad8 = kui_settings_security::normalize_and_validate_domain("acme.123");
    assert(!bad8);
    let _, bad9 = kui_settings_security::normalize_and_validate_domain("bad_host.com");
    assert(!bad9);
    let _, bad10 = kui_settings_security::normalize_and_validate_domain("acme.com/path");
    assert(!bad10);
    let _, bad11 = kui_settings_security::normalize_and_validate_domain("   ");
    assert(!bad11);

    // Label > 63 bytes rejected
    var long_dom: u8[>..] = [];
    for _ in 0..64 { long_dom.push('a'); }
    long_dom.append(".com");
    let _, bad_long = kui_settings_security::normalize_and_validate_domain(long_dom);
    assert(!bad_long);

    // IPv4 & IPv6 CIDR normalization & validation
    let c1, cok1 = kui_settings_security::normalize_and_validate_cidr("203.0.113.0/24");
    assert(cok1 && c1 == "203.0.113.0/24");

    let c2, cok2 = kui_settings_security::normalize_and_validate_cidr("10.0.0.5");
    assert(cok2 && c2 == "10.0.0.5/32");

    let c3, cok3 = kui_settings_security::normalize_and_validate_cidr("0.0.0.0/0");
    assert(cok3 && c3 == "0.0.0.0/0");

    let c4, cok4 = kui_settings_security::normalize_and_validate_cidr("2001:DB8::/32");
    assert(cok4 && c4 == "2001:db8::/32");

    let c5, cok5 = kui_settings_security::normalize_and_validate_cidr("2001:DB8::1");
    assert(cok5 && c5 == "2001:db8::1/128");

    let c6, cok6 = kui_settings_security::normalize_and_validate_cidr("::1");
    assert(cok6 && c6 == "::1/128");

    let _, cbad1 = kui_settings_security::normalize_and_validate_cidr("999.0.0.1/24");
    assert(!cbad1);
    let _, cbad2 = kui_settings_security::normalize_and_validate_cidr("10.0.0.0/33");
    assert(!cbad2);
    let _, cbad3 = kui_settings_security::normalize_and_validate_cidr("01.2.3.4/24");
    assert(!cbad3);
    let _, cbad4 = kui_settings_security::normalize_and_validate_cidr("10.0.0");
    assert(!cbad4);
    let _, cbad5 = kui_settings_security::normalize_and_validate_cidr("10.0.0.1.2/24");
    assert(!cbad5);
    let _, cbad6 = kui_settings_security::normalize_and_validate_cidr("10.0.0.1/");
    assert(!cbad6);
    let _, cbad7 = kui_settings_security::normalize_and_validate_cidr("::1/129");
    assert(!cbad7);
    let _, cbad8 = kui_settings_security::normalize_and_validate_cidr("2001:xyz::/32");
    assert(!cbad8);
    let _, cbad9 = kui_settings_security::normalize_and_validate_cidr(":");
    assert(!cbad9);
    let _, cbad10 = kui_settings_security::normalize_and_validate_cidr("");
    assert(!cbad10);
}

// 2. Direct port of Rust `domain_verification_sso_lock_cidr_and_sign_out_workflow`
fn test_domain_verification_sso_lock_cidr_and_sign_out_workflow() {
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_security::new("test-ss");
    assert(s.security().has_verified_domain());
    assert(s.security().has_pending_domain());
    assert(s.security().sso_required);
    assert(s.security().join_by_domain);
    assert(!s.security().two_factor_required);
    assert(s.security().posture_score() == 2);

    // Removing the only verified domain disables join-by-domain and SAML SSO
    assert(s.remove_domain("acme.com"));
    assert(!s.security().has_verified_domain());
    assert(!s.security().join_by_domain);
    assert(!s.security().sso_required);
    assert(!s.toggle_sso_required());
    assert(!s.toggle_join_by_domain());
    assert(s.security().posture_score() == 0);

    // Verifying acme.io unlocks SAML SSO again and formats "{domain} verified" toast
    assert(s.verify_domain("acme.io"));
    assert(s.toast_msg == "acme.io verified");
    assert(s.security().has_verified_domain());
    assert(!s.security().has_pending_domain());
    assert(s.toggle_sso_required());
    assert(s.security().sso_required);

    // Session length, CIDR allowlist, and confirmed workspace sign-out
    s.set_session_length(kui_settings_security::SessionDuration.FourteenDays);
    assert(s.security().session_length == kui_settings_security::SessionDuration.FourteenDays);

    assert(s.add_ip_range("203.0.113.0/24"));
    assert(s.security().ip_ranges.len == 1);
    assert(s.security().posture_score() == 3);

    s.open_sign_out_confirm();
    assert(s.is_sign_out_confirm_open());
    s.confirm_sign_out_all();
    assert(!s.is_sign_out_confirm_open());

    // Verify emitted events include VerifyDomain("acme.io") and SignOutAll
    var found_verify = false;
    var found_sign_out = false;
    let emitted = s.events();
    for i in 0..emitted.len {
        let is_ver = match emitted[i] {
            VerifyDomain vd => vd.domain == "acme.io",
            _ => false,
        };
        if is_ver { found_verify = true; }
        let is_so = match emitted[i] {
            SignOutAll => true,
            _ => false,
        };
        if is_so { found_sign_out = true; }
    }
    assert(found_verify);
    assert(found_sign_out);
}

// 3. Multiple domains (>1 custom) & CIDR ranges (>2 custom) with labels, dedup, & hover-reveal remove
fn test_multiple_domains_cidr_labels_dedup_and_hover_reveal() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_security::new("ss-multi");
    let base = kui_ui::eid_hash("ss-multi");

    // Add 4 distinct custom domains (no 1-slot cap)
    assert(s.add_domain("corp.example.com"));
    assert(s.add_domain(" https://Team.Example.IO/ "));
    assert(s.add_domain("@eu.acme.org"));
    assert(s.add_domain("labs.dev"));
    assert(s.security().domains.len == 6);
    assert(s.security().domains[2].domain == "corp.example.com");
    assert(s.security().domains[3].domain == "team.example.io");
    assert(s.security().domains[4].domain == "eu.acme.org");
    assert(s.security().domains[5].domain == "labs.dev");

    // Duplicate & invalid domain rejection
    assert(!s.add_domain("ACME.COM"));
    assert(s.toast_msg == "That domain is already listed");
    assert(!s.add_domain("-bad.com"));
    assert(s.toast_msg == "Enter a valid domain such as company.com");

    // Add 4 IPv4/IPv6 ranges with optional labels (no 2-slot cap)
    assert(s.add_ip_range_with_label("203.0.113.0/24", "Vienna office"));
    assert(s.add_ip_range("10.0.0.5"));
    assert(s.add_ip_range_with_label("2001:DB8::/32", "Cloud VPN"));
    assert(s.add_ip_range("2001:DB8::1"));
    assert(s.security().ip_ranges.len == 4);
    assert(s.security().ip_ranges[0].cidr == "203.0.113.0/24");
    assert(s.security().ip_ranges[0].has_label && s.security().ip_ranges[0].label == "Vienna office");
    assert(s.security().ip_ranges[1].cidr == "10.0.0.5/32");
    assert(!s.security().ip_ranges[1].has_label);
    assert(s.security().ip_ranges[2].cidr == "2001:db8::/32");
    assert(s.security().ip_ranges[2].has_label && s.security().ip_ranges[2].label == "Cloud VPN");
    assert(s.security().ip_ranges[3].cidr == "2001:db8::1/128");

    // Duplicate & invalid CIDR rejection
    assert(!s.add_ip_range("10.0.0.5/32"));
    assert(s.toast_msg == "That IP range is already allowed");
    assert(!s.add_ip_range("999.0.0.1/24"));
    assert(s.toast_msg == "Enter a valid CIDR range such as 203.0.113.0/24");

    // Render and confirm label badges appear and remove buttons stay hidden until row hover
    ss_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Vienna office"));
    assert(kui_ui::drawlist_has_text(dl, "Cloud VPN"));
    assert(kui_ui::drawlist_has_text(dl, "2001:db8::1/128"));
    assert(kui_ui::drawlist_has_text(dl, "Workspace security posture: 3/4"));

    let dom_rem0 = kui_settings_security::remove_dom_eid(base, 0);
    let dom_row0 = kui_settings_security::dom_row_eid(base, 0);
    let rng_rem0 = kui_settings_security::remove_range_eid(base, 0);
    let rng_row0 = kui_settings_security::range_row_eid(base, 0);
    assert(node_opacity(ui, dom_rem0) < 0.05);
    assert(node_opacity(ui, rng_rem0) < 0.05);

    // Hover domain row 0 -> reveals domain remove button
    assert(kui_ui::hover_eid(ui, dom_row0));
    ss_frame(s, ui, dl);
    assert(node_opacity(ui, dom_rem0) > 0.95);
    assert(node_opacity(ui, rng_rem0) < 0.05);

    // Hover range row 0 -> hides domain remove, reveals range remove
    assert(kui_ui::hover_eid(ui, rng_row0));
    ss_frame(s, ui, dl);
    assert(node_opacity(ui, dom_rem0) < 0.05);
    assert(node_opacity(ui, rng_rem0) > 0.95);

    // Remove middle range via API & verify 16-entry capacity guard never panics
    assert(s.remove_ip_range("10.0.0.5/32"));
    assert(s.security().ip_ranges.len == 3);
    assert(s.security().ip_ranges[1].cidr == "2001:db8::/32");

    var cap_s = kui_settings_security::new("ss-cap").with_empty(true);
    for idx in 0..16 {
        assert(cap_s.add_domain(str("d", idx, ".example.com")));
        assert(cap_s.add_ip_range(str("10.0.", idx, ".0/24")));
    }
    assert(cap_s.security().domains.len == 16);
    assert(cap_s.security().ip_ranges.len == 16);
    assert(!cap_s.add_domain("overflow.example.com"));
    assert(!cap_s.add_ip_range("10.0.99.0/24"));
}

// 4. Monochrome switches: zero duplicate visible labels + locked-switch 1-frame guard
fn test_monochrome_switches_no_duplicates_and_locked_guard() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_security::new("ss-sw");
    let base = kui_ui::eid_hash("ss-sw");
    let join_eid = kui_settings_security::join_switch_eid("ss-sw");
    let sso_eid = kui_settings_security::sso_switch_eid("ss-sw");
    let tfa_eid = kui_settings_security::two_factor_switch_eid("ss-sw");

    ss_frame(s, ui, dl);
    // CRITICAL: zero duplicate switch labels
    assert(count_exact_text(dl, "Join by domain") == 1);
    assert(count_exact_text(dl, "Require single sign-on (SAML)") == 1);
    assert(count_exact_text(dl, "Two-step verification") == 1);
    assert(node_checked(ui, join_eid));
    assert(node_checked(ui, sso_eid));
    assert(!node_checked(ui, tfa_eid));

    // Remove the only verified domain -> switches become locked & off
    assert(s.remove_domain("acme.com"));
    ss_frame(s, ui, dl);
    assert(!node_checked(ui, join_eid));
    assert(!node_checked(ui, sso_eid));
    // Unlock opacity springs smoothly from 1.0 down to 0.5
    kui_ui::advance_test_clock(0.08);
    ss_frame(s, ui, dl);
    let mid_op = node_opacity(ui, kui_settings_security::key(base, "joining-card"));
    assert(mid_op > 0.52 && mid_op < 0.98);
    kui_ui::advance_test_clock(0.50);
    ss_frame(s, ui, dl);
    assert(abs(node_opacity(ui, kui_settings_security::key(base, "joining-card")) - 0.5) < 0.03);

    // Click locked Join-by-domain switch -> MUST stay OFF on THAT VERY FRAME (no 1-frame ON glitch!)
    assert(kui_ui::click_eid(ui, join_eid));
    ss_frame(s, ui, dl);
    assert(!s.security().join_by_domain);
    assert(!node_checked(ui, join_eid));
    assert(ui.state_of(join_eid).primary_slide.to < 0.01);
    assert(s.toast_msg == "Verify an email domain first to enable joining by domain");

    // Click locked SAML SSO switch -> MUST stay OFF on THAT VERY FRAME
    assert(kui_ui::click_eid(ui, sso_eid));
    ss_frame(s, ui, dl);
    assert(!s.security().sso_required);
    assert(!node_checked(ui, sso_eid));
    assert(ui.state_of(sso_eid).primary_slide.to < 0.01);
    assert(s.toast_msg == "Verify an email domain first to require single sign-on");

    // Two-step verification STILL works without a verified domain and folds open TOTP notice
    assert(kui_ui::click_eid(ui, tfa_eid));
    ss_frame(s, ui, dl);
    assert(s.security().two_factor_required);
    assert(node_checked(ui, tfa_eid));
    kui_ui::advance_test_clock(0.30);
    ss_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "TOTP authenticator codes (6-digit RFC 6238)"));
    assert(kui_ui::drawlist_has_text(dl, "Two-step verification required"));

    // Verify acme.io -> domain_unlock_alpha springs back to 1.0 and clicking Join-by-domain unlocks!
    assert(kui_ui::click_eid(ui, kui_settings_security::verify_dom_eid(base, 0)));
    ss_frame(s, ui, dl);
    assert(s.security().has_verified_domain());
    assert(s.toast_msg == "acme.io verified");
    kui_ui::advance_test_clock(0.55);
    ss_frame(s, ui, dl);
    assert(abs(node_opacity(ui, kui_settings_security::key(base, "joining-card")) - 1.0) < 0.03);

    assert(kui_ui::click_eid(ui, join_eid));
    ss_frame(s, ui, dl);
    assert(s.security().join_by_domain);
    assert(node_checked(ui, join_eid));
}

// 5. Persistent editors (auto-focus, Return submit, Escape cancel, metadata Return + Blur save)
fn test_persistent_editors_autofocus_and_metadata_save() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 30.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_security::new("ss-ed");
    let base = kui_ui::eid_hash("ss-ed");
    ss_frame(s, ui, dl);

    // Click "+ Add domain" -> opens inline form AND auto-focuses domain_ed
    assert(kui_ui::click_eid(ui, kui_settings_security::key(base, "add-domain-btn")));
    ss_frame(s, ui, dl);
    assert(s.adding_domain);
    assert(ui.is_focused(s.domain_ed.id));

    // Type normalized domain and press Return -> adds domain and clears focus
    kui_ui::type_text(ui, "  HTTPS://Beta.Acme.DE/ ");
    ss_frame(s, ui, dl);
    assert(s.domain_ed.value == "  HTTPS://Beta.Acme.DE/ ");
    kui_ui::press_key(ui, "Return");
    ss_frame(s, ui, dl);
    assert(!s.adding_domain);
    assert(s.security().domains.len == 3);
    assert(s.security().domains[2].domain == "beta.acme.de");
    assert(!s.security().domains[2].verified);
    assert(!ui.is_focused(s.domain_ed.id));

    // Open Add domain again, type partial, press Escape -> cancels & clears draft
    assert(kui_ui::click_eid(ui, kui_settings_security::key(base, "add-domain-btn")));
    ss_frame(s, ui, dl);
    assert(ui.is_focused(s.domain_ed.id));
    kui_ui::type_text(ui, "draft.io");
    ss_frame(s, ui, dl);
    kui_ui::press_key(ui, "Escape");
    ss_frame(s, ui, dl);
    assert(!s.adding_domain);
    assert(s.domain_ed.value.len == 0);

    // Click "+ Add range" -> auto-focuses range_ed, enter bare IPv4 + optional label, Return submits
    assert(kui_ui::click_eid(ui, kui_settings_security::key(base, "add-range-btn")));
    ss_frame(s, ui, dl);
    assert(s.adding_range);
    assert(ui.is_focused(s.range_ed.id));
    kui_ui::type_text(ui, "198.51.100.10");
    ss_frame(s, ui, dl);
    ui.set_focus(s.range_label_ed.id, false);
    kui_ui::type_text(ui, "Berlin HQ");
    ss_frame(s, ui, dl);
    kui_ui::press_key(ui, "Return");
    ss_frame(s, ui, dl);
    assert(!s.adding_range);
    assert(s.security().ip_ranges.len == 1);
    assert(s.security().ip_ranges[0].cidr == "198.51.100.10/32");
    assert(s.security().ip_ranges[0].has_label && s.security().ip_ranges[0].label == "Berlin HQ");
    kui_ui::advance_test_clock(0.20);
    ss_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "198.51.100.10/32"));
    assert(kui_ui::drawlist_has_text(dl, "Berlin HQ"));

    // Persistent meta_ed: cursor persists across frames, Return saves with toast
    let prev_ev = s.events().len;
    ui.set_focus(s.meta_ed.id, false);
    kui_ui::press_key(ui, "End");
    ss_frame(s, ui, dl);
    kui_ui::type_text(ui, "?v=2");
    ss_frame(s, ui, dl);
    assert(s.meta_ed.value == "https://acme.okta.com/app/exk4p2/sso/saml/metadata?v=2");
    // Not yet committed until Return or Blur
    assert(s.security().metadata_url == "https://acme.okta.com/app/exk4p2/sso/saml/metadata");
    kui_ui::press_key(ui, "Return");
    ss_frame(s, ui, dl);
    assert(s.security().metadata_url == "https://acme.okta.com/app/exk4p2/sso/saml/metadata?v=2");
    assert(s.toast_msg == "Identity provider metadata saved");
    assert(s.events().len == prev_ev + 1);

    // Edit meta_ed again and BLUR without Return -> commits metadata_url & emits Save + toast!
    kui_ui::type_text(ui, "&env=prod");
    ss_frame(s, ui, dl);
    assert(s.security().metadata_url == "https://acme.okta.com/app/exk4p2/sso/saml/metadata?v=2");
    ui.clear_focus();
    ss_frame(s, ui, dl);
    assert(s.security().metadata_url == "https://acme.okta.com/app/exk4p2/sso/saml/metadata?v=2&env=prod");
    assert(s.toast_msg == "Identity provider metadata saved");
    assert(s.events().len == prev_ev + 2);

    // Re-focus and blur with no edits -> no duplicate Save event
    ui.set_focus(s.meta_ed.id, false);
    ss_frame(s, ui, dl);
    ui.clear_focus();
    ss_frame(s, ui, dl);
    assert(s.events().len == prev_ev + 2);
}

// 6. Real clipboard_write on Audience URI / ACS URL / DNS TXT + 1.8s expiry (even under reduced_motion)
fn test_clipboard_copy_and_expiry_under_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 40.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_security::new("ss-clip");
    let base = kui_ui::eid_hash("ss-clip");
    ss_frame(s, ui, dl);

    // Copy Audience URI -> real clipboard_write + "Copied" state + 1.8s auto-expiry
    assert(kui_ui::click_eid(ui, kui_settings_security::key(base, "copy-audience")));
    ss_frame(s, ui, dl);
    assert(kui::clipboard_read(ui) == "https://app.workspace.ai/saml/acme");
    assert(s.copied_field == kui_settings_security::CopiedField.AudienceUri);
    assert(kui_ui::drawlist_has_text(dl, "Copied"));
    assert(s.toast_msg == "Audience URI copied");

    kui_ui::advance_test_clock(1.0);
    ss_frame(s, ui, dl);
    assert(s.copied_field == kui_settings_security::CopiedField.AudienceUri);
    assert(ui.needs_redraw);

    kui_ui::advance_test_clock(0.95);
    ss_frame(s, ui, dl);
    assert(s.copied_field == kui_settings_security::CopiedField.None);
    assert(!kui_ui::drawlist_has_text(dl, "Copied"));

    // Copy ACS URL
    assert(kui_ui::click_eid(ui, kui_settings_security::key(base, "copy-acs")));
    ss_frame(s, ui, dl);
    assert(kui::clipboard_read(ui) == "https://app.workspace.ai/saml/acme/acs");
    assert(s.copied_field == kui_settings_security::CopiedField.AcsUrl);
    assert(s.toast_msg == "ACS URL copied");

    // Copy DNS TXT token under reduced_motion -> writes clipboard AND still expires after 1.8s!
    ui.reduced_motion = true;
    assert(kui_ui::click_eid(ui, kui_settings_security::key(base, "copy-dns-txt")));
    ss_frame(s, ui, dl);
    assert(kui::clipboard_read(ui) == "workspace-verify=7f3a9c");
    assert(s.copied_field == kui_settings_security::CopiedField.DnsTxt);
    assert(s.toast_msg == "DNS TXT record copied");
    assert(ui.needs_redraw);

    kui_ui::advance_test_clock(1.9);
    ss_frame(s, ui, dl);
    assert(s.copied_field == kui_settings_security::CopiedField.None);

    // Timed toast hover-pause & 2.60s auto-dismiss
    ui.reduced_motion = false;
    assert(kui_ui::click_eid(ui, kui_settings_security::key(base, "copy-audience")));
    ss_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    ss_frame(s, ui, dl);
    let toast_eid = kui_settings_security::key(base, "toast");
    assert(kui_ui::drawlist_has_text(dl, "Audience URI copied"));
    assert(kui_ui::hover_eid(ui, toast_eid));
    ss_frame(s, ui, dl);
    kui_ui::advance_test_clock(3.0);
    ss_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Audience URI copied"));
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 10.0, y: 10.0, .. }, "");
    ss_frame(s, ui, dl);
    kui_ui::advance_test_clock(2.8);
    ss_frame(s, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "Audience URI copied"));
}

// 7. Anchored Session length dropdown popover + keyboard nav + click-outside + global Escape chain
fn test_session_dropdown_keyboard_and_escape_priority_chain() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 50.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_security::new("ss-menu");
    let base = kui_ui::eid_hash("ss-menu");
    let trig_eid = kui_settings_security::key(base, "session-length-select");
    let danger_eid = kui_settings_security::key(base, "danger-card");

    ss_frame(s, ui, dl);
    let danger_y_closed = ui.bounds_of(danger_eid).origin.y;

    // Click Session length combobox -> floating popover opens without reflowing layout below!
    assert(kui_ui::click_eid(ui, trig_eid));
    ss_frame(s, ui, dl);
    assert(s.session_menu_open);
    assert(s.session_highlight == 2); // 30 days
    kui_ui::advance_test_clock(0.25);
    ss_frame(s, ui, dl);
    assert(has_node_eid(ui, kui_settings_security::key(base, "session-popover")));
    assert(has_node_eid(ui, kui_settings_security::key(base, "session-listbox")));
    assert(has_node_eid(ui, kui_settings_security::key(base, "session-scrim")));
    let danger_y_open = ui.bounds_of(danger_eid).origin.y;
    assert(abs(danger_y_open - danger_y_closed) < 0.5);

    // Popover sits anchored near trigger (not inline inside signin_card)
    let trig_b = ui.bounds_of(trig_eid);
    let pop_b = ui.bounds_of(kui_settings_security::key(base, "session-popover"));
    assert(pop_b.size.width >= 180.0);
    assert(abs(pop_b.origin.x - trig_b.origin.x) < 25.0);
    assert(pop_b.origin.y >= trig_b.origin.y + trig_b.size.height - 2.0 || pop_b.origin.y + pop_b.size.height <= trig_b.origin.y + 2.0);

    // Keyboard navigation: Down (2->3), j (3->0), Up (0->3), k (3->2), k (2->1), Return -> 14 days
    kui_ui::press_key(ui, "Down");
    ss_frame(s, ui, dl);
    assert(s.session_highlight == 3);
    kui_ui::press_key(ui, "j");
    ss_frame(s, ui, dl);
    assert(s.session_highlight == 0);
    kui_ui::press_key(ui, "Up");
    ss_frame(s, ui, dl);
    assert(s.session_highlight == 3);
    kui_ui::press_key(ui, "k");
    ss_frame(s, ui, dl);
    assert(s.session_highlight == 2);
    kui_ui::press_key(ui, "k");
    ss_frame(s, ui, dl);
    assert(s.session_highlight == 1);
    kui_ui::press_key(ui, "Return");
    ss_frame(s, ui, dl);
    assert(!s.session_menu_open);
    assert(s.security().session_length == kui_settings_security::SessionDuration.FourteenDays);
    assert(s.toast_msg == "Session length updated");

    // Click option directly (90 days = idx 3)
    assert(kui_ui::click_eid(ui, trig_eid));
    ss_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    ss_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_settings_security::sess_opt_eid(base, 3)));
    ss_frame(s, ui, dl);
    assert(!s.session_menu_open);
    assert(s.security().session_length == kui_settings_security::SessionDuration.NinetyDays);

    // Open again -> click outside scrim closes without changing selection
    assert(kui_ui::click_eid(ui, trig_eid));
    ss_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    ss_frame(s, ui, dl);
    assert(s.session_menu_open);
    assert(kui_ui::click_eid(ui, kui_settings_security::key(base, "session-scrim")));
    ss_frame(s, ui, dl);
    assert(!s.session_menu_open);
    assert(s.security().session_length == kui_settings_security::SessionDuration.NinetyDays);

    // Global Escape priority chain: session_menu -> sign_out_confirm -> adding_domain -> adding_range
    s.open_add_range();
    s.open_add_domain();
    s.open_sign_out_confirm();
    s.session_menu_open = true;
    ss_frame(s, ui, dl);
    ui.clear_focus();
    ss_frame(s, ui, dl);
    assert(s.session_menu_open && s.sign_out_confirm_open && s.adding_domain && s.adding_range);

    kui_ui::press_key(ui, "Escape");
    ss_frame(s, ui, dl);
    assert(!s.session_menu_open && s.sign_out_confirm_open && s.adding_domain && s.adding_range);

    kui_ui::press_key(ui, "Escape");
    ss_frame(s, ui, dl);
    assert(!s.sign_out_confirm_open && s.adding_domain && s.adding_range);

    kui_ui::press_key(ui, "Escape");
    ss_frame(s, ui, dl);
    assert(!s.adding_domain && s.adding_range);

    kui_ui::press_key(ui, "Escape");
    ss_frame(s, ui, dl);
    assert(!s.adding_range);

    // When AppShell ⌘K palette is open, Escape closes ⌘K first without dismissing sign_out_confirm_open
    s.open_sign_out_confirm();
    ss_frame(s, ui, dl);
    kui_ui::press_key(ui, "k", false, false, true);
    ss_frame(s, ui, dl);
    assert(s.shell.cmd_open && s.sign_out_confirm_open);
    kui_ui::press_key(ui, "Escape");
    ss_frame(s, ui, dl);
    assert(!s.shell.cmd_open && s.sign_out_confirm_open);
}

// 8. Loading skeleton, empty state, custom builders, & standalone mode
fn test_loading_empty_builders_and_standalone() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 60.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_security::new("ss-load")
        .with_workspace("Northwind")
        .with_user(kui_settings_security::user_new("Sam Rivera", "sam@northwind.io"))
        .with_loading(true);
    let base = kui_ui::eid_hash("ss-load");

    assert(s.workspace() == "Northwind");
    assert(s.user().name == "Sam Rivera");
    assert(s.user().email == "sam@northwind.io");
    assert(s.is_loading());

    ss_frame(s, ui, dl);
    assert(has_node_eid(ui, kui_settings_security::key(base, "loading-skeleton")));
    assert(!has_node_eid(ui, kui_settings_security::key(base, "posture-bar")));
    assert(kui_ui::drawlist_has_text(dl, "Security"));
    assert(kui_ui::drawlist_has_text(dl, "Sam Rivera"));
    assert(ui.needs_redraw);

    // Reduced motion freezes loading shimmer
    ui.reduced_motion = true;
    ss_frame(s, ui, dl);
    assert(!ui.needs_redraw);
    ui.reduced_motion = false;

    // Runtime set_loading(false) transitions cleanly to ready body
    s.set_loading(false);
    assert(!s.is_loading());
    ss_frame(s, ui, dl);
    assert(!has_node_eid(ui, kui_settings_security::key(base, "loading-skeleton")));
    assert(has_node_eid(ui, kui_settings_security::key(base, "posture-bar")));

    // Empty state via with_empty / set_empty
    var emp = kui_settings_security::new("ss-emp").with_empty(true);
    assert(emp.is_empty());
    assert(emp.security().domains.len == 0);
    assert(emp.security().ip_ranges.len == 0);
    assert(!emp.security().join_by_domain);
    assert(!emp.security().sso_required);
    assert(emp.security().posture_score() == 0);

    ss_frame(emp, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "No domains yet"));
    assert(kui_ui::drawlist_has_text(dl, "No IP ranges"));
    assert(kui_ui::drawlist_has_text(dl, "Workspace security posture: 0/4"));

    // Runtime set_empty(false) restores canonical domains & switches
    emp.set_empty(false);
    assert(!emp.is_empty());
    assert(emp.security().domains.len == 2);
    assert(emp.security().join_by_domain);
    assert(emp.security().sso_required);

    // Standalone mode omits AppShell sidebar chrome
    var alone = kui_settings_security::new("ss-alone").with_standalone(true);
    ss_frame(alone, ui, dl, 900.0, 900.0);
    assert(kui_ui::drawlist_has_text(dl, "Email domains"));
    assert(!kui_ui::drawlist_has_text(dl, "Personal"));
    assert(!kui_ui::drawlist_has_text(dl, "Billing"));
}

// 9. AppShell Settings preset, desktop/narrow/mobile breakpoints, dark mode, i18n, & session isolation
fn test_appshell_responsive_breakpoints_i18n_and_session_isolation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 70.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_security::new("settings-security");
    let base = kui_ui::eid_hash("settings-security");
    let shell_base = kui_settings_security::key(base, "shell");

    // --- Desktop 1280x1400 ---
    ss_frame(s, ui, dl, 1280.0, 1400.0);
    ss_frame(s, ui, dl, 1280.0, 1400.0);

    // Settings sidebar preset: < Settings back, Personal (4) + Workspace (5, Security=7 active), Search..., Alex Morgan
    assert(kui_ui::drawlist_has_text(dl, "Settings"));
    assert(kui_ui::drawlist_has_text(dl, "Search..."));
    assert(kui_ui::drawlist_has_text(dl, "Personal"));
    assert(kui_ui::drawlist_has_text(dl, "Workspace"));
    assert(kui_ui::drawlist_has_text(dl, "Security"));
    assert(kui_ui::drawlist_has_text(dl, "Alex Morgan"));
    assert(s.shell.active_nav == 7);

    // Back button emits Navigate("Back to app"); clicking Billing (idx 8) emits Navigate("Billing")
    assert(kui_ui::click_eid(ui, kui_settings_security::key(shell_base, "back-btn")));
    ss_frame(s, ui, dl, 1280.0, 1400.0);
    let back_ok = match s.events()[s.events().len - 1] {
        Navigate nv => nv.label == "Back to app",
        _ => false,
    };
    assert(back_ok);

    assert(kui_ui::click_eid(ui, kui_ui::eid_index(shell_base, 100 + 8)));
    ss_frame(s, ui, dl, 1280.0, 1400.0);
    let nav_ok = match s.events()[s.events().len - 1] {
        Navigate nv => nv.label == "Billing",
        _ => false,
    };
    assert(nav_ok);

    // Desktop geometry: centered max_w(760), posture track 128px, session combobox 160px, Audience/ACS 220px, Metadata 260px
    let page_b = ui.bounds_of(kui_settings_security::key(base, "page-root"));
    let dom_card_b = ui.bounds_of(kui_settings_security::key(base, "domains-card"));
    assert(dom_card_b.size.width <= 760.5 && dom_card_b.size.width >= 700.0);
    let left_gap = dom_card_b.origin.x - page_b.origin.x;
    let right_gap = (page_b.origin.x + page_b.size.width) - (dom_card_b.origin.x + dom_card_b.size.width);
    assert(abs(left_gap - right_gap) < 2.0);

    assert(abs(ui.bounds_of(kui_settings_security::key(base, "posture-track")).size.width - 128.0) < 1.0);
    assert(abs(ui.bounds_of(kui_settings_security::key(base, "session-length-select")).size.width - 160.0) < 1.0);
    assert(abs(ui.bounds_of(kui_settings_security::key(base, "aud-val-box")).size.width - 220.0) < 1.0);
    assert(abs(ui.bounds_of(kui_settings_security::key(base, "acs-val-box")).size.width - 220.0) < 1.0);
    assert(abs(ui.bounds_of(kui_settings_security::key(base, "meta-box")).size.width - 260.0) < 1.0);

    // Container-measured narrow breakpoint (<600px standalone pane inside 1280px window)
    var embedded = kui_settings_security::new("ss-embed").with_standalone(true);
    let emb_base = kui_ui::eid_hash("ss-embed");
    for _ in 0..2 {
        ui.begin_frame(1280.0, 1400.0);
        let emb_el = embedded.render(ui);
        let root = kui_ui::div(ui).size_full().flex_row()
            .child(kui_ui::div(ui).w(500.0).h_full().flex_none().child(emb_el));
        kui_ui::finish_frame(ui, dl, root.idx);
        ui.clear_events();
    }
    assert(embedded.page_width < 600.0);
    assert(abs(ui.bounds_of(kui_settings_security::key(emb_base, "posture-track")).size.width - 84.0) < 1.0);

    // --- Mobile 390x1800 ---
    ss_frame(s, ui, dl, 390.0, 1800.0);
    ss_frame(s, ui, dl, 390.0, 1800.0);
    assert(!has_node_eid(ui, kui_settings_security::key(shell_base, "side-pane")));
    assert(has_node_eid(ui, kui_settings_security::key(shell_base, "mobile-open")));

    // Posture bar shrinks 128 -> 84; stacked headers, session combobox, IdP inputs, and Danger button go full-width!
    assert(abs(ui.bounds_of(kui_settings_security::key(base, "posture-track")).size.width - 84.0) < 1.0);
    let m_dom_hdr_b = ui.bounds_of(kui_settings_security::key(base, "domains-header"));
    let m_add_dom_b = ui.bounds_of(kui_settings_security::key(base, "add-domain-btn"));
    assert(m_add_dom_b.origin.y > m_dom_hdr_b.origin.y + 30.0);
    assert(abs(m_add_dom_b.origin.x - m_dom_hdr_b.origin.x) < 2.0);

    let m_signin_b = ui.bounds_of(kui_settings_security::key(base, "signin-card"));
    let m_sess_b = ui.bounds_of(kui_settings_security::key(base, "session-length-select"));
    assert(m_sess_b.size.width >= m_signin_b.size.width - 36.0);

    let m_idp_b = ui.bounds_of(kui_settings_security::key(base, "idp-card"));
    let m_aud_b = ui.bounds_of(kui_settings_security::key(base, "aud-val-box"));
    let m_meta_b = ui.bounds_of(kui_settings_security::key(base, "meta-box"));
    assert(m_aud_b.size.width > 180.0);
    assert(m_meta_b.size.width >= m_idp_b.size.width - 36.0);

    let m_danger_b = ui.bounds_of(kui_settings_security::key(base, "danger-card"));
    let m_so_btn_b = ui.bounds_of(kui_settings_security::key(base, "sign-out-everyone-btn"));
    assert(m_so_btn_b.size.width >= m_danger_b.size.width - 36.0);

    // Dark mode renders cleanly
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui);
    ss_frame(s, ui, dl, 1280.0, 1400.0);
    assert(kui_ui::drawlist_has_text(dl, "Security"));
    assert(kui_ui::drawlist_has_text(dl, "Identity provider"));
    kui::reset_theme();
    kui::sync_theme_to_ui(ui);

    // Chinese localization
    ui.chinese = true;
    ss_frame(s, ui, dl, 1280.0, 1850.0);
    assert(kui_ui::drawlist_has_text(dl, "安全"));
    assert(kui_ui::drawlist_has_text(dl, "企业邮箱域名"));
    assert(kui_ui::drawlist_has_text(dl, "登录策略"));
    assert(kui_ui::drawlist_has_text(dl, "身份提供商 (IdP)"));
    assert(kui_ui::drawlist_has_text(dl, "IP 白名单"));
    assert(kui_ui::drawlist_has_text(dl, "危险操作"));
    assert(kui_ui::drawlist_has_text(dl, "退出全部成员"));
    ui.chinese = false;

    // Session isolation across preview_slot 0 and preview_slot 1
    var ui0 = kui_ui::Ui { .. };
    var ui1 = kui_ui::Ui { .. };
    kui::init(ui0);
    kui::init(ui1);
    ui0.preview_slot = 0;
    ui1.preview_slot = 1;

    demo_frame(ui0, dl, 1280.0, 1400.0);
    demo_frame(ui1, dl, 1280.0, 1400.0);

    // Mutate slot 0: verify acme.io + toggle 2FA + open sign-out confirmation
    assert(kui_ui::click_eid(ui0, kui_settings_security::verify_dom_eid(base, 1)));
    demo_frame(ui0, dl, 1280.0, 1400.0);
    assert(kui_ui::click_eid(ui0, kui_settings_security::two_factor_switch_eid("settings-security")));
    demo_frame(ui0, dl, 1280.0, 1400.0);
    kui_ui::advance_test_clock(0.30);
    demo_frame(ui0, dl, 1280.0, 1400.0);
    assert(kui_ui::drawlist_has_text(dl, "Workspace security posture: 3/4"));
    assert(kui_ui::drawlist_has_text(dl, "TOTP authenticator codes (6-digit RFC 6238)"));

    // Slot 1 remains completely untouched
    demo_frame(ui1, dl, 1280.0, 1400.0);
    assert(kui_ui::drawlist_has_text(dl, "Workspace security posture: 2/4"));
    assert(!kui_ui::drawlist_has_text(dl, "TOTP authenticator codes (6-digit RFC 6238)"));
}
