// Comprehensive parity tests for KUI Pro `stepper-form` (StepperForm):
//   1. Port of Rust unit test 1: `slugify_converts_workspace_names_to_clean_urls` + `is_valid_slug` + `is_valid_email`
//   2. Port of Rust unit test 2: `validation_blocks_invalid_step_and_completes_with_reset` + `reset()` restoring custom `initial_values`
//   3. Full public API (`StepperPlanOption`, builders, Step 2 `plan_id` validation, typed `StepperFormEvent` payloads)
//   4. Multi-email comma/semicolon/whitespace splitting, inline `kui::input_line` editing, Step 0 validation focus, same-frame updates
//   5. Step 2 native `"Left"`/`"Right"` keyboard plan cycling, gliding `pro_pill_indicator`, real clipboard copy & floating toast
//   6. Motion & Reduced Motion: `pro_step_transition`, measured height morphing (`Slide` 0.28s), error shake gated on reduced motion (0 shake & 0 RAF), `pro_fold`, `pro_check_draw`, `pro_spring_bar_keyed`
//   7. `loading` skeleton (`rounded(10.0)`) and `empty` state inside card wrapper with same-frame CTA restore
//   8. Responsive layout (Desktop 1280, Mobile 390, narrow container < 420px `"STEP N OF 4 · TITLE"`), Light/Dark & ZH i18n, and `demo(ui)` session isolation.

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.stepper_form;

