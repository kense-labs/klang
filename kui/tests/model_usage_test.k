// Comprehensive parity tests for KUI Pro `model-usage` (ModelUsage):
//   1. Port of Rust test 1: `short_formatter_handles_tokens_cost_and_requests` + `format_compact_clean` + `nice_company_ceiling`
//   2. Port of Rust test 2: `task_shares_filter_dynamically_by_hovered_provider`
//   3. Port of Rust test 3: `provider_columns_morph_heights_and_spotlight_smoothly` + staggered mount rise, segment springs & gliding tooltip
//   4. Full public API builders, getters, custom companies/models/metrics/tasks, `<1%` tooltip share, zero-usage overlay, typed events
//   5. Dark-mode segment tint verification (secondary segments mix toward dark `card_bg` #1c1c1e, NEVER white; exact `#242427` dark `pop_bg`; zero height overflow)
//   6. Pointer hover/click, metric tab switching (`pro_pill_indicator`), and native keyboard navigation (`Left`/`Right`/`Home`/`End`/`Escape`)
//   7. Loading skeleton, empty card state, and reduced-motion (`ui.reduced_motion` + `kui::disabled_motion()`)
//   8. Responsive layout (Desktop 1280x760 & Mobile 390x844), Light/Dark & ZH i18n, and `demo(ui)` session isolation.

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.model_usage;

fn mu_frame(
    s: kui_model_usage::ModelUsage&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = s.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_center().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn mu_stage_frame(
    s: kui_model_usage::ModelUsage&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32,
    h: f32,
    pad_x: f32,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = s.render(ui);
    let root = kui_ui::div(ui).size_full().px_pad(pad_x).flex_col().items_center().child(el);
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
    let el = kui_model_usage::demo(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_center().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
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

fn hover_eid(ui: kui_ui::Ui&, id: u64) {
    let b = ui.bounds_of(id);
    assert(b.size.width > 0.5 && b.size.height > 0.5);
    let cx = b.origin.x + b.size.width * 0.5;
    let cy = b.origin.y + b.size.height * 0.5;
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: cx, y: cy, .. }, "");
}

fn move_mouse(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
}

fn press_key(ui: kui_ui::Ui&, name: const u8[:]) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, .. }, name);
}

fn rgb_luma(c: kgpui::Hsla) -> f32 {
    let ch = kui_ui::to_rgba(c);
    0.299 * ch.r + 0.587 * ch.g + 0.114 * ch.b
}

// 1. Direct port of Rust test 1: `short_formatter_handles_tokens_cost_and_requests`
fn test_short_formatter_handles_tokens_cost_and_requests() {
    // Exact Rust test assertions
    assert(kui_model_usage::format_usage_short(9760000.0, kui_model_usage::UsageMetric.Tokens) == "9.76M");
    assert(kui_model_usage::format_usage_short(68.4, kui_model_usage::UsageMetric.Cost) == "$68.40");
    assert(kui_model_usage::format_usage_short(0.0, kui_model_usage::UsageMetric.Cost) == "$0");

    // Additional scale & edge coverage matching Rust implementation
    assert(kui_model_usage::format_usage_short(0.0, kui_model_usage::UsageMetric.Tokens) == "0");
    assert(kui_model_usage::format_usage_short(-12.5, kui_model_usage::UsageMetric.Cost) == "$0");
    assert(kui_model_usage::format_usage_short(40.0, kui_model_usage::UsageMetric.Cost) == "$40");
    assert(kui_model_usage::format_usage_short(1500.0, kui_model_usage::UsageMetric.Cost) == "$1.5k");
    assert(kui_model_usage::format_usage_short(2000.0, kui_model_usage::UsageMetric.Cost) == "$2k");
    assert(kui_model_usage::format_usage_short(3910.0, kui_model_usage::UsageMetric.Requests) == "3.91k");
    assert(kui_model_usage::format_usage_short(125400.0, kui_model_usage::UsageMetric.Requests) == "125k");
    assert(kui_model_usage::format_usage_short(5000000.0, kui_model_usage::UsageMetric.Tokens) == "5M");
    assert(kui_model_usage::format_usage_short(2450000000.0, kui_model_usage::UsageMetric.Tokens) == "2.45B");
    assert(kui_model_usage::format_usage_short(1250000000000.0, kui_model_usage::UsageMetric.Cost) == "$1.25T");
    assert(kui_model_usage::format_usage_short(550.0, kui_model_usage::UsageMetric.Requests) == "550");

    // Compact clean formatter & dynamic nice ceiling (never hardcoded!)
    assert(kui_model_usage::format_compact_clean(5000000.0, kui_model_usage::UsageMetric.Tokens) == "5M");
    assert(kui_model_usage::format_compact_clean(2500000.0, kui_model_usage::UsageMetric.Tokens) == "2.5M");
    assert(kui_model_usage::format_compact_clean(40.0, kui_model_usage::UsageMetric.Cost) == "$40.00");
    assert(kui_model_usage::format_compact_clean(0.0, kui_model_usage::UsageMetric.Cost) == "$0");

    assert(abs(kui_model_usage::nice_company_ceiling(4060000.0) - 5000000.0) < 1.0);
    assert(abs(kui_model_usage::nice_company_ceiling(33.84) - 40.0) < 0.001);
    assert(abs(kui_model_usage::nice_company_ceiling(2550.0) - 4000.0) < 0.001);
    assert(abs(kui_model_usage::nice_company_ceiling(1100.0) - 1200.0) < 0.001);
    assert(abs(kui_model_usage::nice_company_ceiling(72000000.0) - 80000000.0) < 1.0);
    assert(abs(kui_model_usage::nice_company_ceiling(0.0) - 100.0) < 0.001);
}

