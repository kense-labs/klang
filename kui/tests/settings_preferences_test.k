// Comprehensive parity tests for KUI Pro `settings-preferences` (SettingsPreferencesScreen):
//   1. Rust unit test 1 port: `model_filtering_and_paused_instructions_preserve_text` + builders/types
//   2. Rust unit test 2 port: `memory_forget_and_clear_lifecycle` + dynamic 16-item list + Start a chat CTA
//   3. Continuous 5-slot time-driven Auto Model Wheel (WHEEL_STEP_MS=2200, WHEEL_GLIDE_MS=560,
//      cosine depth projection, request_animation_frame, reduced_motion freeze, disabled model filtering)
//   4. Anchored floating combobox popovers (Default model, Image model, Language): zero layout push,
//      Up/Down/j/k/Return/Escape keyboard nav, hover highlight, outside-scrim dismiss, direct trigger switch
//   5. Persistent LongEditor custom instructions: 1,500-char limit, comma-formatted counter, red error &
//      save blocking, Cmd/Ctrl+S & Cmd+Return submit, Escape discard, expand/collapse springs,
//      monochrome switches (no duplicate labels), full-width max_w(760) dirty bar
//   6. AppShell Settings preset, desktop/mobile (<680 drawer, <600 stacking), standalone container-measured
//      narrow, loading skeleton, empty mode, timed toast auto-dismiss + hover pause, ZH i18n, previews[16] isolation

import std;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.settings_preferences;

fn sp_frame(
    s: kui_settings_preferences::SettingsPreferencesScreen&,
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

fn sp_demo_frame(
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 860.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_settings_preferences::demo(ui);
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

fn node_expanded(ui: const kui_ui::Ui&, id: u64) -> bool {
    for n in ui.nodes {
        if n.eid == id { return n.style.expanded; }
    }
    false
}

fn node_selected(ui: const kui_ui::Ui&, id: u64) -> bool {
    for n in ui.nodes {
        if n.eid == id { return n.style.selected; }
    }
    false
}

fn count_drawlist_text(dl: const kui_ui::DrawList&, exact: const u8[:]) -> i64 {
    var cnt: i64 = 0;
    for t in dl.texts {
        if dl.text_slice(t) == exact { cnt += 1; }
    }
    cnt
}

fn click_point(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: x, y: y, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: x, y: y, button: 1, clicks: 1, .. }, "");
}

fn repeat_char(ch: const u8[:], count: i64) -> u8[..4096] {
    var out: u8[..4096] = [];
    for _ in 0..count {
        if out.len + ch.len <= 4096 {
            out.append(ch);
        }
    }
    out
}

// 1. Rust unit test 1 port: `model_filtering_and_paused_instructions_preserve_text` + types/builders
fn test_model_filtering_and_paused_instructions_preserve_text() {
    var providers: kui_settings_preferences::WorkspaceModelOption[..24] = [];
    providers.push(kui_settings_preferences::workspace_model_chat("auto", "Auto", "auto"));
    providers.push(kui_settings_preferences::workspace_model_chat("sonnet", "Claude Sonnet 5.5", "claude"));
    providers.push(kui_settings_preferences::workspace_model_chat("opus", "Claude Opus 4.6", "claude").with_enabled(false));
    providers.push(kui_settings_preferences::workspace_model_image("gpt-img", "GPT Image 2", "openai"));
    providers.push(kui_settings_preferences::workspace_model_image("flux", "Flux 1.1 Pro", "flux").with_enabled(false));

    var s = kui_settings_preferences::new("test-settings-preferences").with_providers(providers);

    // Only enabled models appear in available lists
    assert(s.available_chat_models().len == 2);
    assert(s.available_image_models().len == 1);

    // Disabled workspace models cannot be picked
    assert(!s.select_default_model("Claude Opus 4.6"));
    assert(s.preferences().default_model == "Claude Sonnet 5.5");
    assert(!s.select_image_model("Flux 1.1 Pro"));
    assert(s.preferences().image_model == "GPT Image 2");

    // Switching to Auto succeeds and emits Save
    s.switch_to_auto();
    assert(s.preferences().default_model == "Auto");

    // Pausing instructions preserves the 121-character default text
    assert(kui::utf8_char_count(s.preferences().instructions.about) == 121);
    s.toggle_instructions_enabled();
    assert(!s.preferences().instructions.enabled);
    assert(kui::utf8_char_count(s.preferences().instructions.about) == 121);
    assert(s.about_ed.disabled && s.about_ed.read_only);
    assert(s.style_ed.disabled && s.style_ed.read_only);

    // Selecting Dark appearance emits AppearanceChanged(Dark) and Save
    s.select_appearance(kui_settings_preferences::AppearanceChoice.Dark);
    assert(s.preferences().appearance == kui_settings_preferences::AppearanceChoice.Dark);

    var saw_dark = false;
    var save_count: i64 = 0;
    for ev in s.events {
        match ev {
            AppearanceChanged ac => {
                if ac.choice == kui_settings_preferences::AppearanceChoice.Dark { saw_dark = true; }
            },
            Save _ => { save_count += 1; },
            _ => {},
        }
    }
    assert(saw_dark);
    assert(save_count == 3);

    // CustomInstructions validation at 1,500 vs 1,501 chars (ASCII + multi-byte UTF-8)
    var ok_ci = kui_settings_preferences::custom_instructions_default();
    ok_ci.about = repeat_char("a", 1500);
    ok_ci.style = repeat_char("é", 1500); // 1,500 chars = 3,000 UTF-8 bytes -> valid!
    assert(ok_ci.is_valid());

    var over_about = ok_ci;
    over_about.about = repeat_char("a", 1501);
    assert(!over_about.is_valid());

    var over_style = ok_ci;
    over_style.style = repeat_char("é", 1501); // 1,501 chars = 3,002 UTF-8 bytes -> invalid!
    assert(!over_style.is_valid());

    // AppearanceChoice & default catalog helpers + builders
    let all_app = kui_settings_preferences::appearance_all();
    assert(all_app.len == 3);
    assert(all_app[0].label() == "System");
    assert(all_app[1].label() == "Light");
    assert(all_app[2].label() == "Dark");
    assert(kui_settings_preferences::default_workspace_models().len == 9);
    assert(kui_settings_preferences::default_sample_memories().len == 3);

    var custom_prefs = kui_settings_preferences::preferences_default();
    custom_prefs.language = kui_settings_preferences::buf64("Deutsch");
    let built = kui_settings_preferences::new("pref-built")
        .with_preferences(custom_prefs)
        .with_workspace("Northwind")
        .with_user(kui_settings_preferences::user_new("Maya Lin", "maya@northwind.io"))
        .with_loading(true)
        .with_standalone(true);
    assert(built.preferences().language == "Deutsch");
    assert(built.workspace() == "Northwind");
    assert(built.user().name == "Maya Lin");
    assert(built.user().email == "maya@northwind.io");
    assert(built.is_loading());
    assert(built.standalone);
}