fn sf_frame(
    sf: kui_stepper_form::StepperForm&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = sf.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn sf_boxed_frame(
    sf: kui_stepper_form::StepperForm&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    box_w: f32,
    vp_w: f32 = 1280.0,
    vp_h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(vp_w, vp_h);
    let el = sf.render(ui);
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
    let el = kui_stepper_form::demo(ui);
    let root = kui_ui::div(ui).size_full().flex_col().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn has_node_eid(ui: const kui_ui::Ui&, id: u64) -> bool {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        if ui.nodes[idx].eid == id { return true; }
        idx += 1;
    }
    false
}

fn find_node_idx(ui: const kui_ui::Ui&, id: u64) -> i64 {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        if ui.nodes[idx].eid == id { return idx; }
        idx += 1;
    }
    -1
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

// 1. Direct port of Rust `slugify_converts_workspace_names_to_clean_urls` + slug/email validators
fn test_slugify_and_validators() {
    assert(kui_stepper_form::slugify_workspace("Lumen Studio!") == "lumen-studio");
    assert(kui_stepper_form::slugify_workspace("  KUI   Pro  2026 ") == "kui-pro-2026");
    assert(kui_stepper_form::slugify_workspace("Kense Cloud") == "kense-cloud");
    assert(kui_stepper_form::slugify_workspace("---hello___world---") == "hello-world");
    assert(kui_stepper_form::slugify_workspace("!!!") == "");

    // Slug validation
    assert(kui_stepper_form::is_valid_slug("lumen-studio"));
    assert(kui_stepper_form::is_valid_slug("ab"));
    assert(kui_stepper_form::is_valid_slug("kui-2026"));
    assert(!kui_stepper_form::is_valid_slug("a"));
    assert(!kui_stepper_form::is_valid_slug("-abc"));
    assert(!kui_stepper_form::is_valid_slug("abc-"));
    assert(!kui_stepper_form::is_valid_slug("a--b"));
    assert(!kui_stepper_form::is_valid_slug("Upper-Case"));
    assert(!kui_stepper_form::is_valid_slug("bad slug"));

    // Email validation
    assert(kui_stepper_form::is_valid_email("maya@kense.dev"));
    assert(kui_stepper_form::is_valid_email("  alex@sub.company.com "));
    assert(!kui_stepper_form::is_valid_email("not-an-email"));
    assert(!kui_stepper_form::is_valid_email("@kense.dev"));
    assert(!kui_stepper_form::is_valid_email("alex@"));
    assert(!kui_stepper_form::is_valid_email("alex@localhost"));
    assert(!kui_stepper_form::is_valid_email("alex@.kense.dev"));
    assert(!kui_stepper_form::is_valid_email("alex@kense."));
    assert(!kui_stepper_form::is_valid_email("a b@kense.dev"));
}

// 2. Direct port of Rust `validation_blocks_invalid_step_and_completes_with_reset`
//    + verification that `reset()` restores configured `initial_values` (not hardcoded defaults).
fn test_validation_blocks_invalid_step_and_completes_with_reset() {
    var sf = kui_stepper_form::new("test-stepper-form");

    assert(sf.step() == 0);
    // Clearing workspace name blocks Continue
    sf.set_workspace_name("");
    assert(!sf.is_current_step_valid());
    assert(!sf.next_or_submit());
    assert(sf.step() == 0);

    // Restoring valid name auto-slugifies and advances to Team
    sf.set_workspace_name("Kense Cloud");
    assert(sf.values().workspace_slug == "kense-cloud");
    assert(sf.next_or_submit());
    assert(sf.step() == 1);

    // Invalid email rejected, valid email chip added
    assert(!sf.add_invite("not-an-email"));
    assert(sf.add_invite("leo@kense.dev"));
    assert(sf.values().invites.len == 2);

    // Advance through Plan -> Review -> jump back -> Complete -> Reset
    assert(sf.next_or_submit());
    assert(sf.step() == 2);
    assert(sf.select_plan("enterprise"));
    assert(sf.next_or_submit());
    assert(sf.step() == 3);
    assert(sf.go_to_step(0));
    assert(sf.step() == 0);
    assert(sf.next_or_submit());
    assert(sf.next_or_submit());
    assert(sf.next_or_submit());
    assert(sf.next_or_submit());
    assert(sf.is_completed());

    sf.reset();
    assert(!sf.is_completed());
    assert(sf.step() == 0);
    assert(sf.values().workspace_name == "Lumen Studio");
    assert(sf.values().workspace_slug == "lumen-studio");
    assert(sf.values().plan_id == "pro");
    assert(sf.values().invites.len == 1);

    // Custom initial_values MUST be restored by reset() (NOT hardcoded defaults!)
    var custom_init = kui_stepper_form::values_new("Acme Cloud", "acme-cloud", "starter");
    custom_init.invites.push(kui_stepper_form::buf96("ops@acme.io"));
    var sf_custom = kui_stepper_form::new("test-custom-reset").with_values(custom_init);
    sf_custom.set_workspace_name("Modified Corp");
    sf_custom.set_workspace_slug("mod-corp");
    assert(sf_custom.add_invite("extra@acme.io"));
    assert(sf_custom.select_plan("enterprise"));
    assert(sf_custom.next_or_submit());
    assert(sf_custom.next_or_submit());
    assert(sf_custom.next_or_submit());
    assert(sf_custom.next_or_submit());
    assert(sf_custom.is_completed());

    sf_custom.reset();
    assert(!sf_custom.is_completed());
    assert(sf_custom.step() == 0);
    assert(sf_custom.values().workspace_name == "Acme Cloud");
    assert(sf_custom.values().workspace_slug == "acme-cloud");
    assert(sf_custom.values().plan_id == "starter");
    assert(sf_custom.values().invites.len == 1);
    assert(sf_custom.values().invites[0] == "ops@acme.io");
    assert(sf_custom.name_editor.text_value() == "Acme Cloud");
    assert(sf_custom.slug_editor.text_value() == "acme-cloud");
    assert(sf_custom.invite_editor.text_value() == "");
}

// 3. Full Builders, Step 2 Plan Validation, and Typed StepperFormEvent Payloads
fn test_builders_step2_plan_validation_and_typed_events() {
    let custom_plans: kui_stepper_form::StepperPlanOption[2] = [
        kui_stepper_form::new("hobby", "Hobby", "$0 / mo", "Personal projects.")
            .with_zh("个人版", "适合个人项目。"),
        kui_stepper_form::plan_option_new("team", "Team", "$49 / mo", "Shared repos & CI.")
            .with_zh("团队版", "共享仓库与持续集成。")
            .with_badge("Best value"),
    ];
    var sf = kui_stepper_form::new("sf-api")
        .with_plans(custom_plans)
        .with_initial_step(2)
        .with_submit_label("Launch now")
        .with_loading(false)
        .with_empty(false);

    assert(sf.step() == 2);
    assert(sf.plans().len == 2);
    assert(sf.plans()[1].has_badge && sf.plans()[1].badge == "Best value");
    assert(sf.plans()[1].title_zh == "团队版");
    assert(sf.submit_label == "Launch now");

    // Default plan_id is "pro", which is NOT in custom_plans -> Step 2 is INVALID!
    assert(!sf.is_current_step_valid());
    assert(!sf.next_or_submit());
    assert(sf.step() == 2);

    // Selecting nonexistent plan returns false; selecting "team" validates Step 2!
    assert(!sf.select_plan("nonexistent"));
    assert(sf.select_plan("team"));
    assert(sf.is_current_step_valid());

    // Step backward & forward, add/remove invite, submit & reset -> verify typed event payloads
    assert(sf.prev_step());
    assert(sf.step() == 1);
    assert(sf.add_invite("dev@acme.io"));
    assert(sf.remove_invite(1));
    assert(sf.next_or_submit()); // 1 -> 2
    assert(sf.next_or_submit()); // 2 -> 3
    assert(sf.next_or_submit()); // 3 -> completed
    assert(sf.is_completed());
    sf.reset();

    let evs = sf.take_events();
    assert(evs.len == 8);
    let ok0 = match evs[0] { PlanSelected ev => ev.plan_id == "team", _ => false };
    let ok1 = match evs[1] { StepChanged ev => ev.step == 1, _ => false };
    let ok2 = match evs[2] { InviteAdded ev => ev.email == "dev@acme.io", _ => false };
    let ok3 = match evs[3] { InviteRemoved ev => ev.email == "dev@acme.io", _ => false };
    let ok4 = match evs[4] { StepChanged ev => ev.step == 2, _ => false };
    let ok5 = match evs[5] { StepChanged ev => ev.step == 3, _ => false };
    let ok6 = match evs[6] { Submitted ev => ev.values.plan_id == "team" && ev.values.workspace_slug == "lumen-studio", _ => false };
    let ok7 = match evs[7] { Reset => true, _ => false };
    assert(ok0 && ok1 && ok2 && ok3 && ok4 && ok5 && ok6 && ok7);
    assert(sf.events().len == 0);
}

// 4. Multi-Email Splitting, Inline `kui::input_line` Editing, Step 0 Focus on Validation Error, Same-Frame Updates
fn test_multi_email_split_editors_and_validation_focus() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var sf = kui_stepper_form::new("sf-edit");
    let base = kui_ui::eid_hash("sf-edit");

    // 4a. Multi-email comma, semicolon, and space splitting (NOT concatenating!)
    assert(sf.add_invite("a@b.com, c@d.com"));
    assert(sf.values().invites.len == 3);
    assert(sf.values().invites[1] == "a@b.com");
    assert(sf.values().invites[2] == "c@d.com");
    assert(sf.add_invite("Alpha@One.io; beta@two.org   GAMMA@three.net"));
    assert(sf.values().invites.len == 6);
    assert(sf.values().invites[3] == "alpha@one.io");
    assert(sf.values().invites[4] == "beta@two.org");
    assert(sf.values().invites[5] == "gamma@three.net");

    // Reset back to clean state for interactive UI tests
    sf.reset();
    sf.clear_events();
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    sf_frame(sf, ui, dl, 1280.0, 760.0);

    // 4b. Step 0 empty name validation focuses `name_editor.id` & shows error in SAME frame!
    sf.set_workspace_name("");
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    ui.clear_focus();
    click_eid(ui, kui_stepper_form::foot_next_eid(base));
    kui_ui::set_test_clock(true, 1.05);
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    assert(sf.step() == 0);
    assert(ui.is_focused(sf.name_editor.id));
    assert(sf.name_error == "Give your workspace a name");
    assert(has_node_eid(ui, kui_stepper_form::name_err_fold_eid(base)));
    assert(ui.needs_redraw);
    kui_ui::set_test_clock(true, 1.22);
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Give your workspace a name"));

    // 4c. Type valid name directly into focused `name_editor` via real `kui::input_line` -> auto-slugifies in SAME frame!
    type_ascii(ui, "Nova Studio");
    kui_ui::set_test_clock(true, 1.30);
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    assert(sf.values().workspace_name == "Nova Studio");
    assert(sf.values().workspace_slug == "nova-studio");
    assert(kui_ui::drawlist_has_text(dl, "Nova Studio"));
    assert(kui_ui::drawlist_has_text(dl, "nova-studio"));

    // 4d. Invalid slug validation focuses `slug_editor.id`!
    sf.set_workspace_slug("BAD SLUG");
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    ui.clear_focus();
    click_eid(ui, kui_stepper_form::foot_next_eid(base));
    kui_ui::set_test_clock(true, 1.40);
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    assert(sf.step() == 0);
    assert(ui.is_focused(sf.slug_editor.id));
    assert(sf.slug_error == "Use at least 2 lowercase letters, digits, or single hyphens");
    assert(has_node_eid(ui, kui_stepper_form::slug_err_fold_eid(base)));
    assert(ui.needs_redraw);
    kui_ui::set_test_clock(true, 1.58);
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Use at least 2 lowercase letters, digits, or single hyphens"));

    // Fix slug via Cmd+A + typing + Return -> advances to Step 1 in SAME frame!
    press_key(ui, "a", false, true);
    type_ascii(ui, "nova-hq");
    press_key(ui, "Return");
    kui_ui::set_test_clock(true, 1.65);
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    assert(sf.step() == 1);
    assert(sf.values().workspace_slug == "nova-hq");
    assert(kui_ui::drawlist_has_text(dl, "Invite teammates"));

    // 4e. Step 1: click invite box, type two comma-separated emails + Return -> both chips appear in SAME frame!
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    click_eid(ui, kui_stepper_form::invite_box_eid(base));
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    assert(ui.is_focused(sf.invite_editor.id));
    type_ascii(ui, "sam@nova.io, jules@nova.io");
    press_key(ui, "Return");
    kui_ui::set_test_clock(true, 1.75);
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    assert(sf.values().invites.len == 3);
    assert(sf.values().invites[1] == "sam@nova.io");
    assert(sf.values().invites[2] == "jules@nova.io");
    assert(kui_ui::drawlist_has_text(dl, "sam@nova.io"));
    assert(kui_ui::drawlist_has_text(dl, "jules@nova.io"));

    // Remove second chip (`sam@nova.io`) -> disappears in SAME frame!
    click_eid(ui, kui_stepper_form::rm_inv_eid(base, 1));
    kui_ui::set_test_clock(true, 1.85);
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    assert(sf.values().invites.len == 2);
    assert(sf.values().invites[1] == "jules@nova.io");
    assert(!kui_ui::drawlist_has_text(dl, "sam@nova.io"));

    // Step strip jump-back to Step 0 works in SAME frame!
    click_eid(ui, kui_stepper_form::step_jump_eid(base, 0));
    kui_ui::set_test_clock(true, 1.95);
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    assert(sf.step() == 0);
    assert(kui_ui::drawlist_has_text(dl, "Name your workspace"));
}

