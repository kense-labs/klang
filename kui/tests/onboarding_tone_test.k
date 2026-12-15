// Comprehensive 100% parity test suite for KUI Pro `onboarding-tone` (`OnboardingToneScreen`):
//   - Upstream Rust unit tests (handover email validation, 3x3x3 bilingual reply matrix,
//     domain/brand extraction, invalid handover blocking until disabled or fixed)
//   - All 16 builders & all runtime mutators
//   - Persistent Editor inputs (auto_focus, typing, mid-string edit, Ctrl+A, validation borders,
//     empty vs non-empty invalid email border rule, disabled Continue without cursor_pointer)
//   - Radio groups (`Role.RadioGroup` / `Role.RadioButton`), roving `tab_index`, Left/Up/Right/Down
//     arrow-key navigation, rail clicks, and 10x10 circular axis slider thumb positioning
//   - Monochrome 32x20 `pro_switch_aria` (zero duplicate label), `pro_fold` email collapse,
//     live right-hand dashboard preview (`Test chat` scenarios, name/email/handover sync)
//   - Desktop (1280x760, 232px sidebar), Compact-side (1080x760, 52px sidebar), Mobile (390x760,
//     dark mode), and `AppShellLayout.Flat`
//   - Loading shimmer skeleton, Empty state CTA, Chinese localization, motion vs reduced-motion
//   - Session-isolated `demo()` across `preview_slot`s and fresh `Ui` sessions

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.app_shell;
import kui.components.onboarding_tone;

fn tone_frame(
    s: kui_onboarding_tone::OnboardingToneScreen&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_onboarding_tone::render(s, ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn demo_frame(ui: kui_ui::Ui&, dl: kui_ui::DrawList&, w: f32 = 1280.0, h: f32 = 760.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_onboarding_tone::demo(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn find_node_eid(ui: const kui_ui::Ui&, id: u64) -> i64 {
    for i in 0..ui.nodes.len {
        if ui.nodes[i].eid == id { return i; }
    }
    -1
}

fn has_node_eid(ui: const kui_ui::Ui&, id: u64) -> bool {
    find_node_eid(ui, id) >= 0
}

fn count_drawlist_text(dl: const kui_ui::DrawList&, exact: const u8[:]) -> i64 {
    var count: i64 = 0;
    for cmd in dl.texts {
        if dl.text_slice(cmd) == exact { count += 1; }
    }
    count
}

fn push_key(ui: kui_ui::Ui&, kname: const u8[:], ctrl: bool = false) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, ctrl: ctrl, .. }, kname);
}

fn push_text(ui: kui_ui::Ui&, text: const u8[:]) {
    for i in 0..text.len {
        ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.TextInput, codepoint: text[i], .. }, "");
    }
}

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

