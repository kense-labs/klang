import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.onboarding_ready;

fn run_frame(
    s: kui_onboarding_ready::OnboardingReadyScreen&,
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
    let el = kui_onboarding_ready::demo(ui);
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

fn is_edit_step(ev: kui_onboarding_ready::OnboardingReadyEvent, want: kui_onboarding_ready::OnboardingEditStep) -> bool {
    match ev {
        Edit payload => payload.step == want,
        _ => false,
    }
}

fn is_finish(ev: kui_onboarding_ready::OnboardingReadyEvent) -> bool {
    match ev {
        Finish => true,
        _ => false,
    }
}

fn is_back(ev: kui_onboarding_ready::OnboardingReadyEvent) -> bool {
    match ev {
        Back => true,
        _ => false,
    }
}

fn is_logout(ev: kui_onboarding_ready::OnboardingReadyEvent) -> bool {
    match ev {
        Logout => true,
        _ => false,
    }
}

fn is_open_legal(ev: kui_onboarding_ready::OnboardingReadyEvent, target_want: const u8[:]) -> bool {
    match ev {
        OpenLegal payload => payload.target[..] == target_want,
        _ => false,
    }
}

// 1. Exact port of Rust unit test `summary_formatters_match_reference_copy_and_empty_handover`
//    plus `brand_from_domain` coverage.
fn test_summary_formatters_match_reference_copy_and_empty_handover() {
    assert(
        kui_onboarding_ready::format_voice_summary(
            kui_onboarding_ready::OnboardingReadyTone.Neutral,
            kui_onboarding_ready::OnboardingReadyLength.Balanced,
        )[..] == "Neutral, balanced replies"
    );
    assert(
        kui_onboarding_ready::format_voice_summary(
            kui_onboarding_ready::OnboardingReadyTone.Formal,
            kui_onboarding_ready::OnboardingReadyLength.Detailed,
        )[..] == "Formal, detailed replies"
    );
    assert(
        kui_onboarding_ready::format_voice_summary(
            kui_onboarding_ready::OnboardingReadyTone.Friendly,
            kui_onboarding_ready::OnboardingReadyLength.Short,
        )[..] == "Friendly, short replies"
    );
    assert(
        kui_onboarding_ready::format_handover_summary("support@northwind.com")[..]
            == "support@northwind.com"
    );
    assert(
        kui_onboarding_ready::format_handover_summary("   ")[..]
            == "Nobody – it answers itself"
    );
    assert(
        kui_onboarding_ready::format_handover_summary("")[..]
            == "Nobody – it answers itself"
    );

    // Brand derivation from domains and subdomains
    assert(kui_onboarding_ready::brand_from_domain("fieldwork.io")[..] == "Fieldwork");
    assert(kui_onboarding_ready::brand_from_domain("docs.fieldwork.io")[..] == "Fieldwork");
    assert(kui_onboarding_ready::brand_from_domain("https://www.north-wind.com/docs")[..] == "North Wind");
    assert(kui_onboarding_ready::brand_from_domain("   ")[..] == "Northwind");
}

// 2. Exact port of Rust unit test `ready_screen_routes_step_edits_and_finish_events`
//    plus all 16 builders & mutators verification.
fn test_ready_screen_routes_step_edits_and_finish_events() {
    var ui = kui_ui::Ui { .. };
    kui::reset_theme();
    kui::init(ui);

    let doms: const u8[:][2] = ["fieldwork.io", "docs.fieldwork.io"];
    var screen = kui_onboarding_ready::new("test-obw-ready")
        .with_domains(doms)
        .with_tone(kui_onboarding_ready::OnboardingReadyTone.Friendly)
        .with_length(kui_onboarding_ready::OnboardingReadyLength.Short)
        .with_handover_to("");

    assert(screen.domains().len == 2);
    assert(screen.resolved_brand()[..] == "Fieldwork");
    assert(screen.assistant_name()[..] == "Fieldwork Assistant");
    assert(screen.voice_summary(ui)[..] == "Friendly, short replies");
    assert(screen.handover_summary(ui)[..] == "Nobody – it answers itself");

    screen.edit_step(kui_onboarding_ready::OnboardingEditStep.Website);
    screen.edit_step(kui_onboarding_ready::OnboardingEditStep.Tone);
    screen.finish();

    assert(screen.events.len == 3);
    assert(is_edit_step(screen.events[0], kui_onboarding_ready::OnboardingEditStep.Website));
    assert(is_edit_step(screen.events[1], kui_onboarding_ready::OnboardingEditStep.Tone));
    assert(is_finish(screen.events[2]));

    assert(kui_onboarding_ready::step_number(kui_onboarding_ready::OnboardingEditStep.Website) == 1);
    assert(kui_onboarding_ready::step_number(kui_onboarding_ready::OnboardingEditStep.Brand) == 2);
    assert(kui_onboarding_ready::step_number(kui_onboarding_ready::OnboardingEditStep.Tone) == 3);

    // Remaining builders & mutators
    let als: const u8[:][2] = ["FW", "Fieldwork Labs"];
    var custom = kui_onboarding_ready::new("custom-ready")
        .with_domains(doms)
        .with_brand("Fieldwork AI")
        .with_aliases(als)
        .with_name("Faye")
        .with_tone(kui_onboarding_ready::OnboardingReadyTone.Formal)
        .with_length(kui_onboarding_ready::OnboardingReadyLength.Detailed)
        .with_handover_to("help@fieldwork.io")
        .with_show_edit(false)
        .with_show_back(false)
        .with_email("maya@fieldwork.io")
        .with_product("Kense")
        .with_layout(kui::AppShellLayout.Flat)
        .with_step(3, 5)
        .with_auto_focus(true)
        .with_loading(true)
        .with_empty(true);

    assert(custom.resolved_brand()[..] == "Fieldwork AI");
    assert(custom.assistant_name()[..] == "Faye");
    assert(custom.voice_summary(ui)[..] == "Formal, detailed replies");
    assert(custom.handover_summary(ui)[..] == "help@fieldwork.io");
    assert(!custom.show_edit && !custom.show_back);
    assert(custom.email[..] == "maya@fieldwork.io");
    assert(custom.product[..] == "Kense");
    assert(custom.layout == kui::AppShellLayout.Flat);
    assert(custom.step == 3 && custom.steps == 5);
    assert(custom.auto_focus);
    assert(custom.is_loading() && custom.is_empty());

    custom.set_loading(false);
    custom.set_empty(false);
    assert(!custom.is_loading() && !custom.is_empty());
}

// 3. Clipboard copy (`Copy embed` & `Share test link`) + timed toast hover-pause & auto-dismiss.
fn test_clipboard_copy_embed_share_link_and_toast() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    let doms: const u8[:][2] = ["fieldwork.io", "docs.fieldwork.io"];
    var s = kui_onboarding_ready::new("clip-ready").with_domains(doms);
    let base = kui_ui::eid_hash("clip-ready");

    run_frame(s, ui, dl, 1280.0, 760.0);

    // Click Copy embed -> writes exact widget script snippet to clipboard + shows animated toast
    let toast_id = kui_onboarding_ready::key(base, "ready-toast");
    assert(kui_ui::click_eid(ui, kui_onboarding_ready::key(base, "copy-embed-btn")));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(ui.clipboard_pending);
    assert(
        kui::clipboard_read(ui)
            == "<script src=\"https://cdn.kui.dev/widget.js\" data-domain=\"fieldwork.io\" defer></script>"
    );
    assert(has_node_eid(ui, toast_id));
    // Advance through 220ms slide-up entrance and confirm upward travel + painted text
    kui_ui::advance_test_clock(0.05);
    run_frame(s, ui, dl, 1280.0, 760.0);
    let toast_y_mid = ui.bounds_of(toast_id).origin.y;
    kui_ui::advance_test_clock(0.25);
    run_frame(s, ui, dl, 1280.0, 760.0);
    let toast_y_settled = ui.bounds_of(toast_id).origin.y;
    assert(toast_y_settled < toast_y_mid);
    assert(kui_ui::drawlist_has_text(dl, "Widget snippet copied to clipboard"));

    // Hovering over toast pauses auto-dismiss timer past 2.6s
    assert(kui_ui::hover_eid(ui, toast_id));
    run_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(3.0);
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(has_node_eid(ui, toast_id));

    // Click Share test link -> writes exact preview URL + updates toast
    assert(kui_ui::click_eid(ui, kui_onboarding_ready::key(base, "share-preview-btn")));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui::clipboard_read(ui) == "https://app.kui.dev/preview/fieldwork.io");
    kui_ui::advance_test_clock(0.25);
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Preview link copied to clipboard"));

    // Unhovered toast auto-dismisses after 2.60s
    kui_ui::advance_test_clock(2.60);
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(!has_node_eid(ui, toast_id));
}