// 2. Direct port of Rust test 2: `task_shares_filter_dynamically_by_hovered_provider`
fn test_task_shares_filter_dynamically_by_hovered_provider() {
    var mu = kui_model_usage::new("mu-test");

    let all_shares = mu.task_shares(-1, kui_model_usage::UsageMetric.Tokens);
    assert(all_shares.len == 4);
    var sum_all: u32 = 0;
    var i: i64 = 0;
    while i < all_shares.len {
        sum_all += all_shares[i].pct;
        i += 1;
    }
    assert(sum_all == 100);
    assert(all_shares[0].pct == 40);
    assert(all_shares[1].pct == 24);
    assert(all_shares[2].pct == 23);
    assert(all_shares[3].pct == 13);

    let anth_shares = mu.task_shares(0, kui_model_usage::UsageMetric.Tokens);
    assert(anth_shares.len == 4);
    var sum_anth: u32 = 0;
    i = 0;
    while i < anth_shares.len {
        sum_anth += anth_shares[i].pct;
        i += 1;
    }
    assert(sum_anth == 100);
    assert(all_shares[2].pct != anth_shares[2].pct);
    assert(anth_shares[2].pct == 28);

    mu.set_metric(kui_model_usage::UsageMetric.Cost);
    assert(mu.active_metric() == kui_model_usage::UsageMetric.Cost);
    assert(mu.period_total(kui_model_usage::UsageMetric.Cost) > 50.0);
    assert(abs(mu.period_total(kui_model_usage::UsageMetric.Cost) - 68.40) < 0.01);
    assert(abs(mu.period_total(kui_model_usage::UsageMetric.Tokens) - 9760000.0) < 1.0);
    assert(abs(mu.period_total(kui_model_usage::UsageMetric.Requests) - 5840.0) < 0.01);

    // Check MetricChanged event emitted
    let evs = mu.take_events();
    assert(evs.len == 1);
    match evs[0] {
        MetricChanged mc => { assert(mc.metric == kui_model_usage::UsageMetric.Cost); },
        _ => { assert(false); },
    }
}