// 2. Rust unit test 2 port: `memory_forget_and_clear_lifecycle` + dynamic 16-entry list + Start a chat CTA
fn test_memory_forget_and_clear_lifecycle() {
    var s = kui_settings_preferences::new("test-preferences-memories");
    assert(s.preferences().memories.len == 3);
    assert(!s.forget_memory("missing"));
    assert(s.forget_memory("mem-2"));
    assert(s.preferences().memories.len == 2);
    assert(s.preferences().memories[0].id == "mem-1");
    assert(s.preferences().memories[1].id == "mem-3");

    s.clear_memories();
    assert(s.preferences().memories.len == 0);

    var saw_mem2 = false;
    var saw_cleared = false;
    for ev in s.events {
        match ev {
            MemoryForgotten mf => {
                if mf.id == "mem-2" { saw_mem2 = true; }
            },
            MemoriesCleared => { saw_cleared = true; },
            _ => {},
        }
    }
    assert(saw_mem2);
    assert(saw_cleared);

    // Dynamic SavedMemory list beyond 3 items (tests non-bitmask storage up to 16 entries)
    var prefs = kui_settings_preferences::preferences_default();
    prefs.memories.resize(0);
    for i in 0..6 {
        prefs.memories.push(kui_settings_preferences::saved_memory_new(
            str("custom-", i),
            str("Remembered preference #", i),
            "Saved today",
        ));
    }
    var dyn_s = kui_settings_preferences::new("dyn-mem").with_preferences(prefs);
    assert(dyn_s.preferences().memories.len == 6);
    assert(dyn_s.forget_memory("custom-4"));
    assert(dyn_s.preferences().memories.len == 5);

    // UI memory lifecycle: forget row, Clear all, empty-off "Turn on memory", empty-on "Start a chat"
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var uis = kui_settings_preferences::new("mem-ui").with_standalone(true);
    let base = kui_ui::eid_hash("mem-ui");

    // Tall viewport so memory section at bottom is directly clickable without scrolling
    sp_frame(uis, ui, dl, 960.0, 1800.0);
    sp_frame(uis, ui, dl, 960.0, 1800.0);

    // Memory is OFF by default while 3 memories exist -> mem-off notice visible
    assert(kui_ui::drawlist_has_text(dl, "Memory is off, so nothing new is kept. Turn it on under Chat tools."));
    assert(kui_ui::drawlist_has_text(dl, "Works in Figma and Linear; the team ships every second Thursday"));

    // Click forget button for mem-2
    assert(kui_ui::click_eid(ui, kui_settings_preferences::forget_memory_eid(base, "mem-2")));
    sp_frame(uis, ui, dl, 960.0, 1800.0);
    assert(uis.preferences().memories.len == 2);
    assert(!kui_ui::drawlist_has_text(dl, "Works in Figma and Linear; the team ships every second Thursday"));

    // Click Clear all -> shows empty state with "Turn on memory" CTA (since memory tool is OFF)
    assert(kui_ui::click_eid(ui, kui_settings_preferences::key(base, "clear-all-memories")));
    sp_frame(uis, ui, dl, 960.0, 1800.0);
    assert(uis.preferences().memories.len == 0);
    assert(kui_ui::drawlist_has_text(dl, "No memories yet"));
    assert(kui_ui::drawlist_has_text(dl, "Turn on memory"));

    // Click "Turn on memory" -> enables memory tool and switches CTA to "Start a chat"
    assert(kui_ui::click_eid(ui, kui_settings_preferences::key(base, "empty-memories-cta")));
    sp_frame(uis, ui, dl, 960.0, 1800.0);
    assert(uis.preferences().chat_tools.memory);
    assert(kui_ui::drawlist_has_text(dl, "Start a chat"));

    // Click "Start a chat" -> emits StartChat AND Navigate("New chat")!
    uis.clear_events();
    assert(kui_ui::click_eid(ui, kui_settings_preferences::key(base, "empty-memories-cta")));
    sp_frame(uis, ui, dl, 960.0, 1800.0);
    assert(uis.events.len == 2);
    var saw_start_chat = false;
    var saw_nav_new_chat = false;
    for ev in uis.events {
        match ev {
            StartChat => { saw_start_chat = true; },
            Navigate nav => { if nav.label == "New chat" { saw_nav_new_chat = true; } },
            _ => {},
        }
    }
    assert(saw_start_chat);
    assert(saw_nav_new_chat);
}