// 4. Multi-domain +extra badge, expandable pro_fold on all 4 rows, checklist progress bar,
//    distinct Edit buttons, and top bar / footer event routing.
fn test_multi_domain_folds_checklist_and_distinct_events() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    let doms: const u8[:][3] = ["fieldwork.io", "docs.fieldwork.io", "help.fieldwork.io"];
    let als: const u8[:][2] = ["FW", "Fieldwork Labs"];
    var s = kui_onboarding_ready::new("multi-ready")
        .with_domains(doms)
        .with_aliases(als)
        .with_handover_to("")
        .with_email("maya@fieldwork.io")
        .with_product("Kense");
    let base = kui_ui::eid_hash("multi-ready");

    run_frame(s, ui, dl, 1280.0, 760.0);
    // Multi-domain +2 badge, KPI "3 sources", autonomous handover, custom email/product
    assert(kui_ui::drawlist_has_text(dl, "fieldwork.io"));
    assert(kui_ui::drawlist_has_text(dl, "+2"));
    assert(kui_ui::drawlist_has_text(dl, "3 sources"));
    assert(kui_ui::drawlist_has_text(dl, "Nobody – it answers itself"));
    assert(kui_ui::drawlist_has_text(dl, "maya@fieldwork.io"));
    assert(kui_ui::drawlist_has_text(dl, "© 2026 Kense"));
    assert(kui_ui::drawlist_has_text(dl, "4 of 4 verified"));

    // Tall viewport confirms all 3 configured domains appear in the 7-row Knowledge table even before expanding row 0
    run_frame(s, ui, dl, 1280.0, 1280.0);
    assert(kui_ui::drawlist_has_text(dl, "docs.fieldwork.io"));
    assert(kui_ui::drawlist_has_text(dl, "help.fieldwork.io"));
    assert(kui_ui::drawlist_has_text(dl, "Learning"));
    run_frame(s, ui, dl, 1280.0, 760.0);

    // Expand all 4 summary rows in sequence and verify fold content
    let exp_base = kui_onboarding_ready::key(base, "ready-exp");
    let fold_base = kui_onboarding_ready::key(base, "ready-row-fold");

    assert(kui_ui::click_eid(ui, kui_ui::eid_index(exp_base, 0)));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.expanded_row == 0);
    assert(has_node_eid(ui, kui_ui::eid_child(kui_ui::eid_index(fold_base, 0), "wrap")));
    assert(kui_ui::drawlist_has_text(dl, "docs.fieldwork.io"));
    assert(kui_ui::drawlist_has_text(dl, "help.fieldwork.io"));

    assert(kui_ui::click_eid(ui, kui_ui::eid_index(exp_base, 1)));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.expanded_row == 1);
    assert(has_node_eid(ui, kui_ui::eid_child(kui_ui::eid_index(fold_base, 1), "wrap")));
    assert(kui_ui::drawlist_has_text(dl, "Brand: Fieldwork"));
    assert(kui_ui::drawlist_has_text(dl, "Fieldwork Labs"));

    assert(kui_ui::click_eid(ui, kui_ui::eid_index(exp_base, 2)));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.expanded_row == 2);
    assert(has_node_eid(ui, kui_ui::eid_child(kui_ui::eid_index(fold_base, 2), "wrap")));
    assert(kui_ui::drawlist_has_text(dl, "Grounded strictly in your indexed knowledge sources with citations."));

    assert(kui_ui::click_eid(ui, kui_ui::eid_index(exp_base, 3)));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.expanded_row == 3);
    assert(has_node_eid(ui, kui_ui::eid_child(kui_ui::eid_index(fold_base, 3), "wrap")));
    assert(kui_ui::drawlist_has_text(dl, "Autonomous mode: asks clarifying follow-ups instead of escalating."));

    // Collapse row 3 by clicking again
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(exp_base, 3)));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.expanded_row == -1);
    assert(!has_node_eid(ui, kui_ui::eid_child(kui_ui::eid_index(fold_base, 3), "wrap")));

    // Toggle checklist checkboxes 0 and 2 -> "2 of 4 verified"
    let chk_base = kui_onboarding_ready::key(base, "ready-chk");
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(chk_base, 0)));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "3 of 4 verified"));
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(chk_base, 2)));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "2 of 4 verified"));

    // Distinct Edit buttons + Top Bar + Footer + Open dashboard CTA
    s.clear_events();
    assert(kui_ui::click_eid(ui, kui_onboarding_ready::key(base, "edit-learns")));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui, kui_onboarding_ready::key(base, "edit-name")));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui, kui_onboarding_ready::key(base, "edit-voice")));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui, kui_onboarding_ready::key(base, "edit-handover")));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui, kui_onboarding_ready::key(base, "back")));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui, kui_onboarding_ready::key(base, "logout")));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui, kui_onboarding_ready::key(base, "terms")));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui, kui_onboarding_ready::key(base, "privacy")));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui, kui_onboarding_ready::key(base, "open-dashboard")));
    run_frame(s, ui, dl, 1280.0, 760.0);

    assert(s.events.len == 9);
    assert(is_edit_step(s.events[0], kui_onboarding_ready::OnboardingEditStep.Website));
    assert(is_edit_step(s.events[1], kui_onboarding_ready::OnboardingEditStep.Brand));
    assert(is_edit_step(s.events[2], kui_onboarding_ready::OnboardingEditStep.Tone));
    assert(is_edit_step(s.events[3], kui_onboarding_ready::OnboardingEditStep.Tone));
    assert(is_back(s.events[4]));
    assert(is_logout(s.events[5]));
    assert(is_open_legal(s.events[6], "terms"));
    assert(is_open_legal(s.events[7], "privacy"));
    assert(is_finish(s.events[8]));

    // With show_edit = false and show_back = false, buttons are absent
    var minimal = kui_onboarding_ready::new("min-ready")
        .with_show_edit(false)
        .with_show_back(false);
    let mbase = kui_ui::eid_hash("min-ready");
    run_frame(minimal, ui, dl, 1280.0, 760.0);
    assert(!has_node_eid(ui, kui_onboarding_ready::key(mbase, "back")));
    assert(!has_node_eid(ui, kui_onboarding_ready::key(mbase, "edit-learns")));
    assert(!has_node_eid(ui, kui_onboarding_ready::key(mbase, "edit-name")));
    assert(!has_node_eid(ui, kui_onboarding_ready::key(mbase, "edit-voice")));
    assert(!has_node_eid(ui, kui_onboarding_ready::key(mbase, "edit-handover")));
}