// 3. Direct port of Rust test 3: `provider_columns_morph_heights_and_spotlight_smoothly`
//    + staggered mount rise (0.50s, delay=ci*0.06), segment springs (0.38s), gliding tooltip_x
fn test_provider_columns_morph_heights_and_spotlight_smoothly() {
    kui_ui::set_test_clock(true, 1.0);
    kui::reset_theme();
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::init(ui);
    ui.reduced_motion = false;

    var mu = kui_model_usage::new("mu-morph");

    // Mount stagger check at t = +0.18s: col 0 started at 0.0s, col 3 started at 0.18s (so col 0 is ahead of col 3)
    kui_ui::advance_test_clock(0.18);
    mu_frame(mu, ui, dl, 580.0, 460.0);
    assert(ui.needs_redraw);
    let base_m = kui_ui::eid_hash("mu-morph");
    let c0_rise_idx = find_node_idx(ui, kui_model_usage::col_eid(base_m, "anthropic"));
    let c3_rise_idx = find_node_idx(ui, kui_model_usage::col_eid(base_m, "deepseek"));
    let bar0_rise_h = ui.nodes[ui.nodes[c0_rise_idx].last_child].layout_bounds.size.height;
    let bar3_rise_h = ui.nodes[ui.nodes[c3_rise_idx].last_child].layout_bounds.size.height;
    assert(bar0_rise_h > 40.0 && bar3_rise_h < 1.0);

    // Advance past mount completion (1.0s) so columns reach settled height
    kui_ui::advance_test_clock(1.0);
    mu_frame(mu, ui, dl, 580.0, 460.0);
    let h0, _ = mu.col_height_slides[0].value(false);
    assert(abs(h0 - 162.4) < 0.2);

    // Record Anthropic's bottom segment (Sonnet) height on Tokens (53.7% share) before switching to Cost (38.7% share)
    let c0_tok_idx = find_node_idx(ui, kui_model_usage::col_eid(base_m, "anthropic"));
    let stack_tok = ui.nodes[c0_tok_idx].last_child;
    let sonnet_h_tok = ui.nodes[ui.nodes[stack_tok].last_child].layout_bounds.size.height;

    // Switch metric to Cost + spotlight provider 0 (Anthropic: 162.4px -> 169.2px)
    mu.set_metric(kui_model_usage::UsageMetric.Cost);
    mu.set_hovered_company(0);
    mu_frame(mu, ui, dl, 580.0, 460.0);
    let tip_x0, _ = mu.tooltip_x.value(false);

    // Advance 75ms -> column height morphed, segment share morphed, spotlight active, tooltip fading in
    kui_ui::advance_test_clock(0.075);
    mu_frame(mu, ui, dl, 580.0, 460.0);

    let h_mid, _ = mu.col_height_slides[0].value(false);
    assert(abs(h_mid - h0) > 0.1);
    assert(h_mid < 169.2);

    let c0_mid_idx = find_node_idx(ui, kui_model_usage::col_eid(base_m, "anthropic"));
    let stack_mid = ui.nodes[c0_mid_idx].last_child;
    let sonnet_h_mid = ui.nodes[ui.nodes[stack_mid].last_child].layout_bounds.size.height;
    assert(sonnet_h_mid < sonnet_h_tok - 1.0);

    let spot_on, _ = mu.col_spotlights[0].value(false);
    let spot_dim, _ = mu.col_spotlights[1].value(false);
    assert(spot_on > spot_dim && spot_dim < 0.95);

    // Switch hover to provider 3 (DeepSeek, right half) -> tooltip_x glides smoothly leftward
    mu.set_hovered_company(3);
    mu_frame(mu, ui, dl, 580.0, 460.0);
    kui_ui::advance_test_clock(0.06);
    mu_frame(mu, ui, dl, 580.0, 460.0);
    let tip_x_mid, _ = mu.tooltip_x.value(false);
    assert(abs(tip_x_mid - tip_x0) > 5.0);

    kui_ui::set_test_clock(false, 0.0);
}