// 1. Upstream Rust test #1: email validation, domain/brand helpers, step_by wrapping, and full 3x3x3 bilingual reply matrix
fn test_handover_email_validation_and_tone_replies_cover_matrix() {
    // Exact Rust unit test assertions (onboarding_tone.rs:2805-2822)
    assert(kui_onboarding_tone::is_valid_handover_email("support@northwind.com"));
    assert(kui_onboarding_tone::is_valid_handover_email("  help.desk@fieldwork.co.uk "));
    assert(!kui_onboarding_tone::is_valid_handover_email(""));
    assert(!kui_onboarding_tone::is_valid_handover_email("support@northwind"));
    assert(!kui_onboarding_tone::is_valid_handover_email("@northwind.com"));
    assert(!kui_onboarding_tone::is_valid_handover_email("support @northwind.com"));

    // Additional edge cases
    assert(kui_onboarding_tone::is_valid_handover_email("a@b.c"));
    assert(!kui_onboarding_tone::is_valid_handover_email("   \t\n  "));
    assert(!kui_onboarding_tone::is_valid_handover_email("a@b..c"));
    assert(!kui_onboarding_tone::is_valid_handover_email("a@.b.c"));
    assert(!kui_onboarding_tone::is_valid_handover_email("a@b.c."));
    assert(!kui_onboarding_tone::is_valid_handover_email("a@@b.c"));
    assert(!kui_onboarding_tone::is_valid_handover_email("a@b.c\td"));

    assert(
        kui_onboarding_tone::sample_test_reply(
            kui_onboarding_tone::OnboardingToneVoice.Neutral,
            kui_onboarding_tone::OnboardingReplyLength.Balanced,
        ) == "Yes. You can change your plan at any time; the difference is prorated."
    );
    assert(
        kui_onboarding_tone::sample_test_reply(
            kui_onboarding_tone::OnboardingToneVoice.Friendly,
            kui_onboarding_tone::OnboardingReplyLength.Short,
        ) != kui_onboarding_tone::sample_test_reply(
            kui_onboarding_tone::OnboardingToneVoice.Formal,
            kui_onboarding_tone::OnboardingReplyLength.Detailed,
        )
    );

    // Full 3x3x3 reply matrix in English and Chinese: all 27 cells non-empty and pairwise distinct
    var ui_en = kui_ui::Ui { .. };
    var ui_zh = kui_ui::Ui { .. };
    ui_en.chinese = false;
    ui_zh.chinese = true;
    kui::set_ui_language(kui::UiLanguage.English);

    let tones = kui_onboarding_tone::tone_all();
    let lens = kui_onboarding_tone::length_all();
    let scens = kui_onboarding_tone::scenario_all();

    var en_replies: const u8[:][27] = [""; 27];
    var zh_replies: const u8[:][27] = [""; 27];
    var idx: i64 = 0;
    for si in 0..3 {
        let q_en = scens[si].question(ui_en);
        let q_zh = scens[si].question(ui_zh);
        assert(q_en.len > 10 && q_zh.len > 6 && q_en != q_zh);
        for ti in 0..3 {
            for li in 0..3 {
                let r_en = scens[si].reply(tones[ti], lens[li], ui_en);
                let r_zh = scens[si].reply(tones[ti], lens[li], ui_zh);
                assert(r_en.len > 20 && r_zh.len > 12 && r_en != r_zh);
                if si == 0 {
                    assert(r_en == kui_onboarding_tone::sample_test_reply(tones[ti], lens[li]));
                }
                en_replies[idx] = r_en;
                zh_replies[idx] = r_zh;
                idx += 1;
            }
        }
    }
    assert(idx == 27);
    for a in 0..27 {
        for b in (a + 1)..27 {
            assert(en_replies[a] != en_replies[b]);
            assert(zh_replies[a] != zh_replies[b]);
        }
    }

    // Enum step_by wrapping & canonical keys
    assert(kui_onboarding_tone::OnboardingToneVoice.Friendly.step_by(-1) == kui_onboarding_tone::OnboardingToneVoice.Formal);
    assert(kui_onboarding_tone::OnboardingToneVoice.Formal.step_by(1) == kui_onboarding_tone::OnboardingToneVoice.Friendly);
    assert(kui_onboarding_tone::OnboardingToneVoice.Neutral.as_str() == "neutral");
    assert(kui_onboarding_tone::OnboardingReplyLength.Short.step_by(-1) == kui_onboarding_tone::OnboardingReplyLength.Detailed);
    assert(kui_onboarding_tone::OnboardingReplyLength.Detailed.step_by(1) == kui_onboarding_tone::OnboardingReplyLength.Short);
    assert(kui_onboarding_tone::OnboardingReplyLength.Balanced.as_str() == "balanced");

    // Domain & brand helpers
    assert(kui_onboarding_tone::clean_host("https://www.fieldwork.io/docs?a=1")[..] == "fieldwork.io");
    assert(kui_onboarding_tone::clean_host("http://docs.acme-labs.io:8080/home")[..] == "docs.acme-labs.io");
    assert(kui_onboarding_tone::clean_host("   ")[..] == "northwind.com");
    assert(kui_onboarding_tone::brand_from_domain("https://docs.blue-river.co.uk/guide")[..] == "Blue River");
    assert(kui_onboarding_tone::brand_from_domain("help.northwind.com")[..] == "Northwind");
    assert(kui_onboarding_tone::brand_from_domain("www.fieldwork_ai.io")[..] == "Fieldwork Ai");
    assert(kui_onboarding_tone::brand_from_domain("")[..] == "Northwind");
}

