// Comprehensive parity tests for KUI Pro `settings-privacy` (SettingsPrivacyScreen):
//   - Port of Rust unit test 1: `session_protection_and_shared_chat_scope_counts` (+ dynamic 16-slot arrays)
//   - Port of Rust unit test 2: `privacy_switches_share_revocation_export_and_delete_confirmation`
//   - Zero duplicate switch labels (`pro_switch_aria` monochrome switches) + telemetry footprint bar
//   - Real `kui::clipboard_write` & 1.8s timed `"Copied"` expiry (normal AND `reduced_motion`)
//   - Dynamic `max_views = max(10, max over remaining chats)` clamped `[0.06, 1.0]`
//   - Hover-reveal & focus-reveal revoke (`×`) button, single-border empty shared chats + `"Open chats"` CTA
//   - Priority `Escape` chain (`delete_confirm -> export_banner -> cookies`), AppShell overlay precedence,
//     3 `pro_fold`s, `pro_phase` `"Sign out others"` fade-out, `pro_pill_indicator` scope tabs,
//     `pro_timed_toast` hover-pause & auto-dismiss
//   - Loading skeleton (`with_loading`/`set_loading`), Empty toggle (`with_empty`/`set_empty`),
//     `with_standalone`, `with_workspace`, `with_user`
//   - AppShell Settings preset (`< Settings`, `Privacy` active), desktop vs mobile (<600px) & container-measured
//     narrow layout adaptations, dark mode, Chinese i18n, and `preview_slot` session isolation.

import std;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.settings_privacy;

