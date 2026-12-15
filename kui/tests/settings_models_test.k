// Comprehensive parity tests for KUI Pro `settings-models` (SettingsModelsScreen):
//   1. Port of Rust unit test 1: `disabling_default_chat_model_falls_back_to_auto` + live switch reconciliation & enabled-only ImageDefault menu
//   2. Port of Rust unit test 2: `model_filtering_and_byok_masking_match_contracts` + search on id/subtitle/provider, clear-search `x`, empty-region hiding & Reset filters
//   3. Dynamic Custom Models (multiple Chat & Image models, empty-name rejection, Chat/Image pill toggle, searchable & selectable as defaults, Return submit)
//   4. Dynamic BYOK API Keys (up to 16 keys, masked persistent Editor + Eye reveal, empty-secret rejection, form & per-key Test -> KeyTested, timestamp, remove)
//   5. Expandable Per-model Access pro_fold segmented strip (opens menu instead of cycling, updates access & emits Saved)
//   6. Dynamic 5-slot Auto Model Wheel (reads enabled Chat models dynamically, clickable with glide animation & reduced_motion snap)
//   7. Keyboard shortcuts (`/` focuses search without intercepting URL typing, `Escape` closes menus/forms, `Return` submits forms)
//   8. Builders (`standalone`, `with_workspace`, `with_user`, `with_providers`, `with_default_*`, `with_keys`), Loading skeleton & Empty states
//   9. AppShell Settings preset (`< Settings` back, `Models` active, user footer, `<680px` mobile drawer), container-measured `<600px` stacking & mobile hiding, Chinese i18n, toast lifecycle & `preview_slot` session isolation.

import std;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.settings_models;

fn sm_frame(
    s: kui_settings_models::SettingsModelsScreen&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 1000.0,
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
    h: f32 = 820.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_settings_models::demo(ui);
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

// 1. Direct port of Rust `disabling_default_chat_model_falls_back_to_auto` + live switch reconciliation
fn test_disabling_default_chat_model_falls_back_to_auto() {
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var providers = kui_settings_models::default_model_providers();
    var default_chat = kui_settings_models::buf64("claude-opus-5-5");
    var default_fallback = kui_settings_models::buf64("claude-opus-5-5");
    var default_image = kui_settings_models::buf64("gpt-image");

    // Turn off Claude Opus 5.5 and GPT Image 2, enable Imagen 5
    providers[0].models[0].enabled = false;
    providers[1].models[3].enabled = false;
    providers[3].models[2].enabled = true;

    kui_settings_models::reconcile_model_defaults(
        providers,
        default_chat,
        default_fallback,
        default_image,
    );

    assert(default_chat == "auto");
    assert(default_fallback == "claude-sonnet-5-5");
    assert(default_image == "imagen-5");

    // Verify live UI toggle reconciliation & ImageDefault dropdown listing ONLY enabled image models
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);

    var s = kui_settings_models::new("sm-rec")
        .with_default_chat("claude-opus-5-5")
        .with_default_fallback("claude-opus-5-5")
        .with_default_image("gpt-image");
    let base = kui_ui::eid_hash("sm-rec");
    sm_frame(s, ui, dl);

    // Open ImageDefault menu: GPT Image 2 is enabled, Imagen 5 is disabled -> only GPT Image 2 is listed!
    assert(kui_ui::click_eid(ui, kui_settings_models::key(base, "pick-image")));
    sm_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    sm_frame(s, ui, dl);
    assert(has_node_eid(ui, kui_settings_models::key(base, "opt-def-gpt-image")));
    assert(!has_node_eid(ui, kui_settings_models::key(base, "opt-def-imagen-5")));

    // Close ImageDefault menu
    assert(kui_ui::click_eid(ui, kui_settings_models::key(base, "pick-image")));
    sm_frame(s, ui, dl);

    // Click monochrome switch to disable Claude Opus 5.5 (pi=0, mi=0) -> defaults reconcile immediately!
    let sw_opus = kui_settings_models::switch_eid("sm-rec", 0, 0);
    assert(kui_ui::click_eid(ui, sw_opus));
    sm_frame(s, ui, dl);
    assert(!s.providers[0].models[0].enabled);
    assert(s.default_chat == "auto");
    assert(s.default_fallback == "claude-sonnet-5-5");
    assert(s.providers[0].enabled_count() == 2);
    assert(s.events().len == 1);
    let saved_ok = match s.events()[0] {
        Saved sv => sv.snapshot.default_chat == "auto" && sv.snapshot.default_fallback == "claude-sonnet-5-5",
        _ => false,
    };
    assert(saved_ok);
}