// 5. Starter prompt switcher (syncing left description & right greeting) + Preview tabs switching
//    + Empty aliases skeleton fallback.
fn test_starter_prompt_and_preview_tab_switching() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_onboarding_ready::new("tabs-ready");
    let base = kui_ui::eid_hash("tabs-ready");

    // 2 frames so pro_pill_indicator measures surface & selected tab bounds
    run_frame(s, ui, dl, 1280.0, 760.0);
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Greets visitors and resolves account & billing questions."));
    assert(kui_ui::drawlist_has_text(dl, "Hi, I'm Northwind Assistant – ask me anything about our products, plans or your account."));
    assert(kui_ui::drawlist_has_text(dl, "Also answers to"));

    let wf_pill_id = kui_onboarding_ready::key(base, "starter-wf-pill");
    let wf_x0 = ui.bounds_of(wf_pill_id).origin.x;

    // Switch starter prompt to Pricing
    assert(kui_ui::click_eid(ui, kui_onboarding_ready::key(base, "starter-wf-pricing")));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.starter_prompt == kui_onboarding_ready::StarterPromptKind.Pricing);
    assert(kui_ui::drawlist_has_text(dl, "Compares subscription tiers, seat bands, and proration."));
    assert(kui_ui::drawlist_has_text(dl, "Welcome! I'm Northwind Assistant – compare plans, seats, or ask for an enterprise quote."));
    kui_ui::advance_test_clock(0.35);
    run_frame(s, ui, dl, 1280.0, 760.0);
    let wf_x1 = ui.bounds_of(wf_pill_id).origin.x;
    assert(wf_x1 > wf_x0);

    // Switch starter prompt to Docs
    assert(kui_ui::click_eid(ui, kui_onboarding_ready::key(base, "starter-wf-docs")));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.starter_prompt == kui_onboarding_ready::StarterPromptKind.Docs);
    assert(kui_ui::drawlist_has_text(dl, "Guides builders to quickstarts, SDKs, and API references."));
    assert(kui_ui::drawlist_has_text(dl, "Hey! I'm Northwind Assistant – tell me what you're building and I'll link the exact docs."));

    // Switch preview tabs (Overview -> Conversations -> Knowledge -> Settings)
    let pv_tab_base = kui_onboarding_ready::key(base, "ready-pv-tab");
    let pv_pill_id = kui_onboarding_ready::key(base, "ready-pv-tabs-pill");
    let pv_x0 = ui.bounds_of(pv_pill_id).origin.x;

    assert(kui_ui::click_eid(ui, kui_ui::eid_index(pv_tab_base, 1)));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.preview_tab == 1);
    assert(ui.needs_redraw);
    kui_ui::advance_test_clock(0.35);
    run_frame(s, ui, dl, 1280.0, 760.0);
    let pv_x1 = ui.bounds_of(pv_pill_id).origin.x;
    assert(pv_x1 > pv_x0);

    assert(kui_ui::click_eid(ui, kui_ui::eid_index(pv_tab_base, 2)));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.preview_tab == 2);

    // Empty aliases omits "Also answers to" label and renders skeleton fallback
    let no_al: const u8[:][1] = ["   "];
    var s_no_al = kui_onboarding_ready::new("no-alias-ready").with_aliases(no_al);
    run_frame(s_no_al, ui, dl, 1280.0, 760.0);
    assert(!kui_ui::drawlist_has_text(dl, "Also answers to"));
}