// 3. Continuous 5-slot Auto Model Wheel: time progression, cosine glide, reduced_motion, disabled filtering
fn test_auto_model_wheel_time_progression_reduced_motion_and_filtering() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    // Disable "Claude Opus 4.6" and "DeepSeek R2" -> wheel MUST exclude them!
    var providers: kui_settings_preferences::WorkspaceModelOption[..24] = [];
    providers.push(kui_settings_preferences::workspace_model_chat("auto", "Auto", "auto"));
    providers.push(kui_settings_preferences::workspace_model_chat("sonnet", "Claude Sonnet 5.5", "claude"));
    providers.push(kui_settings_preferences::workspace_model_chat("opus", "Claude Opus 4.6", "claude").with_enabled(false));
    providers.push(kui_settings_preferences::workspace_model_chat("gpt", "GPT-5.4", "openai"));
    providers.push(kui_settings_preferences::workspace_model_chat("gemini", "Gemini 2.5 Pro", "gemini"));
    providers.push(kui_settings_preferences::workspace_model_chat("deepseek", "DeepSeek R2", "deepseek").with_enabled(false));
    providers.push(kui_settings_preferences::workspace_model_image("gpt-img", "GPT Image 2", "openai"));

    var s = kui_settings_preferences::new("wheel-test").with_providers(providers).with_standalone(true);
    let base = kui_ui::eid_hash("wheel-test");

    // Initially manual mode -> nudge banner visible, wheel absent
    sp_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Get more out of your plan with Auto"));
    assert(!has_node_eid(ui, kui_settings_preferences::key(base, "model-wheel")));

    // Click "Switch to Auto" -> switches to Auto, resets wheel_started_at, shows 5-slot drum
    assert(kui_ui::click_eid(ui, kui_settings_preferences::key(base, "switch-to-auto")));
    sp_frame(s, ui, dl);
    assert(s.preferences().default_model == "Auto");
    assert(kui_ui::drawlist_has_text(dl, "How Auto works"));
    assert(has_node_eid(ui, kui_settings_preferences::key(base, "model-wheel")));
    // Continuous animation requests next frame when !reduced_motion
    assert(ui.needs_redraw);

    // Disabled workspace models MUST NOT appear in the Auto Model Wheel!
    assert(kui_ui::drawlist_has_text(dl, "Claude Sonnet 5.5"));
    assert(kui_ui::drawlist_has_text(dl, "GPT-5.4"));
    assert(kui_ui::drawlist_has_text(dl, "Gemini 2.5 Pro"));
    assert(!kui_ui::drawlist_has_text(dl, "Claude Opus 4.6"));
    assert(!kui_ui::drawlist_has_text(dl, "DeepSeek R2"));

    // At t = 0ms (during hold phase: 0..1640ms), base_idx = 0, frac = 0.0 -> slot 2 sits at y = 69px
    let idx0, frac0 = kui_settings_preferences::wheel_phase(10.0, 10.5, 3, false);
    assert(idx0 == 0 && abs(frac0) < 0.001);
    let slot2_hold_y = ui.bounds_of(kui_settings_preferences::wheel_slot_eid(base, 2)).origin.y;

    // Advance into glide phase (t = 1920ms -> 280ms into 560ms glide): frac > 0, slot 2 glides upward!
    kui_ui::advance_test_clock(1.92);
    let idx_g, frac_g = kui_settings_preferences::wheel_phase(10.0, 11.92, 3, false);
    assert(idx_g == 0 && frac_g > 0.3 && frac_g < 0.99);
    sp_frame(s, ui, dl);
    let slot2_glide_y = ui.bounds_of(kui_settings_preferences::wheel_slot_eid(base, 2)).origin.y;
    assert(slot2_glide_y < slot2_hold_y - 8.0);
    assert(ui.needs_redraw);

    // Advance past full step (t = 2250ms -> base_idx advances from 0 to 1, frac resets to 0.0)
    kui_ui::advance_test_clock(0.33);
    let idx1, frac1 = kui_settings_preferences::wheel_phase(10.0, 12.25, 3, false);
    assert(idx1 == 1 && abs(frac1) < 0.001);

    // Reduced motion freezes wheel_phase at (0, 0.0) and stops animation frames!
    let idx_rm, frac_rm = kui_settings_preferences::wheel_phase(10.0, 12.25, 3, true);
    assert(idx_rm == 0 && abs(frac_rm) < 0.001);
    ui.reduced_motion = true;
    kui_ui::advance_test_clock(4.0); // expire toast & settle transitions
    sp_frame(s, ui, dl);
    sp_frame(s, ui, dl);
    assert(!ui.needs_redraw);
}