// 2. Direct port of Rust `model_filtering_and_byok_masking_match_contracts` + search & empty-region UI
fn test_model_filtering_and_byok_masking_match_contracts() {
    let providers = kui_settings_models::default_model_providers();
    var eu_count: i64 = 0;
    for pi in 0..providers.len {
        if providers[pi].region == kui_settings_models::HostingRegion.Eu {
            eu_count += 1;
        }
    }
    assert(eu_count == 3);

    let image_only = kui_settings_models::filter_model_providers(providers, kui_settings_models::ModelFilter.Image, "");
    var total_images: i64 = 0;
    for fi in 0..image_only.len {
        let pi = image_only[fi].provider_idx;
        total_images += image_only[fi].model_indices.len;
        for idx in 0..image_only[fi].model_indices.len {
            let mi = image_only[fi].model_indices[idx];
            assert(providers[pi].models[mi].kind == kui_settings_models::ModelKind.Image);
        }
    }
    assert(total_images == 2);

    let opus_query = kui_settings_models::filter_model_providers(providers, kui_settings_models::ModelFilter.All, "opus");
    assert(opus_query.len == 1);
    assert(opus_query[0].provider_idx == 0);
    assert(opus_query[0].model_indices.len == 1);
    assert(opus_query[0].model_indices[0] == 0);

    // Search also matches model id, subtitle, and provider name
    let by_id = kui_settings_models::filter_model_providers(providers, kui_settings_models::ModelFilter.All, "gpt-5-6");
    assert(by_id.len == 1 && by_id[0].provider_idx == 1 && by_id[0].model_indices[0] == 2);
    let by_sub = kui_settings_models::filter_model_providers(providers, kui_settings_models::ModelFilter.All, "Hosted by xAI");
    assert(by_sub.len == 1 && by_sub[0].provider_idx == 4 && by_sub[0].model_indices.len == 2);
    let by_prov = kui_settings_models::filter_model_providers(providers, kui_settings_models::ModelFilter.All, "mistral");
    assert(by_prov.len == 1 && by_prov[0].provider_idx == 2 && by_prov[0].model_indices.len == 2);

    // Exact BYOK masking contract
    assert(kui_settings_models::mask_api_key("sk-ant-api03-9988776655449f2a") == "sk-ant-••••••••9f2a");
    assert(kui_settings_models::mask_api_key("short99") == "••••••••99");
    assert(kui_settings_models::mask_api_key("sk-proj-1234567890abcd") == "sk-p••••••••abcd");
    assert(kui_settings_models::mask_api_key("  a  ") == "••••••••a");

    // UI verification: searching "grok" hides empty "Hosted in the EU" heading & shows clear-search X button
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 5.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_models::new("sm-filt");
    let base = kui_ui::eid_hash("sm-filt");
    sm_frame(s, ui, dl);

    ui.set_focus(s.search_ed.id, false);
    kui_ui::type_text(ui, "grok");
    sm_frame(s, ui, dl);
    assert(s.search_ed.value == "grok");
    assert(has_node_eid(ui, kui_settings_models::key(base, "clear-search")));
    assert(!kui_ui::drawlist_has_text(dl, "Hosted in the EU"));
    assert(kui_ui::drawlist_has_text(dl, "Global"));
    assert(kui_ui::drawlist_has_text(dl, "Grok 4"));

    // Clear search via `x` icon restores EU region
    assert(kui_ui::click_eid(ui, kui_settings_models::key(base, "clear-search")));
    sm_frame(s, ui, dl);
    assert(s.search_ed.value == "");
    assert(!has_node_eid(ui, kui_settings_models::key(base, "clear-search")));
    assert(kui_ui::drawlist_has_text(dl, "Hosted in the EU"));

    // No-match search shows "No matching models" + working "Reset filters" CTA
    ui.set_focus(s.search_ed.id, false);
    kui_ui::type_text(ui, "nonexistent-xyz");
    sm_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "No matching models"));
    assert(has_node_eid(ui, kui_settings_models::key(base, "reset-model-filters")));

    // Switch filter to Image too, then click Reset filters -> restores All + clears search
    assert(kui_ui::click_eid(ui, kui_settings_models::key(base, "filter-2")));
    sm_frame(s, ui, dl);
    assert(s.filter == kui_settings_models::ModelFilter.Image);
    assert(kui_ui::click_eid(ui, kui_settings_models::key(base, "reset-model-filters")));
    sm_frame(s, ui, dl);
    assert(s.filter == kui_settings_models::ModelFilter.All);
    assert(s.search_ed.value == "");
    assert(kui_ui::drawlist_has_text(dl, "Hosted in the EU"));
}