// 6. Keyboard shortcuts (`Enter` triggers finish, blocked on loading/empty, does not double-fire
//    when `auto_focus` focuses `Open dashboard`, and does not hijack Enter on focused Edit buttons).
fn test_keyboard_enter_shortcut_and_auto_focus() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    // Case A: default (auto_focus = false), root Return triggers Finish once
    var s = kui_onboarding_ready::new("kb-ready");
    let base = kui_ui::eid_hash("kb-ready");
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(!ui.is_focused(kui_onboarding_ready::key(base, "open-dashboard")));

    kui_ui::press_key(ui, "Return");
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.events.len == 1 && is_finish(s.events[0]));

    // Blocked while loading or empty
    s.clear_events();
    s.set_loading(true);
    run_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::press_key(ui, "Return");
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.events.len == 0);

    s.set_loading(false);
    s.set_empty(true);
    run_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::press_key(ui, "Return");
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.events.len == 0);

    // Focused Edit button + Return activates Edit(Website) only (does NOT also emit Finish)
    s.set_empty(false);
    run_frame(s, ui, dl, 1280.0, 760.0);
    ui.set_focus(kui_onboarding_ready::key(base, "edit-learns"), true);
    kui_ui::press_key(ui, "Return");
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.events.len == 1 && is_edit_step(s.events[0], kui_onboarding_ready::OnboardingEditStep.Website));

    // Case B: with_auto_focus(true) focuses Open dashboard on first frame and Return emits Finish ONCE
    var ui2 = kui_ui::Ui { .. };
    kui::init(ui2);
    ui2.reduced_motion = true;
    var s_af = kui_onboarding_ready::new("af-ready").with_auto_focus(true);
    let af_base = kui_ui::eid_hash("af-ready");
    run_frame(s_af, ui2, dl, 1280.0, 760.0);
    assert(ui2.is_focused(kui_onboarding_ready::key(af_base, "open-dashboard")));

    kui_ui::press_key(ui2, "Return");
    run_frame(s_af, ui2, dl, 1280.0, 760.0);
    assert(s_af.events.len == 1 && is_finish(s_af.events[0]));
}