// 4. Dark-mode card_bg mixing verification + segment height clamping + tooltip pop_bg
fn test_dark_mode_segment_card_bg_mixing_and_no_overflow() {
    kui_ui::set_test_clock(true, 10.0);
    kui::reset_theme();
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::init(ui);
    ui.reduced_motion = true;

    let base = kui_ui::eid_hash("mu-tint");
    let anth_col_id = kui_model_usage::col_eid(base, "anthropic");

    // A. Light mode check
    kui::theme_global_mut().set_mode(kui::ThemeMode.Light);
    kui::theme_global_mut().reduced_motion = true;
    kui::sync_theme_to_ui(ui);
    var mu_light = kui_model_usage::new("mu-tint");
    mu_light.set_hovered_company(0);
    mu_frame(mu_light, ui, dl, 1280.0, 760.0);

    let col_idx_l = find_node_idx(ui, anth_col_id);
    assert(col_idx_l >= 0);
    // stack_col is the last child of col_idx_l
    let stack_l = ui.nodes[col_idx_l].last_child;
    assert(stack_l >= 0);
    let stack_h_l = ui.nodes[stack_l].layout_bounds.size.height;
    assert(abs(stack_h_l - 162.4) < 1.0);
    assert(ui.nodes[stack_l].child_count == 3);

    // Light segments: top (rev_i=2, 0.35 toward white) is lighter than bottom (rev_i=0, base red #f04438)
    let seg_top_l = ui.nodes[stack_l].first_child;
    let seg_mid_l = ui.nodes[seg_top_l].next_sibling;
    let seg_bot_l = ui.nodes[seg_mid_l].next_sibling;
    assert(rgb_luma(ui.nodes[seg_top_l].style.bg) > rgb_luma(ui.nodes[seg_mid_l].style.bg));
    assert(rgb_luma(ui.nodes[seg_mid_l].style.bg) > rgb_luma(ui.nodes[seg_bot_l].style.bg));

    // Segment heights + gaps never overflow stack_h_l
    let sum_seg_l = ui.nodes[seg_top_l].layout_bounds.size.height
        + ui.nodes[seg_mid_l].layout_bounds.size.height
        + ui.nodes[seg_bot_l].layout_bounds.size.height
        + 4.0;
    assert(abs(sum_seg_l - stack_h_l) < 1.0);

    // B. Dark mode check — CRITICAL: secondary models MUST mix toward dark card_bg (#1c1c1e), NEVER white!
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui);
    var mu_dark = kui_model_usage::new("mu-tint");
    mu_dark.set_hovered_company(0);
    mu_frame(mu_dark, ui, dl, 1280.0, 760.0);

    let col_idx_d = find_node_idx(ui, anth_col_id);
    assert(col_idx_d >= 0);
    let stack_d = ui.nodes[col_idx_d].last_child;
    assert(stack_d >= 0 && ui.nodes[stack_d].child_count == 3);

    let seg_top_d = ui.nodes[stack_d].first_child;
    let seg_mid_d = ui.nodes[seg_top_d].next_sibling;
    let seg_bot_d = ui.nodes[seg_mid_d].next_sibling;

    let luma_top_d = rgb_luma(ui.nodes[seg_top_d].style.bg);
    let luma_mid_d = rgb_luma(ui.nodes[seg_mid_d].style.bg);
    let luma_bot_d = rgb_luma(ui.nodes[seg_bot_d].style.bg);
    // In dark mode, secondary models are DARKER (mixed toward #1c1c1e), never brighter pastels!
    assert(luma_top_d < luma_mid_d);
    assert(luma_mid_d < luma_bot_d);
    assert(luma_top_d < 0.30);

    // Verify tooltip card uses exact dark pop_bg (#242427)
    let expected_pop = kui_ui::to_rgba(kui_ui::rgb(0x242427));
    var found_pop = false;
    var ni: i64 = 0;
    while ni < ui.nodes.len {
        let c = kui_ui::to_rgba(ui.nodes[ni].style.bg);
        if abs(c.r - expected_pop.r) < 0.01 && abs(c.g - expected_pop.g) < 0.01 && abs(c.b - expected_pop.b) < 0.01 && c.a > 0.99 {
            found_pop = true;
            break;
        }
        ni += 1;
    }
    assert(found_pop);

    // Verify column has NO extra hover stroke border around it
    assert(ui.nodes[col_idx_d].style.border_widths.top == 0.0);
    assert(ui.nodes[stack_d].style.border_widths.top == 0.0);

    kui::reset_theme();
    kui_ui::set_test_clock(false, 0.0);
}