// 2. Upstream Rust test #2 + all 16 builders & runtime mutators
fn test_tone_form_blocks_invalid_handover_email_until_disabled_or_fixed() {
    var screen = kui_onboarding_tone::new("test-obw-tone")
        .with_domain("fieldwork.io")
        .with_brand("Fieldwork");

    let initial = screen.values();
    assert(initial.name[..] == "Fieldwork Assistant");
    assert(initial.email[..] == "support@fieldwork.io");
    assert(initial.tone == kui_onboarding_tone::OnboardingToneVoice.Neutral);
    assert(initial.length == kui_onboarding_tone::OnboardingReplyLength.Balanced);
    assert(initial.handover);
    assert(screen.can_submit());

    // Invalid email blocks submission while handover is enabled
    screen.set_handover_email("invalid-address");
    assert(!screen.can_submit());
    assert(!screen.submit());

    // Turning off handover permits submission even with invalid email
    screen.set_tone(kui_onboarding_tone::OnboardingToneVoice.Friendly);
    screen.set_length(kui_onboarding_tone::OnboardingReplyLength.Short);
    screen.set_handover(false);
    assert(screen.can_submit());
    assert(screen.submit());

    var saw_continue = false;
    for ev in screen.events {
        match ev {
            Continue c => {
                if c.values.tone == kui_onboarding_tone::OnboardingToneVoice.Friendly
                    && c.values.length == kui_onboarding_tone::OnboardingReplyLength.Short
                    && !c.values.handover
                {
                    saw_continue = true;
                }
            },
            _ => {},
        }
    }
    assert(saw_continue);

    // Re-enabling handover blocks again until email is fixed
    screen.set_handover(true);
    assert(!screen.can_submit());
    assert(!screen.submit());
    screen.set_handover_email("  help@fieldwork.io  ");
    assert(screen.can_submit());
    assert(screen.values().email[..] == "help@fieldwork.io");
    assert(screen.submit());

    // Whitespace-only assistant name blocks submission
    screen.set_assistant_name("   \t  ");
    assert(screen.values().name.len == 0);
    assert(!screen.can_submit());
    assert(!screen.submit());
    screen.set_assistant_name("  Fieldwork Concierge  ");
    assert(screen.values().name[..] == "Fieldwork Concierge");
    assert(screen.can_submit());

    // Verify all 16 builders
    let custom_aliases: const u8[:][3] = ["FW", "  ", "Fieldwork HQ"];
    var built = kui_onboarding_tone::new("all-builders")
        .with_domain("https://www.kense.ai")
        .with_brand("Kense")
        .with_aliases(custom_aliases)
        .with_default_name("Kense Guide")
        .with_default_tone(kui_onboarding_tone::OnboardingToneVoice.Formal)
        .with_default_length(kui_onboarding_tone::OnboardingReplyLength.Detailed)
        .with_default_handover(false)
        .with_default_email("ops@kense.ai")
        .with_email("leon@kense.ai")
        .with_product("Kense Cloud")
        .with_layout(kui::AppShellLayout.Flat)
        .with_step(2, 5)
        .with_show_back(false)
        .with_auto_focus(true)
        .with_loading(true)
        .with_empty(true);

    assert(built.resolved_brand()[..] == "Kense");
    assert(built.aliases.len == 2 && built.aliases[0].text[..] == "FW" && built.aliases[1].text[..] == "Fieldwork HQ");
    let bvals = built.values();
    assert(bvals.name[..] == "Kense Guide");
    assert(bvals.tone == kui_onboarding_tone::OnboardingToneVoice.Formal);
    assert(bvals.length == kui_onboarding_tone::OnboardingReplyLength.Detailed);
    assert(!bvals.handover);
    assert(bvals.email[..] == "ops@kense.ai");
    assert(built.account_email[..] == "leon@kense.ai");
    assert(built.product[..] == "Kense Cloud");
    assert(built.layout == kui::AppShellLayout.Flat);
    assert(built.step == 2 && built.steps == 5);
    assert(!built.show_back && built.auto_focus);
    assert(built.is_loading() && built.is_empty());

    built.set_loading(false);
    built.set_empty(false);
    assert(!built.is_loading() && !built.is_empty());
}