// 5. Step 2 Native `"Left"` / `"Right"` Keyboard Plan Cycling, Gliding `pro_pill_indicator`,
//    Real Clipboard Copy, and Floating Toast (Zero Layout Shift)
fn test_plan_keyboard_pill_and_clipboard_copy() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 2.0);
    defer kui_ui::set_test_clock(false);

    var sf = kui_stepper_form::new("sf-plan").with_initial_step(2);
    let base = kui_ui::eid_hash("sf-plan");

    // Settle Step 2 layout so pro_pill_indicator measures initial card bounds
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    assert(sf.values().plan_id == "pro");

    // Dead ArrowLeft/ArrowRight do nothing; native "Right" and "Left" cycle plans!
    press_key(ui, "ArrowRight");
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    assert(sf.values().plan_id == "pro");

    let starter_b = ui.bounds_of(kui_stepper_form::plan_card_eid(base, "starter"));
    let pro_b = ui.bounds_of(kui_stepper_form::plan_card_eid(base, "pro"));
    let ent_b = ui.bounds_of(kui_stepper_form::plan_card_eid(base, "enterprise"));
    assert(pro_b.origin.x > starter_b.origin.x);
    assert(ent_b.origin.x > pro_b.origin.x);

    // Press "Right": pro -> enterprise (triggers gliding pro_pill_indicator!)
    press_key(ui, "Right");
    kui_ui::set_test_clock(true, 2.10);
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    assert(sf.values().plan_id == "enterprise");
    assert(ui.needs_redraw); // Pill is gliding!

    // Advance +70ms -> pill X is strictly in flight between pro and enterprise!
    let surf_idx = find_node_idx(ui, kui_stepper_form::plan_surface_eid(base));
    assert(surf_idx >= 0);
    kui_ui::set_test_clock(true, 2.17);
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    let surf_idx2 = find_node_idx(ui, kui_stepper_form::plan_surface_eid(base));
    let pill_idx = ui.nodes[surf_idx2].first_child;
    assert(pill_idx >= 0);
    let surf_x = ui.bounds_of(kui_stepper_form::plan_surface_eid(base)).origin.x;
    let pro_local_x = pro_b.origin.x - surf_x;
    let ent_local_x = ent_b.origin.x - surf_x;
    let pill_left = ui.nodes[pill_idx].style.inset_left;
    assert(pill_left > pro_local_x + 1.0 && pill_left < ent_local_x - 1.0);

    // Press "Right" wraps enterprise -> starter, "Left" wraps starter -> enterprise -> pro
    press_key(ui, "Right");
    kui_ui::set_test_clock(true, 2.60);
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    assert(sf.values().plan_id == "starter");

    press_key(ui, "Left");
    kui_ui::set_test_clock(true, 2.70);
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    assert(sf.values().plan_id == "enterprise");

    // Advance to Step 3 (Review), test Edit jump-back, then complete wizard
    click_eid(ui, kui_stepper_form::foot_next_eid(base));
    kui_ui::set_test_clock(true, 2.80);
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    assert(sf.step() == 3);
    assert(kui_ui::drawlist_has_text(dl, "Review setup"));
    assert(kui_ui::drawlist_has_text(dl, "Scale · $99 / mo"));

    // Click Review Edit on Plan row (row 2) -> jumps straight to Step 2 in SAME frame
    click_eid(ui, kui_stepper_form::rev_edit_eid(base, 2));
    kui_ui::set_test_clock(true, 2.90);
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    assert(sf.step() == 2);
    assert(kui_ui::drawlist_has_text(dl, "Select a plan"));

    // Advance back to Review and submit
    click_eid(ui, kui_stepper_form::foot_next_eid(base));
    kui_ui::set_test_clock(true, 3.00);
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    click_eid(ui, kui_stepper_form::foot_next_eid(base));
    kui_ui::set_test_clock(true, 3.10);
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    assert(sf.is_completed());
    assert(kui_ui::drawlist_has_text(dl, "Workspace created"));

    // Settle completion layout (both 0.28s height morph and 0.24s footer fold-out complete!)
    kui_ui::set_test_clock(true, 3.15);
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    kui_ui::set_test_clock(true, 3.85);
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    assert(!has_node_eid(ui, kui_stepper_form::foot_fold_eid(base)));

    // Click Copy URL -> real clipboard write, Copied event, label swap, floating toast with ZERO card height shift!
    let done_card_h0 = ui.bounds_of(kui_stepper_form::card_eid(base)).size.height;
    sf.clear_events();
    click_eid(ui, kui_stepper_form::copy_url_eid(base));
    kui_ui::set_test_clock(true, 3.90);
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    assert(kui::clipboard_read(ui) == "https://kense.app/lumen-studio");
    assert(sf.toast_msg == "Workspace URL copied");
    assert(ui.needs_redraw);
    let copy_evs = sf.take_events();
    assert(copy_evs.len == 1);
    let copied_ok = match copy_evs[0] { Copied ev => ev.url == "https://kense.app/lumen-studio", _ => false };
    assert(copied_ok);

    // Advance +60ms -> pro_swap_label ("Copied URL") & floating pro_timed_toast visible with ZERO card height shift!
    kui_ui::set_test_clock(true, 3.96);
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Copied URL"));
    assert(kui_ui::drawlist_has_text(dl, "Workspace URL copied"));
    let done_card_h1 = ui.bounds_of(kui_stepper_form::card_eid(base)).size.height;
    assert(abs(done_card_h1 - done_card_h0) < 0.5);

    // Click Reset button on completed screen -> returns to Step 0 in SAME frame
    click_eid(ui, kui_stepper_form::reset_eid(base));
    kui_ui::set_test_clock(true, 4.00);
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    assert(!sf.is_completed());
    assert(sf.step() == 0);
    assert(kui_ui::drawlist_has_text(dl, "Name your workspace"));
}