// 5. Full keyboard navigation (`Left`/`Right`/`Home`/`End`/`Escape`) + pointer hover/click + metric tabs
fn test_keyboard_pointer_and_metric_interactions() {
    kui_ui::set_test_clock(true, 5.0);
    kui::reset_theme();
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::init(ui);
    ui.reduced_motion = true;

    var mu = kui_model_usage::new("mu-kb");
    let base = kui_ui::eid_hash("mu-kb");
    mu_frame(mu, ui, dl, 1280.0, 760.0);

    // Initial state: no hover, Tokens active, headline 9.76M +38% since last week
    let _, has_h0 = mu.hovered_company();
    assert(!has_h0);
    assert(kui_ui::drawlist_has_text(dl, "This week"));
    assert(kui_ui::drawlist_has_text(dl, "9.76M"));
    assert(kui_ui::drawlist_has_text(dl, "+38%"));
    assert(kui_ui::drawlist_has_text(dl, "since last week"));
    assert(kui_ui::drawlist_has_text(dl, "Tasks across all models"));
    assert(kui_ui::drawlist_has_text(dl, "40%"));

    // Focus root card & test native keyboard navigation
    ui.set_focus(base, true);

    // Right from None -> 0 ("anthropic")
    press_key(ui, "Right");
    mu_frame(mu, ui, dl, 1280.0, 760.0);
    let hc1, ok1 = mu.hovered_company();
    assert(ok1 && hc1 == "anthropic");
    assert(kui_ui::drawlist_has_text(dl, "Tasks for Anthropic"));
    assert(kui_ui::drawlist_has_text(dl, "Claude Sonnet 4.6"));
    assert(kui_ui::drawlist_has_text(dl, "of total"));
    assert(kui_ui::drawlist_has_text(dl, "Total"));

    // Right -> 1 ("openai")
    press_key(ui, "Right");
    mu_frame(mu, ui, dl, 1280.0, 760.0);
    let hc2, ok2 = mu.hovered_company();
    assert(ok2 && hc2 == "openai");
    assert(kui_ui::drawlist_has_text(dl, "GPT-5"));

    // End -> 3 ("deepseek")
    press_key(ui, "End");
    mu_frame(mu, ui, dl, 1280.0, 760.0);
    let hc3, ok3 = mu.hovered_company();
    assert(ok3 && hc3 == "deepseek");
    assert(kui_ui::drawlist_has_text(dl, "DeepSeek V3.2"));

    // Left -> 2 ("google")
    press_key(ui, "Left");
    mu_frame(mu, ui, dl, 1280.0, 760.0);
    let hc4, ok4 = mu.hovered_company();
    assert(ok4 && hc4 == "google");

    // Home -> 0 ("anthropic")
    press_key(ui, "Home");
    mu_frame(mu, ui, dl, 1280.0, 760.0);
    let hc5, ok5 = mu.hovered_company();
    assert(ok5 && hc5 == "anthropic");

    // Escape -> None
    press_key(ui, "Escape");
    mu_frame(mu, ui, dl, 1280.0, 760.0);
    let _, ok6 = mu.hovered_company();
    assert(!ok6);

    // Left from None -> last ("deepseek")
    press_key(ui, "Left");
    mu_frame(mu, ui, dl, 1280.0, 760.0);
    let hc7, ok7 = mu.hovered_company();
    assert(ok7 && hc7 == "deepseek");
    press_key(ui, "Escape");
    mu_frame(mu, ui, dl, 1280.0, 760.0);

    // Click Cost tab -> updates headline ($68.40), Y-axis ($40.00 / $20.00 / $0)
    click_eid(ui, kui_model_usage::mtab_eid(base, kui_model_usage::UsageMetric.Cost));
    mu_frame(mu, ui, dl, 1280.0, 760.0);
    assert(mu.active_metric() == kui_model_usage::UsageMetric.Cost);
    assert(kui_ui::drawlist_has_text(dl, "$68.40"));
    assert(kui_ui::drawlist_has_text(dl, "$40.00"));
    assert(kui_ui::drawlist_has_text(dl, "$20.00"));
    assert(kui_ui::drawlist_has_text(dl, "$0"));

    // Click Requests tab -> dynamic ceiling 4k / 2k / 0 (NOT hardcoded 3k!)
    click_eid(ui, kui_model_usage::mtab_eid(base, kui_model_usage::UsageMetric.Requests));
    mu_frame(mu, ui, dl, 1280.0, 760.0);
    assert(mu.active_metric() == kui_model_usage::UsageMetric.Requests);
    assert(kui_ui::drawlist_has_text(dl, "5.84k"));
    assert(kui_ui::drawlist_has_text(dl, "4k"));
    assert(kui_ui::drawlist_has_text(dl, "2k"));

    // Pointer hover enter & leave on Google column
    hover_eid(ui, kui_model_usage::col_eid(base, "google"));
    mu_frame(mu, ui, dl, 1280.0, 760.0);
    let hc_hov, ok_hov = mu.hovered_company();
    assert(ok_hov && hc_hov == "google");
    assert(kui_ui::drawlist_has_text(dl, "Gemini 2.5 Pro"));

    // Move pointer away -> clears hover
    move_mouse(ui, 4.0, 4.0);
    mu_frame(mu, ui, dl, 1280.0, 760.0);
    let _, ok_left = mu.hovered_company();
    assert(!ok_left);

    // Verify HoverCompanyChanged events were recorded
    let evs = mu.take_events();
    assert(evs.len > 0);

    kui_ui::set_test_clock(false, 0.0);
}