// 3. Multiple Dynamic Custom Models (Chat + Image), validation, searchable & selectable as defaults
fn test_multiple_dynamic_custom_models() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_models::new("sm-custom");
    let base = kui_ui::eid_hash("sm-custom");
    sm_frame(s, ui, dl);
    assert(s.providers.len == 5);

    // Open Custom model form
    assert(kui_ui::click_eid(ui, kui_settings_models::key(base, "btn-custom-model")));
    sm_frame(s, ui, dl);
    assert(s.custom_form_open);
    kui_ui::advance_test_clock(0.30);
    sm_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Add custom model"));

    // Empty name submission is rejected (does NOT add fake Llama 4 70B!)
    assert(kui_ui::click_eid(ui, kui_settings_models::key(base, "custom-submit")));
    sm_frame(s, ui, dl);
    assert(s.custom_form_open);
    assert(s.providers.len == 5);

    // Add 1st custom model (Chat, with custom URL, submitted via Return)
    ui.set_focus(s.custom_name_ed.id, false);
    kui_ui::type_text(ui, "Llama 4 70B");
    sm_frame(s, ui, dl);
    ui.set_focus(s.custom_url_ed.id, false);
    kui_ui::type_text(ui, "https://vllm.acme.internal/v1");
    sm_frame(s, ui, dl);
    kui_ui::press_key(ui, "Return");
    sm_frame(s, ui, dl);
    assert(!s.custom_form_open);
    assert(s.providers.len == 6);
    assert(s.providers[5].region == kui_settings_models::HostingRegion.Custom);
    assert(s.providers[5].models.len == 1);
    assert(s.providers[5].models[0].id == "custom-llama-4-70b");
    assert(s.providers[5].models[0].subtitle == "https://vllm.acme.internal/v1");
    assert(s.providers[5].models[0].kind == kui_settings_models::ModelKind.Chat);
    assert(s.custom_name_ed.value == "");
    assert(s.custom_url_ed.value == "");

    // Re-open form, switch segmented kind toggle to Image, add 2nd custom model with default URL
    assert(kui_ui::click_eid(ui, kui_settings_models::key(base, "btn-custom-model")));
    sm_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    sm_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_settings_models::key(base, "custom-kind-1")));
    sm_frame(s, ui, dl);
    assert(s.custom_kind == kui_settings_models::ModelKind.Image);

    ui.set_focus(s.custom_name_ed.id, false);
    kui_ui::type_text(ui, "Flux Pro Local");
    sm_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_settings_models::key(base, "custom-submit")));
    sm_frame(s, ui, dl);
    assert(s.providers.len == 6);
    assert(s.providers[5].models.len == 2);
    assert(s.providers[5].models[1].id == "custom-flux-pro-local");
    assert(s.providers[5].models[1].kind == kui_settings_models::ModelKind.Image);
    assert(s.providers[5].models[1].context_window == "Image");
    assert(s.providers[5].models[1].subtitle == "https://inference.acme.internal/v1");

    // Both custom models are selectable as defaults in ChatDefault & ImageDefault!
    assert(kui_ui::click_eid(ui, kui_settings_models::key(base, "pick-chat")));
    sm_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    sm_frame(s, ui, dl);
    assert(has_node_eid(ui, kui_settings_models::key(base, "opt-def-custom-llama-4-70b")));
    assert(kui_ui::click_eid(ui, kui_settings_models::key(base, "opt-def-custom-llama-4-70b")));
    sm_frame(s, ui, dl);
    assert(s.default_chat == "custom-llama-4-70b");

    assert(kui_ui::click_eid(ui, kui_settings_models::key(base, "pick-image")));
    sm_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    sm_frame(s, ui, dl);
    assert(has_node_eid(ui, kui_settings_models::key(base, "opt-def-custom-flux-pro-local")));
    assert(kui_ui::click_eid(ui, kui_settings_models::key(base, "opt-def-custom-flux-pro-local")));
    sm_frame(s, ui, dl);
    assert(s.default_image == "custom-flux-pro-local");

    // Filter to Custom shows ONLY the Custom endpoints region and both custom models, toggleable!
    assert(kui_ui::click_eid(ui, kui_settings_models::key(base, "filter-3")));
    sm_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Custom endpoints"));
    assert(!kui_ui::drawlist_has_text(dl, "Hosted in the EU"));
    assert(kui_ui::drawlist_has_text(dl, "Llama 4 70B"));
    assert(kui_ui::drawlist_has_text(dl, "Flux Pro Local"));

    // Toggle off Llama 4 70B -> reconciles default_chat back to "auto"!
    assert(kui_ui::click_eid(ui, kui_settings_models::switch_eid("sm-custom", 5, 0)));
    sm_frame(s, ui, dl);
    assert(!s.providers[5].models[0].enabled);
    assert(s.default_chat == "auto");
}