// 3. Persistent editors (mid-string edits, Ctrl+A), validation border rules, and disabled Continue cursor
fn test_persistent_editors_validation_and_submit() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_onboarding_tone::new("tone-ed").with_auto_focus(true);
    let base = kui_ui::eid_hash("tone-ed");
    tone_frame(s, ui, dl);

    // auto_focus focuses persistent name_ed on open
    assert(ui.focused_eid == s.name_ed.id);
    let name_n = find_node_eid(ui, s.name_ed.id);
    assert(name_n >= 0 && ui.nodes[name_n].style.role == kgpui::Role.TextInput);

    // Mid-string edit: Left x9 from end of "Northwind Assistant" (len 19 -> cursor 10), insert "AI "
    for _ in 0..9 { push_key(ui, "Left"); }
    push_text(ui, "AI ");
    tone_frame(s, ui, dl);
    assert(s.values().name[..] == "Northwind AI Assistant");
    assert(kui_ui::drawlist_has_text(dl, "Northwind AI Assistant"));

    // Select all + whitespace only -> name_empty blocks submit and removes pointer cursor from Continue
    push_key(ui, "a", true);
    push_text(ui, "   ");
    tone_frame(s, ui, dl);
    assert(!s.can_submit());
    let go_idx = find_node_eid(ui, key(base, "continue"));
    assert(go_idx >= 0);
    assert(ui.nodes[go_idx].style.disabled);
    assert(ui.nodes[go_idx].style.tab_index == -1);
    assert(ui.nodes[go_idx].style.cursor != kgpui::CursorStyle.PointingHand);

    // Restore valid name
    push_key(ui, "a", true);
    push_text(ui, "Lumen Helper");
    tone_frame(s, ui, dl);
    assert(s.can_submit());
    let go_idx2 = find_node_eid(ui, key(base, "continue"));
    assert(go_idx2 >= 0 && !ui.nodes[go_idx2].style.disabled && ui.nodes[go_idx2].style.cursor == kgpui::CursorStyle.PointingHand);

    // Focus email editor, clear to empty -> disables submit WITHOUT coloring border red!
    ui.set_focus(s.email_ed.id, false);
    push_key(ui, "a", true);
    push_key(ui, "Backspace");
    tone_frame(s, ui, dl);
    assert(!s.can_submit());
    let pal = kui_onboarding_tone::resolve_tokens(false);
    let ebox_empty = find_node_eid(ui, key(base, "email-box"));
    assert(ebox_empty >= 0);
    assert(abs(ui.nodes[ebox_empty].style.border_color.h - pal.red.h) > 0.01 || ui.nodes[ebox_empty].style.border_color.s < 0.1);

    // Type non-empty invalid email -> border turns red (`pal.red`)
    push_text(ui, "not-an-email");
    tone_frame(s, ui, dl);
    assert(!s.can_submit());
    let ebox_bad = find_node_eid(ui, key(base, "email-box"));
    assert(ebox_bad >= 0);
    assert(abs(ui.nodes[ebox_bad].style.border_color.h - pal.red.h) < 0.01 && ui.nodes[ebox_bad].style.border_color.s > 0.5);

    // Fix email and press Enter -> submits and shows toast!
    s.clear_events();
    push_key(ui, "a", true);
    push_text(ui, "care@northwind.com");
    push_key(ui, "Return");
    tone_frame(s, ui, dl);
    assert(s.can_submit());
    assert(s.values().email[..] == "care@northwind.com");
    assert(kui_ui::drawlist_has_text(dl, "care@northwind.com"));
    var got_submit = false;
    for ev in s.events {
        match ev {
            Continue c => {
                if c.values.name[..] == "Lumen Helper" && c.values.email[..] == "care@northwind.com" {
                    got_submit = true;
                }
            },
            _ => {},
        }
    }
    assert(got_submit);
    assert(s.toast_message.len > 0);
}