// 6. Custom builders, `<1%` tooltip share, single-metric hidden tabs, zero-usage overlay, loading & empty states
fn test_builders_edge_states_and_reduced_motion() {
    kui_ui::set_test_clock(true, 2.0);
    kui::reset_theme();
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::init(ui);

    // A. Loading skeleton state + disabled_motion()
    kui::theme_global_mut().reduced_motion = true;
    kui::sync_theme_to_ui(ui);
    ui.reduced_motion = false; // Specifically verify `kui::disabled_motion()` alone suppresses motion!
    var mu_load = kui_model_usage::new("mu-load").with_loading(true);
    mu_frame(mu_load, ui, dl, 1280.0, 760.0);
    assert(find_node_idx(ui, kui_model_usage::loading_eid(kui_ui::eid_hash("mu-load"))) >= 0);
    assert(!ui.needs_redraw);

    // B. Empty card state
    var mu_empty = kui_model_usage::new("mu-empty").with_empty(true);
    mu_frame(mu_empty, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "No model usage"));

    // C. Custom company with tiny model (<1% share in tooltip), custom title/since, single metric (hides switcher)
    var custom_co = kui_model_usage::usage_company_new("mistral", "Mistral")
        .with_brand("mistral")
        .add_model(
            kui_model_usage::usage_model_new("m-large", "Mistral Large", kui_model_usage::usage_amounts_new(1000000.0, 10.0, 500.0))
                .with_task("code", kui_model_usage::usage_amounts_new(1000000.0, 10.0, 500.0))
        )
        .add_model(
            kui_model_usage::usage_model_new("m-tiny", "Mistral Tiny", kui_model_usage::usage_amounts_new(2000.0, 0.02, 2.0))
                .with_task("code", kui_model_usage::usage_amounts_new(2000.0, 0.02, 2.0))
        );
    let comps: kui_model_usage::UsageCompany[1] = [custom_co];
    let one_metric: kui_model_usage::UsageMetric[1] = [kui_model_usage::UsageMetric.Tokens];
    let one_task: kui_model_usage::UsageTaskKind[1] = [
        kui_model_usage::usage_task_kind_new("code", "Code", kui_ui::rgb(0x5fc88a)),
    ];
    var mu_custom = kui_model_usage::new("mu-custom")
        .with_title("Last 30 days")
        .with_since("vs prior month")
        .with_previous(kui_model_usage::usage_amounts_new(2000000.0, 20.0, 1000.0), true)
        .with_companies(comps)
        .with_metrics(one_metric)
        .with_default_metric(kui_model_usage::UsageMetric.Tokens)
        .with_task_kinds(one_task);

    mu_frame(mu_custom, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Last 30 days"));
    assert(kui_ui::drawlist_has_text(dl, "vs prior month"));
    // Negative delta uses real Unicode minus U+2212
    assert(kui_ui::drawlist_has_text(dl, "−50%"));
    // Single metric hides switcher tabs
    assert(find_node_idx(ui, kui_model_usage::mtabs_eid(kui_ui::eid_hash("mu-custom"))) < 0);

    // Hover custom company -> `<1%` formatted for tiny model
    mu_custom.set_hovered_company(0);
    mu_frame(mu_custom, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "<1%"));
    assert(kui_ui::drawlist_has_text(dl, "Mistral Tiny"));

    // D. Zero-usage dataset renders "No usage this week" overlay
    let zero_co = kui_model_usage::usage_company_new("anthropic", "Anthropic")
        .add_model(kui_model_usage::usage_model_new("c1", "Claude", kui_model_usage::usage_amounts_new(0.0, 0.0, 0.0)));
    let zero_arr: kui_model_usage::UsageCompany[1] = [zero_co];
    var mu_zero = kui_model_usage::new("mu-zero").with_companies(zero_arr);
    mu_frame(mu_zero, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "No usage this week"));

    // E. Reduced motion via disabled_motion() snaps heights & spotlights immediately with zero pending frames
    var mu_rm = kui_model_usage::new("mu-rm");
    mu_frame(mu_rm, ui, dl, 1280.0, 760.0);
    mu_rm.set_metric(kui_model_usage::UsageMetric.Cost);
    mu_rm.set_hovered_company(0);
    mu_frame(mu_rm, ui, dl, 1280.0, 760.0);
    let hr, h_act = mu_rm.col_height_slides[0].value(true);
    assert(!h_act && abs(hr - 169.2) < 0.2);

    kui::reset_theme();
    kui_ui::set_test_clock(false, 0.0);
}