// 6. Motion (`pro_step_transition`, height morphing, damped-sine shake) & Reduced Motion Strictness
fn test_motion_and_reduced_motion_strictness() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 5.0);
    defer kui_ui::set_test_clock(false);

    var sf = kui_stepper_form::new("sf-motion");
    let base = kui_ui::eid_hash("sf-motion");

    // Settle initial frame on Step 0
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    let step0_h = ui.bounds_of(kui_stepper_form::pane_measure_eid(base)).size.height;
    assert(step0_h > 200.0);

    // 6a. Normal motion: Step 0 -> Step 1 triggers directional +dx slide & measured height morph
    click_eid(ui, kui_stepper_form::foot_next_eid(base));
    kui_ui::set_test_clock(true, 5.04);
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    assert(sf.step() == 1);
    let m_idx_fwd = find_node_idx(ui, kui_stepper_form::pane_measure_eid(base));
    assert(m_idx_fwd >= 0);
    let stx_fwd = ui.nodes[m_idx_fwd].first_child;
    assert(stx_fwd >= 0);
    // Forward slide comes from the right (+dx)
    assert(ui.nodes[stx_fwd].style.inset_left > 0.5);
    assert(ui.needs_redraw);

    // Next frame detects height difference between Step 0 & Step 1 and morphs smoothly
    kui_ui::set_test_clock(true, 5.08);
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    let step1_h = ui.bounds_of(kui_stepper_form::pane_measure_eid(base)).size.height;
    assert(abs(step0_h - step1_h) > 10.0);
    assert(ui.needs_redraw);

    // Settle, then go Back (Step 1 -> Step 0) -> directional -dx slide!
    kui_ui::set_test_clock(true, 6.0);
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    click_eid(ui, kui_stepper_form::foot_back_eid(base));
    kui_ui::set_test_clock(true, 6.04);
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    assert(sf.step() == 0);
    let m_idx_back = find_node_idx(ui, kui_stepper_form::pane_measure_eid(base));
    let stx_back = ui.nodes[m_idx_back].first_child;
    assert(stx_back >= 0);
    assert(ui.nodes[stx_back].style.inset_left < -0.5);

    // 6b. Normal motion damped-sine error shake produces non-zero horizontal offset & schedules RAF
    kui_ui::set_test_clock(true, 7.0);
    sf.set_workspace_name("");
    assert(!sf.next_or_submit());
    kui_ui::set_test_clock(true, 7.05); // u = 0.05/0.38 = 0.1316 -> sin(1.65) ~ +1.0 -> dx ~ +3.0px!
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    let box_idx = find_node_idx(ui, kui_stepper_form::name_box_eid(base));
    assert(box_idx >= 0);
    assert(abs(ui.nodes[box_idx].style.inset_left) > 1.0);
    assert(ui.needs_redraw);

    // 6c. REDUCED MOTION: ZERO shake offset, ZERO step slide offset, ZERO height morph, ZERO RAF!
    var ui_rm = kui_ui::Ui { .. };
    var dl_rm = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui_rm);
    ui_rm.reduced_motion = true;
    kui_ui::set_test_clock(true, 10.0);

    var sf_rm = kui_stepper_form::new("sf-rm");
    let rm_base = kui_ui::eid_hash("sf-rm");
    sf_frame(sf_rm, ui_rm, dl_rm, 1280.0, 760.0);
    sf_frame(sf_rm, ui_rm, dl_rm, 1280.0, 760.0);

    // Trigger error shake under reduced motion -> dx MUST be strictly 0.0 and needs_redraw MUST be false!
    sf_rm.set_workspace_name("");
    assert(!sf_rm.next_or_submit());
    kui_ui::set_test_clock(true, 10.05);
    sf_frame(sf_rm, ui_rm, dl_rm, 1280.0, 760.0);
    let rm_box = find_node_idx(ui_rm, kui_stepper_form::name_box_eid(rm_base));
    assert(rm_box >= 0 && abs(ui_rm.nodes[rm_box].style.inset_left) < 0.0001);
    assert(!ui_rm.needs_redraw);

    // Also verify theme-level `disabled_motion()` gate independently of `ui.reduced_motion`!
    ui_rm.reduced_motion = false;
    kui::theme_global_mut().reduced_motion = true;
    kui_ui::set_test_clock(true, 10.06);
    sf_frame(sf_rm, ui_rm, dl_rm, 1280.0, 760.0);
    let rm_box2 = find_node_idx(ui_rm, kui_stepper_form::name_box_eid(rm_base));
    assert(rm_box2 >= 0 && abs(ui_rm.nodes[rm_box2].style.inset_left) < 0.0001);
    assert(!ui_rm.needs_redraw);

    // Step transition under reduced motion -> dx MUST be 0.0 and ZERO RAF!
    sf_rm.set_workspace_name("Static Corp");
    assert(sf_rm.next_or_submit());
    kui_ui::set_test_clock(true, 10.10);
    sf_frame(sf_rm, ui_rm, dl_rm, 1280.0, 760.0);
    let rm_meas = find_node_idx(ui_rm, kui_stepper_form::pane_measure_eid(rm_base));
    let rm_stx = ui_rm.nodes[rm_meas].first_child;
    assert(rm_stx >= 0 && abs(ui_rm.nodes[rm_stx].style.inset_left) < 0.0001);
    assert(!ui_rm.needs_redraw);
    kui::reset_theme();
}

