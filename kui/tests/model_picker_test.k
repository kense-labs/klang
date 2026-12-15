// Comprehensive parity tests for KUI Pro `model-picker` (ModelPicker):
//   1. Port of Rust unit test 1: `effort_multipliers_scale_first_token_latency_and_price`
//      + ThinkingEffort (`next`, `prev`, `key`, `label` EN/ZH) & PickerModel (`new`, `with_metrics` clamping)
//   2. Port of Rust unit test 2: `default_models_include_major_providers_and_auto_router`
//      + dynamic model lists (3-model, 8-model) & Auto router detection by `id == "auto"` / `provider == "auto"` (NEVER fixed index 5)
//   3. Builders, getters, mutators & typed `ModelPickerEvent` sequence
//   4. Full keyboard navigation (`Return`, `Space`, `Down`, `Up`, `Home`, `End`, `Left`, `Right`, `Escape`) + focus ring & tab_index
//   5. Pointer interactions (trigger toggle, row hover & click, monochrome switches & rows, effort strip, zero 1-frame stale state, zero duplicate labels, separate "~")
//   6. Modes & Layout (`align: Start/End`, `side: Bottom/Top`, `demo_chrome: true/false`, `loading`, `empty` + CTA)
//   7. Motion primitives (`0.34s` spring bars, `0.24s` `pro_fold` effort, `0.28s` rolling latency/price, `0.20s/0.15s` menu presence, `pro_pill_indicator`, `pro_swap_label`, `pro_check_draw`) + reduced motion
//   8. Responsive layout (Desktop 1280, Mobile 390, Narrow container < 350), Light/Dark & ZH i18n, and `demo(ui)` `preview_slot` session isolation.

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.model_picker;