// 7. Desktop 1280x760 & Mobile 390x844 responsive layout + ZH i18n
fn test_desktop_mobile_layout_and_i18n() {
    kui_ui::set_test_clock(true, 10.0);
    kui::reset_theme();
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::init(ui);
    ui.reduced_motion = true;

    let base = kui_ui::eid_hash("mu-layout");
    var mu = kui_model_usage::new("mu-layout");

    // Desktop 1280x760
    mu_stage_frame(mu, ui, dl, 1280.0, 760.0, 44.0);
    let card_d = ui.bounds_of(base);
    assert(card_d.size.width >= 559.0 && card_d.size.width <= 561.0);
    let plot_d = ui.bounds_of(kui_model_usage::plot_eid(base));
    assert(abs(plot_d.size.height - 200.0) < 1.0);

    let c0_d = ui.bounds_of(kui_model_usage::col_eid(base, "anthropic"));
    let c1_d = ui.bounds_of(kui_model_usage::col_eid(base, "openai"));
    let c2_d = ui.bounds_of(kui_model_usage::col_eid(base, "google"));
    let c3_d = ui.bounds_of(kui_model_usage::col_eid(base, "deepseek"));
    assert(c0_d.origin.x + c0_d.size.width <= c1_d.origin.x + 0.5);
    assert(c1_d.origin.x + c1_d.size.width <= c2_d.origin.x + 0.5);
    assert(c2_d.origin.x + c2_d.size.width <= c3_d.origin.x + 0.5);
    // Desktop stack bar width == 68px
    let col0_idx_d = find_node_idx(ui, kui_model_usage::col_eid(base, "anthropic"));
    let stack0_d = ui.nodes[col0_idx_d].last_child;
    assert(abs(ui.nodes[stack0_d].layout_bounds.size.width - 68.0) < 1.0);

    // Desktop 2x2 task grid: tasks_grid has 2 line rows, each pair sits side by side
    let card_idx_d = find_node_idx(ui, base);
    let task_sec_d = ui.nodes[card_idx_d].last_child;
    let task_grid_d = ui.nodes[task_sec_d].last_child;
    let pair0_d = ui.nodes[task_grid_d].first_child;
    let t0_d = ui.nodes[pair0_d].first_child;
    let t1_d = ui.nodes[t0_d].next_sibling;
    assert(abs(ui.nodes[t0_d].layout_bounds.origin.y - ui.nodes[t1_d].layout_bounds.origin.y) < 1.0);
    assert(ui.nodes[t0_d].layout_bounds.origin.x + ui.nodes[t0_d].layout_bounds.size.width <= ui.nodes[t1_d].layout_bounds.origin.x + 1.0);

    // Mobile 390x844 (AffectProStage uses 16px horizontal padding -> 358px card)
    mu_stage_frame(mu, ui, dl, 390.0, 844.0, 16.0);
    let card_m = ui.bounds_of(base);
    assert(card_m.size.width > 320.0 && card_m.size.width <= 359.0);
    let c0_m = ui.bounds_of(kui_model_usage::col_eid(base, "anthropic"));
    let c1_m = ui.bounds_of(kui_model_usage::col_eid(base, "openai"));
    let c2_m = ui.bounds_of(kui_model_usage::col_eid(base, "google"));
    let c3_m = ui.bounds_of(kui_model_usage::col_eid(base, "deepseek"));
    // Zero overlap between columns on narrow mobile
    assert(c0_m.origin.x + c0_m.size.width <= c1_m.origin.x + 0.5);
    assert(c1_m.origin.x + c1_m.size.width <= c2_m.origin.x + 0.5);
    assert(c2_m.origin.x + c2_m.size.width <= c3_m.origin.x + 0.5);
    // Stack bar scales cleanly below 68px to fit column on mobile
    let col0_idx_m = find_node_idx(ui, kui_model_usage::col_eid(base, "anthropic"));
    let stack0_m = ui.nodes[col0_idx_m].last_child;
    assert(ui.nodes[stack0_m].layout_bounds.size.width <= c0_m.size.width + 0.5);
    assert(ui.nodes[stack0_m].layout_bounds.size.width > 30.0);

    // Mobile task rows wrap to 1x4 vertical stack (t1 wraps below t0)
    let card_idx_m = find_node_idx(ui, base);
    let task_sec_m = ui.nodes[card_idx_m].last_child;
    let task_grid_m = ui.nodes[task_sec_m].last_child;
    let pair0_m = ui.nodes[task_grid_m].first_child;
    let t0_m = ui.nodes[pair0_m].first_child;
    let t1_m = ui.nodes[t0_m].next_sibling;
    assert(ui.nodes[t1_m].layout_bounds.origin.y >= ui.nodes[t0_m].layout_bounds.origin.y + 28.0);

    // Chinese locale + dark mode verification
    ui.chinese = true;
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::theme_global_mut().reduced_motion = true;
    kui::sync_theme_to_ui(ui);
    mu_stage_frame(mu, ui, dl, 1280.0, 760.0, 44.0);
    assert(kui_ui::drawlist_has_text(dl, "本周用量"));
    assert(kui_ui::drawlist_has_text(dl, "Token"));
    assert(kui_ui::drawlist_has_text(dl, "费用"));
    assert(kui_ui::drawlist_has_text(dl, "请求数"));
    assert(kui_ui::drawlist_has_text(dl, "全部模型任务分布"));

    mu.set_hovered_company(0);
    mu_stage_frame(mu, ui, dl, 1280.0, 760.0, 44.0);
    assert(kui_ui::drawlist_has_text(dl, "任务分布 · Anthropic"));
    assert(kui_ui::drawlist_has_text(dl, "占比"));
    assert(kui_ui::drawlist_has_text(dl, "小计"));

    kui::reset_theme();
    kui_ui::set_test_clock(false, 0.0);
}