// 7. Responsive desktop / compact-side / mobile, Inset vs Flat layout, Dark mode,
//    Loading / Empty states, and Chinese localization.
fn test_responsive_layouts_loading_empty_and_i18n() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_onboarding_ready::new("resp-ready");
    let base = kui_ui::eid_hash("resp-ready");
    let preview_id = kui_onboarding_ready::key(base, "dashboard-preview");
    let side_id = kui_onboarding_ready::key(base, "preview-side");
    let left_id = kui_onboarding_ready::key(base, "ready-left-col");

    // Wide desktop 1280x760: preview visible, sidebar 232px, left col 640px, "Logged in as" shown
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(has_node_eid(ui, preview_id));
    assert(abs(ui.bounds_of(side_id).size.width - 232.0) < 0.5);
    assert(abs(ui.bounds_of(left_id).size.width - 640.0) < 0.5);
    assert(abs(ui.bounds_of(kui_onboarding_ready::key(base, "preview-agent-card")).size.height - 168.0) < 0.5);
    assert(abs(ui.bounds_of(kui_onboarding_ready::key(base, "preview-conv-chart")).size.height - 248.0) < 1.5);
    assert(abs(ui.bounds_of(kui_onboarding_ready::key(base, "preview-know-table")).size.height - 242.0) < 1.5);
    assert(abs(ui.bounds_of(kui_onboarding_ready::key(base, "preview-bottom-fade")).size.height - 190.0) < 0.5);
    assert(kui_ui::drawlist_has_text(dl, "Logged in as"));
    assert(kui_ui::drawlist_has_text(dl, "Your assistant"));
    assert(kui_ui::drawlist_has_text(dl, "Conversations"));
    assert(kui_ui::drawlist_has_text(dl, "Knowledge"));

    // Taller viewport 1280x1280 reveals the full 7-row Knowledge table including "Learning" badge
    run_frame(s, ui, dl, 1280.0, 1280.0);
    assert(kui_ui::drawlist_has_text(dl, "Learning"));

    // Compact desktop 1080x760 (<= 1120): sidebar collapses to 52px
    run_frame(s, ui, dl, 1080.0, 760.0);
    assert(has_node_eid(ui, preview_id));
    assert(abs(ui.bounds_of(side_id).size.width - 52.0) < 0.5);

    // Mobile 390x760 (< 740): preview hidden, "Logged in as" hidden, left col spans 390px
    run_frame(s, ui, dl, 390.0, 760.0);
    assert(!has_node_eid(ui, preview_id));
    assert(!kui_ui::drawlist_has_text(dl, "Logged in as"));
    assert(abs(ui.bounds_of(left_id).size.width - 390.0) < 0.5);
    assert(kui_ui::drawlist_has_text(dl, "Your assistant is ready"));

    // Flat layout & Dark mode render cleanly
    var s_flat = kui_onboarding_ready::new("flat-ready").with_layout(kui::AppShellLayout.Flat);
    ui.dark_mode = true;
    run_frame(s_flat, ui, dl, 1280.0, 760.0);
    assert(has_node_eid(ui, kui_onboarding_ready::key(kui_ui::eid_hash("flat-ready"), "dashboard-preview")));
    ui.dark_mode = false;

    // Loading state renders skeleton container and hides main heading
    s.set_loading(true);
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(has_node_eid(ui, kui_onboarding_ready::key(base, "ready-loading")));
    assert(!kui_ui::drawlist_has_text(dl, "Your assistant is ready"));

    // Empty state renders incomplete message; CTA clears empty & emits Edit(Website)
    s.set_loading(false);
    s.set_empty(true);
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Assistant setup incomplete"));
    assert(kui_ui::drawlist_has_text(dl, "Add website source"));
    s.clear_events();
    assert(kui_ui::click_eid(ui, kui_onboarding_ready::key(base, "empty-edit-website")));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.is_empty());
    assert(s.events.len == 1 && is_edit_step(s.events[0], kui_onboarding_ready::OnboardingEditStep.Website));
    assert(kui_ui::drawlist_has_text(dl, "Your assistant is ready"));

    // Chinese localization (with autonomous handover)
    var s_zh = kui_onboarding_ready::new("zh-ready").with_handover_to("");
    ui.chinese = true;
    run_frame(s_zh, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "你的助手已准备就绪"));
    assert(kui_ui::drawlist_has_text(dl, "上线检查清单"));
    assert(kui_ui::drawlist_has_text(dl, "4 / 4 项已确认"));
    assert(kui_ui::drawlist_has_text(dl, "中性，适中回复"));
    assert(kui_ui::drawlist_has_text(dl, "无——由助手独立回答"));
    assert(kui_ui::drawlist_has_text(dl, "预设欢迎工作流"));
    assert(kui_ui::drawlist_has_text(dl, "打开控制台"));
    ui.chinese = false;
}