// 4. Radio groups (Role.RadioGroup/Role.RadioButton + roving tab_index), arrow-key nav, and 10x10 axis thumb geometry
fn test_radio_groups_arrow_keys_and_axis_thumbs() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_onboarding_tone::new("tone-radio");
    let base = kui_ui::eid_hash("tone-radio");
    tone_frame(s, ui, dl);
    tone_frame(s, ui, dl);

    // Check ARIA roles and roving tab_index
    let tg = find_node_eid(ui, key(base, "tone-group"));
    let lg = find_node_eid(ui, key(base, "length-group"));
    assert(tg >= 0 && ui.nodes[tg].style.role == kgpui::Role.RadioGroup);
    assert(lg >= 0 && ui.nodes[lg].style.role == kgpui::Role.RadioGroup);

    let tf = find_node_eid(ui, key(base, "tone-friendly"));
    let tn = find_node_eid(ui, key(base, "tone-neutral"));
    let to = find_node_eid(ui, key(base, "tone-formal"));
    assert(tf >= 0 && ui.nodes[tf].style.role == kgpui::Role.RadioButton && ui.nodes[tf].style.tab_index == -1);
    assert(tn >= 0 && ui.nodes[tn].style.role == kgpui::Role.RadioButton && ui.nodes[tn].style.tab_index == 0);
    assert(to >= 0 && ui.nodes[to].style.role == kgpui::Role.RadioButton && ui.nodes[to].style.tab_index == -1);

    // Verify 10x10 axis thumb centered at 0.50 of track width for Neutral / Balanced
    let t_track = ui.bounds_of(key(base, "tone-axis-track"));
    let t_thumb = ui.bounds_of(key(base, "tone-axis-thumb"));
    assert(t_track.size.width > 300.0);
    assert(abs(t_thumb.size.width - 10.0) < 0.5 && abs(t_thumb.size.height - 10.0) < 0.5);
    assert(abs((t_thumb.origin.x + 5.0) - (t_track.origin.x + t_track.size.width * 0.50)) < 1.5);

    // Arrow-key navigation on Tone group: Neutral -> Right -> Formal -> Right -> Friendly -> Up -> Formal
    ui.set_focus(key(base, "tone-neutral"), true);
    push_key(ui, "Right");
    tone_frame(s, ui, dl);
    assert(s.tone == kui_onboarding_tone::OnboardingToneVoice.Formal);
    assert(ui.focused_eid == key(base, "tone-formal"));
    let t_thumb_formal = ui.bounds_of(key(base, "tone-axis-thumb"));
    assert(abs((t_thumb_formal.origin.x + 5.0) - (t_track.origin.x + t_track.size.width * 0.84)) < 1.5);

    push_key(ui, "ArrowRight");
    tone_frame(s, ui, dl);
    assert(s.tone == kui_onboarding_tone::OnboardingToneVoice.Friendly);
    assert(ui.focused_eid == key(base, "tone-friendly"));
    let t_thumb_friendly = ui.bounds_of(key(base, "tone-axis-thumb"));
    assert(abs((t_thumb_friendly.origin.x + 5.0) - (t_track.origin.x + t_track.size.width * 0.16)) < 1.5);

    push_key(ui, "Up");
    tone_frame(s, ui, dl);
    assert(s.tone == kui_onboarding_tone::OnboardingToneVoice.Formal);
    assert(ui.focused_eid == key(base, "tone-formal"));

    // Arrow-key navigation on Reply length group: Balanced -> Left -> Short -> Down -> Balanced -> Down -> Detailed
    ui.set_focus(key(base, "len-balanced"), true);
    push_key(ui, "Left");
    tone_frame(s, ui, dl);
    assert(s.length == kui_onboarding_tone::OnboardingReplyLength.Short);
    assert(ui.focused_eid == key(base, "len-short"));

    push_key(ui, "Down");
    tone_frame(s, ui, dl);
    assert(s.length == kui_onboarding_tone::OnboardingReplyLength.Balanced);
    assert(ui.focused_eid == key(base, "len-balanced"));

    push_key(ui, "ArrowDown");
    tone_frame(s, ui, dl);
    assert(s.length == kui_onboarding_tone::OnboardingReplyLength.Detailed);
    assert(ui.focused_eid == key(base, "len-detailed"));

    let l_track = ui.bounds_of(key(base, "len-axis-track"));
    let l_thumb = ui.bounds_of(key(base, "len-axis-thumb"));
    assert(abs(l_thumb.size.width - 10.0) < 0.5 && abs(l_thumb.size.height - 10.0) < 0.5);
    assert(abs((l_thumb.origin.x + 5.0) - (l_track.origin.x + l_track.size.width * 0.84)) < 1.5);

    // Clicking the axis rail hits updates selection directly
    assert(kui_ui::click_eid(ui, key(base, "tone-rail-friendly")));
    tone_frame(s, ui, dl);
    assert(s.tone == kui_onboarding_tone::OnboardingToneVoice.Friendly);

    assert(kui_ui::click_eid(ui, key(base, "len-rail-short")));
    tone_frame(s, ui, dl);
    assert(s.length == kui_onboarding_tone::OnboardingReplyLength.Short);
}