// 4. Dynamic BYOK API Keys (up to 16 keys, masked persistent Editor + Eye reveal, Test -> KeyTested, timestamp, remove)
fn test_byok_api_keys_lifecycle_and_16_capacity() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_models::new("sm-byok");
    let base = kui_ui::eid_hash("sm-byok");
    sm_frame(s, ui, dl, 1280.0, 1800.0);
    assert(s.keys.len == 0);
    assert(kui_ui::drawlist_has_text(dl, "No API keys"));

    // Open Add key form via empty-state CTA
    assert(kui_ui::click_eid(ui, kui_settings_models::key(base, "empty-add-key")));
    sm_frame(s, ui, dl, 1280.0, 1800.0);
    assert(s.key_form_open);
    assert(s.key_secret_ed.masked);
    kui_ui::advance_test_clock(0.35);
    sm_frame(s, ui, dl, 1280.0, 1800.0);

    // Reject empty secret!
    assert(kui_ui::click_eid(ui, kui_settings_models::key(base, "key-save")));
    sm_frame(s, ui, dl, 1280.0, 1800.0);
    assert(s.key_form_open);
    assert(s.keys.len == 0);

    // Type real user secret into masked editor, toggle Eye reveal on/off
    ui.set_focus(s.key_secret_ed.id, false);
    kui_ui::type_text(ui, "sk-ant-api03-secret998877a1b2");
    sm_frame(s, ui, dl, 1280.0, 1800.0);
    assert(s.key_secret_ed.masked);
    assert(!kui_ui::drawlist_has_text(dl, "sk-ant-api03-secret998877a1b2"));

    assert(kui_ui::click_eid(ui, kui_settings_models::key(base, "toggle-key-reveal")));
    sm_frame(s, ui, dl, 1280.0, 1800.0);
    assert(!s.key_secret_ed.masked);
    assert(kui_ui::drawlist_has_text(dl, "sk-ant-api03-secret998877a1b2"));

    // Save WITHOUT testing first -> stored as NOT verified, masked properly, with "Added just now"
    assert(kui_ui::click_eid(ui, kui_settings_models::key(base, "key-save")));
    sm_frame(s, ui, dl, 1280.0, 1800.0);
    assert(!s.key_form_open);
    assert(s.keys.len == 1);
    assert(s.keys[0].provider == "Anthropic");
    assert(s.keys[0].masked == "sk-ant-••••••••a1b2");
    assert(s.keys[0].raw_preview == "sk-ant-api03-secret998877a1b2");
    assert(s.keys[0].added == "Added just now");
    assert(!s.keys[0].verified);
    assert(kui_ui::drawlist_has_text(dl, "sk-ant-••••••••a1b2"));
    assert(kui_ui::drawlist_has_text(dl, "Added just now"));
    assert(!kui_ui::drawlist_has_text(dl, "Verified"));

    // Toggle saved key Eye reveal -> shows REAL user secret (NOT hardcoded fake string!)
    assert(kui_ui::click_eid(ui, kui_settings_models::key(base, "key-eye-0")));
    sm_frame(s, ui, dl, 1280.0, 1800.0);
    assert(s.revealed_keys[0]);
    assert(kui_ui::drawlist_has_text(dl, "sk-ant-api03-secret998877a1b2"));

    // Click per-key Test button -> marks verified, emits KeyTested, shows Verified badge!
    s.clear_events();
    assert(kui_ui::click_eid(ui, kui_settings_models::key(base, "key-verify-0")));
    sm_frame(s, ui, dl, 1280.0, 1800.0);
    assert(s.keys[0].verified);
    assert(kui_ui::drawlist_has_text(dl, "Verified"));
    assert(s.events().len == 1);
    let tested_ok = match s.events()[0] {
        KeyTested kt => kt.provider == "Anthropic" && kt.ok,
        _ => false,
    };
    assert(tested_ok);

    // Add second key for OpenAI using provider picker fold + form Test button -> saved already verified!
    assert(kui_ui::click_eid(ui, kui_settings_models::key(base, "btn-add-key")));
    sm_frame(s, ui, dl, 1280.0, 1800.0);
    kui_ui::advance_test_clock(0.35);
    sm_frame(s, ui, dl, 1280.0, 1800.0);
    assert(kui_ui::click_eid(ui, kui_settings_models::key(base, "key-prov-trigger")));
    sm_frame(s, ui, dl, 1280.0, 1800.0);
    kui_ui::advance_test_clock(0.35);
    sm_frame(s, ui, dl, 1280.0, 1800.0);
    assert(kui_ui::click_eid(ui, kui_settings_models::key(base, "key-prov-opt-1")));
    sm_frame(s, ui, dl, 1280.0, 1800.0);
    assert(s.key_provider == "OpenAI");

    assert(kui_ui::click_eid(ui, kui_settings_models::key(base, "key-test")));
    sm_frame(s, ui, dl, 1280.0, 1800.0);
    assert(s.key_test_banner == "Connected · 38ms");
    assert(kui_ui::drawlist_has_text(dl, "Connected · 38ms"));

    ui.set_focus(s.key_secret_ed.id, false);
    kui_ui::type_text(ui, "sk-proj-openai9876543210wxyz");
    sm_frame(s, ui, dl, 1280.0, 1800.0);
    kui_ui::press_key(ui, "Return");
    sm_frame(s, ui, dl, 1280.0, 1800.0);
    assert(s.keys.len == 2);
    assert(s.keys[1].provider == "OpenAI");
    assert(s.keys[1].masked == "sk-p••••••••wxyz");
    assert(s.keys[1].verified);

    // Delete first key -> shifts remaining OpenAI key to index 0
    assert(kui_ui::click_eid(ui, kui_settings_models::key(base, "key-del-0")));
    sm_frame(s, ui, dl, 1280.0, 1800.0);
    assert(s.keys.len == 1);
    assert(s.keys[0].provider == "OpenAI");

    // Verify full 16-key dynamic capacity via with_keys!
    var sixteen: kui_settings_models::ProviderApiKey[..16] = [];
    for idx in 0..16 {
        sixteen.push(kui_settings_models::provider_api_key_new(
            str("Provider-", idx),
            kui_settings_models::mask_api_key(str("sk-live-000011112222", idx, "99")),
            "Added 2d ago",
        ));
    }
    let s16 = kui_settings_models::new("sm-16").with_keys(sixteen);
    assert(s16.keys.len == 16);
    assert(s16.keys[15].provider == "Provider-15");
}