// 8. Motion & Reduced-Motion: 420ms intro glide (-44px -> 0px), pro_fold height animation,
//    pro_spring_bar_keyed animation, and instant snapping under reduced_motion = true.
fn test_motion_intro_glide_fold_spring_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_onboarding_ready::new("mot-ready");
    let base = kui_ui::eid_hash("mot-ready");
    let glide_id = kui_onboarding_ready::key(base, "preview-glide");

    // Frame at t = 0ms -> offset_y = -44px (origin.y is 44px higher than settled)
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(ui.needs_redraw);
    let y0 = ui.bounds_of(glide_id).origin.y;

    // Frame at t = 150ms -> gliding downward toward settled position
    kui_ui::advance_test_clock(0.15);
    run_frame(s, ui, dl, 1280.0, 760.0);
    let y_mid = ui.bounds_of(glide_id).origin.y;
    assert(y_mid > y0);

    // Frame at t = 450ms -> settled at 0px offset (+44px from initial y0)
    kui_ui::advance_test_clock(0.30);
    run_frame(s, ui, dl, 1280.0, 760.0);
    let y_end = ui.bounds_of(glide_id).origin.y;
    assert(abs((y_end - y0) - 44.0) < 0.5);

    // Animated pro_fold on row 0 grows over time
    let exp0 = kui_ui::eid_index(kui_onboarding_ready::key(base, "ready-exp"), 0);
    let fold0_wrap = kui_ui::eid_child(kui_ui::eid_index(kui_onboarding_ready::key(base, "ready-row-fold"), 0), "wrap");
    assert(kui_ui::click_eid(ui, exp0));
    run_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.05);
    run_frame(s, ui, dl, 1280.0, 760.0);
    let fold_mid_h = ui.bounds_of(fold0_wrap).size.height;
    kui_ui::advance_test_clock(0.40);
    run_frame(s, ui, dl, 1280.0, 760.0);
    let fold_full_h = ui.bounds_of(fold0_wrap).size.height;
    assert(fold_mid_h > 0.0 && fold_full_h > fold_mid_h);

    // Animated pro_spring_bar_keyed responds smoothly when unchecking a checklist item
    let chk0 = kui_ui::eid_index(kui_onboarding_ready::key(base, "ready-chk"), 0);
    assert(kui_ui::click_eid(ui, chk0));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(ui.needs_redraw);
    kui_ui::advance_test_clock(0.60);
    run_frame(s, ui, dl, 1280.0, 760.0);
    let bar_v, bar_moving = ui.state_of(kui_onboarding_ready::key(base, "ready-progress-bar")).primary_slide.value(false);
    assert(!bar_moving && abs(bar_v - 0.75) < 0.02);

    // pro_view_transition starts animating on starter prompt & preview tab switches and settles after 200ms
    assert(kui_ui::click_eid(ui, kui_onboarding_ready::key(base, "starter-wf-pricing")));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(ui.state_of(kui_onboarding_ready::key(base, "ready-greet-tx")).clock.start_secs >= 0.0);
    assert(ui.state_of(kui_onboarding_ready::key(base, "starter-wf-desc-tx")).clock.start_secs >= 0.0);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_onboarding_ready::key(base, "ready-pv-tab"), 2)));
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(ui.state_of(kui_onboarding_ready::key(base, "ready-pv-body-tx")).clock.start_secs >= 0.0);
    kui_ui::advance_test_clock(0.25);
    run_frame(s, ui, dl, 1280.0, 760.0);
    assert(ui.state_of(kui_onboarding_ready::key(base, "ready-pv-body-tx")).clock.start_secs < 0.0);

    // Under reduced_motion = true, intro glide snaps immediately on frame 1 (no 44px offset)
    var ui_rm = kui_ui::Ui { .. };
    kui::init(ui_rm);
    ui_rm.reduced_motion = true;
    var s_rm = kui_onboarding_ready::new("rm-ready");
    let rm_base = kui_ui::eid_hash("rm-ready");
    run_frame(s_rm, ui_rm, dl, 1280.0, 760.0);
    let rm_y0 = ui_rm.bounds_of(kui_onboarding_ready::key(rm_base, "preview-glide")).origin.y;
    assert(abs(rm_y0 - y_end) < 0.5);
}