// 5. Monochrome 32x20 switch (zero duplicate label), foldable email, live preview scenario sync, and chrome events
fn test_handover_switch_preview_and_chrome_events() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_onboarding_tone::new("tone-sw");
    let base = kui_ui::eid_hash("tone-sw");
    let sw_eid = kui_ui::eid_hash("tone-sw-handover-switch");
    tone_frame(s, ui, dl);
    tone_frame(s, ui, dl);

    // Monochrome 32x20 switch with Role.Switch and ZERO duplicate label
    let sw_idx = find_node_eid(ui, sw_eid);
    assert(sw_idx >= 0 && ui.nodes[sw_idx].style.role == kgpui::Role.Switch && ui.nodes[sw_idx].style.checked);
    let sw_b = ui.bounds_of(sw_eid);
    assert(abs(sw_b.size.width - 32.0) < 0.5 && abs(sw_b.size.height - 20.0) < 0.5);
    assert(count_drawlist_text(dl, "Hand over to a person") == 1);
    assert(kui_ui::drawlist_has_text(dl, "Not sure? It hands over to"));
    assert(kui_ui::drawlist_has_text(dl, "support@northwind.com"));

    // Toggle switch off: preview updates on SAME frame & email fold collapses
    assert(kui_ui::click_eid(ui, sw_eid));
    tone_frame(s, ui, dl);
    assert(!s.handover);
    assert(s.email_ed.disabled);
    assert(!has_node_eid(ui, key(base, "email-box")));
    assert(kui_ui::drawlist_has_text(dl, "It answers everything itself"));
    assert(!kui_ui::drawlist_has_text(dl, "Not sure? It hands over to"));

    // Toggle switch back on: email field reappears
    assert(kui_ui::click_eid(ui, sw_eid));
    tone_frame(s, ui, dl);
    assert(s.handover && !s.email_ed.disabled);
    assert(has_node_eid(ui, key(base, "email-box")));
    assert(kui_ui::drawlist_has_text(dl, "Not sure? It hands over to"));

    // Click preview scenario tabs (`Refund` and `Security`) and verify live reply updates
    assert(kui_ui::click_eid(ui, key(base, "pv-scen-refund")));
    tone_frame(s, ui, dl);
    assert(s.scenario == kui_onboarding_tone::ToneSampleScenario.Refund);
    assert(kui_ui::drawlist_has_text(dl, "How do refunds work if we cancel?"));

    assert(kui_ui::click_eid(ui, key(base, "pv-scen-security")));
    tone_frame(s, ui, dl);
    assert(s.scenario == kui_onboarding_tone::ToneSampleScenario.Security);
    assert(kui_ui::drawlist_has_text(dl, "Where is our workspace data stored?"));

    // Chrome buttons: Back, Logout, Terms, Privacy emit exact events
    s.clear_events();
    assert(kui_ui::click_eid(ui, key(base, "back")));
    tone_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, key(base, "logout")));
    tone_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, key(base, "terms")));
    tone_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, key(base, "privacy")));
    tone_frame(s, ui, dl);

    var got_back = false;
    var got_logout = false;
    var got_terms = false;
    var got_priv = false;
    for ev in s.events {
        match ev {
            Back => { got_back = true; },
            Logout => { got_logout = true; },
            OpenLegal l => {
                if l.target[..] == "terms" { got_terms = true; }
                if l.target[..] == "privacy" { got_priv = true; }
            },
            _ => {},
        }
    }
    assert(got_back && got_logout && got_terms && got_priv);

    // with_show_back(false) omits Back button
    var no_back = kui_onboarding_tone::new("tone-noback").with_show_back(false);
    let nb_base = kui_ui::eid_hash("tone-noback");
    tone_frame(no_back, ui, dl);
    assert(!has_node_eid(ui, key(nb_base, "back")));
}