fn sp_frame(
    s: kui_settings_privacy::SettingsPrivacyScreen&,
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
    let el = kui_settings_privacy::demo(ui);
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

fn node_opacity(ui: const kui_ui::Ui&, id: u64) -> f32 {
    for n in ui.nodes {
        if n.eid == id { return n.style.opacity; }
    }
    -1.0
}

fn count_exact_text(dl: const kui_ui::DrawList&, needle: const u8[:]) -> i64 {
    var count: i64 = 0;
    for t in dl.texts {
        let lo = t.text_offset as i64;
        let hi = (t.text_offset + t.text_len) as i64;
        if lo >= 0 && hi <= dl.text_buf.len && dl.text_buf[lo..hi] == needle {
            count += 1;
        }
    }
    count
}

// 1. Direct port of Rust `session_protection_and_shared_chat_scope_counts` + dynamic capacity & max_views math
fn test_session_protection_and_shared_chat_scope_counts() {
    var vals = kui_settings_privacy::privacy_default();
    assert(!vals.ad_measurement);
    assert(vals.product_analytics);
    assert(!vals.model_training);
    assert(vals.cookies.functional);
    assert(!vals.cookies.performance);
    assert(!vals.product_emails);
    assert(vals.other_session_count() == 2);
    assert(vals.shared_count(kui_settings_privacy::SharedChatScope.Workspace) == 2);
    assert(vals.shared_count(kui_settings_privacy::SharedChatScope.Public) == 1);
    assert(vals.enabled_optional_controls() == 2);

    // Current device cannot be signed out from Privacy
    assert(!vals.sign_out_session("chrome-macos"));
    assert(!vals.sign_out_session("nonexistent"));
    assert(vals.sign_out_session("safari-iphone"));
    assert(vals.other_session_count() == 1);

    assert(vals.sign_out_other_sessions() == 1);
    assert(vals.other_session_count() == 0);
    assert(vals.sessions.len == 1);
    assert(vals.sessions[0].current);
    assert(vals.sessions[0].id == "chrome-macos");

    // Dynamic arrays support > 3 sessions and > 3 shared chats (up to 16 each, not 3-bit bitmasks!)
    for idx in 1..6 {
        vals.sessions.push(kui_settings_privacy::session_new(
            str("extra-sess-", idx),
            kui_settings_privacy::SessionDevice.Mobile,
            str("Device ", idx),
            "Active just now",
            false,
        ));
    }
    assert(vals.sessions.len == 6);
    assert(vals.other_session_count() == 5);
    assert(vals.sign_out_session("extra-sess-3"));
    assert(vals.sessions.len == 5);
    assert(vals.sign_out_other_sessions() == 4);
    assert(vals.sessions.len == 1);

    // Scope labels
    assert(kui_settings_privacy::label(kui_settings_privacy::SharedChatScope.Workspace) == "In the workspace");
    assert(kui_settings_privacy::label(kui_settings_privacy::SharedChatScope.Public) == "Public links");

    // Dynamic max_views math (NOT hardcoded 89.0)
    assert(vals.compute_max_views() == 89);
    let r14 = kui_settings_privacy::chat_view_ratio(14, 89);
    assert(abs(r14 - (14.0 / 89.0)) < 0.002);
    assert(abs(kui_settings_privacy::chat_view_ratio(89, 89) - 1.0) < 0.001);

    // Revoking highest-view chat dynamically lowers max_views from 89 -> 31
    assert(vals.stop_sharing_chat("prompt-eval"));
    assert(vals.compute_max_views() == 31);
    assert(abs(kui_settings_privacy::chat_view_ratio(31, 31) - 1.0) < 0.001);
    assert(abs(kui_settings_privacy::chat_view_ratio(14, 31) - (14.0 / 31.0)) < 0.002);

    // Low-view chats floor max_views at 10, and ratio clamps to [0.06, 1.0]
    vals.shared_chats.resize(0);
    vals.shared_chats.push(kui_settings_privacy::shared_chat_new(
        "zero-views",
        "Quiet chat",
        kui_settings_privacy::SharedChatScope.Workspace,
        "Shared today",
        0,
        "https://app.workspace.ai/share/zero-views",
    ));
    vals.shared_chats.push(kui_settings_privacy::shared_chat_new(
        "four-views",
        "Small chat",
        kui_settings_privacy::SharedChatScope.Workspace,
        "Shared today",
        4,
        "https://app.workspace.ai/share/four-views",
    ));
    assert(vals.compute_max_views() == 10);
    assert(abs(kui_settings_privacy::chat_view_ratio(0, 10) - 0.06) < 0.001);
    assert(abs(kui_settings_privacy::chat_view_ratio(4, 10) - 0.40) < 0.001);

    // High-view custom chat scales above 89
    vals.shared_chats.push(kui_settings_privacy::shared_chat_new(
        "viral",
        "Launch FAQ",
        kui_settings_privacy::SharedChatScope.Public,
        "Shared today",
        250,
        "https://app.workspace.ai/p/viral",
    ));
    assert(vals.compute_max_views() == 250);
    assert(abs(kui_settings_privacy::chat_view_ratio(250, 250) - 1.0) < 0.001);
}

// 2. Direct port of Rust `privacy_switches_share_revocation_export_and_delete_confirmation`
fn test_privacy_switches_share_revocation_export_and_delete_confirmation() {
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_privacy::new("test-spv");
    assert(s.workspace() == "Acme");
    assert(s.user().name == "Alex Morgan");
    assert(s.user().email == "alex@acme.com");

    s.toggle_model_training();
    assert(s.privacy().model_training);

    s.toggle_product_emails();
    assert(s.privacy().product_emails);

    assert(s.stop_sharing_chat("q4-pricing"));
    assert(s.privacy().shared_count(kui_settings_privacy::SharedChatScope.Workspace) == 1);

    s.request_export();
    assert(s.is_export_banner_open());

    s.open_delete_confirm();
    assert(s.is_delete_confirm_open());
    s.confirm_delete_chats();
    assert(!s.is_delete_confirm_open());
    assert(s.privacy().shared_chats.len == 0);

    let emitted = s.events();
    assert(emitted.len == 6);
    var has_export = false;
    var has_delete = false;
    var save_count: i64 = 0;
    for ev in emitted {
        match ev {
            Save _ => { save_count += 1; },
            Export => { has_export = true; },
            DeleteChats => { has_delete = true; },
            _ => {},
        }
    }
    assert(has_export);
    assert(has_delete);
    assert(save_count == 4);

    // Cancel delete confirmation does not delete or emit DeleteChats
    s.open_delete_confirm();
    assert(s.is_delete_confirm_open());
    s.cancel_delete_confirm();
    assert(!s.is_delete_confirm_open());
    assert(s.events().len == 6);
}

// 3. Zero duplicate switch labels (`pro_switch_aria`) + interactive switch toggles & footprint bar
fn test_switches_zero_duplicate_labels_and_footprint_bar() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_privacy::new("sp-sw");
    let base = kui_ui::eid_hash("sp-sw");
    sp_frame(s, ui, dl);

    // Each of the 3 top-level switch rows MUST appear EXACTLY ONCE (no duplicate label next to toggle!)
    assert(count_exact_text(dl, "Ad measurement") == 1);
    assert(count_exact_text(dl, "Product analytics") == 1);
    assert(count_exact_text(dl, "Improve models with my chats") == 1);
    assert(kui_ui::drawlist_has_text(dl, "Optional telemetry & cookies enabled: 2/5"));

    // Click Ad measurement switch -> toggles ON, emits Save, updates count to 3/5
    let ad_eid = kui_ui::eid_hash("sp-sw-ad-measurement-sw");
    let an_eid = kui_ui::eid_hash("sp-sw-product-analytics-sw");
    let tr_eid = kui_ui::eid_hash("sp-sw-model-training-sw");
    assert(kui_ui::click_eid(ui, ad_eid));
    sp_frame(s, ui, dl);
    assert(s.privacy().ad_measurement);
    assert(kui_ui::drawlist_has_text(dl, "Optional telemetry & cookies enabled: 3/5"));
    kui_ui::advance_test_clock(0.18);
    sp_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Ad measurement enabled"));

    // Click Product analytics -> OFF (2/5), Click Model training -> ON (3/5)
    assert(kui_ui::click_eid(ui, an_eid));
    sp_frame(s, ui, dl);
    assert(!s.privacy().product_analytics);
    assert(kui_ui::drawlist_has_text(dl, "Optional telemetry & cookies enabled: 2/5"));

    assert(kui_ui::click_eid(ui, tr_eid));
    sp_frame(s, ui, dl);
    assert(s.privacy().model_training);
    assert(kui_ui::drawlist_has_text(dl, "Optional telemetry & cookies enabled: 3/5"));

    // Open Manage cookies drawer -> verify BOTH inner cookie switches also have ZERO duplicate labels!
    assert(kui_ui::click_eid(ui, kui_settings_privacy::key(base, "manage-cookies-btn")));
    sp_frame(s, ui, dl);
    assert(s.is_cookies_open());
    kui_ui::advance_test_clock(0.30);
    sp_frame(s, ui, dl);
    assert(count_exact_text(dl, "Essential cookies") == 1);
    assert(count_exact_text(dl, "Functional preferences") == 1);
    assert(count_exact_text(dl, "Performance & crash reports") == 1);
    assert(kui_ui::drawlist_has_text(dl, "Always on"));

    // Toggle both inner cookie switches via pro_switch_aria eids
    let cf_eid = kui_ui::eid_hash("sp-sw-cookie-func-sw");
    let cp_eid = kui_ui::eid_hash("sp-sw-cookie-perf-sw");
    assert(kui_ui::click_eid(ui, cp_eid));
    sp_frame(s, ui, dl);
    assert(s.privacy().cookies.performance);
    assert(kui_ui::drawlist_has_text(dl, "Optional telemetry & cookies enabled: 4/5"));
    kui_ui::advance_test_clock(0.18);
    sp_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Cookie preferences saved"));

    assert(kui_ui::click_eid(ui, cf_eid));
    sp_frame(s, ui, dl);
    assert(!s.privacy().cookies.functional);
    assert(kui_ui::drawlist_has_text(dl, "Optional telemetry & cookies enabled: 3/5"));

    // Privacy policy inline button emits OpenPrivacyPolicy and shows toast
    let prev_ev = s.events().len;
    assert(kui_ui::click_eid(ui, kui_settings_privacy::key(base, "privacy-policy-link")));
    sp_frame(s, ui, dl);
    assert(s.events().len == prev_ev + 1);
    let pol_ok = match s.events()[s.events().len - 1] {
        OpenPrivacyPolicy => true,
        _ => false,
    };
    assert(pol_ok);
    kui_ui::advance_test_clock(0.18);
    sp_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Opening privacy policy…"));
}