fn mp_frame(
    s: kui_model_picker::ModelPicker&,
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

fn mp_boxed_frame(
    s: kui_model_picker::ModelPicker&,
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
    let el = kui_model_picker::demo(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn has_node_eid(ui: const kui_ui::Ui&, id: u64) -> bool {
    var i: i64 = 0;
    while i < ui.nodes.len {
        if ui.nodes[i].eid == id { return true; }
        i += 1;
    }
    false
}

fn find_node_idx(ui: const kui_ui::Ui&, id: u64) -> i64 {
    var i: i64 = 0;
    while i < ui.nodes.len {
        if ui.nodes[i].eid == id { return i; }
        i += 1;
    }
    -1
}

fn count_drawlist_exact_text(dl: const kui_ui::DrawList&, exact: const u8[:]) -> i64 {
    var count: i64 = 0;
    var i: i64 = 0;
    while i < dl.texts.len {
        let cmd = dl.texts[i];
        if dl.text_slice(cmd) == exact { count += 1; }
        i += 1;
    }
    count
}

fn move_mouse(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
}

// 1. Direct port of Rust `effort_multipliers_scale_first_token_latency_and_price`
//    + ThinkingEffort helpers + PickerModel clamping
fn test_effort_multipliers_scale_first_token_latency_and_price() {
    let sonnet = kui_model_picker::PickerModelMetrics {
        speed: 4,
        quality: 4,
        cost: 3,
        latency_ms: 1000,
        price_per_m: 15.0,
    };

    let base_t, base_p = kui_model_picker::compute_effective_tray_stats(
        sonnet, false, kui_model_picker::ThinkingEffort.Medium, false,
    );
    assert(abs(base_t - 1.0) < 0.000001);
    assert(abs(base_p - 15.0) < 0.000001);

    let low_t, low_p = kui_model_picker::compute_effective_tray_stats(
        sonnet, true, kui_model_picker::ThinkingEffort.Low, false,
    );
    let med_t, med_p = kui_model_picker::compute_effective_tray_stats(
        sonnet, true, kui_model_picker::ThinkingEffort.Medium, false,
    );
    let high_t, high_p = kui_model_picker::compute_effective_tray_stats(
        sonnet, true, kui_model_picker::ThinkingEffort.High, true,
    );
    let web_only_t, web_only_p = kui_model_picker::compute_effective_tray_stats(
        sonnet, false, kui_model_picker::ThinkingEffort.Medium, true,
    );

    assert(abs(low_t - 1.6) < 0.000001);
    assert(abs(low_p - 17.25) < 0.000001);
    assert(abs(med_t - 2.5) < 0.000001);
    assert(abs(med_p - 20.25) < 0.000001);
    assert(abs(high_t - 4.35) < 0.000001);
    assert(abs(high_p - 24.0) < 0.000001);
    assert(high_p > base_p);
    assert(abs(web_only_t - 1.35) < 0.000001);
    assert(abs(web_only_p - 15.0) < 0.000001);

    // ThinkingEffort cycle & keys
    let low = kui_model_picker::ThinkingEffort.Low;
    let med = kui_model_picker::ThinkingEffort.Medium;
    let high = kui_model_picker::ThinkingEffort.High;
    assert(low.key() == "low");
    assert(med.key() == "medium");
    assert(high.key() == "high");
    assert(low.next() == med);
    assert(med.next() == high);
    assert(high.next() == low);
    assert(low.prev() == high);
    assert(med.prev() == low);
    assert(high.prev() == med);

    // PickerModel::new + with_metrics clamping (1..=5, price >= 0.0)
    let clamped = kui_model_picker::new("custom-1", "Custom 1", "openai", "Test")
        .with_metrics(0, 9, -4, -100, -5.0);
    assert(clamped.has_metrics);
    assert(clamped.metrics.speed == 1);
    assert(clamped.metrics.quality == 5);
    assert(clamped.metrics.cost == 1);
    assert(clamped.metrics.latency_ms == 0);
    assert(abs(clamped.metrics.price_per_m) < 0.000001);
}

// 2. Direct port of Rust `default_models_include_major_providers_and_auto_router`
//    + Auto router detection by id/provider across dynamic model lists (NEVER fixed index 5!)
fn test_default_models_and_dynamic_auto_router_detection() {
    let models = kui_model_picker::default_models();
    assert(models.len == 6);

    var has_claude = false;
    var has_openai = false;
    var has_gemini = false;
    var has_deepseek = false;
    var i: i64 = 0;
    while i < models.len {
        if models[i].provider == "claude" { has_claude = true; }
        if models[i].provider == "openai" { has_openai = true; }
        if models[i].provider == "gemini" { has_gemini = true; }
        if models[i].provider == "deepseek" { has_deepseek = true; }
        i += 1;
    }
    assert(has_claude && has_openai && has_gemini && has_deepseek);
    assert(!models[models.len - 1].has_metrics);
    assert(kui_model_picker::is_auto_model(models[5]));
    assert(!kui_model_picker::is_auto_model(models[1]));

    // Dynamic 3-model list with Auto at index 0 (NOT index 5!)
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    let short_list: kui_model_picker::PickerModel[3] = [
        kui_model_picker::picker_model_new("auto", "Auto Router", "kense", "Picks best model"),
        kui_model_picker::picker_model_new("smart-route", "Smart Route", "auto", "Dynamic provider"),
        kui_model_picker::picker_model_new("fast-1", "Fast One", "gemini", "Sub-second").with_metrics(5, 3, 1, 300, 1.5),
    ];
    assert(kui_model_picker::is_auto_model(short_list[0]));
    assert(kui_model_picker::is_auto_model(short_list[1]));
    assert(!kui_model_picker::is_auto_model(short_list[2]));

    var picker = kui_model_picker::new("mp-dyn-3").with_models(short_list);
    let m0, ok0 = picker.selected_model();
    assert(ok0 && m0.id == "auto");
    mp_frame(picker, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Auto Router"));
    assert(kui_ui::drawlist_has_text(dl, "Varies"));
    assert(kui_ui::drawlist_has_text(dl, "Routes automatically by prompt complexity"));

    // Dynamic 8-model list where index 5 is a REGULAR model (NOT Auto!) and index 7 is Auto
    let long_list: kui_model_picker::PickerModel[8] = [
        kui_model_picker::picker_model_new("m0", "Model 0", "claude", "D0").with_metrics(2, 5, 5, 2000, 20.0),
        kui_model_picker::picker_model_new("m1", "Model 1", "openai", "D1").with_metrics(3, 4, 4, 1200, 14.0),
        kui_model_picker::picker_model_new("m2", "Model 2", "gemini", "D2").with_metrics(5, 4, 2, 500, 6.0),
        kui_model_picker::picker_model_new("m3", "Model 3", "deepseek", "D3").with_metrics(3, 4, 1, 700, 2.0),
        kui_model_picker::picker_model_new("m4", "Model 4", "slack", "Slack artwork").with_metrics(4, 3, 2, 600, 4.0),
        kui_model_picker::picker_model_new("m5-regular", "Model 5 Regular", "gmail", "Not auto").with_metrics(4, 4, 3, 800, 11.0),
        kui_model_picker::picker_model_new("m6", "Model 6", "unknown-co", "Fallback tile").with_metrics(5, 3, 1, 400, 3.0),
        kui_model_picker::picker_model_new("auto", "Auto Final", "kense", "Auto at idx 7"),
    ];
    assert(!kui_model_picker::is_auto_model(long_list[5]));
    assert(kui_model_picker::is_auto_model(long_list[7]));

    var picker8 = kui_model_picker::new("mp-dyn-8").with_models(long_list).with_value("m5-regular");
    let m5, ok5 = picker8.selected_model();
    assert(ok5 && m5.id == "m5-regular");
    mp_frame(picker8, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Model 5 Regular"));
    assert(kui_ui::drawlist_has_text(dl, "0.8s"));
    assert(kui_ui::drawlist_has_text(dl, "$11/1M"));
    assert(has_node_eid(ui, kui_model_picker::opt_eid(kui_ui::eid_hash("mp-dyn-8"), 7)));
}

// 3. Full API builders, getters, domain mutators, and exact ModelPickerEvent emissions
fn test_public_api_builders_mutators_and_events() {
    var picker = kui_model_picker::new("mp-api")
        .with_value("gpt-5")
        .with_thinking(true)
        .with_effort(kui_model_picker::ThinkingEffort.High)
        .with_web_search(true)
        .with_open(false)
        .with_align(kui_model_picker::ModelMenuAlign.End)
        .with_side(kui_model_picker::ModelMenuSide.Top)
        .with_demo_chrome(false);

    let sm, ok = picker.selected_model();
    assert(ok && sm.id == "gpt-5" && sm.name == "GPT-5");
    assert(picker.is_thinking());
    assert(picker.effort() == kui_model_picker::ThinkingEffort.High);
    assert(picker.is_web_search());
    assert(!picker.is_open());
    assert(picker.align == kui_model_picker::ModelMenuAlign.End);
    assert(picker.side == kui_model_picker::ModelMenuSide.Top);
    assert(!picker.demo_chrome);
    assert(picker.events().len == 0);

    picker.toggle_open();
    assert(picker.is_open());

    picker.select_index(3, true); // Gemini 2.5 Pro + close menu
    let sm2, ok2 = picker.selected_model();
    assert(ok2 && sm2.id == "gemini-2.5-pro");
    assert(!picker.is_open());

    picker.toggle_thinking();
    assert(!picker.is_thinking());

    picker.set_effort(kui_model_picker::ThinkingEffort.Low);
    assert(picker.effort() == kui_model_picker::ThinkingEffort.Low);
    // Duplicate set_effort emits no extra event
    picker.set_effort(kui_model_picker::ThinkingEffort.Low);

    picker.toggle_web_search();
    assert(!picker.is_web_search());

    let evs = picker.events();
    assert(evs.len == 6);
    let c0 = match evs[0] { OpenChanged ev => ev.open == true, _ => false };
    let c1 = match evs[1] { ModelChanged ev => ev.model_id == "gemini-2.5-pro", _ => false };
    let c2 = match evs[2] { OpenChanged ev => ev.open == false, _ => false };
    let c3 = match evs[3] { ThinkingChanged ev => ev.thinking == false, _ => false };
    let c4 = match evs[4] { EffortChanged ev => ev.effort == kui_model_picker::ThinkingEffort.Low, _ => false };
    let c5 = match evs[5] { WebSearchChanged ev => ev.web_search == false, _ => false };
    assert(c0 && c1 && c2 && c3 && c4 && c5);
}

// 4. Full Keyboard Navigation (Return/Space/Down/Up/Home/End/Left/Right/Escape) + Focus Ring & tab_index
fn test_full_keyboard_navigation_and_focus() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var picker = kui_model_picker::new("mp-kbd").with_open(false);
    let base = kui_ui::eid_hash("mp-kbd");
    let trig_eid = kui_model_picker::eid_key(base, "mdp-trigger");

    mp_frame(picker, ui, dl);
    assert(!picker.is_open());
    // Verify tab_index(0) + focus_ring on root & trigger
    let root_idx = find_node_idx(ui, base);
    let trig_idx = find_node_idx(ui, trig_eid);
    assert(root_idx >= 0 && ui.nodes[root_idx].style.tab_index == 0 && ui.nodes[root_idx].style.has_focus_ring);
    assert(trig_idx >= 0 && ui.nodes[trig_idx].style.tab_index == 0 && ui.nodes[trig_idx].style.has_focus_ring);

    // Closed + "Return" on focused trigger opens menu ONCE (no double-toggle!)
    ui.set_focus(trig_eid, true);
    kui_ui::press_key(ui, "Return");
    mp_frame(picker, ui, dl);
    assert(picker.is_open());

    // Open + "Escape" closes menu
    kui_ui::press_key(ui, "Escape");
    mp_frame(picker, ui, dl);
    assert(!picker.is_open());
    assert(!picker.pointing);

    // Closed + "Space" opens menu
    ui.set_focus(base, true);
    kui_ui::press_key(ui, "Space");
    mp_frame(picker, ui, dl);
    assert(picker.is_open());

    // Close again, then closed + "Down" opens menu
    kui_ui::press_key(ui, "Escape");
    mp_frame(picker, ui, dl);
    assert(!picker.is_open());

    kui_ui::press_key(ui, "Down");
    mp_frame(picker, ui, dl);
    assert(picker.is_open());
    assert(picker.inspected_idx == 1); // Claude Sonnet 4.5
    // Advance clock past 0.20s menu entrance fade so menu content paints at full opacity
    kui_ui::advance_test_clock(0.30);
    mp_frame(picker, ui, dl);

    // Verify model row nodes have tab_index(0) and focus_ring
    let opt0_idx = find_node_idx(ui, kui_model_picker::opt_eid(base, 0));
    assert(opt0_idx >= 0 && ui.nodes[opt0_idx].style.tab_index == 0 && ui.nodes[opt0_idx].style.has_focus_ring);

    // "Down" moves inspected_idx 1 -> 2 (GPT-5) and updates footer stats on SAME frame!
    kui_ui::press_key(ui, "Down");
    mp_frame(picker, ui, dl);
    assert(picker.pointing);
    assert(picker.inspected_idx == 2);
    assert(picker.selected_idx == 1);
    kui_ui::advance_test_clock(0.35);
    mp_frame(picker, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "1.1s"));
    assert(kui_ui::drawlist_has_text(dl, "$18/1M"));

    // "End" jumps to last model (Auto at idx 5) -> footer immediately shows Auto caption on SAME frame!
    kui_ui::press_key(ui, "End");
    mp_frame(picker, ui, dl);
    assert(picker.inspected_idx == 5);
    assert(kui_ui::drawlist_has_text(dl, "Routes automatically by prompt complexity"));

    // "Down" wraps from 5 -> 0 (Claude Opus 4.5)
    kui_ui::press_key(ui, "Down");
    mp_frame(picker, ui, dl);
    assert(picker.inspected_idx == 0);

    // "Up" wraps from 0 -> 5 (Auto)
    kui_ui::press_key(ui, "Up");
    mp_frame(picker, ui, dl);
    assert(picker.inspected_idx == 5);

    // "Home" jumps to 0 (Claude Opus 4.5)
    kui_ui::press_key(ui, "Home");
    mp_frame(picker, ui, dl);
    assert(picker.inspected_idx == 0);

    // "Return" selects inspected model (index 0: claude-opus) without closing menu
    picker.clear_events();
    kui_ui::press_key(ui, "Return");
    mp_frame(picker, ui, dl);
    assert(picker.selected_idx == 0);
    assert(picker.is_open());
    let sm_op, ok_op = picker.selected_model();
    assert(ok_op && sm_op.id == "claude-opus");
    assert(picker.events().len == 1);
    let got_opus = match picker.events()[0] { ModelChanged ev => ev.model_id == "claude-opus", _ => false };
    assert(got_opus);

    // "Space" also selects inspected model after "Down" -> index 1
    kui_ui::press_key(ui, "Down");
    mp_frame(picker, ui, dl);
    assert(picker.inspected_idx == 1);
    kui_ui::press_key(ui, "Space");
    mp_frame(picker, ui, dl);
    assert(picker.selected_idx == 1);

    // "Left"/"Right" do NOTHING while Extended thinking is OFF
    assert(!picker.is_thinking());
    assert(picker.effort() == kui_model_picker::ThinkingEffort.Medium);
    kui_ui::press_key(ui, "Right");
    mp_frame(picker, ui, dl);
    assert(picker.effort() == kui_model_picker::ThinkingEffort.Medium);
    kui_ui::press_key(ui, "Left");
    mp_frame(picker, ui, dl);
    assert(picker.effort() == kui_model_picker::ThinkingEffort.Medium);

    // Enable thinking -> "Right" cycles Medium -> High -> Low, "Left" cycles Low -> High -> Medium
    picker.toggle_thinking();
    picker.clear_events();
    mp_frame(picker, ui, dl);

    kui_ui::press_key(ui, "Right");
    mp_frame(picker, ui, dl);
    assert(picker.effort() == kui_model_picker::ThinkingEffort.High);

    kui_ui::press_key(ui, "Right");
    mp_frame(picker, ui, dl);
    assert(picker.effort() == kui_model_picker::ThinkingEffort.Low);

    kui_ui::press_key(ui, "Left");
    mp_frame(picker, ui, dl);
    assert(picker.effort() == kui_model_picker::ThinkingEffort.High);

    kui_ui::press_key(ui, "Left");
    mp_frame(picker, ui, dl);
    assert(picker.effort() == kui_model_picker::ThinkingEffort.Medium);
    assert(picker.events().len == 4);

    // Trigger focused + "Down" moves into model rows, then "Return" selects that model (not close!)
    ui.set_focus(trig_eid, true);
    kui_ui::press_key(ui, "Down");
    mp_frame(picker, ui, dl);
    assert(picker.inspected_idx == 2);
    kui_ui::press_key(ui, "Return");
    mp_frame(picker, ui, dl);
    assert(picker.is_open());
    assert(picker.selected_idx == 2);
}

// 5. Pointer Interactions, Zero 1-Frame Stale State, Monochrome Switches Aria & Separate "~"
fn test_pointer_interactions_switches_and_visual_details() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var picker = kui_model_picker::new("mp-ptr");
    let base = kui_ui::eid_hash("mp-ptr");
    let trig_eid = kui_model_picker::eid_key(base, "mdp-trigger");
    let opt2_eid = kui_model_picker::opt_eid(base, 2); // GPT-5
    let think_row_eid = kui_model_picker::eid_key(base, "row-thinking");
    let web_row_eid = kui_model_picker::eid_key(base, "row-web-search");
    let think_sw_eid = kui_model_picker::switch_eid_for("mp-ptr", "sw-thinking");
    let web_sw_eid = kui_model_picker::switch_eid_for("mp-ptr", "sw-web");

    // Settle layout bounds
    mp_frame(picker, ui, dl);
    mp_frame(picker, ui, dl);

    // Verify separate "~" text node next to bold latency ("0.9s") and ZERO duplicate switch labels!
    assert(count_drawlist_exact_text(dl, "~") == 1);
    assert(count_drawlist_exact_text(dl, "0.9s") == 1);
    assert(count_drawlist_exact_text(dl, "$15/1M") == 1);
    assert(count_drawlist_exact_text(dl, "Extended thinking") == 1);
    assert(count_drawlist_exact_text(dl, "Web search") == 1);

    // Verify Switch roles & aria labels
    let tsw_idx = find_node_idx(ui, think_sw_eid);
    let wsw_idx = find_node_idx(ui, web_sw_eid);
    assert(tsw_idx >= 0 && ui.nodes[tsw_idx].style.role == kgpui::Role.Switch);
    assert(ui.node_str(ui.nodes[tsw_idx].aria_offset, ui.nodes[tsw_idx].aria_len) == "Extended thinking");
    assert(wsw_idx >= 0 && ui.nodes[wsw_idx].style.role == kgpui::Role.Switch);
    assert(ui.node_str(ui.nodes[wsw_idx].aria_offset, ui.nodes[wsw_idx].aria_len) == "Web search");

    // Hover GPT-5 row -> updates inspected_idx & footer stats on the VERY SAME frame
    assert(kui_ui::hover_eid(ui, opt2_eid));
    mp_frame(picker, ui, dl);
    assert(picker.pointing);
    assert(picker.inspected_idx == 2);
    assert(kui_ui::drawlist_has_text(dl, "1.1s"));
    assert(kui_ui::drawlist_has_text(dl, "$18/1M"));

    // Move mouse away -> clears pointing
    move_mouse(ui, 4.0, 4.0);
    mp_frame(picker, ui, dl);
    assert(!picker.pointing);

    // Click GPT-5 row -> selects GPT-5 immediately on the same frame
    assert(kui_ui::click_eid(ui, opt2_eid));
    mp_frame(picker, ui, dl);
    assert(picker.selected_idx == 2);
    let sm, ok = picker.selected_model();
    assert(ok && sm.id == "gpt-5");

    // Click Extended thinking switch directly -> toggles ON without double-toggle, unfolds Effort on SAME frame!
    assert(kui_ui::click_eid(ui, think_sw_eid));
    mp_frame(picker, ui, dl);
    assert(picker.is_thinking());
    assert(has_node_eid(ui, kui_model_picker::effort_eid(base, kui_model_picker::ThinkingEffort.High)));
    // GPT-5: 1.05s * 2.5 = 2.625 -> "2.6s", $18 * 1.35 = $24.3 -> "$24/1M"
    assert(kui_ui::drawlist_has_text(dl, "2.6s"));
    assert(kui_ui::drawlist_has_text(dl, "$24/1M"));

    // Click High effort button -> updates effort & stats on SAME frame!
    // GPT-5 High: 1.05 * 4.0 = 4.2s, $18 * 1.60 = $28.8 -> "$29/1M"
    assert(kui_ui::click_eid(ui, kui_model_picker::effort_eid(base, kui_model_picker::ThinkingEffort.High)));
    mp_frame(picker, ui, dl);
    assert(picker.effort() == kui_model_picker::ThinkingEffort.High);
    assert(kui_ui::drawlist_has_text(dl, "4.2s"));
    assert(kui_ui::drawlist_has_text(dl, "$29/1M"));

    // Click Web search switch directly -> +0.35s -> 4.55 -> "4.6s" on SAME frame!
    assert(kui_ui::click_eid(ui, web_sw_eid));
    mp_frame(picker, ui, dl);
    assert(picker.is_web_search());
    assert(kui_ui::drawlist_has_text(dl, "4.6s"));

    // Click Web search ROW -> toggles OFF cleanly
    assert(kui_ui::click_eid(ui, web_row_eid));
    mp_frame(picker, ui, dl);
    assert(!picker.is_web_search());

    // Click Extended thinking ROW -> toggles OFF cleanly & collapses Effort
    assert(kui_ui::click_eid(ui, think_row_eid));
    mp_frame(picker, ui, dl);
    assert(!picker.is_thinking());
    assert(!has_node_eid(ui, kui_model_picker::effort_eid(base, kui_model_picker::ThinkingEffort.High)));

    // Click trigger -> closes menu on SAME frame
    assert(kui_ui::click_eid(ui, trig_eid));
    mp_frame(picker, ui, dl);
    assert(!picker.is_open());
    assert(!has_node_eid(ui, kui_model_picker::eid_key(base, "mdp-menu-card")));
}

// 6. Alignment (`Start`/`End`), Placement (`Bottom`/`Top`), `demo_chrome: false`, `loading`, and `empty` + CTA
fn test_align_side_demo_chrome_loading_and_empty() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    // 6a. demo_chrome: false + align Start vs End
    var p_start = kui_model_picker::new("mp-align-s")
        .with_demo_chrome(false)
        .with_align(kui_model_picker::ModelMenuAlign.Start)
        .with_side(kui_model_picker::ModelMenuSide.Bottom);
    let bs = kui_ui::eid_hash("mp-align-s");
    mp_frame(p_start, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "Ask anything"));
    let ts_b = ui.bounds_of(kui_model_picker::eid_key(bs, "mdp-trigger"));
    let ms_b = ui.bounds_of(kui_model_picker::eid_key(bs, "mdp-menu-card"));
    assert(abs(ts_b.origin.x - ms_b.origin.x) < 1.5);
    assert(ts_b.origin.y + ts_b.size.height < ms_b.origin.y); // Bottom placement

    var p_end = kui_model_picker::new("mp-align-e")
        .with_demo_chrome(false)
        .with_align(kui_model_picker::ModelMenuAlign.End)
        .with_side(kui_model_picker::ModelMenuSide.Top);
    let be = kui_ui::eid_hash("mp-align-e");
    mp_frame(p_end, ui, dl);
    let te_b = ui.bounds_of(kui_model_picker::eid_key(be, "mdp-trigger"));
    let me_b = ui.bounds_of(kui_model_picker::eid_key(be, "mdp-menu-card"));
    let te_right = te_b.origin.x + te_b.size.width;
    let me_right = me_b.origin.x + me_b.size.width;
    assert(abs(te_right - me_right) < 1.5); // End-aligned flush with menu right edge!
    assert(me_b.origin.y + me_b.size.height < te_b.origin.y); // Top placement: menu above trigger!

    // 6b. Loading state (360px skeleton card, busy=true, no model rows)
    var p_load = kui_model_picker::new("mp-load").with_loading(true);
    let bl = kui_ui::eid_hash("mp-load");
    mp_frame(p_load, ui, dl);
    let load_card_b = ui.bounds_of(kui_model_picker::eid_key(bl, "loading-card"));
    assert(load_card_b.size.width > 300.0 && load_card_b.size.width <= 361.0);
    let load_root_idx = find_node_idx(ui, bl);
    assert(load_root_idx >= 0 && ui.nodes[load_root_idx].style.busy);
    assert(!has_node_eid(ui, kui_model_picker::opt_eid(bl, 0)));

    // 6c. Empty state + "Load default models" CTA restores interactive picker
    var p_empty = kui_model_picker::new("mp-empty").with_empty(true);
    let bemp = kui_ui::eid_hash("mp-empty");
    mp_frame(p_empty, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "No models configured"));
    assert(kui_ui::drawlist_has_text(dl, "Load default models"));
    let restore_eid = kui_model_picker::eid_key(bemp, "restore-models");
    assert(has_node_eid(ui, restore_eid));

    assert(kui_ui::click_eid(ui, restore_eid));
    mp_frame(p_empty, ui, dl);
    assert(!p_empty.empty);
    assert(has_node_eid(ui, kui_model_picker::eid_key(bemp, "mdp-menu-card")));
    assert(kui_ui::drawlist_has_text(dl, "Claude Sonnet 4.5"));
}