// 6. Desktop (1280x760), Compact-sidebar (1080x760), Mobile dark (390x760), and Flat layout
fn test_desktop_compact_mobile_and_flat_layout() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_onboarding_tone::new("tone-resp");
    let base = kui_ui::eid_hash("tone-resp");

    // Desktop 1280x760 -> 232px preview sidebar, Test chat card framed cleanly in viewport
    tone_frame(s, ui, dl, 1280.0, 760.0);
    tone_frame(s, ui, dl, 1280.0, 760.0);
    assert(has_node_eid(ui, key(base, "pv-stage")));
    let side_desk = ui.bounds_of(key(base, "pv-side"));
    assert(abs(side_desk.size.width - 232.0) < 1.0);
    let chat_b = ui.bounds_of(key(base, "pv-chat-card"));
    assert(chat_b.origin.y >= 100.0 && chat_b.origin.y + chat_b.size.height <= 680.0);
    assert(kui_ui::drawlist_has_text(dl, "Test chat"));
    assert(kui_ui::drawlist_has_text(dl, "Sample scenario"));
    assert(kui_ui::drawlist_has_text(dl, "Logged in as"));

    // Compact sidebar 1080x760 (740 <= w <= 1120) -> 52px sidebar
    tone_frame(s, ui, dl, 1080.0, 760.0);
    tone_frame(s, ui, dl, 1080.0, 760.0);
    let side_cmp = ui.bounds_of(key(base, "pv-side"));
    assert(abs(side_cmp.size.width - 52.0) < 1.0);

    // Mobile 390x760 in Dark mode -> right preview hidden, "Logged in as" hidden, form stays inside 390px
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui);
    ui.reduced_motion = true;
    tone_frame(s, ui, dl, 390.0, 760.0);
    tone_frame(s, ui, dl, 390.0, 760.0);
    assert(!has_node_eid(ui, key(base, "pv-stage")));
    assert(!kui_ui::drawlist_has_text(dl, "Logged in as"));
    assert(kui_ui::drawlist_has_text(dl, "How should your assistant sound?"));
    let lp_mob = ui.bounds_of(key(base, "left-pane"));
    assert(lp_mob.size.width <= 390.5 && lp_mob.size.width >= 389.0);
    let go_mob = ui.bounds_of(key(base, "continue"));
    assert(go_mob.origin.x >= 18.0 && go_mob.origin.x + go_mob.size.width <= 372.0);
    assert(go_mob.origin.y + go_mob.size.height <= 712.0);

    // Flat layout renders cleanly on desktop
    kui::theme_global_mut().set_mode(kui::ThemeMode.Light);
    kui::sync_theme_to_ui(ui);
    ui.reduced_motion = true;
    var flat_s = kui_onboarding_tone::new("tone-flat").with_layout(kui::AppShellLayout.Flat);
    let fbase = kui_ui::eid_hash("tone-flat");
    tone_frame(flat_s, ui, dl, 1280.0, 760.0);
    tone_frame(flat_s, ui, dl, 1280.0, 760.0);
    assert(has_node_eid(ui, key(fbase, "pv-stage")));
    assert(kui_ui::drawlist_has_text(dl, "Test chat"));
}