// 7. Loading Skeleton (`rounded(10.0)`) and Empty State Inside Card Wrapper + Same-Frame CTA Restore
fn test_loading_and_empty_states() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    // Loading state: rounded(10.0) centered card with busy flag
    var sf_load = kui_stepper_form::new("sf-load").with_loading(true);
    let load_base = kui_ui::eid_hash("sf-load");
    sf_frame(sf_load, ui, dl, 1280.0, 760.0);
    let load_root_idx = find_node_idx(ui, load_base);
    let load_card_idx = find_node_idx(ui, kui_stepper_form::card_eid(load_base));
    assert(load_root_idx >= 0 && ui.nodes[load_root_idx].style.busy);
    assert(load_card_idx >= 0 && abs(ui.nodes[load_card_idx].style.corners.top_left - 10.0) < 0.1);
    let load_b = ui.bounds_of(kui_stepper_form::card_eid(load_base));
    assert(abs(load_b.size.width - 500.0) < 2.0);
    assert(abs(load_b.origin.x - (1280.0 - load_b.origin.x - load_b.size.width)) < 2.0);

    // Empty state inside rounded(10.0) card wrapper + CTA restores wizard in SAME frame!
    var sf_empty = kui_stepper_form::new("sf-empty").with_empty(true);
    let empty_base = kui_ui::eid_hash("sf-empty");
    sf_frame(sf_empty, ui, dl, 1280.0, 760.0);
    let empty_card_idx = find_node_idx(ui, kui_stepper_form::card_eid(empty_base));
    assert(empty_card_idx >= 0 && abs(ui.nodes[empty_card_idx].style.corners.top_left - 10.0) < 0.1);
    assert(kui_ui::drawlist_has_text(dl, "No wizard steps configured"));
    assert(has_node_eid(ui, kui_stepper_form::empty_restore_eid(empty_base)));

    click_eid(ui, kui_stepper_form::empty_restore_eid(empty_base));
    sf_frame(sf_empty, ui, dl, 1280.0, 760.0);
    assert(!sf_empty.empty);
    assert(sf_empty.step() == 0);
    assert(kui_ui::drawlist_has_text(dl, "Name your workspace"));
}