// 4. Anchored floating combobox popovers + keyboard (Up/Down/j/k/Return/Escape) + outside click
fn test_anchored_popovers_and_keyboard_navigation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 5.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_preferences::new("pref-combo");
    let base = kui_ui::eid_hash("pref-combo");
    let chat_trg = kui_settings_preferences::key(base, "default-model-trigger");
    let img_trg = kui_settings_preferences::key(base, "image-model-trigger");
    let lang_trg = kui_settings_preferences::key(base, "language-trigger");
    let lang_card = kui_settings_preferences::key(base, "lang-app-card");
    let pop_id = kui_settings_preferences::key(base, "picker-popover");

    sp_frame(s, ui, dl);
    sp_frame(s, ui, dl);
    let lang_card_y0 = ui.bounds_of(lang_card).origin.y;
    assert(!node_expanded(ui, chat_trg));
    assert(!has_node_eid(ui, pop_id));

    // Open Default model popover -> floats above page WITHOUT pushing lang-app-card down!
    assert(kui_ui::click_eid(ui, chat_trg));
    sp_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    sp_frame(s, ui, dl);
    assert(s.open_picker == kui_settings_preferences::OpenPicker.DefaultModel);
    assert(node_expanded(ui, chat_trg));
    assert(has_node_eid(ui, pop_id));
    assert(abs(ui.bounds_of(lang_card).origin.y - lang_card_y0) < 0.5);
    // Initial highlight matches selected "Claude Sonnet 5.5" (index 1)
    assert(s.picker_highlight == 1);
    assert(node_selected(ui, kui_settings_preferences::picker_opt_eid(base, 1)));

    // Vim j/k + Arrow Down/Up + Return navigation: 1 -> j(2) -> Down(3="GPT-5.4") -> k(2) -> Down(3) -> Return
    kui_ui::press_key(ui, "j");
    sp_frame(s, ui, dl);
    assert(s.picker_highlight == 2);
    kui_ui::press_key(ui, "Down");
    sp_frame(s, ui, dl);
    assert(s.picker_highlight == 3);
    kui_ui::press_key(ui, "k");
    sp_frame(s, ui, dl);
    assert(s.picker_highlight == 2);
    kui_ui::press_key(ui, "Down");
    sp_frame(s, ui, dl);
    assert(s.picker_highlight == 3);

    s.clear_events();
    kui_ui::press_key(ui, "Return");
    sp_frame(s, ui, dl);
    assert(s.open_picker == kui_settings_preferences::OpenPicker.None);
    assert(s.preferences().default_model == "GPT-5.4");
    assert(!s.is_dirty());
    assert(s.events.len == 1);
    kui_ui::advance_test_clock(0.25);
    sp_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Default model updated"));

    // Open Image model popover -> click "Imagen 4" (index 1)
    assert(kui_ui::click_eid(ui, img_trg));
    sp_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    sp_frame(s, ui, dl);
    assert(s.open_picker == kui_settings_preferences::OpenPicker.ImageModel);
    assert(kui_ui::click_eid(ui, kui_settings_preferences::picker_opt_eid(base, 1)));
    sp_frame(s, ui, dl);
    assert(s.open_picker == kui_settings_preferences::OpenPicker.None);
    assert(s.preferences().image_model == "Imagen 4");

    // Open Language popover -> hover 日本語 (index 4), then Escape dismisses without changing
    assert(kui_ui::click_eid(ui, lang_trg));
    sp_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    sp_frame(s, ui, dl);
    assert(s.open_picker == kui_settings_preferences::OpenPicker.Language);
    assert(kui_ui::hover_eid(ui, kui_settings_preferences::picker_opt_eid(base, 4)));
    sp_frame(s, ui, dl);
    assert(s.picker_highlight == 4);

    kui_ui::press_key(ui, "Escape");
    sp_frame(s, ui, dl);
    assert(s.open_picker == kui_settings_preferences::OpenPicker.None);
    assert(s.preferences().language == "English");

    // Re-open Language -> click outside on top-left of page -> scrim dismisses cleanly
    assert(kui_ui::click_eid(ui, lang_trg));
    sp_frame(s, ui, dl);
    assert(s.open_picker == kui_settings_preferences::OpenPicker.Language);
    let page_b = ui.bounds_of(kui_settings_preferences::key(base, "page-root"));
    click_point(ui, page_b.origin.x + 18.0, page_b.origin.y + 18.0);
    sp_frame(s, ui, dl);
    assert(s.open_picker == kui_settings_preferences::OpenPicker.None);

    // Direct switch from Language trigger to DefaultModel trigger while open (chat_trg sits above Language popover)
    assert(kui_ui::click_eid(ui, lang_trg));
    sp_frame(s, ui, dl);
    assert(s.open_picker == kui_settings_preferences::OpenPicker.Language);
    let cb = ui.bounds_of(chat_trg);
    click_point(ui, cb.origin.x + cb.size.width * 0.5, cb.origin.y + cb.size.height * 0.5);
    sp_frame(s, ui, dl);
    assert(s.open_picker == kui_settings_preferences::OpenPicker.DefaultModel);
    // Close DefaultModel via Escape, then open Language and select Deutsch (index 1)
    kui_ui::press_key(ui, "Escape");
    sp_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, lang_trg));
    sp_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_settings_preferences::picker_opt_eid(base, 1)));
    sp_frame(s, ui, dl);
    assert(s.preferences().language == "Deutsch");
}