// 7. Motion Primitives (`0.34s` spring bars, `pro_fold`, `pro_rolling_value`, menu presence) + Reduced Motion
fn test_motion_primitives_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var picker = kui_model_picker::new("mp-mot");
    let base = kui_ui::eid_hash("mp-mot");
    mp_frame(picker, ui, dl);
    kui_ui::advance_test_clock(0.02);
    mp_frame(picker, ui, dl);

    // 7a. Inspect Opus (index 0) -> 0.34s spring bar animates & rolling latency/price rolls mid-flight!
    kui_ui::press_key(ui, "Up");
    mp_frame(picker, ui, dl);
    assert(picker.inspected_idx == 0); // Opus: 2.1s, $25/1M, speed 2/5 = 0.40

    kui_ui::advance_test_clock(0.10);
    mp_frame(picker, ui, dl);
    assert(ui.needs_redraw);
    let sp0_st .= ui.state_of(kui_model_picker::eid_key(base, "bar-sp-0"));
    let sp0_v, sp0_moving = sp0_st.primary_slide.value(false);
    // Resting Opus speed = (2/5)*0.42 = 0.168, lit target = 0.40 -> strictly mid-flight at 0.10s!
    assert(sp0_moving);
    assert(sp0_v > 0.17 && sp0_v < 0.39);

    // Rolling latency element has non-zero vertical roll offset during 0.28s window
    let roll_idx = find_node_idx(ui, kui_model_picker::eid_key(base, "roll-ttft-el"));
    assert(roll_idx >= 0 && abs(ui.nodes[roll_idx].style.inset_top) > 0.05);

    // After 0.55s, both bars and rolling numbers settle
    kui_ui::advance_test_clock(0.55);
    mp_frame(picker, ui, dl);
    let sp0_settled, _ = ui.state_of(kui_model_picker::eid_key(base, "bar-sp-0")).primary_slide.value(false);
    assert(abs(sp0_settled - 0.40) < 0.02);
    let roll_idx2 = find_node_idx(ui, kui_model_picker::eid_key(base, "roll-ttft-el"));
    assert(roll_idx2 >= 0 && abs(ui.nodes[roll_idx2].style.inset_top) < 0.01);
    assert(kui_ui::drawlist_has_text(dl, "2.1s"));
    assert(kui_ui::drawlist_has_text(dl, "$25/1M"));

    // Select Opus (index 0) -> pro_check_draw and pro_swap_label both animate cleanly
    kui_ui::press_key(ui, "Return");
    mp_frame(picker, ui, dl);
    kui_ui::advance_test_clock(0.08);
    mp_frame(picker, ui, dl);
    let chk0_mid = kui::pro_phase(ui, kui_model_picker::eid_key(base, "mdp-chk-0"), true, 0.25, 0.25);
    assert(chk0_mid > 0.05 && chk0_mid < 0.98);
    let swap_st .= ui.state_of(kui_model_picker::eid_key(base, "trigger-name-lbl"));
    let _, swap_moving = swap_st.clock.time(0.18, false);
    assert(swap_moving);

    // Move back to Sonnet (index 1) -> rows pro_pill_indicator animates vertically
    kui_ui::press_key(ui, "Down");
    mp_frame(picker, ui, dl);
    kui_ui::advance_test_clock(0.06);
    mp_frame(picker, ui, dl);
    let pill_y_st .= ui.state_of(kui_ui::eid_child(kui_model_picker::eid_key(base, "mdp-rows-surface"), "pill-y"));
    let _, py_ma = pill_y_st.primary_slide.value(false);
    let _, py_mb = pill_y_st.secondary_slide.value(false);
    assert(py_ma || py_mb);

    // 7b. Toggle thinking ON -> pro_fold animates Effort section smoothly over 0.24s
    //     AND Sonnet quality bar gets +0.12 thinking bonus (4/5 = 0.80 -> 0.92)!
    picker.toggle_thinking();
    mp_frame(picker, ui, dl);
    kui_ui::advance_test_clock(0.08);
    mp_frame(picker, ui, dl);
    let fold_phase = kui::pro_phase(ui, kui_model_picker::eid_key(base, "effort-fold-phase"), true, 0.24, 0.24);
    assert(fold_phase > 0.05 && fold_phase < 0.95);
    assert(has_node_eid(ui, kui_model_picker::eid_key(base, "effort-fold")));

    kui_ui::advance_test_clock(0.55);
    mp_frame(picker, ui, dl);
    let fold_settled = kui::pro_phase(ui, kui_model_picker::eid_key(base, "effort-fold-phase"), true, 0.24, 0.24);
    assert(fold_settled > 0.99);
    let ql1_boost, _ = ui.state_of(kui_model_picker::eid_key(base, "bar-ql-1")).primary_slide.value(false);
    assert(abs(ql1_boost - 0.92) < 0.02);

    // Cycle Effort with Right arrow -> effort strip pro_pill_indicator slides horizontally!
    mp_frame(picker, ui, dl);
    kui_ui::press_key(ui, "Right");
    mp_frame(picker, ui, dl);
    kui_ui::advance_test_clock(0.05);
    mp_frame(picker, ui, dl);
    let eff_pill_x .= ui.state_of(kui_ui::eid_child(kui_model_picker::eid_key(base, "eff-strip"), "pill-x"));
    let _, ex_ma = eff_pill_x.primary_slide.value(false);
    let _, ex_mb = eff_pill_x.secondary_slide.value(false);
    assert(ex_ma || ex_mb);

    // 7c. Close menu -> popover presence animates exit (0.15s) before unmounting
    kui_ui::press_key(ui, "Escape");
    mp_frame(picker, ui, dl);
    assert(!picker.is_open());
    kui_ui::advance_test_clock(0.05);
    mp_frame(picker, ui, dl);
    // Still mounted mid-exit with partial opacity and downward settle offset
    let wrap_idx = find_node_idx(ui, kui_model_picker::eid_key(base, "mdp-menu-wrap"));
    assert(wrap_idx >= 0);
    assert(ui.nodes[wrap_idx].style.opacity > 0.02 && ui.nodes[wrap_idx].style.opacity < 0.98);
    assert(ui.nodes[wrap_idx].style.inset_top > 0.1);

    // After exit settles, menu unmounts cleanly
    kui_ui::advance_test_clock(0.40);
    mp_frame(picker, ui, dl);
    assert(!has_node_eid(ui, kui_model_picker::eid_key(base, "mdp-menu-wrap")));

    // 7d. Reduced motion snaps menu presence, bars, fold, and rolling numbers immediately
    ui.reduced_motion = true;
    picker.toggle_open();
    mp_frame(picker, ui, dl);
    let wrap_rm = find_node_idx(ui, kui_model_picker::eid_key(base, "mdp-menu-wrap"));
    assert(wrap_rm >= 0 && ui.nodes[wrap_rm].style.opacity > 0.99 && abs(ui.nodes[wrap_rm].style.inset_top) < 0.01);

    picker.toggle_thinking(); // OFF -> snaps immediately, unmounts effort fold
    mp_frame(picker, ui, dl);
    assert(!has_node_eid(ui, kui_model_picker::eid_key(base, "effort-fold")));

    kui_ui::press_key(ui, "Down"); // switch inspected -> snaps rolling number immediately (dy == 0)
    mp_frame(picker, ui, dl);
    let roll_rm = find_node_idx(ui, kui_model_picker::eid_key(base, "roll-ttft-el"));
    assert(roll_rm >= 0 && abs(ui.nodes[roll_rm].style.inset_top) < 0.01);
}