// 4. Real clipboard write + 1.8s timed expiry (normal AND reduced_motion)
fn test_clipboard_copy_and_timed_expiry() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_privacy::new("sp-clip").with_standalone(true);
    let base = kui_ui::eid_hash("sp-clip");
    // Render tall enough viewport so Shared chats rows are directly clickable without scrolling
    sp_frame(s, ui, dl, 900.0, 1400.0);
    sp_frame(s, ui, dl, 900.0, 1400.0);

    let copy_eid = kui_settings_privacy::key_pair(base, "copy-chat-", "q4-pricing");
    assert(kui_ui::click_eid(ui, copy_eid));
    sp_frame(s, ui, dl, 900.0, 1400.0);

    // Real clipboard_write populated ui.clipboard_buf with the exact share URL!
    assert(kui::clipboard_read(ui) == "https://app.workspace.ai/share/q4-pricing");
    assert(s.copied_chat() == "q4-pricing");
    assert(kui_ui::drawlist_has_text(dl, "Copied"));
    assert(ui.needs_redraw);

    kui_ui::advance_test_clock(0.20);
    sp_frame(s, ui, dl, 900.0, 1400.0);
    assert(kui_ui::drawlist_has_text(dl, "Link copied to clipboard"));

    // At +1.0s (total 1.2s <= 1.8s): still "Copied"
    kui_ui::advance_test_clock(1.0);
    sp_frame(s, ui, dl, 900.0, 1400.0);
    assert(s.copied_chat() == "q4-pricing");
    assert(kui_ui::drawlist_has_text(dl, "Copied"));

    // At +0.7s (total 1.9s > 1.8s): auto-resets back to "Copy link"!
    kui_ui::advance_test_clock(0.7);
    sp_frame(s, ui, dl, 900.0, 1400.0);
    assert(s.copied_chat() == "");
    assert(!kui_ui::drawlist_has_text(dl, "Copied"));
    assert(kui_ui::drawlist_has_text(dl, "Copy link"));

    // Under reduced_motion = true: clipboard STILL writes, RAF stays requested for timer, and STILL expires after 1.8s!
    ui.reduced_motion = true;
    let copy2_eid = kui_settings_privacy::key_pair(base, "copy-chat-", "onboarding-checklist");
    assert(kui_ui::click_eid(ui, copy2_eid));
    sp_frame(s, ui, dl, 900.0, 1400.0);
    assert(kui::clipboard_read(ui) == "https://app.workspace.ai/share/onboarding-checklist");
    assert(s.copied_chat() == "onboarding-checklist");
    assert(kui_ui::drawlist_has_text(dl, "Copied"));
    assert(ui.needs_redraw);

    kui_ui::advance_test_clock(1.9);
    sp_frame(s, ui, dl, 900.0, 1400.0);
    assert(s.copied_chat() == "");
    assert(!kui_ui::drawlist_has_text(dl, "Copied"));
}