// 5. LongEditor 1,500-char limit & save blocking, Cmd/Ctrl+S, Escape discard, springs, monochrome switches
fn test_instructions_limit_shortcuts_springs_and_monochrome_switches() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_preferences::new("pref-ed").with_standalone(true);
    let base = kui_ui::eid_hash("pref-ed");

    // Tall viewport so instructions card & dirty bar are both on-screen
    sp_frame(s, ui, dl, 1000.0, 1400.0);
    sp_frame(s, ui, dl, 1000.0, 1400.0);

    // Verify ZERO duplicate switch labels!
    assert(count_drawlist_text(dl, "Find app actions on its own") == 1);
    assert(count_drawlist_text(dl, "Use my instructions") == 1);
    assert(kui_ui::drawlist_has_text(dl, "121 / 1,500"));
    assert(kui_ui::drawlist_has_text(dl, "0 / 1,500"));

    // Toggle "Find app actions on its own" monochrome switch -> immediate Save, NOT dirty
    s.clear_events();
    assert(kui_ui::click_eid(ui, kui_settings_preferences::auto_app_switch_eid("pref-ed")));
    sp_frame(s, ui, dl, 1000.0, 1400.0);
    assert(s.preferences().auto_app_actions);
    assert(!s.is_dirty());
    assert(s.events.len == 1);

    // Persistent cursor editing in about_ed + Escape discards dirty changes
    ui.set_focus(s.about_ed.id, false);
    kui_ui::press_key(ui, "Home");
    sp_frame(s, ui, dl, 1000.0, 1400.0);
    assert(s.about_ed.cursor == 0);
    kui_ui::type_text(ui, "Hi! ");
    sp_frame(s, ui, dl, 1000.0, 1400.0);
    assert(s.is_dirty());
    assert(kui::utf8_char_count(s.draft().instructions.about) == 125);
    assert(kui_ui::drawlist_has_text(dl, "125 / 1,500"));

    // Full-width max_w(760) dirty save bar
    kui_ui::advance_test_clock(0.30);
    sp_frame(s, ui, dl, 1000.0, 1400.0);
    assert(kui_ui::drawlist_has_text(dl, "Unsaved changes"));
    let dirty_card_b = ui.bounds_of(kui_settings_preferences::key(base, "dirty-bar-card"));
    assert(dirty_card_b.size.width >= 755.0 && dirty_card_b.size.width <= 761.0);

    // Unfocused Escape discards dirty edits back to 121 chars!
    ui.clear_focus();
    kui_ui::press_key(ui, "Escape");
    sp_frame(s, ui, dl, 1000.0, 1400.0);
    assert(!s.is_dirty());
    assert(kui::utf8_char_count(s.draft().instructions.about) == 121);

    // 1,500-char limit & over-limit blocking via LongEditor
    s.set_draft_instructions(repeat_char("x", 1500), "");
    sp_frame(s, ui, dl, 1000.0, 1400.0);
    assert(kui_ui::drawlist_has_text(dl, "1,500 / 1,500"));
    assert(!kui_ui::drawlist_has_text(dl, "Keep instructions under 1,500 characters."));

    // Type 1 more character -> 1,501 / 1,500 -> error message shown, Cmd+S and Cmd+Return blocked!
    ui.set_focus(s.about_ed.id, false);
    kui_ui::type_text(ui, "!");
    sp_frame(s, ui, dl, 1000.0, 1400.0);
    assert(kui::utf8_char_count(s.draft().instructions.about) == 1501);
    assert(!s.draft().instructions.is_valid());
    assert(kui_ui::drawlist_has_text(dl, "1,501 / 1,500"));
    assert(kui_ui::drawlist_has_text(dl, "Keep instructions under 1,500 characters."));

    kui_ui::press_key(ui, "s", false, false, true); // Cmd+S blocked
    sp_frame(s, ui, dl, 1000.0, 1400.0);
    assert(s.is_dirty());
    assert(kui::utf8_char_count(s.preferences().instructions.about) == 121);

    kui_ui::press_key(ui, "Return", false, false, true); // Cmd+Return command_submit blocked while over-limit
    sp_frame(s, ui, dl, 1000.0, 1400.0);
    assert(s.is_dirty());

    // Backspace 1 char -> 1,500 / 1,500 -> Cmd+S succeeds!
    kui_ui::press_key(ui, "Backspace");
    sp_frame(s, ui, dl, 1000.0, 1400.0);
    assert(kui::utf8_char_count(s.draft().instructions.about) == 1500);
    assert(s.draft().instructions.is_valid());
    s.clear_events();
    kui_ui::press_key(ui, "s", false, true, false); // Ctrl+S succeeds!
    sp_frame(s, ui, dl, 1000.0, 1400.0);
    assert(!s.is_dirty());
    assert(kui::utf8_char_count(s.preferences().instructions.about) == 1500);
    assert(s.events.len == 1);
    kui_ui::advance_test_clock(0.25);
    sp_frame(s, ui, dl, 1000.0, 1400.0);
    assert(kui_ui::drawlist_has_text(dl, "Preferences saved"));

    // Cmd+Return command_submit saves style_ed edits!
    ui.set_focus(s.style_ed.id, false);
    kui_ui::type_text(ui, "Concise bullets.");
    sp_frame(s, ui, dl, 1000.0, 1400.0);
    assert(s.is_dirty());
    assert(s.draft().instructions.style == "Concise bullets.");
    kui_ui::press_key(ui, "Return", false, false, true);
    sp_frame(s, ui, dl, 1000.0, 1400.0);
    assert(!s.is_dirty());
    assert(s.preferences().instructions.style == "Concise bullets.");

    // Expand/collapse spring animates about-box height from 72 -> 148
    let h_collapsed = ui.bounds_of(kui_settings_preferences::key(base, "about-box")).size.height;
    assert(abs(h_collapsed - 72.0) < 1.5);
    assert(kui_ui::click_eid(ui, kui_settings_preferences::key(base, "expand-about")));
    sp_frame(s, ui, dl, 1000.0, 1400.0);
    assert(s.about_expanded);
    kui_ui::advance_test_clock(0.60);
    sp_frame(s, ui, dl, 1000.0, 1400.0);
    let h_expanded = ui.bounds_of(kui_settings_preferences::key(base, "about-box")).size.height;
    assert(abs(h_expanded - 148.0) < 2.0);

    // Pausing "Use my instructions" switch disables editing while preserving saved text
    assert(kui_ui::click_eid(ui, kui_settings_preferences::instructions_switch_eid("pref-ed")));
    sp_frame(s, ui, dl, 1000.0, 1400.0);
    assert(!s.preferences().instructions.enabled);
    assert(s.style_ed.disabled && s.style_ed.read_only);
    ui.set_focus(s.style_ed.id, false);
    kui_ui::type_text(ui, "SHOULD NOT APPEAR");
    sp_frame(s, ui, dl, 1000.0, 1400.0);
    assert(s.draft().instructions.style == "Concise bullets.");
    assert(kui::utf8_char_count(s.preferences().instructions.about) == 1500);
}