// 5. Expandable Per-model Access fold strip (NOT silent cycling!)
fn test_per_model_access_fold_strip() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 30.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_models::new("sm-acc");
    let base = kui_ui::eid_hash("sm-acc");
    sm_frame(s, ui, dl, 1280.0, 1100.0);

    // Clicking access badge on Claude Opus 5.5 (pi=0, mi=0) opens OpenMenu.Access without silently changing access!
    assert(s.providers[0].models[0].access == kui_settings_models::ModelAccess.Everyone);
    assert(kui_ui::click_eid(ui, kui_settings_models::key(base, "access-0-0")));
    sm_frame(s, ui, dl, 1280.0, 1100.0);
    assert(s.providers[0].models[0].access == kui_settings_models::ModelAccess.Everyone);
    assert(kui_settings_models::is_menu_access(s.open_menu, 0, 0));

    kui_ui::advance_test_clock(0.30);
    sm_frame(s, ui, dl, 1280.0, 1100.0);
    assert(has_node_eid(ui, kui_settings_models::key(base, "acc-opt-0-0-0")));
    assert(has_node_eid(ui, kui_settings_models::key(base, "acc-opt-0-0-1")));
    assert(has_node_eid(ui, kui_settings_models::key(base, "acc-opt-0-0-2")));

    // Select "Engineering" (index 2) -> updates access, closes strip, emits Saved!
    s.clear_events();
    assert(kui_ui::click_eid(ui, kui_settings_models::key(base, "acc-opt-0-0-2")));
    sm_frame(s, ui, dl, 1280.0, 1100.0);
    assert(s.providers[0].models[0].access == kui_settings_models::ModelAccess.Engineering);
    assert(kui_settings_models::is_menu_none(s.open_menu));
    assert(s.events().len == 1);
    assert(kui_ui::drawlist_has_text(dl, "Engineering"));
}

// 6. Dynamic 5-slot Auto Model Wheel (enabled Chat models, clickable + smooth glide & reduced_motion)
fn test_dynamic_5_slot_auto_model_wheel() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 40.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_models::new("sm-wheel");
    let base = kui_ui::eid_hash("sm-wheel");
    sm_frame(s, ui, dl);

    // All 5 wheel slots exist and display enabled Chat models matching Rust reference screenshot
    for slot_i in 0..5 {
        assert(has_node_eid(ui, kui_settings_models::key(base, str("wheel-slot-", slot_i))));
    }
    assert(kui_ui::drawlist_has_text(dl, "Gemini 3 Pro"));
    assert(kui_ui::drawlist_has_text(dl, "Grok 4"));
    assert(kui_ui::drawlist_has_text(dl, "Claude Opus 5.5"));
    assert(kui_ui::drawlist_has_text(dl, "Claude Sonnet 5.5"));
    assert(kui_ui::drawlist_has_text(dl, "Claude Haiku 5.5"));
    // Disabled models are NOT in the wheel
    assert(!kui_ui::drawlist_has_text(dl, "Mistral Large 3"));

    // Click slot 3 (+1 = Claude Sonnet 5.5) -> rotates center to index 1 & animates glide!
    assert(kui_ui::click_eid(ui, kui_settings_models::key(base, "wheel-slot-3")));
    sm_frame(s, ui, dl);
    assert(s.wheel_index == 1);
    assert(s.wheel_anim_start >= 0.0);
    assert(ui.needs_redraw);

    kui_ui::advance_test_clock(0.40);
    sm_frame(s, ui, dl);
    assert(s.wheel_anim_start < 0.0);

    // Under reduced_motion, wheel click snaps immediately without requesting extra animation frames
    ui.reduced_motion = true;
    assert(kui_ui::click_eid(ui, kui_settings_models::key(base, "wheel-slot-4")));
    sm_frame(s, ui, dl);
    assert(s.wheel_index == 3);
    assert(s.wheel_anim_start < 0.0);
    ui.reduced_motion = false;

    // Turning off Claude Opus 5.5 dynamically removes it from enabled_wheel_models
    s.toggle_model(0, 0);
    let wheel_after = s.enabled_wheel_models();
    for wi in 0..wheel_after.len {
        assert(wheel_after[wi].name != "Claude Opus 5.5");
    }
}