// 5. Hover-reveal & focus-reveal revoke (×) button, empty shared chats (single border + "Open chats" CTA), scope tabs
fn test_hover_reveal_revoke_empty_cta_and_scope_tabs() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 30.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_privacy::new("sp-rev").with_standalone(true);
    let base = kui_ui::eid_hash("sp-rev");
    sp_frame(s, ui, dl, 900.0, 1400.0);
    sp_frame(s, ui, dl, 900.0, 1400.0);

    let row_q4 = kui_settings_privacy::key_pair(base, "chat-row-", "q4-pricing");
    let stop_q4 = kui_settings_privacy::key_pair(base, "stop-chat-", "q4-pricing");
    let stop_onb = kui_settings_privacy::key_pair(base, "stop-chat-", "onboarding-checklist");

    // At rest: stop button is hidden (opacity 0.0)
    assert(abs(node_opacity(ui, stop_q4) - 0.0) < 0.01);
    assert(abs(node_opacity(ui, stop_onb) - 0.0) < 0.01);

    // Hovering chat row reveals its revoke (×) button to opacity 1.0, leaving sibling row hidden
    assert(kui_ui::hover_eid(ui, row_q4));
    sp_frame(s, ui, dl, 900.0, 1400.0);
    assert(abs(node_opacity(ui, stop_q4) - 1.0) < 0.01);
    assert(abs(node_opacity(ui, stop_onb) - 0.0) < 0.01);

    // Moving mouse away hides it again
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 5.0, y: 5.0, .. }, "");
    sp_frame(s, ui, dl, 900.0, 1400.0);
    assert(abs(node_opacity(ui, stop_q4) - 0.0) < 0.01);

    // Keyboard focus reveals the revoke button to opacity 1.0!
    ui.set_focus(stop_q4, true);
    sp_frame(s, ui, dl, 900.0, 1400.0);
    assert(abs(node_opacity(ui, stop_q4) - 1.0) < 0.01);
    ui.clear_focus();

    // Revoke both workspace chats -> empty shared chats state with single border and "Open chats" CTA
    assert(kui_ui::click_eid(ui, stop_q4));
    sp_frame(s, ui, dl, 900.0, 1400.0);
    assert(s.privacy().shared_count(kui_settings_privacy::SharedChatScope.Workspace) == 1);

    assert(kui_ui::click_eid(ui, stop_onb));
    sp_frame(s, ui, dl, 900.0, 1400.0);
    assert(s.privacy().shared_count(kui_settings_privacy::SharedChatScope.Workspace) == 0);
    assert(has_node_eid(ui, kui_settings_privacy::key(base, "shared-empty-card")));
    assert(kui_ui::drawlist_has_text(dl, "No shared chats"));
    assert(kui_ui::drawlist_has_text(dl, "Open chats"));

    // Verify ZERO double border around empty card (outer card has 1 border, inner icon tile is 40x40; no second full-width bordered container!)
    let empty_card_b = ui.bounds_of(kui_settings_privacy::key(base, "shared-empty-card"));
    var full_bordered_boxes: i64 = 0;
    for q in dl.quads {
        if q.border_widths.top > 0.5
            && q.rect.size.width >= empty_card_b.size.width - 10.0
            && q.rect.origin.y >= empty_card_b.origin.y - 2.0
            && q.rect.origin.y <= empty_card_b.origin.y + empty_card_b.size.height
        {
            full_bordered_boxes += 1;
        }
    }
    assert(full_bordered_boxes == 1);

    // Clicking "Open chats" emits Navigate("Chats")
    assert(kui_ui::click_eid(ui, kui_settings_privacy::key(base, "open-chats-cta")));
    sp_frame(s, ui, dl, 900.0, 1400.0);
    let nav_chats_ok = match s.events()[s.events().len - 1] {
        Navigate nv => nv.label == "Chats",
        _ => false,
    };
    assert(nav_chats_ok);

    // Switch to "Public links" tab -> shows Prompt evaluation benchmark notes, then revoking shows "No public links"
    assert(kui_ui::click_eid(ui, kui_settings_privacy::key(base, "tab-public")));
    sp_frame(s, ui, dl, 900.0, 1400.0);
    assert(s.active_scope() == kui_settings_privacy::SharedChatScope.Public);
    assert(kui_ui::drawlist_has_text(dl, "Prompt evaluation benchmark notes"));

    let stop_pub = kui_settings_privacy::key_pair(base, "stop-chat-", "prompt-eval");
    assert(kui_ui::click_eid(ui, stop_pub));
    sp_frame(s, ui, dl, 900.0, 1400.0);
    assert(kui_ui::drawlist_has_text(dl, "No public links"));
    assert(kui_ui::drawlist_has_text(dl, "Open chats"));
}