// 6. AppShell Settings preset, desktop/mobile responsive layout, standalone, loading, empty, toast, i18n, session isolation
fn test_appshell_responsive_loading_empty_toast_i18n_and_session_isolation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_preferences::new("settings-preferences")
        .with_user(kui_settings_preferences::user_new("Sam Rivera", "sam@acme.com"));
    let base = kui_ui::eid_hash("settings-preferences");
    let shell_base = kui_settings_preferences::key(base, "shell");

    // --- Desktop 1280x960 ---
    sp_frame(s, ui, dl, 1280.0, 960.0);
    sp_frame(s, ui, dl, 1280.0, 960.0);

    // Settings AppShell preset: `← Settings`, Personal/Workspace groups, Preferences active, custom user footer
    assert(kui_ui::drawlist_has_text(dl, "Settings"));
    assert(kui_ui::drawlist_has_text(dl, "Personal"));
    assert(kui_ui::drawlist_has_text(dl, "Workspace"));
    assert(kui_ui::drawlist_has_text(dl, "Preferences"));
    assert(kui_ui::drawlist_has_text(dl, "Sam Rivera"));
    assert(s.shell.active_nav == 1);

    // Desktop combobox trigger widths (200px model, 160px language) & 3-col horizontal Chat Tools
    let chat_b = ui.bounds_of(kui_settings_preferences::key(base, "default-model-trigger"));
    let lang_b = ui.bounds_of(kui_settings_preferences::key(base, "language-trigger"));
    assert(abs(chat_b.size.width - 200.0) < 1.5);
    assert(abs(lang_b.size.width - 160.0) < 1.5);
    let web_b = ui.bounds_of(kui_settings_preferences::key(base, "tool-web-search"));
    let img_b = ui.bounds_of(kui_settings_preferences::key(base, "tool-image-gen"));
    let mem_b = ui.bounds_of(kui_settings_preferences::key(base, "tool-memory"));
    assert(abs(web_b.origin.y - img_b.origin.y) < 1.5);
    assert(abs(img_b.origin.y - mem_b.origin.y) < 1.5);
    assert(img_b.origin.x > web_b.origin.x + 100.0);

    // Clicking `← Settings` emits Navigate("Back to app"); clicking Billing emits Navigate("Billing")
    s.clear_events();
    assert(kui_ui::click_eid(ui, kui_settings_preferences::key(shell_base, "back-btn")));
    sp_frame(s, ui, dl, 1280.0, 960.0);
    assert(s.events.len == 1);
    match s.events[0] {
        Navigate nav => { assert(nav.label == "Back to app"); },
        _ => { assert(false); },
    }

    s.clear_events();
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(shell_base, 100 + 8))); // Billing
    sp_frame(s, ui, dl, 1280.0, 960.0);
    assert(s.events.len == 1);
    match s.events[0] {
        Navigate nav => { assert(nav.label == "Billing"); },
        _ => { assert(false); },
    }

    // Appearance segmented control click updates radio selection and emits AppearanceChanged
    s.clear_events();
    assert(kui_ui::click_eid(ui, kui_settings_preferences::appearance_eid(base, kui_settings_preferences::AppearanceChoice.Light)));
    sp_frame(s, ui, dl, 1280.0, 960.0);
    assert(s.preferences().appearance == kui_settings_preferences::AppearanceChoice.Light);
    assert(node_selected(ui, kui_settings_preferences::appearance_eid(base, kui_settings_preferences::AppearanceChoice.Light)));

    // --- Mobile 390x1200 (<680 mobile drawer, <600 vertical stacking of rows + 3-col chat tools) ---
    sp_frame(s, ui, dl, 390.0, 1200.0);
    sp_frame(s, ui, dl, 390.0, 1200.0);
    assert(!has_node_eid(ui, kui_settings_preferences::key(shell_base, "side-pane")));
    assert(has_node_eid(ui, kui_settings_preferences::key(shell_base, "mobile-open")));

    let m_card_b = ui.bounds_of(kui_settings_preferences::key(base, "models-card"));
    let m_chat_b = ui.bounds_of(kui_settings_preferences::key(base, "default-model-trigger"));
    // Narrow row stacks vertically: combobox trigger spans full card inner width
    assert(m_chat_b.size.width > m_card_b.size.width - 34.0);
    assert(m_chat_b.origin.x < m_card_b.origin.x + 20.0);

    // 3-col Chat Tools stacks into vertical column on 390px mobile
    let m_web_b = ui.bounds_of(kui_settings_preferences::key(base, "tool-web-search"));
    let m_img_b = ui.bounds_of(kui_settings_preferences::key(base, "tool-image-gen"));
    let m_mem_b = ui.bounds_of(kui_settings_preferences::key(base, "tool-memory"));
    assert(m_img_b.origin.y > m_web_b.origin.y + 40.0);
    assert(m_mem_b.origin.y > m_img_b.origin.y + 40.0);
    assert(abs(m_web_b.origin.x - m_img_b.origin.x) < 1.5);

    // --- Container-measured narrow (<600px) inside wide 1280px viewport + Standalone mode ---
    var ui_s = kui_ui::Ui { .. };
    var dl_s = kui_ui::DrawList { .. };
    kui::init(ui_s);
    var st_alone = kui_settings_preferences::new("pref-alone").with_standalone(true);
    let a_base = kui_ui::eid_hash("pref-alone");
    for _ in 0..2 {
        if ui_s.events.len > 0 { kui_ui::dispatch_events(ui_s); }
        ui_s.begin_frame(1280.0, 1200.0);
        let el = st_alone.render(ui_s);
        let root = kui_ui::div(ui_s).size_full().flex_row().child(kui_ui::div(ui_s).w(520.0).h(1200.0).flex_none().child(el));
        kui_ui::finish_frame(ui_s, dl_s, root.idx);
        ui_s.clear_events();
    }
    assert(!kui_ui::drawlist_has_text(dl_s, "Billing")); // no AppShell sidebar in standalone mode
    assert(st_alone.page_width < 600.0);
    let a_web = ui_s.bounds_of(kui_settings_preferences::key(a_base, "tool-web-search"));
    let a_img = ui_s.bounds_of(kui_settings_preferences::key(a_base, "tool-image-gen"));
    assert(a_img.origin.y > a_web.origin.y + 40.0); // stacked vertically!

    // --- Loading skeleton & reduced_motion ---
    var sl = kui_settings_preferences::new("pref-load").with_loading(true);
    let l_base = kui_ui::eid_hash("pref-load");
    sp_frame(sl, ui, dl, 1280.0, 960.0);
    assert(has_node_eid(ui, kui_settings_preferences::key(l_base, "loading-skeleton")));
    assert(!has_node_eid(ui, kui_settings_preferences::key(l_base, "models-card")));
    assert(ui.needs_redraw);

    ui.reduced_motion = true;
    sp_frame(sl, ui, dl, 1280.0, 960.0);
    assert(!ui.needs_redraw);
    ui.reduced_motion = false;

    sl.set_loading(false);
    sp_frame(sl, ui, dl, 1280.0, 960.0);
    assert(!has_node_eid(ui, kui_settings_preferences::key(l_base, "loading-skeleton")));
    assert(has_node_eid(ui, kui_settings_preferences::key(l_base, "models-card")));

    // --- Empty mode (`with_empty` & `set_empty`) ---
    var se = kui_settings_preferences::new("pref-empty").with_empty(true).with_standalone(true);
    assert(se.is_empty());
    assert(se.preferences().instructions.about.len == 0);
    assert(se.preferences().instructions.style.len == 0);
    assert(se.preferences().memories.len == 0);
    sp_frame(se, ui, dl, 960.0, 1600.0);
    assert(kui_ui::drawlist_has_text(dl, "No memories yet"));
    assert(!kui_ui::drawlist_has_text(dl, "Clear all"));

    var se2 = kui_settings_preferences::new("pref-empty2").with_standalone(true);
    assert(se2.preferences().memories.len == 3);
    se2.set_empty(true);
    assert(se2.is_empty() && se2.preferences().memories.len == 0 && se2.about_ed.value.len == 0);

    // --- Timed toast auto-dismiss + hover pause ---
    sl.select_language("Français");
    sp_frame(sl, ui, dl, 1280.0, 960.0);
    kui_ui::advance_test_clock(0.25);
    sp_frame(sl, ui, dl, 1280.0, 960.0);
    assert(kui_ui::drawlist_has_text(dl, "Language updated"));

    let toast_eid = kui_settings_preferences::key(l_base, "toast");
    kui_ui::advance_test_clock(1.0);
    sp_frame(sl, ui, dl, 1280.0, 960.0);
    assert(kui_ui::hover_eid(ui, toast_eid));
    sp_frame(sl, ui, dl, 1280.0, 960.0);
    kui_ui::advance_test_clock(3.0); // paused while hovered!
    sp_frame(sl, ui, dl, 1280.0, 960.0);
    assert(kui_ui::drawlist_has_text(dl, "Language updated"));

    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 5.0, y: 5.0, .. }, "");
    sp_frame(sl, ui, dl, 1280.0, 960.0);
    kui_ui::advance_test_clock(2.0);
    sp_frame(sl, ui, dl, 1280.0, 960.0);
    assert(!kui_ui::drawlist_has_text(dl, "Language updated"));

    // --- Chinese localization ---
    ui.chinese = true;
    sp_frame(sl, ui, dl, 1280.0, 1400.0);
    assert(kui_ui::drawlist_has_text(dl, "偏好设置"));
    assert(kui_ui::drawlist_has_text(dl, "默认模型"));
    assert(kui_ui::drawlist_has_text(dl, "对话工具"));
    assert(kui_ui::drawlist_has_text(dl, "自定义指令"));
    assert(kui_ui::drawlist_has_text(dl, "记忆库"));
    ui.chinese = false;

    // --- Session isolation via `preview_slot` + `begin_demo` ---
    var ui0 = kui_ui::Ui { preview_slot: 0, .. };
    var ui1 = kui_ui::Ui { preview_slot: 1, .. };
    var dl0 = kui_ui::DrawList { .. };
    var dl1 = kui_ui::DrawList { .. };
    kui::init(ui0);
    kui::init(ui1);

    sp_demo_frame(ui0, dl0);
    sp_demo_frame(ui1, dl1);

    // Click "Switch to Auto" in slot 0 -> slot 0 shows "How Auto works"
    let demo_base = kui_ui::eid_hash("settings-preferences");
    assert(kui_ui::click_eid(ui0, kui_settings_preferences::key(demo_base, "switch-to-auto")));
    sp_demo_frame(ui0, dl0);
    assert(kui_ui::drawlist_has_text(dl0, "How Auto works"));

    // Slot 1 remains untouched ("Get more out of your plan with Auto")
    sp_demo_frame(ui1, dl1);
    assert(kui_ui::drawlist_has_text(dl1, "Get more out of your plan with Auto"));
    assert(!kui_ui::drawlist_has_text(dl1, "How Auto works"));
}

fn main() {
    test_model_filtering_and_paused_instructions_preserve_text();
    test_memory_forget_and_clear_lifecycle();
    test_auto_model_wheel_time_progression_reduced_motion_and_filtering();
    test_anchored_popovers_and_keyboard_navigation();
    test_instructions_limit_shortcuts_springs_and_monochrome_switches();
    test_appshell_responsive_loading_empty_toast_i18n_and_session_isolation();
    print("settings_preferences_test: ALL 6 TEST SUITES PASSED\n");
}