// 8. Responsive Breakpoints (Desktop 1280, Mobile 390, Narrow < 350), Light/ZH & Demo Session Isolation
fn test_responsive_layout_i18n_and_demo_isolation() {
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    // 8a. Desktop 1280x760: max_w == 376, outer p == 20, columns & keycaps visible
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var picker = kui_model_picker::new("mp-resp");
    let base = kui_ui::eid_hash("mp-resp");
    mp_frame(picker, ui, dl, 1280.0, 760.0);
    mp_frame(picker, ui, dl, 1280.0, 760.0);
    let menu_desk = ui.bounds_of(kui_model_picker::eid_key(base, "mdp-menu-card"));
    assert(abs(menu_desk.size.width - 376.0) < 1.5);
    assert(kui_ui::drawlist_has_text(dl, "SPEED"));
    assert(kui_ui::drawlist_has_text(dl, "QUALITY"));
    assert(kui_ui::drawlist_has_text(dl, "COST"));
    assert(has_node_eid(ui, kui_model_picker::eid_key(base, "keycap-hints")));

    // 8b. Mobile 390x844: fits within viewport without horizontal overflow, columns still visible (>= 350px)
    mp_frame(picker, ui, dl, 390.0, 844.0);
    mp_frame(picker, ui, dl, 390.0, 844.0);
    let menu_mob = ui.bounds_of(kui_model_picker::eid_key(base, "mdp-menu-card"));
    assert(menu_mob.size.width > 300.0 && menu_mob.size.width <= 390.0);
    assert(menu_mob.origin.x >= 0.0 && menu_mob.origin.x + menu_mob.size.width <= 390.5);
    assert(kui_ui::drawlist_has_text(dl, "SPEED"));
    assert(has_node_eid(ui, kui_model_picker::eid_key(base, "keycap-hints")));

    // 8c. Narrow container (320px < 350px) inside a 1280px viewport: measured_width triggers narrow mode!
    var picker_n = kui_model_picker::new("mp-narrow").with_thinking(true);
    let bn = kui_ui::eid_hash("mp-narrow");
    mp_boxed_frame(picker_n, ui, dl, 320.0, 1280.0, 760.0);
    mp_boxed_frame(picker_n, ui, dl, 320.0, 1280.0, 760.0);
    assert(picker_n.measured_width < 350.0);
    let n_root_idx = find_node_idx(ui, bn);
    assert(n_root_idx >= 0 && abs(ui.nodes[n_root_idx].style.padding.left - 12.0) < 0.5);
    assert(!kui_ui::drawlist_has_text(dl, "SPEED"));
    assert(!has_node_eid(ui, kui_model_picker::eid_key(bn, "keycap-hints")));
    let menu_n = ui.bounds_of(kui_model_picker::eid_key(bn, "mdp-menu-card"));
    assert(menu_n.size.width <= 320.5);

    // 8d. Dark mode + Light mode + Chinese i18n
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui);
    ui.reduced_motion = true;
    mp_frame(picker, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Claude Sonnet 4.5"));

    kui::theme_global_mut().set_mode(kui::ThemeMode.Light);
    kui::sync_theme_to_ui(ui);
    ui.reduced_motion = true;
    ui.chinese = true;
    mp_frame(picker, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "模型"));
    assert(kui_ui::drawlist_has_text(dl, "深度思考"));
    assert(kui_ui::drawlist_has_text(dl, "联网搜索"));
    kui::reset_theme();

    // 8e. Session-isolated demo(ui) across preview_slots AND fresh replay
    var ui_a = kui_ui::Ui { .. };
    var dl_a = kui_ui::DrawList { .. };
    kui::init(ui_a);
    ui_a.preview_slot = 0;
    ui_a.reduced_motion = true;

    var ui_b = kui_ui::Ui { .. };
    var dl_b = kui_ui::DrawList { .. };
    kui::init(ui_b);
    ui_b.preview_slot = 1;
    ui_b.reduced_motion = true;

    demo_frame(ui_a, dl_a);
    demo_frame(ui_b, dl_b);

    // Mutate slot 0: select GPT-5 and turn on Extended thinking
    let demo_base = kui_ui::eid_hash("model-picker");
    assert(kui_ui::click_eid(ui_a, kui_model_picker::opt_eid(demo_base, 2)));
    demo_frame(ui_a, dl_a);
    assert(kui_ui::click_eid(ui_a, kui_model_picker::eid_key(demo_base, "row-thinking")));
    demo_frame(ui_a, dl_a);
    assert(kui_ui::drawlist_has_text(dl_a, "Effort"));

    // Slot 1 MUST remain completely unaffected (still Claude Sonnet 4.5, thinking OFF)
    demo_frame(ui_b, dl_b);
    assert(!kui_ui::drawlist_has_text(dl_b, "Effort"));
    assert(kui_ui::drawlist_has_text(dl_b, "0.9s"));
    assert(kui_ui::drawlist_has_text(dl_b, "$15/1M"));

    // Fresh Ui on slot 0 MUST reinitialize via begin_demo (no leaked state from ui_a!)
    var ui_fresh = kui_ui::Ui { .. };
    var dl_fresh = kui_ui::DrawList { .. };
    kui::init(ui_fresh);
    ui_fresh.preview_slot = 0;
    ui_fresh.reduced_motion = true;
    demo_frame(ui_fresh, dl_fresh);
    assert(!kui_ui::drawlist_has_text(dl_fresh, "Effort"));
    assert(kui_ui::drawlist_has_text(dl_fresh, "0.9s"));
    assert(kui_ui::drawlist_has_text(dl_fresh, "$15/1M"));
}