// 6. Priority Escape chain, AppShell overlay precedence, Sign out others fade-out, and timed toast hover-pause
fn test_escape_priority_chain_sign_out_others_and_timed_toast() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 40.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_privacy::new("sp-esc");
    let base = kui_ui::eid_hash("sp-esc");
    sp_frame(s, ui, dl, 1280.0, 1400.0);

    // Open all 3 folded drawers: cookies, export banner, delete confirm
    s.toggle_cookies_open();
    s.request_export();
    s.open_delete_confirm();
    sp_frame(s, ui, dl, 1280.0, 1400.0);
    assert(s.is_cookies_open() && s.is_export_banner_open() && s.is_delete_confirm_open());

    // Open AppShell ⌘K command palette -> Escape closes ⌘K FIRST without touching any page drawer!
    kui_ui::press_key(ui, "k", false, false, true);
    sp_frame(s, ui, dl, 1280.0, 1400.0);
    assert(s.shell.cmd_open);
    kui_ui::press_key(ui, "Escape");
    sp_frame(s, ui, dl, 1280.0, 1400.0);
    assert(!s.shell.cmd_open);
    assert(s.is_delete_confirm_open() && s.is_export_banner_open() && s.is_cookies_open());

    // Priority 1: Escape closes delete_confirm_open FIRST
    kui_ui::press_key(ui, "Escape");
    sp_frame(s, ui, dl, 1280.0, 1400.0);
    assert(!s.is_delete_confirm_open());
    assert(s.is_export_banner_open() && s.is_cookies_open());

    // Priority 2: Next Escape closes export_banner_open
    kui_ui::press_key(ui, "Escape");
    sp_frame(s, ui, dl, 1280.0, 1400.0);
    assert(!s.is_export_banner_open());
    assert(s.is_cookies_open());

    // Priority 3: Next Escape closes cookies_open
    kui_ui::press_key(ui, "Escape");
    sp_frame(s, ui, dl, 1280.0, 1400.0);
    assert(!s.is_cookies_open());

    // Click "Sign out others" -> revokes 2 non-current sessions, smoothly fades out button, shows timed toast
    let so_others_eid = kui_settings_privacy::key(base, "sign-out-others-btn");
    assert(has_node_eid(ui, so_others_eid));
    assert(kui_ui::click_eid(ui, so_others_eid));
    sp_frame(s, ui, dl, 1280.0, 1400.0);
    assert(s.privacy().other_session_count() == 0);
    assert(s.privacy().sessions.len == 1);
    assert(kui_ui::drawlist_has_text(dl, "Chrome on macOS"));
    assert(!kui_ui::drawlist_has_text(dl, "Safari on iPhone"));
    assert(ui.needs_redraw);

    // Mid-fade at 0.06s: still mounted while fading out; at +0.34s (0.40s total): completely gone!
    kui_ui::advance_test_clock(0.06);
    sp_frame(s, ui, dl, 1280.0, 1400.0);
    assert(has_node_eid(ui, so_others_eid));
    kui_ui::advance_test_clock(0.34);
    sp_frame(s, ui, dl, 1280.0, 1400.0);
    assert(kui_ui::drawlist_has_text(dl, "Signed out other devices"));
    assert(!has_node_eid(ui, so_others_eid));

    let toast_eid = kui_settings_privacy::key(base, "toast");
    assert(kui_ui::hover_eid(ui, toast_eid));
    sp_frame(s, ui, dl, 1280.0, 1400.0);
    kui_ui::advance_test_clock(3.0);
    sp_frame(s, ui, dl, 1280.0, 1400.0);
    assert(kui_ui::drawlist_has_text(dl, "Signed out other devices"));

    // Unhover and advance past 2.60s -> toast auto-dismisses
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 10.0, y: 10.0, .. }, "");
    sp_frame(s, ui, dl, 1280.0, 1400.0);
    kui_ui::advance_test_clock(2.8);
    sp_frame(s, ui, dl, 1280.0, 1400.0);
    assert(!kui_ui::drawlist_has_text(dl, "Signed out other devices"));
}

// 7. Loading skeleton, Empty preset toggle, Standalone, Custom User & Workspace builders
fn test_loading_empty_standalone_and_custom_builders() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 50.0);
    defer kui_ui::set_test_clock(false);

    let custom_user = kui_settings_privacy::user_new("Jordan Lee", "jordan@starlight.dev");
    var s = kui_settings_privacy::new("sp-load")
        .with_workspace("Starlight")
        .with_user(custom_user)
        .with_loading(true);
    let base = kui_ui::eid_hash("sp-load");

    // Loading state renders skeleton, hides switches, requests RAF when !reduced_motion
    assert(s.is_loading());
    assert(s.workspace() == "Starlight");
    assert(s.user().email == "jordan@starlight.dev");
    sp_frame(s, ui, dl);
    assert(has_node_eid(ui, kui_settings_privacy::key(base, "loading-skeleton")));
    assert(!has_node_eid(ui, kui_ui::eid_hash("sp-load-ad-measurement-sw")));
    assert(kui_ui::drawlist_has_text(dl, "Privacy"));
    assert(kui_ui::drawlist_has_text(dl, "Jordan Lee"));
    assert(ui.needs_redraw);

    // Reduced motion freezes loading shimmer
    ui.reduced_motion = true;
    sp_frame(s, ui, dl);
    assert(!ui.needs_redraw);
    ui.reduced_motion = false;

    // Runtime set_loading(false) reveals full ready screen & custom user email in export banner
    s.set_loading(false);
    s.request_export();
    sp_frame(s, ui, dl, 1280.0, 1400.0);
    kui_ui::advance_test_clock(0.30);
    sp_frame(s, ui, dl, 1280.0, 1400.0);
    assert(!has_node_eid(ui, kui_settings_privacy::key(base, "loading-skeleton")));
    assert(has_node_eid(ui, kui_ui::eid_hash("sp-load-ad-measurement-sw")));
    assert(kui_ui::drawlist_has_text(dl, "jordan@starlight.dev"));

    // Empty preset retains only current device and clears shared chats; set_empty(false) restores defaults
    var empty_s = kui_settings_privacy::new("sp-empty").with_empty(true);
    assert(empty_s.is_empty());
    assert(empty_s.privacy().sessions.len == 1);
    assert(empty_s.privacy().sessions[0].current);
    assert(empty_s.privacy().shared_chats.len == 0);
    sp_frame(empty_s, ui, dl, 1280.0, 1400.0);
    assert(kui_ui::drawlist_has_text(dl, "No shared chats"));
    assert(!has_node_eid(ui, kui_settings_privacy::key(kui_ui::eid_hash("sp-empty"), "sign-out-others-btn")));

    empty_s.set_empty(false);
    assert(!empty_s.is_empty());
    assert(empty_s.privacy().sessions.len == 3);
    assert(empty_s.privacy().shared_chats.len == 3);

    // Standalone mode omits AppShell sidebar chrome
    var alone = kui_settings_privacy::new("sp-alone").with_standalone(true);
    sp_frame(alone, ui, dl, 900.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Data and cookies"));
    assert(!kui_ui::drawlist_has_text(dl, "Personal"));
    assert(!kui_ui::drawlist_has_text(dl, "Billing"));
}