// 8. Session isolation in `demo(ui)` across preview slots & replay
fn test_demo_session_isolation() {
    kui_ui::set_test_clock(true, 1.0);
    kui::reset_theme();
    var dl = kui_ui::DrawList { .. };

    // Slot 0 session
    var ui0 = kui_ui::Ui { .. };
    kui::init(ui0);
    ui0.preview_slot = 0;
    ui0.reduced_motion = true;
    demo_frame(ui0, dl);
    assert(kui_ui::drawlist_has_text(dl, "9.76M"));

    // Switch slot 0 to Cost
    let base0 = kui_ui::eid_hash("model-usage");
    click_eid(ui0, kui_model_usage::mtab_eid(base0, kui_model_usage::UsageMetric.Cost));
    demo_frame(ui0, dl);
    assert(kui_ui::drawlist_has_text(dl, "$68.40"));

    // Slot 1 session must start completely fresh on Tokens (9.76M), unaffected by slot 0
    var ui1 = kui_ui::Ui { .. };
    kui::init(ui1);
    ui1.preview_slot = 1;
    ui1.reduced_motion = true;
    demo_frame(ui1, dl);
    assert(kui_ui::drawlist_has_text(dl, "9.76M"));
    assert(!kui_ui::drawlist_has_text(dl, "$68.40"));

    // Fresh replay on slot 0 (new Ui) reinitializes cleanly back to Tokens
    var ui0_replay = kui_ui::Ui { .. };
    kui::init(ui0_replay);
    ui0_replay.preview_slot = 0;
    ui0_replay.reduced_motion = true;
    demo_frame(ui0_replay, dl);
    assert(kui_ui::drawlist_has_text(dl, "9.76M"));

    kui_ui::set_test_clock(false, 0.0);
}