// 8. Responsive Layout (Desktop 1280, Mobile 390, Narrow < 420px `"STEP N OF 4 · TITLE"`),
//    Dark Mode + ZH i18n, and `demo(ui)` Session Isolation
fn test_responsive_layout_i18n_and_demo_isolation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var sf = kui_stepper_form::new("sf-resp");
    let base = kui_ui::eid_hash("sf-resp");

    // 8a. Desktop 1280x760: centered 500px card, 4-step strip with uppercase titles, no narrow header
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    let card_b = ui.bounds_of(kui_stepper_form::card_eid(base));
    assert(abs(card_b.size.width - 500.0) < 2.0);
    let left_m = card_b.origin.x;
    let right_m = 1280.0 - (card_b.origin.x + card_b.size.width);
    assert(abs(left_m - right_m) < 2.0); // mx_auto centering parity
    assert(has_node_eid(ui, kui_stepper_form::step_strip_eid(base)));
    assert(!has_node_eid(ui, kui_stepper_form::narrow_header_eid(base)));
    assert(kui_ui::drawlist_has_text(dl, "WORKSPACE"));
    assert(kui_ui::drawlist_has_text(dl, "TEAM"));
    assert(kui_ui::drawlist_has_text(dl, "PLAN"));
    assert(kui_ui::drawlist_has_text(dl, "REVIEW"));
    // Real inline editors render default values on Step 0
    assert(kui_ui::drawlist_has_text(dl, "Lumen Studio"));
    assert(kui_ui::drawlist_has_text(dl, "lumen-studio"));
    // Step 0 has NO clickable back steps; advancing to Step 1 makes Step 0 clickable with m(-3)
    assert(!has_node_eid(ui, kui_stepper_form::step_jump_eid(base, 0)));
    assert(sf.next_or_submit());
    kui_ui::set_test_clock(true, 1.05);
    sf_frame(sf, ui, dl, 1280.0, 760.0);
    let jump0_idx = find_node_idx(ui, kui_stepper_form::step_jump_eid(base, 0));
    assert(jump0_idx >= 0);
    assert(abs(ui.nodes[jump0_idx].style.margin.left - (-3.0)) < 0.01);
    assert(!has_node_eid(ui, kui_stepper_form::step_jump_eid(base, 1)));
    assert(sf.prev_step());
    sf_frame(sf, ui, dl, 1280.0, 760.0);

    // 8b. Mobile 390x844: narrow < 420 collapses 4-step strip into "STEP 1 OF 4 · WORKSPACE", zero overflow!
    sf_frame(sf, ui, dl, 390.0, 844.0);
    sf_frame(sf, ui, dl, 390.0, 844.0);
    let mob_b = ui.bounds_of(kui_stepper_form::card_eid(base));
    assert(mob_b.size.width <= 390.5);
    assert(has_node_eid(ui, kui_stepper_form::narrow_header_eid(base)));
    assert(!has_node_eid(ui, kui_stepper_form::step_strip_eid(base)));
    assert(kui_ui::drawlist_has_text(dl, "STEP 1 OF 4"));
    assert(kui_ui::drawlist_has_text(dl, "WORKSPACE"));

    // 8c. Narrow boxed container (380px) inside Desktop 1280px triggers narrow (< 420.0) via bounds_of!
    sf_boxed_frame(sf, ui, dl, 380.0, 1280.0, 760.0);
    sf_boxed_frame(sf, ui, dl, 380.0, 1280.0, 760.0);
    assert(has_node_eid(ui, kui_stepper_form::narrow_header_eid(base)));
    assert(!has_node_eid(ui, kui_stepper_form::step_strip_eid(base)));
    assert(kui_ui::drawlist_has_text(dl, "STEP 1 OF 4"));

    // Step 2 on mobile stacks plan cards vertically (flex_col)
    assert(sf.next_or_submit());
    assert(sf.next_or_submit());
    sf_frame(sf, ui, dl, 390.0, 844.0);
    sf_frame(sf, ui, dl, 390.0, 844.0);
    assert(kui_ui::drawlist_has_text(dl, "STEP 3 OF 4"));
    assert(kui_ui::drawlist_has_text(dl, "PLAN"));
    let st_b = ui.bounds_of(kui_stepper_form::plan_card_eid(base, "starter"));
    let pr_b = ui.bounds_of(kui_stepper_form::plan_card_eid(base, "pro"));
    assert(pr_b.origin.y > st_b.origin.y + 40.0);

    // 8d. Dark mode + ZH i18n
    sf.reset();
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui);
    ui.chinese = true;
    kui_ui::set_test_clock(true, 1.30);
    sf_frame(sf, ui, dl, 390.0, 844.0);
    kui_ui::set_test_clock(true, 1.55);
    sf_frame(sf, ui, dl, 390.0, 844.0);
    assert(kui_ui::drawlist_has_text(dl, "第 1 / 4 步"));
    assert(kui_ui::drawlist_has_text(dl, "工作区"));
    assert(kui_ui::drawlist_has_text(dl, "命名你的工作区"));
    assert(kui_ui::drawlist_has_text(dl, "下一步"));
    kui::reset_theme();

    // 8e. Demo session isolation via `preview_slot` (`previews[16]` + per-slot unique editor IDs)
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
    assert(kui_stepper_form::previews[0].name_editor.id != kui_stepper_form::previews[1].name_editor.id);
    assert(kui_stepper_form::previews[0].slug_editor.id != kui_stepper_form::previews[1].slug_editor.id);
    assert(kui_stepper_form::previews[0].invite_editor.id != kui_stepper_form::previews[1].invite_editor.id);

    // Advance slot 0 via Continue button -> slot 1 remains completely untouched on Step 0!
    let base_a = kui_ui::eid_hash("stepper-form");
    click_eid(ui_a, kui_stepper_form::foot_next_eid(base_a));
    demo_frame(ui_a, dl_a, 1280.0, 760.0);
    demo_frame(ui_b, dl_b, 1280.0, 760.0);
    assert(kui_stepper_form::previews[0].step() == 1);
    assert(kui_stepper_form::previews[1].step() == 0);
}

fn main() {
    test_slugify_and_validators();
    test_validation_blocks_invalid_step_and_completes_with_reset();
    test_builders_step2_plan_validation_and_typed_events();
    test_multi_email_split_editors_and_validation_focus();
    test_plan_keyboard_pill_and_clipboard_copy();
    test_motion_and_reduced_motion_strictness();
    test_loading_and_empty_states();
    test_responsive_layout_i18n_and_demo_isolation();
    print("stepper_form_test: all 8 suites passed\n");
}