// 8. AppShell Settings preset, Desktop vs Mobile (<600px) & container-measured responsive layout, Dark mode, i18n, preview_slot isolation
fn test_appshell_responsive_desktop_mobile_i18n_and_isolation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 60.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_privacy::new("settings-privacy");
    let base = kui_ui::eid_hash("settings-privacy");
    let shell_base = kui_settings_privacy::key(base, "shell");

    // --- Desktop 1280x1400 ---
    sp_frame(s, ui, dl, 1280.0, 1400.0);
    sp_frame(s, ui, dl, 1280.0, 1400.0);

    // AppShell Settings preset: < Settings back, Search, Personal (4, Privacy active=3), Workspace (5), Alex Morgan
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
    assert(s.shell.active_nav == 3);

    // `< Settings` back button emits Navigate("Back to app")
    assert(kui_ui::click_eid(ui, kui_settings_privacy::key(shell_base, "back-btn")));
    sp_frame(s, ui, dl, 1280.0, 1400.0);
    let back_ok = match s.events()[s.events().len - 1] {
        Navigate nv => nv.label == "Back to app",
        _ => false,
    };
    assert(back_ok);

    // Clicking `Security` (nav index 7) emits Navigate("Security")
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(shell_base, 100 + 7)));
    sp_frame(s, ui, dl, 1280.0, 1400.0);
    let nav_sec_ok = match s.events()[s.events().len - 1] {
        Navigate nv => nv.label == "Security",
        _ => false,
    };
    assert(nav_sec_ok);

    // Desktop geometry: max_w 760 centered, footprint bar 112px, Copy link wide + view bar visible
    let page_b = ui.bounds_of(kui_settings_privacy::key(base, "page-root"));
    let data_b = ui.bounds_of(kui_settings_privacy::key(base, "data-card"));
    let foot_b = ui.bounds_of(kui_settings_privacy::key(base, "footprint-bar-wrap"));
    let copy_b = ui.bounds_of(kui_settings_privacy::key_pair(base, "copy-chat-", "q4-pricing"));
    let view_wrap_eid = kui_settings_privacy::key_pair(base, "chat-views-wrap-", "q4-pricing");
    assert(data_b.size.width <= 760.5 && data_b.size.width >= 700.0);
    let left_gap = data_b.origin.x - page_b.origin.x;
    let right_gap = (page_b.origin.x + page_b.size.width) - (data_b.origin.x + data_b.size.width);
    assert(abs(left_gap - right_gap) < 2.0);
    assert(abs(foot_b.size.width - 112.0) < 1.0);
    assert(copy_b.size.width > 70.0);
    assert(has_node_eid(ui, view_wrap_eid));
    assert(kui_ui::drawlist_has_text(dl, "Copy link"));

    // --- Mobile 390x1400 (< 600px narrow) ---
    sp_frame(s, ui, dl, 390.0, 1400.0);
    sp_frame(s, ui, dl, 390.0, 1400.0);
    assert(!has_node_eid(ui, kui_settings_privacy::key(shell_base, "side-pane")));
    assert(has_node_eid(ui, kui_settings_privacy::key(shell_base, "mobile-open")));

    let m_data_b = ui.bounds_of(kui_settings_privacy::key(base, "data-card"));
    let m_cookies_row = ui.bounds_of(kui_settings_privacy::key(base, "row-cookies"));
    let m_cookies_btn = ui.bounds_of(kui_settings_privacy::key(base, "manage-cookies-btn"));
    let m_foot_b = ui.bounds_of(kui_settings_privacy::key(base, "footprint-bar-wrap"));
    let m_emails_card = ui.bounds_of(kui_settings_privacy::key(base, "emails-card"));
    let m_email_btn = ui.bounds_of(kui_settings_privacy::key(base, "product-emails-btn"));
    let m_copy_b = ui.bounds_of(kui_settings_privacy::key_pair(base, "copy-chat-", "q4-pricing"));
    let m_del_row = ui.bounds_of(kui_settings_privacy::key(base, "row-delete"));
    let m_del_btn = ui.bounds_of(kui_settings_privacy::key(base, "delete-all-chats-btn"));

    // Narrow checks:
    // 1. Cookies row stacks vertically + full-width "Manage cookies" button
    assert(m_cookies_btn.size.width >= m_data_b.size.width - 36.0);
    assert(m_cookies_btn.origin.y > m_cookies_row.origin.y + 36.0);
    // 2. Footprint bar shrinks 112px -> 80px
    assert(abs(m_foot_b.size.width - 80.0) < 1.0);
    // 3. Product updates stacks + full-width Subscribe button
    assert(m_email_btn.size.width >= m_emails_card.size.width - 36.0);
    assert(m_email_btn.origin.y > m_emails_card.origin.y + 36.0);
    // 4. Copy link collapses to 30px icon-only & view bar hidden on narrow
    assert(abs(m_copy_b.size.width - 30.0) < 1.0);
    assert(!kui_ui::drawlist_has_text(dl, "Copy link"));
    assert(!has_node_eid(ui, view_wrap_eid));
    // 5. Danger zone stacks + full-width "Delete all chats" trigger
    assert(m_del_btn.size.width >= m_data_b.size.width - 36.0);
    assert(m_del_btn.origin.y > m_del_row.origin.y + 36.0);
    // 6. Card fits cleanly inside 390px viewport & Ad measurement description doesn't collide with switch
    assert(m_data_b.origin.x >= 0.0 && m_data_b.origin.x + m_data_b.size.width <= 390.0);
    let m_ad_sw = ui.bounds_of(kui_ui::eid_hash("settings-privacy-ad-measurement-sw"));
    let m_pol_b = ui.bounds_of(kui_settings_privacy::key(base, "privacy-policy-link"));
    assert(m_pol_b.origin.x + m_pol_b.size.width < m_ad_sw.origin.x);

    // Opening mobile drawer reveals Settings sidebar; Escape closes it
    assert(kui_ui::click_eid(ui, kui_settings_privacy::key(shell_base, "mobile-open")));
    sp_frame(s, ui, dl, 390.0, 1400.0);
    kui_ui::advance_test_clock(0.30);
    sp_frame(s, ui, dl, 390.0, 1400.0);
    assert(s.shell.mobile_side_open);
    assert(kui_ui::drawlist_has_text(dl, "Personal"));
    kui_ui::press_key(ui, "Escape");
    sp_frame(s, ui, dl, 390.0, 1400.0);
    assert(!s.shell.mobile_side_open);

    // Container-measured narrow breakpoint: standalone inside 500px pane on 1280px window triggers narrow!
    var emb = kui_settings_privacy::new("sp-embed").with_standalone(true);
    let emb_base = kui_ui::eid_hash("sp-embed");
    for _ in 0..2 {
        ui.begin_frame(1280.0, 1400.0);
        let el = emb.render(ui);
        let root = kui_ui::div(ui).size_full().flex_row()
            .child(kui_ui::div(ui).w(500.0).h_full().flex_none().child(el));
        kui_ui::finish_frame(ui, dl, root.idx);
        ui.clear_events();
    }
    assert(emb.page_width < 600.0);
    assert(abs(ui.bounds_of(kui_settings_privacy::key(emb_base, "footprint-bar-wrap")).size.width - 80.0) < 1.0);

    // Dark mode renders cleanly
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui);
    sp_frame(s, ui, dl, 1280.0, 1400.0);
    assert(kui_ui::drawlist_has_text(dl, "Privacy"));
    assert(kui_ui::drawlist_has_text(dl, "Data and cookies"));
    kui::reset_theme();
    kui::sync_theme_to_ui(ui);

    // Chinese i18n renders localized labels
    ui.chinese = true;
    sp_frame(s, ui, dl, 1280.0, 1400.0);
    assert(kui_ui::drawlist_has_text(dl, "隐私"));
    assert(kui_ui::drawlist_has_text(dl, "数据与 Cookie"));
    assert(kui_ui::drawlist_has_text(dl, "工作区内"));
    assert(kui_ui::drawlist_has_text(dl, "公开链接"));
    assert(kui_ui::drawlist_has_text(dl, "复制链接"));
    ui.chinese = false;

    // Preview slot session isolation: slot 0 mutations must NOT bleed into slot 1!
    var ui0 = kui_ui::Ui { preview_slot: 0, .. };
    var ui1 = kui_ui::Ui { preview_slot: 1, .. };
    var dl0 = kui_ui::DrawList { .. };
    var dl1 = kui_ui::DrawList { .. };
    kui::init(ui0);
    kui::init(ui1);

    demo_frame(ui0, dl0, 1280.0, 1400.0);
    demo_frame(ui1, dl1, 1280.0, 1400.0);
    assert(kui_ui::drawlist_has_text(dl0, "Optional telemetry & cookies enabled: 2/5"));
    assert(kui_ui::drawlist_has_text(dl1, "Optional telemetry & cookies enabled: 2/5"));

    // Toggle Ad measurement in slot 0 only
    assert(kui_ui::click_eid(ui0, kui_ui::eid_hash("settings-privacy-ad-measurement-sw")));
    demo_frame(ui0, dl0, 1280.0, 1400.0);
    demo_frame(ui1, dl1, 1280.0, 1400.0);
    assert(kui_ui::drawlist_has_text(dl0, "Optional telemetry & cookies enabled: 3/5"));
    assert(kui_ui::drawlist_has_text(dl1, "Optional telemetry & cookies enabled: 2/5"));
}