// 9. Session isolation across demo() preview slots (slot 0 vs slot 1).
fn test_demo_session_isolation() {
    var ui0 = kui_ui::Ui { preview_slot: 0, .. };
    var ui1 = kui_ui::Ui { preview_slot: 1, .. };
    var dl0 = kui_ui::DrawList { .. };
    var dl1 = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui0);
    kui::init(ui1);
    ui0.reduced_motion = true;
    ui1.reduced_motion = true;
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    let base = kui_ui::eid_hash("onboarding-ready");

    demo_frame(ui0, dl0, 1280.0, 760.0);
    demo_frame(ui1, dl1, 1280.0, 760.0);

    // Mutate slot 0: uncheck row 0, switch starter prompt to Docs, copy embed
    assert(kui_ui::click_eid(ui0, kui_ui::eid_index(kui_onboarding_ready::key(base, "ready-chk"), 0)));
    demo_frame(ui0, dl0, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui0, kui_onboarding_ready::key(base, "starter-wf-docs")));
    demo_frame(ui0, dl0, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui0, kui_onboarding_ready::key(base, "copy-embed-btn")));
    demo_frame(ui0, dl0, 1280.0, 760.0);

    assert(kui_ui::drawlist_has_text(dl0, "3 of 4 verified"));
    assert(kui_ui::drawlist_has_text(dl0, "Hey! I'm Northwind Assistant"));
    assert(kui_ui::drawlist_has_text(dl0, "Widget snippet copied to clipboard"));

    // Slot 1 MUST remain completely unaffected!
    demo_frame(ui1, dl1, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl1, "4 of 4 verified"));
    assert(kui_ui::drawlist_has_text(dl1, "Hi, I'm Northwind Assistant"));
    assert(!kui_ui::drawlist_has_text(dl1, "Widget snippet copied to clipboard"));
}