// 7. Keyboard shortcuts: `/` focuses search (not while typing URLs), `Escape` closes menus/forms
fn test_keyboard_shortcuts_slash_and_escape() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 50.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_models::new("sm-kbd");
    let base = kui_ui::eid_hash("sm-kbd");
    sm_frame(s, ui, dl);
    assert(!ui.is_focused(s.search_ed.id));

    // Pressing `/` focuses search_ed without inserting `/` into search text!
    kui_ui::press_key(ui, "/");
    sm_frame(s, ui, dl);
    assert(ui.is_focused(s.search_ed.id));
    assert(s.search_ed.value == "");

    // Open Custom form and type URL containing `/` -> `/` must NOT steal focus away from custom_url_ed!
    ui.clear_focus();
    assert(kui_ui::click_eid(ui, kui_settings_models::key(base, "btn-custom-model")));
    sm_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    sm_frame(s, ui, dl);
    ui.set_focus(s.custom_url_ed.id, false);
    kui_ui::press_key(ui, "/");
    kui_ui::type_text(ui, "/v1");
    sm_frame(s, ui, dl);
    assert(ui.is_focused(s.custom_url_ed.id));
    assert(!ui.is_focused(s.search_ed.id));
    assert(s.custom_url_ed.value == "/v1");

    // Page-level Escape closes open custom form even when focus is elsewhere
    ui.clear_focus();
    kui_ui::press_key(ui, "Escape");
    sm_frame(s, ui, dl);
    assert(!s.custom_form_open);

    // Escape closes open default menu AND key form
    assert(kui_ui::click_eid(ui, kui_settings_models::key(base, "pick-chat")));
    sm_frame(s, ui, dl);
    assert(kui_settings_models::is_menu_chat(s.open_menu));
    kui_ui::press_key(ui, "Escape");
    sm_frame(s, ui, dl);
    assert(kui_settings_models::is_menu_none(s.open_menu));

    // When AppShell ⌘K palette is open, Escape closes ⌘K FIRST without closing screen's custom form
    s.custom_form_open = true;
    sm_frame(s, ui, dl);
    kui_ui::press_key(ui, "k", false, false, true);
    sm_frame(s, ui, dl);
    assert(s.shell.cmd_open && s.custom_form_open);
    kui_ui::press_key(ui, "Escape");
    sm_frame(s, ui, dl);
    assert(!s.shell.cmd_open && s.custom_form_open);
}

// 8. Builders, Loading skeleton & Empty state
fn test_builders_loading_skeleton_and_empty_state() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 60.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_models::new("sm-load")
        .with_workspace("Northwind")
        .with_user("Jordan Lee", "jordan@northwind.io")
        .with_loading(true);
    let base = kui_ui::eid_hash("sm-load");

    // Loading state renders shimmering skeleton & custom user footer, hides defaults card
    sm_frame(s, ui, dl);
    assert(has_node_eid(ui, kui_settings_models::key(base, "loading-skeleton")));
    assert(!has_node_eid(ui, kui_settings_models::key(base, "defaults-card")));
    assert(kui_ui::drawlist_has_text(dl, "Models"));
    assert(kui_ui::drawlist_has_text(dl, "Jordan Lee"));
    assert(ui.needs_redraw);

    // Reduced motion freezes skeleton animation
    ui.reduced_motion = true;
    sm_frame(s, ui, dl);
    assert(!ui.needs_redraw);
    ui.reduced_motion = false;

    // Runtime set_loading(false) + set_empty(true) shows "No models yet" & CTA opens custom form
    s.set_loading(false);
    s.set_empty(true);
    sm_frame(s, ui, dl);
    assert(!has_node_eid(ui, kui_settings_models::key(base, "loading-skeleton")));
    assert(has_node_eid(ui, kui_settings_models::key(base, "models-empty-card")));
    assert(kui_ui::drawlist_has_text(dl, "No models yet"));
    assert(kui_ui::click_eid(ui, kui_settings_models::key(base, "empty-custom-model")));
    sm_frame(s, ui, dl);
    assert(s.custom_form_open);

    // Standalone builder omits AppShell sidebar chrome
    var s_alone = kui_settings_models::new("sm-alone").standalone().with_empty(true);
    sm_frame(s_alone, ui, dl, 900.0, 1000.0);
    assert(kui_ui::drawlist_has_text(dl, "No models yet"));
    assert(!kui_ui::drawlist_has_text(dl, "Personal"));
    assert(!kui_ui::drawlist_has_text(dl, "Notifications"));

    // with_providers reconciles stale defaults automatically
    var custom_provs: kui_settings_models::ModelProvider[..8] = [];
    let only_chat: kui_settings_models::WorkspaceModel[1] = [
        kui_settings_models::workspace_model_new("solo-chat", "Solo Chat", "Self-hosted", kui_settings_models::ModelKind.Chat, "64k", "Free", true),
    ];
    custom_provs.push(kui_settings_models::model_provider_new("solo", "Solo", "Custom", kui_settings_models::HostingRegion.Custom, true, only_chat));
    let s_prov = kui_settings_models::new("sm-prov")
        .with_default_chat("claude-opus-5-5")
        .with_default_fallback("claude-sonnet-5-5")
        .with_default_image("gpt-image")
        .with_providers(custom_provs)
        .with_standalone(true);
    assert(s_prov.standalone);
    assert(s_prov.default_chat == "auto");
    assert(s_prov.default_fallback == "solo-chat");
    assert(s_prov.default_image == "auto");
}