// 9. End-to-end UI clicks: Product emails toggle, single-session sign-out, dynamic view-bar rescale, Export/Dismiss, Delete/Cancel/Confirm
fn test_emails_single_session_signout_dynamic_view_bars_and_danger_zone_clicks() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 80.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_privacy::new("sp-e2e").with_standalone(true);
    let base = kui_ui::eid_hash("sp-e2e");
    sp_frame(s, ui, dl, 900.0, 1500.0);
    sp_frame(s, ui, dl, 900.0, 1500.0);

    // 1. Product updates Subscribe -> Subscribed -> Subscribe
    assert(kui_ui::drawlist_has_text(dl, "Subscribe"));
    assert(kui_ui::click_eid(ui, kui_settings_privacy::key(base, "product-emails-btn")));
    sp_frame(s, ui, dl, 900.0, 1500.0);
    assert(s.privacy().product_emails);
    assert(kui_ui::drawlist_has_text(dl, "Subscribed"));
    kui_ui::advance_test_clock(0.18);
    sp_frame(s, ui, dl, 900.0, 1500.0);
    assert(kui_ui::drawlist_has_text(dl, "Subscribed to product updates"));

    assert(kui_ui::click_eid(ui, kui_settings_privacy::key(base, "product-emails-btn")));
    sp_frame(s, ui, dl, 900.0, 1500.0);
    assert(!s.privacy().product_emails);
    assert(kui_ui::drawlist_has_text(dl, "Subscribe"));

    // 2. Single-session sign-out button removes only Safari on iPhone, leaving Chrome + Windows
    let so_iphone = kui_settings_privacy::key_pair(base, "signout-", "safari-iphone");
    let so_win = kui_settings_privacy::key_pair(base, "signout-", "desktop-windows");
    assert(has_node_eid(ui, so_iphone));
    assert(has_node_eid(ui, so_win));
    assert(!has_node_eid(ui, kui_settings_privacy::key_pair(base, "signout-", "chrome-macos")));

    assert(kui_ui::click_eid(ui, so_iphone));
    sp_frame(s, ui, dl, 900.0, 1500.0);
    assert(s.privacy().sessions.len == 2);
    assert(s.privacy().other_session_count() == 1);
    assert(!has_node_eid(ui, so_iphone));
    assert(has_node_eid(ui, so_win));

    // 3. Dynamic view-bar spring rescaling when 89-view public chat is revoked:
    //    onboarding-checklist (31 views) grows from 31/89 (0.348) to 31/31 (1.0)
    let bar_onb_id = kui_settings_privacy::key_pair(base, "chat-views-bar-", "onboarding-checklist");
    let before_ratio = ui.state_of(bar_onb_id).primary_slide.to;
    assert(abs(before_ratio - (31.0 / 89.0)) < 0.01);

    assert(s.stop_sharing_chat("prompt-eval"));
    sp_frame(s, ui, dl, 900.0, 1500.0);
    let after_ratio = ui.state_of(bar_onb_id).primary_slide.to;
    assert(abs(after_ratio - 1.0) < 0.01);

    // 4. Danger zone: Export -> banner opens with user email -> Dismiss closes it
    assert(kui_ui::click_eid(ui, kui_settings_privacy::key(base, "export-data-btn")));
    sp_frame(s, ui, dl, 900.0, 1500.0);
    assert(s.is_export_banner_open());
    kui_ui::advance_test_clock(0.30);
    sp_frame(s, ui, dl, 900.0, 1500.0);
    assert(kui_ui::drawlist_has_text(dl, "Archive requested — a ZIP download link will be sent to alex@acme.com"));
    assert(kui_ui::click_eid(ui, kui_settings_privacy::key(base, "dismiss-export-banner-btn")));
    sp_frame(s, ui, dl, 900.0, 1500.0);
    assert(!s.is_export_banner_open());

    // 5. Danger zone: Delete all chats -> Cancel keeps chats -> reopen -> Delete forever wipes shared chats
    assert(kui_ui::click_eid(ui, kui_settings_privacy::key(base, "delete-all-chats-btn")));
    sp_frame(s, ui, dl, 900.0, 1500.0);
    assert(s.is_delete_confirm_open());
    kui_ui::advance_test_clock(0.30);
    sp_frame(s, ui, dl, 900.0, 1500.0);
    assert(kui_ui::drawlist_has_text(dl, "Delete forever"));

    assert(kui_ui::click_eid(ui, kui_settings_privacy::key(base, "cancel-delete-chats-btn")));
    sp_frame(s, ui, dl, 900.0, 1500.0);
    assert(!s.is_delete_confirm_open());
    assert(s.privacy().shared_chats.len == 2);

    assert(kui_ui::click_eid(ui, kui_settings_privacy::key(base, "delete-all-chats-btn")));
    sp_frame(s, ui, dl, 900.0, 1500.0);
    kui_ui::advance_test_clock(0.30);
    sp_frame(s, ui, dl, 900.0, 1500.0);
    assert(kui_ui::click_eid(ui, kui_settings_privacy::key(base, "confirm-delete-chats-btn")));
    sp_frame(s, ui, dl, 900.0, 1500.0);
    assert(!s.is_delete_confirm_open());
    assert(s.privacy().shared_chats.len == 0);
    assert(kui_ui::drawlist_has_text(dl, "No shared chats"));
    kui_ui::advance_test_clock(0.18);
    sp_frame(s, ui, dl, 900.0, 1500.0);
    assert(kui_ui::drawlist_has_text(dl, "All chats deleted"));
}