// 7. Loading skeleton, Empty state CTA, Chinese localization, and motion vs reduced-motion
fn test_loading_empty_chinese_and_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);

    // Motion enabled -> intro vertical glide + loading shimmer request animation frames
    ui.reduced_motion = false;
    var s = kui_onboarding_tone::new("tone-mot").with_loading(true);
    let base = kui_ui::eid_hash("tone-mot");
    tone_frame(s, ui, dl, 1280.0, 760.0);
    assert(has_node_eid(ui, key(base, "loading-body")));
    assert(!has_node_eid(ui, key(base, "continue")));
    assert(ui.needs_redraw);

    // Reduced motion -> loading skeleton & glide settle without forcing redraw
    ui.reduced_motion = true;
    tone_frame(s, ui, dl, 1280.0, 760.0);
    assert(has_node_eid(ui, key(base, "loading-body")));

    // Empty state + clicking CTA restores defaults and exits empty state
    s.set_loading(false);
    s.set_tone(kui_onboarding_tone::OnboardingToneVoice.Formal);
    s.set_length(kui_onboarding_tone::OnboardingReplyLength.Detailed);
    s.set_handover(false);
    s.set_empty(true);
    tone_frame(s, ui, dl, 1280.0, 760.0);
    assert(has_node_eid(ui, key(base, "empty-body")));
    assert(kui_ui::drawlist_has_text(dl, "Voice settings unavailable"));
    assert(kui_ui::drawlist_has_text(dl, "Use recommended voice"));

    assert(kui_ui::click_eid(ui, key(base, "empty-defaults")));
    tone_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.is_empty());
    assert(s.tone == kui_onboarding_tone::OnboardingToneVoice.Neutral);
    assert(s.length == kui_onboarding_tone::OnboardingReplyLength.Balanced);
    assert(s.handover);
    assert(has_node_eid(ui, key(base, "continue")));

    // Chinese localization
    ui.chinese = true;
    tone_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "你的助手应该以什么语气交流？"));
    assert(kui_ui::drawlist_has_text(dl, "友好"));
    assert(kui_ui::drawlist_has_text(dl, "中性"));
    assert(kui_ui::drawlist_has_text(dl, "正式"));
    assert(kui_ui::drawlist_has_text(dl, "简短"));
    assert(kui_ui::drawlist_has_text(dl, "适中"));
    assert(kui_ui::drawlist_has_text(dl, "详尽"));
    assert(kui_ui::drawlist_has_text(dl, "测试对话"));
    assert(kui_ui::drawlist_has_text(dl, "不确定时转交给"));
    ui.chinese = false;
}

// 8. Session-isolated demo() across preview_slots and fresh Ui sessions
fn test_demo_session_isolation() {
    var ui0 = kui_ui::Ui { .. };
    var ui1 = kui_ui::Ui { .. };
    var dl0 = kui_ui::DrawList { .. };
    var dl1 = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui0);
    kui::init(ui1);
    ui0.reduced_motion = true;
    ui1.reduced_motion = true;
    ui0.preview_slot = 0;
    ui1.preview_slot = 1;

    let base = kui_ui::eid_hash("onboarding-tone");
    let sw_eid = kui_ui::eid_hash("onboarding-tone-handover-switch");

    demo_frame(ui0, dl0);
    demo_frame(ui1, dl1);
    assert(kui_ui::drawlist_has_text(dl0, "Not sure? It hands over to"));
    assert(kui_ui::drawlist_has_text(dl1, "Not sure? It hands over to"));

    // Mutate slot 0 (switch handover off + change scenario to Security)
    assert(kui_ui::click_eid(ui0, sw_eid));
    demo_frame(ui0, dl0);
    assert(kui_ui::click_eid(ui0, key(base, "pv-scen-security")));
    demo_frame(ui0, dl0);
    assert(kui_ui::drawlist_has_text(dl0, "It answers everything itself"));
    assert(kui_ui::drawlist_has_text(dl0, "Where is our workspace data stored?"));

    // Slot 1 must remain completely isolated at defaults!
    demo_frame(ui1, dl1);
    assert(kui_ui::drawlist_has_text(dl1, "Not sure? It hands over to"));
    assert(kui_ui::drawlist_has_text(dl1, "Can I change my plan mid-month?"));

    // Fresh Ui on slot 0 re-initializes cleanly via begin_demo
    var ui_fresh = kui_ui::Ui { .. };
    var dl_fresh = kui_ui::DrawList { .. };
    kui::init(ui_fresh);
    ui_fresh.reduced_motion = true;
    ui_fresh.preview_slot = 0;
    demo_frame(ui_fresh, dl_fresh);
    assert(kui_ui::drawlist_has_text(dl_fresh, "Not sure? It hands over to"));
    assert(kui_ui::drawlist_has_text(dl_fresh, "Can I change my plan mid-month?"));
}