// 9. AppShell Settings preset, desktop/mobile responsive layout, i18n, toast lifecycle & session isolation
fn test_appshell_responsive_layout_i18n_toast_and_session_isolation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 70.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_models::new("settings-models");
    let base = kui_ui::eid_hash("settings-models");
    let shell_base = kui_settings_models::key(base, "shell");

    // --- Desktop 1280x900 ---
    sm_frame(s, ui, dl, 1280.0, 900.0);
    sm_frame(s, ui, dl, 1280.0, 900.0);

    // AppShell Settings preset: < Settings back, Personal + Workspace, Models active (idx 6), Alex Morgan footer
    assert(kui_ui::drawlist_has_text(dl, "Settings"));
    assert(kui_ui::drawlist_has_text(dl, "Personal"));
    assert(kui_ui::drawlist_has_text(dl, "Workspace"));
    assert(kui_ui::drawlist_has_text(dl, "Models"));
    assert(kui_ui::drawlist_has_text(dl, "Alex Morgan"));
    assert(s.shell.active_nav == 6);
    assert(has_node_eid(ui, kui_settings_models::key(base, "prov-meter-wrap-anthropic")));
    assert(kui_ui::drawlist_has_text(dl, "Zero data retention, data stays in Frankfurt"));

    // Clicking `< Settings` emits Navigate("Back to app")
    assert(kui_ui::click_eid(ui, kui_settings_models::key(shell_base, "back-btn")));
    sm_frame(s, ui, dl, 1280.0, 900.0);
    let back_ok = match s.events()[s.events().len - 1] {
        Navigate nv => nv.label == "Back to app",
        _ => false,
    };
    assert(back_ok);

    // Clicking `Billing` (nav index 8) emits Navigate("Billing")
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(shell_base, 100 + 8)));
    sm_frame(s, ui, dl, 1280.0, 900.0);
    let nav_ok = match s.events()[s.events().len - 1] {
        Navigate nv => nv.label == "Billing",
        _ => false,
    };
    assert(nav_ok);

    // Timed toast hover-pause & auto-dismiss
    let toast_eid = kui_settings_models::key(base, "toast");
    s.toggle_model(0, 2); // disable Claude Haiku 5.5 -> toast "Claude Haiku 5.5 disabled"
    sm_frame(s, ui, dl, 1280.0, 900.0);
    kui_ui::advance_test_clock(0.25);
    sm_frame(s, ui, dl, 1280.0, 900.0);
    assert(kui_ui::drawlist_has_text(dl, "Claude Haiku 5.5 disabled"));
    assert(kui_ui::hover_eid(ui, toast_eid));
    sm_frame(s, ui, dl, 1280.0, 900.0);
    kui_ui::advance_test_clock(3.0);
    sm_frame(s, ui, dl, 1280.0, 900.0);
    assert(kui_ui::drawlist_has_text(dl, "Claude Haiku 5.5 disabled"));
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 10.0, y: 10.0, .. }, "");
    sm_frame(s, ui, dl, 1280.0, 900.0);
    kui_ui::advance_test_clock(2.8);
    sm_frame(s, ui, dl, 1280.0, 900.0);
    assert(!kui_ui::drawlist_has_text(dl, "Claude Haiku 5.5 disabled"));

    // --- Mobile 390x1400 ---
    let init_keys: kui_settings_models::ProviderApiKey[1] = [
        kui_settings_models::provider_api_key_new("Anthropic", "sk-ant-••••••••9f2a", "Added 3d ago"),
    ];
    var s_mob = kui_settings_models::new("sm-mob").with_keys(init_keys);
    let mob_base = kui_ui::eid_hash("sm-mob");
    let mob_shell = kui_settings_models::key(mob_base, "shell");

    sm_frame(s_mob, ui, dl, 390.0, 1400.0);
    sm_frame(s_mob, ui, dl, 390.0, 1400.0);

    // Mobile hides sidebar inline, shows mobile drawer button
    assert(!has_node_eid(ui, kui_settings_models::key(mob_shell, "side-pane")));
    assert(has_node_eid(ui, kui_settings_models::key(mob_shell, "mobile-open")));

    // Mobile stacks default chat trigger below row title & hides provider progress bar, region note, and key added date!
    let m_row = ui.bounds_of(kui_settings_models::key(mob_base, "row-default-chat"));
    let m_pick = ui.bounds_of(kui_settings_models::key(mob_base, "pick-chat"));
    assert(m_pick.origin.y > m_row.origin.y + 36.0);
    assert(!has_node_eid(ui, kui_settings_models::key(mob_base, "prov-meter-wrap-anthropic")));
    assert(!kui_ui::drawlist_has_text(dl, "Zero data retention, data stays in Frankfurt"));
    assert(!has_node_eid(ui, kui_settings_models::key(mob_base, "key-added-0")));

    // Mobile drawer opens settings sidebar and Escape closes it
    assert(kui_ui::click_eid(ui, kui_settings_models::key(mob_shell, "mobile-open")));
    sm_frame(s_mob, ui, dl, 390.0, 1400.0);
    kui_ui::advance_test_clock(0.35);
    sm_frame(s_mob, ui, dl, 390.0, 1400.0);
    assert(s_mob.shell.mobile_side_open);
    assert(kui_ui::drawlist_has_text(dl, "Personal"));
    kui_ui::press_key(ui, "Escape");
    sm_frame(s_mob, ui, dl, 390.0, 1400.0);
    assert(!s_mob.shell.mobile_side_open);

    // Mobile stacks toolbar, custom form, model rows, and key form without horizontal overflow
    s_mob.custom_form_open = true;
    s_mob.key_form_open = true;
    sm_frame(s_mob, ui, dl, 390.0, 2200.0);
    kui_ui::advance_test_clock(0.35);
    sm_frame(s_mob, ui, dl, 390.0, 2200.0);
    let m_cname = ui.bounds_of(kui_settings_models::key(mob_base, "custom-name-box"));
    let m_curl = ui.bounds_of(kui_settings_models::key(mob_base, "custom-url-box"));
    assert(m_curl.origin.y > m_cname.origin.y + 24.0);
    let m_kprov = ui.bounds_of(kui_settings_models::key(mob_base, "key-prov-trigger"));
    let m_ksec = ui.bounds_of(kui_settings_models::key(mob_base, "key-secret-box"));
    assert(m_ksec.origin.y > m_kprov.origin.y + 24.0);
    let m_def_card = ui.bounds_of(kui_settings_models::key(mob_base, "defaults-card"));
    assert(m_def_card.origin.x >= 0.0 && m_def_card.origin.x + m_def_card.size.width <= 390.0);

    // Container-measured narrow breakpoint: standalone inside 500px pane on 1280px desktop still stacks!
    var emb = kui_settings_models::new("sm-emb").standalone();
    let emb_base = kui_ui::eid_hash("sm-emb");
    for _ in 0..2 {
        ui.begin_frame(1280.0, 900.0);
        let emb_el = emb.render(ui);
        let root = kui_ui::div(ui).size_full().flex_row()
            .child(kui_ui::div(ui).w(500.0).h_full().flex_none().child(emb_el));
        kui_ui::finish_frame(ui, dl, root.idx);
        ui.clear_events();
    }
    assert(emb.page_width < 600.0);
    assert(!has_node_eid(ui, kui_settings_models::key(emb_base, "prov-meter-wrap-anthropic")));

    // Dark mode renders cleanly
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui);
    sm_frame(s, ui, dl, 1280.0, 900.0);
    assert(kui_ui::drawlist_has_text(dl, "How Auto works"));
    kui::reset_theme();
    kui::sync_theme_to_ui(ui);

    // Chinese localization
    ui.chinese = true;
    sm_frame(s, ui, dl, 1280.0, 900.0);
    assert(kui_ui::drawlist_has_text(dl, "模型"));
    assert(kui_ui::drawlist_has_text(dl, "默认设置"));
    assert(kui_ui::drawlist_has_text(dl, "欧盟托管"));
    assert(kui_ui::drawlist_has_text(dl, "自定义模型"));
    ui.chinese = false;

    // --- Session isolation across preview_slot 0 and preview_slot 1 ---
    var ui0 = kui_ui::Ui { .. };
    var ui1 = kui_ui::Ui { .. };
    kui::init(ui0);
    kui::init(ui1);
    ui0.preview_slot = 0;
    ui1.preview_slot = 1;

    demo_frame(ui0, dl, 1280.0, 900.0);
    demo_frame(ui1, dl, 1280.0, 900.0);

    // Mutate slot 0: open custom model form & filter to Image
    assert(kui_ui::click_eid(ui0, kui_settings_models::key(base, "btn-custom-model")));
    demo_frame(ui0, dl, 1280.0, 900.0);
    kui_ui::advance_test_clock(0.30);
    demo_frame(ui0, dl, 1280.0, 900.0);
    assert(kui_ui::drawlist_has_text(dl, "Add custom model"));

    // Slot 1 remains completely untouched
    demo_frame(ui1, dl, 1280.0, 900.0);
    assert(!kui_ui::drawlist_has_text(dl, "Add custom model"));
}
