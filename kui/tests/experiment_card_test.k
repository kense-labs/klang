// Comprehensive unit, layout, motion, and interaction parity tests for KUI Pro `experiment-card`:
//   1. Port of Rust test 1: `computes_deltas_and_confirms_winner`
//   2. Port of Rust test 2: `honors_lower_is_better_metrics` (+ visual green/red lift color checks)
//   3. Port of Rust test 3: `unfolded_card_animates_winner_spotlight_and_metric_switch`
//   4. Hover-to-unfold (`ExperimentTrigger.Hover`), pin-on-click, and `ExperimentTrigger.Click`
//   5. Negative/red lift coloring (higher-is-better & lower-is-better) & all 6 `ExperimentTone` palettes
//   6. Zero-control (`ctrl_v == 0.0`) division-by-zero guard & full public builder API
//   7. Pointer workflow: metric switch (`pro_pill_indicator`), winner pick, post-confirm UI
//      (`Winner {key}`, `"Confirmed {key}"` + green check, floating `pro_timed_toast`), no fold chevron
//   8. Native keyboard navigation (`Return`, `Space`, `Escape`, `Left`, `Right`) & focus ring
//   9. Loading skeleton & empty states (`ProIcon.Activity`, EN & ZH i18n)
//  10. Strict reduced-motion compliance (`ui.reduced_motion` and `kui::disabled_motion()`)
//  11. Responsive Desktop 1280px (exact 340px max_w) & Mobile 390px / 300px layout, single-line rows
//  12. Session-isolated `demo(ui)` across preview slots (`previews[16]` + `begin_demo`) & story defaults.

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.experiment_card;

fn ec_frame(
    card: kui_experiment_card::ExperimentCard&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = card.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_start().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn ec_boxed_frame(
    card: kui_experiment_card::ExperimentCard&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    box_w: f32,
    vp_w: f32 = 390.0,
    vp_h: f32 = 844.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(vp_w, vp_h);
    let el = card.render(ui);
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
    let el = kui_experiment_card::demo(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_start().child(el);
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

fn press_key(ui: kui_ui::Ui&, key: const u8[:]) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, .. }, key);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyUp, .. }, key);
}

fn find_text_color(dl: const kui_ui::DrawList&, needle: const u8[:]) -> kgpui::Hsla, bool {
    var idx: i64 = 0;
    while idx < dl.texts.len {
        let cmd = dl.texts[idx];
        let s = dl.text_slice(cmd);
        if find(s, needle) >= 0 {
            return cmd.color, true;
        }
        idx += 1;
    }
    return kgpui::transparent_black(), false;
}

fn colors_close(a: kgpui::Hsla, b: kgpui::Hsla) -> bool {
    let ra = a.to_rgb();
    let rb = b.to_rgb();
    let dr: i64 = (ra.ink.r as i64) - rb.ink.r;
    let dg: i64 = (ra.ink.g as i64) - rb.ink.g;
    let db: i64 = (ra.ink.b as i64) - rb.ink.b;
    abs(dr) <= 10 && abs(dg) <= 10 && abs(db) <= 10
}

// 1. Direct port of Rust test 1: `computes_deltas_and_confirms_winner`
fn test_computes_deltas_and_confirms_winner() {
    kui::reset_theme();
    kui_ui::set_test_clock(true, 100.0);
    defer kui_ui::set_test_clock(false);

    var card = kui_experiment_card::new("xc-test");
    // Defaults match Rust `ExperimentCard::new`: folded & conversion metric & "Pick winner" prefix
    assert(!card.is_open());
    assert(card.active_metric() == "conversion");
    assert(card.action_prefix == "Pick winner");
    let _, has_w0 = card.winner();
    let _, has_c0 = card.confirmed_winner();
    assert(!has_w0 && !has_c0);

    let lead_idx, pct, good, ok = card.leading_variant();
    assert(ok);
    assert(card.variants[lead_idx].id == "c");
    assert(good);
    assert(abs(pct - 21.428) < 0.1);

    // Switch to revenue
    card.set_metric("revenue");
    assert(card.active_metric() == "revenue");
    let rev_idx, rev_pct, rev_good, rev_ok = card.leading_variant();
    assert(rev_ok);
    assert(card.variants[rev_idx].id == "c");
    assert(rev_good);
    assert(abs(rev_pct - 17.39) < 0.1);

    // Pick winner "b" and confirm
    card.toggle_pick_winner("b");
    let w_id, has_w = card.winner();
    assert(has_w && w_id == "b");

    card.confirm_winner(false);
    let c_id, has_c = card.confirmed_winner();
    assert(has_c && c_id == "b");
    assert(card.status.label == "Winner B");
    assert(card.status.tone == kui_experiment_card::ExperimentTone.Blue);
    assert(card.toast_msg == "Picked winner B");

    // Verify typed events emitted in order
    let evs = card.take_events();
    assert(evs.len == 3);
    var saw_metric = false;
    var saw_winner = false;
    var saw_confirmed = false;
    var ei: i64 = 0;
    while ei < evs.len {
        match evs[ei] {
            MetricChanged ev => { if ev.metric_id == "revenue" { saw_metric = true; } },
            WinnerChanged ev => { if ev.has_winner && ev.winner_id == "b" { saw_winner = true; } },
            WinnerConfirmed ev => { if ev.winner_id == "b" { saw_confirmed = true; } },
            _ => {},
        }
        ei += 1;
    }
    assert(saw_metric && saw_winner && saw_confirmed);

    // Toggling the same winner unpicks and clears confirmed_winner
    card.toggle_pick_winner("b");
    let _, has_w2 = card.winner();
    let _, has_c2 = card.confirmed_winner();
    assert(!has_w2 && !has_c2);
}

// 2. Direct port of Rust test 2: `honors_lower_is_better_metrics` (+ visual green/red lift checks)
fn test_honors_lower_is_better_metrics() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    let metrics: kui_experiment_card::ExperimentMetric[1] = [
        kui_experiment_card::metric_new("bounce", "Bounce")
            .with_format("", 1, "%")
            .with_lower_is_better(true),
    ];
    let variants: kui_experiment_card::ExperimentVariant[3] = [
        kui_experiment_card::variant_new("a", "A", "Control")
            .with_control(true)
            .with_value("bounce", 40.0),
        kui_experiment_card::variant_new("b", "B", "Variant B")
            .with_value("bounce", 37.0),
        kui_experiment_card::variant_new("c", "C", "Variant C")
            .with_value("bounce", 44.0),
    ];
    var card = kui_experiment_card::new("xc-bounce")
        .with_metrics(metrics)
        .with_default_metric("bounce")
        .with_variants(variants)
        .with_default_open(true);

    // Variant B dropped bounce rate from 40% -> 37% = -7.5%, which IS good (lower_is_better)
    let pct_b, good_b, ok_b = card.variant_delta(1);
    assert(ok_b);
    assert(abs(pct_b - (-7.5)) < 0.01);
    assert(good_b);

    // Variant C raised bounce rate from 40% -> 44% = +10.0%, which is BAD
    let pct_c, good_c, ok_c = card.variant_delta(2);
    assert(ok_c);
    assert(abs(pct_c - 10.0) < 0.01);
    assert(!good_c);

    // Leading variant must be B (-7.5%, good=true)
    let lead_idx, lead_pct, lead_good, lead_ok = card.leading_variant();
    assert(lead_ok && lead_idx == 1 && lead_good && abs(lead_pct - (-7.5)) < 0.01);

    // Render and confirm color semantics: −7.5% is GREEN, +10.0% is RED
    ec_frame(card, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "−7.5%"));
    assert(kui_ui::drawlist_has_text(dl, "+10.0%"));
    let _, green_fg = kui_experiment_card::tone_colors(kui_experiment_card::ExperimentTone.Green, false);
    let _, red_fg = kui_experiment_card::tone_colors(kui_experiment_card::ExperimentTone.Red, false);
    let col_b, found_b = find_text_color(dl, "−7.5%");
    let col_c, found_c = find_text_color(dl, "+10.0%");
    assert(found_b && colors_close(col_b, green_fg));
    assert(found_c && colors_close(col_c, red_fg));
}

// 3. Direct port of Rust test 3: `unfolded_card_animates_winner_spotlight_and_metric_switch`
fn test_unfolded_card_animates_winner_spotlight_and_metric_switch() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 50.0);
    defer kui_ui::set_test_clock(false);

    var card = kui_experiment_card::new("xc-open").with_default_open(true);
    ec_frame(card, ui, dl, 360.0, 420.0);

    // Switch metric to retention and pick winner "c"
    card.set_metric("retention");
    card.toggle_pick_winner("c");
    ec_frame(card, ui, dl, 360.0, 420.0);
    // Animations active -> requests frame
    assert(ui.needs_redraw);

    kui_ui::advance_test_clock(0.060);
    ec_frame(card, ui, dl, 360.0, 420.0);

    let w_id, has_w = card.winner();
    assert(has_w && w_id == "c");
    let spot_c, _ = card.variant_spotlights[2].dim.value(false);
    let spot_a, _ = card.variant_spotlights[0].dim.value(false);
    // Winner "c" stays bright (1.0) while non-winner "a" springs smoothly toward 0.32
    assert(spot_c > spot_a);
    assert(spot_a > 0.32 && spot_a < 0.99);

    // After settling (0.6s), spotlight settles to 0.32
    kui_ui::advance_test_clock(0.60);
    ec_frame(card, ui, dl, 360.0, 420.0);
    let spot_a_done, act_a = card.variant_spotlights[0].dim.value(false);
    assert(!act_a);
    assert(abs(spot_a_done - 0.32) < 0.02);
}

// 4. Hover-to-unfold (`ExperimentTrigger.Hover`), pin-on-click, pro_fold height, and `ExperimentTrigger.Click`
fn test_hover_unfold_and_click_trigger() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var card = kui_experiment_card::new("xc-hover");
    let base = kui_ui::eid_hash("xc-hover");
    assert(card.trigger == kui_experiment_card::ExperimentTrigger.Hover);
    assert(!card.is_open());

    // Initial folded frame: body unmounted, compact height (~64px)
    ec_frame(card, ui, dl);
    let folded_h = ui.bounds_of(base).size.height;
    assert(folded_h > 40.0 && folded_h < 90.0);
    assert(!has_node_eid(ui, kui_experiment_card::vrow_eid(base, "a")));

    // Hover onto card -> unfolds via `pro_fold`
    hover_eid(ui, kui_experiment_card::head_btn_eid(base));
    ec_frame(card, ui, dl);
    assert(card.is_open());
    assert(ui.needs_redraw);
    assert(has_node_eid(ui, kui_experiment_card::vrow_eid(base, "a")));

    // Mid-unfold frame (80ms) has intermediate height strictly between folded and full
    kui_ui::advance_test_clock(0.08);
    ec_frame(card, ui, dl);
    let mid_h = ui.bounds_of(base).size.height;
    assert(mid_h > folded_h + 10.0);

    // Settled open height (after 0.6s)
    kui_ui::advance_test_clock(0.60);
    ec_frame(card, ui, dl);
    let open_h = ui.bounds_of(base).size.height;
    assert(open_h > mid_h + 10.0);

    // Hover variant B -> footer swaps to B's confidence & visitors (`pro_swap_label`) and raises B's spotlight hot slide
    hover_eid(ui, kui_experiment_card::vrow_eid(base, "b"));
    ec_frame(card, ui, dl);
    assert(card.has_hovered_variant && card.hovered_variant_id == "b");
    assert(ui.needs_redraw);
    kui_ui::advance_test_clock(0.06);
    ec_frame(card, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "96% confidence · 4,812 visitors"));
    let hot_b, _ = card.variant_spotlights[1].hot.value(false);
    assert(hot_b > 0.05);

    // Move pointer away -> folds back closed
    move_mouse(ui, 900.0, 700.0);
    ec_frame(card, ui, dl);
    assert(!card.is_open());
    assert(!card.has_hovered_variant);
    // Still animating exit fold before settling
    kui_ui::advance_test_clock(0.08);
    ec_frame(card, ui, dl);
    let closing_h = ui.bounds_of(base).size.height;
    assert(closing_h < open_h - 10.0 && closing_h > folded_h + 5.0);

    // After full close (0.6s), body unmounts completely back to folded_h
    kui_ui::advance_test_clock(0.60);
    ec_frame(card, ui, dl);
    assert(!has_node_eid(ui, kui_experiment_card::vrow_eid(base, "a")));
    assert(abs(ui.bounds_of(base).size.height - folded_h) < 1.5);

    // Hover then click header -> pins open; leaving pointer keeps card open!
    hover_eid(ui, kui_experiment_card::head_btn_eid(base));
    ec_frame(card, ui, dl);
    assert(card.is_open() && !card.pinned_open);
    click_eid(ui, kui_experiment_card::head_btn_eid(base));
    ec_frame(card, ui, dl);
    assert(card.pinned_open && card.is_open());
    move_mouse(ui, 900.0, 700.0);
    ec_frame(card, ui, dl);
    assert(card.is_open());

    // Single-frame click on header while pinned open closes it and does NOT re-open from hover
    click_eid(ui, kui_experiment_card::head_btn_eid(base));
    ec_frame(card, ui, dl);
    assert(!card.pinned_open && !card.is_open());
    ec_frame(card, ui, dl);
    assert(!card.is_open());

    // ExperimentTrigger.Click ignores hover and only toggles on click
    var click_card = kui_experiment_card::new("xc-click")
        .with_trigger(kui_experiment_card::ExperimentTrigger.Click);
    let cbase = kui_ui::eid_hash("xc-click");
    ec_frame(click_card, ui, dl);
    hover_eid(ui, kui_experiment_card::head_btn_eid(cbase));
    ec_frame(click_card, ui, dl);
    assert(!click_card.is_open());
    click_eid(ui, kui_experiment_card::head_btn_eid(cbase));
    ec_frame(click_card, ui, dl);
    assert(click_card.is_open());
    click_eid(ui, kui_experiment_card::head_btn_eid(cbase));
    ec_frame(click_card, ui, dl);
    assert(!click_card.is_open());
}

// 5. Negative / red lift coloring & all 6 ExperimentTone palettes (light & dark)
fn test_negative_red_lift_and_all_tones() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 30.0);
    defer kui_ui::set_test_clock(false);

    // Check all 6 ExperimentTone palettes in both light and dark modes
    let tones: kui_experiment_card::ExperimentTone[6] = [
        kui_experiment_card::ExperimentTone.Red,
        kui_experiment_card::ExperimentTone.Amber,
        kui_experiment_card::ExperimentTone.Green,
        kui_experiment_card::ExperimentTone.Blue,
        kui_experiment_card::ExperimentTone.Violet,
        kui_experiment_card::ExperimentTone.Gray,
    ];
    var ti: i64 = 0;
    while ti < 6 {
        let lbg, lfg = kui_experiment_card::tone_colors(tones[ti], false);
        let dbg, dfg = kui_experiment_card::tone_colors(tones[ti], true);
        assert(lbg.a > 0.04 && lfg.a > 0.50);
        assert(dbg.a > 0.07 && dfg.a > 0.50);
        ti += 1;
    }

    // Normal higher-is-better metric where ALL variants underperform control -> negative RED lift & red lead badge!
    let metrics: kui_experiment_card::ExperimentMetric[1] = [
        kui_experiment_card::metric_new("ctr", "CTR").with_format("", 1, "%"),
    ];
    let variants: kui_experiment_card::ExperimentVariant[3] = [
        kui_experiment_card::variant_new("a", "A", "Original")
            .with_control(true)
            .with_value("ctr", 10.0),
        kui_experiment_card::variant_new("b", "B", "Regression B")
            .with_value("ctr", 8.0),
        kui_experiment_card::variant_new("c", "C", "Regression C")
            .with_value("ctr", 9.0),
    ];
    var card = kui_experiment_card::new("xc-neg")
        .with_metrics(metrics)
        .with_variants(variants)
        .with_default_open(true);

    let pb, gb, okb = card.variant_delta(1);
    assert(okb && abs(pb - (-20.0)) < 0.01 && !gb);
    let pc, gc, okc = card.variant_delta(2);
    assert(okc && abs(pc - (-10.0)) < 0.01 && !gc);
    // Lead is C (-10.0% is less bad than -20.0%), but good == false -> RED lead badge!
    let lidx, lpct, lgood, lok = card.leading_variant();
    assert(lok && lidx == 2 && abs(lpct - (-10.0)) < 0.01 && !lgood);

    ec_frame(card, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "−20.0%"));
    assert(kui_ui::drawlist_has_text(dl, "−10.0%"));
    let _, red_fg = kui_experiment_card::tone_colors(kui_experiment_card::ExperimentTone.Red, false);
    let col_b, found_b = find_text_color(dl, "−20.0%");
    let col_c, found_c = find_text_color(dl, "−10.0%");
    assert(found_b && colors_close(col_b, red_fg));
    assert(found_c && colors_close(col_c, red_fg));

    // Also verify dark mode red foreground
    kui::set_mode(kui::theme_global_mut(), kui::ThemeMode.Dark);
    ui.dark_mode = true;
    ec_frame(card, ui, dl);
    let _, dark_red_fg = kui_experiment_card::tone_colors(kui_experiment_card::ExperimentTone.Red, true);
    let dcol_b, dfound_b = find_text_color(dl, "−20.0%");
    assert(dfound_b && colors_close(dcol_b, dark_red_fg));
    kui::reset_theme();
}

// 6. Zero-control (`ctrl_v == 0.0`) division-by-zero guard & full public builders
fn test_zero_control_guard_and_builders() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 40.0);
    defer kui_ui::set_test_clock(false);

    let metrics: kui_experiment_card::ExperimentMetric[1] = [
        kui_experiment_card::metric_new("sales", "Sales").with_format("$", 2, ""),
    ];
    let variants: kui_experiment_card::ExperimentVariant[2] = [
        kui_experiment_card::variant_new("a", "A", "Zero control")
            .with_control(true)
            .with_visitors(1000)
            .with_value("sales", 0.0)
            .with_color(kui_ui::rgb(0x888888)),
        kui_experiment_card::variant_new("b", "B", "Variant B")
            .with_visitors(1234567)
            .with_value("sales", 12.50)
            .with_confidence("sales", 99)
            .with_color(kui_ui::rgb(0x2563eb)),
    ];

    var card = kui_experiment_card::new("xc-zero")
        .with_title("Pricing headline")
        .with_status("Paused", kui_experiment_card::ExperimentTone.Amber)
        .with_note("")
        .with_metrics(metrics)
        .with_variants(variants)
        .with_action_prefix("Ship")
        .with_hint("Choose a winner to ship")
        .with_default_open(true);

    // Zero control safely refuses division by zero (returns valid = false, no NaN/Inf)
    let _, _, ok_d = card.variant_delta(1);
    assert(!ok_d);
    let _, _, _, ok_l = card.leading_variant();
    assert(!ok_l);
    assert(!card.has_note);
    assert(kui_experiment_card::format_visitors(1234567) == "1,234,567");
    assert(kui_experiment_card::format_visitors(0) == "0");

    ec_frame(card, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Pricing headline"));
    assert(kui_ui::drawlist_has_text(dl, "Paused"));
    assert(kui_ui::drawlist_has_text(dl, "Choose a winner to ship"));
    assert(kui_ui::drawlist_has_text(dl, "$0.00"));
    assert(kui_ui::drawlist_has_text(dl, "$12.50"));
    assert(!kui_ui::drawlist_has_text(dl, "Day 9 of 14"));

    // Custom action prefix `"Ship"` works immediately on mount with `with_default_winner`
    var card2 = kui_experiment_card::new("xc-zero-win")
        .with_metrics(metrics)
        .with_variants(variants)
        .with_action_prefix("Ship")
        .with_default_winner("b")
        .with_default_open(true);
    ec_frame(card2, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Ship B"));
}

// 7. Full pointer workflow: metric switch, winner pick, post-confirm UI & floating toast, no fold chevron
fn test_pointer_workflow_post_confirm_and_toast() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 60.0);
    defer kui_ui::set_test_clock(false);

    var card = kui_experiment_card::new("xc-flow").with_default_open(true);
    let base = kui_ui::eid_hash("xc-flow");

    ec_frame(card, ui, dl);
    ec_frame(card, ui, dl);

    // No extra fold chevron in header!
    assert(!kui_ui::drawlist_has_text(dl, "▾"));
    assert(!kui_ui::drawlist_has_text(dl, "▸"));
    // No 2nd sub_meta line inside variant rows!
    assert(!kui_ui::drawlist_has_text(dl, "Control baseline"));
    assert(kui_ui::drawlist_has_text(dl, "Pick a winner"));

    // Click Revenue tab -> switches metric cleanly
    click_eid(ui, kui_experiment_card::metric_btn_eid(base, "revenue"));
    ec_frame(card, ui, dl);
    assert(card.active_metric() == "revenue");
    kui_ui::advance_test_clock(0.35);
    ec_frame(card, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "$18.40"));
    assert(kui_ui::drawlist_has_text(dl, "$19.10"));
    assert(kui_ui::drawlist_has_text(dl, "$21.60"));
    assert(kui_ui::drawlist_has_text(dl, "+3.8%"));
    assert(kui_ui::drawlist_has_text(dl, "+17.4%"));

    // Click variant C -> picks C, shows default action prefix "Pick winner C" (NOT hardcoded "Ship C")
    click_eid(ui, kui_experiment_card::vrow_eid(base, "c"));
    ec_frame(card, ui, dl);
    let w_id, has_w = card.winner();
    assert(has_w && w_id == "c");
    // Move mouse away from variant row so footer swaps to selected state
    move_mouse(ui, 900.0, 700.0);
    ec_frame(card, ui, dl);
    kui_ui::advance_test_clock(0.30);
    ec_frame(card, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Selected C · 94% confidence"));
    assert(kui_ui::drawlist_has_text(dl, "Pick winner C"));

    // Click confirm button -> status becomes "Winner C", button becomes "Confirmed C" (NO "Reset"!),
    // and floating `pro_timed_toast` emits "Picked winner C"!
    click_eid(ui, kui_experiment_card::confirm_btn_eid(base));
    ec_frame(card, ui, dl);
    let c_id, has_c = card.confirmed_winner();
    assert(has_c && c_id == "c");
    kui_ui::advance_test_clock(0.25);
    ec_frame(card, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Winner C"));
    assert(kui_ui::drawlist_has_text(dl, "Confirmed C"));
    assert(kui_ui::drawlist_has_text(dl, "Picked winner C"));
    assert(!kui_ui::drawlist_has_text(dl, "Reset"));
    assert(has_node_eid(ui, kui_experiment_card::toast_eid(base)));

    // After 2.65s toast auto-dismisses
    kui_ui::advance_test_clock(2.65);
    ec_frame(card, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "Picked winner C"));
    assert(!has_node_eid(ui, kui_experiment_card::toast_eid(base)));
}

// 8. Native keyboard navigation (`Return`, `Space`, `Escape`, `Left`, `Right`)
fn test_keyboard_navigation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 70.0);
    defer kui_ui::set_test_clock(false);

    var card = kui_experiment_card::new("xc-kb");
    let base = kui_ui::eid_hash("xc-kb");
    ec_frame(card, ui, dl);
    assert(!card.is_open());

    // Focus card container & verify Left/Right do nothing while folded
    ui.set_focus(base, true);
    press_key(ui, "Right");
    ec_frame(card, ui, dl);
    assert(card.active_metric() == "conversion");
    assert(!card.is_open());

    // Return opens card
    press_key(ui, "Return");
    ec_frame(card, ui, dl);
    assert(card.is_open());

    // Right steps metrics: conversion -> revenue -> retention -> conversion
    press_key(ui, "Right");
    ec_frame(card, ui, dl);
    assert(card.active_metric() == "revenue");
    press_key(ui, "Right");
    ec_frame(card, ui, dl);
    assert(card.active_metric() == "retention");
    press_key(ui, "Right");
    ec_frame(card, ui, dl);
    assert(card.active_metric() == "conversion");

    // Left wraps backward: conversion -> retention -> revenue
    press_key(ui, "Left");
    ec_frame(card, ui, dl);
    assert(card.active_metric() == "retention");
    press_key(ui, "Left");
    ec_frame(card, ui, dl);
    assert(card.active_metric() == "revenue");

    // Escape folds card even when focus is on a descendant (e.g. a variant row)
    ui.set_focus(kui_experiment_card::vrow_eid(base, "b"), true);
    press_key(ui, "Escape");
    ec_frame(card, ui, dl);
    assert(!card.is_open());

    // Space toggles card open and closed when focused on card container
    ui.set_focus(base, true);
    press_key(ui, "Space");
    ec_frame(card, ui, dl);
    assert(card.is_open());
    press_key(ui, "Space");
    ec_frame(card, ui, dl);
    assert(!card.is_open());

    // Head button also toggles on Return without double-toggling
    ui.set_focus(kui_experiment_card::head_btn_eid(base), true);
    press_key(ui, "Return");
    ec_frame(card, ui, dl);
    assert(card.is_open());
    press_key(ui, "Return");
    ec_frame(card, ui, dl);
    assert(!card.is_open());
}

// 9. Loading skeleton & Empty states (including ZH i18n)
fn test_loading_and_empty_states() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 80.0);
    defer kui_ui::set_test_clock(false);

    // Loading skeleton state
    var load_card = kui_experiment_card::new("xc-load").with_loading(true);
    let lbase = kui_ui::eid_hash("xc-load");
    ec_frame(load_card, ui, dl);
    assert(has_node_eid(ui, kui_experiment_card::loading_eid(lbase)));
    let lb = ui.bounds_of(kui_experiment_card::loading_eid(lbase));
    assert(abs(lb.size.width - 340.0) < 1.0);
    assert(lb.size.height > 40.0 && lb.size.height < 80.0);
    assert(ui.needs_redraw); // shimmer animating

    // Loading state under reduced motion requests zero RAF
    ui.reduced_motion = true;
    ec_frame(load_card, ui, dl);
    assert(!ui.needs_redraw);
    ui.reduced_motion = false;

    // Empty state via `with_empty(true)` (EN)
    var emp_card = kui_experiment_card::new("xc-empty").with_empty(true);
    ec_frame(emp_card, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "No active variants"));
    assert(kui_ui::drawlist_has_text(dl, "Add at least two variants to compare conversion and confidence."));

    // Empty state via empty variants slice (ZH)
    let none: kui_experiment_card::ExperimentVariant[0] = [];
    var emp_zh = kui_experiment_card::new("xc-empty-zh").with_variants(none);
    ui.chinese = true;
    ec_frame(emp_zh, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "暂无实验分组"));
    assert(kui_ui::drawlist_has_text(dl, "添加至少两个实验变体以对比转化率与置信度。"));
    ui.chinese = false;
}

// 10. Strict Reduced-Motion Compliance (`ui.reduced_motion` AND `kui::disabled_motion()`)
fn test_reduced_motion_compliance() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 90.0);
    defer kui_ui::set_test_clock(false);
    defer kui::reset_theme();

    // Test global theme reduced_motion (`kui::disabled_motion() == true`) while `ui.reduced_motion == false`!
    ui.reduced_motion = false;
    kui::theme_global_mut().reduced_motion = true;
    assert(kui::disabled_motion());

    var card = kui_experiment_card::new("xc-rm");
    let base = kui_ui::eid_hash("xc-rm");
    ec_frame(card, ui, dl);
    assert(!ui.needs_redraw);

    // Open card -> snaps directly to full open height (no intermediate fold animation)
    card.toggle_open();
    ec_frame(card, ui, dl); // frame 1 measures pill bounds
    ec_frame(card, ui, dl); // frame 2 settled
    assert(!ui.needs_redraw);

    // Switch metric & pick winner -> snaps immediately (spotlights & rolling numbers settled in 1 frame)
    card.set_metric("revenue");
    card.toggle_pick_winner("c");
    ec_frame(card, ui, dl);
    let spot_a, act_a = card.variant_spotlights[0].dim.value(true);
    assert(!act_a && abs(spot_a - 0.32) < 0.01);
    assert(kui_ui::drawlist_has_text(dl, "$21.60"));
    assert(!ui.needs_redraw);
}

// 11. Responsive Desktop 1280px (exact 340px max_w) & Mobile 390px / 300px layout
fn test_responsive_desktop_and_mobile_layout() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 110.0);
    defer kui_ui::set_test_clock(false);

    var card = kui_experiment_card::new("xc-resp")
        .with_default_open(true)
        .with_default_metric("revenue")
        .with_default_winner("c");
    let base = kui_ui::eid_hash("xc-resp");

    // Desktop 1280x760: exact 340px card width (NOT 420px!)
    ec_frame(card, ui, dl, 1280.0, 760.0);
    let desk_b = ui.bounds_of(base);
    assert(abs(desk_b.size.width - 340.0) < 1.0);
    assert(desk_b.size.height > 260.0 && desk_b.size.height < 360.0);

    // Check every child element fits inside card horizontal bounds
    let head_b = ui.bounds_of(kui_experiment_card::head_btn_eid(base));
    let msw_b = ui.bounds_of(kui_experiment_card::msw_eid(base));
    let row_a_b = ui.bounds_of(kui_experiment_card::vrow_eid(base, "a"));
    let row_b_b = ui.bounds_of(kui_experiment_card::vrow_eid(base, "b"));
    let row_c_b = ui.bounds_of(kui_experiment_card::vrow_eid(base, "c"));
    let conf_b = ui.bounds_of(kui_experiment_card::confirm_btn_eid(base));
    assert(head_b.origin.x + head_b.size.width <= desk_b.origin.x + desk_b.size.width + 0.5);
    assert(msw_b.origin.x + msw_b.size.width <= desk_b.origin.x + desk_b.size.width + 0.5);
    assert(row_c_b.origin.x + row_c_b.size.width <= desk_b.origin.x + desk_b.size.width + 0.5);
    assert(conf_b.origin.x + conf_b.size.width <= desk_b.origin.x + desk_b.size.width + 0.5);
    // Compact single-line rows properly stacked vertically without overlap
    assert(row_a_b.size.height > 30.0 && row_a_b.size.height < 52.0);
    assert(row_b_b.origin.y >= row_a_b.origin.y + row_a_b.size.height - 0.5);
    assert(row_c_b.origin.y >= row_b_b.origin.y + row_b_b.size.height - 0.5);

    // Mobile 390x844 inside 358px stage padding: clamps to 340px
    ec_boxed_frame(card, ui, dl, 358.0, 390.0, 844.0);
    let mob_b = ui.bounds_of(base);
    assert(abs(mob_b.size.width - 340.0) < 1.0);
    assert(mob_b.origin.x + mob_b.size.width <= 358.5);

    // Narrow 300px mobile container: shrinks cleanly to 300px with zero horizontal overflow!
    ec_boxed_frame(card, ui, dl, 300.0, 390.0, 844.0);
    let nar_b = ui.bounds_of(base);
    assert(abs(nar_b.size.width - 300.0) < 1.0);
    let nar_msw = ui.bounds_of(kui_experiment_card::msw_eid(base));
    let nar_row = ui.bounds_of(kui_experiment_card::vrow_eid(base, "c"));
    let nar_conf = ui.bounds_of(kui_experiment_card::confirm_btn_eid(base));
    assert(nar_msw.origin.x + nar_msw.size.width <= nar_b.origin.x + nar_b.size.width + 0.5);
    assert(nar_row.origin.x + nar_row.size.width <= nar_b.origin.x + nar_b.size.width + 0.5);
    assert(nar_conf.origin.x + nar_conf.size.width <= nar_b.origin.x + nar_b.size.width + 0.5);
}

// 12. Session-isolated `demo(ui)` across preview slots (`previews[16]` + `begin_demo`) & story defaults
fn test_demo_story_defaults_and_session_isolation() {
    kui::reset_theme();
    kui_ui::set_test_clock(true, 120.0);
    defer kui_ui::set_test_clock(false);

    // Slot 0: starts unfolded on "revenue" matching `affect_pro.rs`
    var ui0 = kui_ui::Ui { .. };
    var dl0 = kui_ui::DrawList { .. };
    kui::init(ui0);
    ui0.preview_slot = 0;
    ui0.reduced_motion = true;
    demo_frame(ui0, dl0);
    demo_frame(ui0, dl0);
    assert(kui_ui::drawlist_has_text(dl0, "Signup button copy"));
    assert(kui_ui::drawlist_has_text(dl0, "$18.40"));
    assert(kui_ui::drawlist_has_text(dl0, "$21.60"));
    assert(kui_ui::drawlist_has_text(dl0, "+17.4%"));
    assert(kui_ui::drawlist_has_text(dl0, "Pick a winner"));

    // Mutate slot 0: switch to conversion & pick winner B
    let base0 = kui_ui::eid_hash("experiment-card");
    click_eid(ui0, kui_experiment_card::metric_btn_eid(base0, "conversion"));
    demo_frame(ui0, dl0);
    click_eid(ui0, kui_experiment_card::vrow_eid(base0, "b"));
    demo_frame(ui0, dl0);
    assert(kui_ui::drawlist_has_text(dl0, "4.2%"));
    assert(kui_ui::drawlist_has_text(dl0, "Pick winner B"));

    // Slot 1 is completely isolated and unaffected by slot 0's mutations!
    var ui1 = kui_ui::Ui { .. };
    var dl1 = kui_ui::DrawList { .. };
    kui::init(ui1);
    ui1.preview_slot = 1;
    ui1.reduced_motion = true;
    demo_frame(ui1, dl1);
    assert(kui_ui::drawlist_has_text(dl1, "$18.40"));
    assert(kui_ui::drawlist_has_text(dl1, "Pick a winner"));
    assert(!kui_ui::drawlist_has_text(dl1, "Pick winner B"));

    // Fresh Ui in slot 0 reinitializes via `begin_demo` cleanly back to story defaults
    var ui0_fresh = kui_ui::Ui { .. };
    var dl0_fresh = kui_ui::DrawList { .. };
    kui::init(ui0_fresh);
    ui0_fresh.preview_slot = 0;
    ui0_fresh.reduced_motion = true;
    demo_frame(ui0_fresh, dl0_fresh);
    assert(kui_ui::drawlist_has_text(dl0_fresh, "$18.40"));
    assert(kui_ui::drawlist_has_text(dl0_fresh, "Pick a winner"));
    assert(!kui_ui::drawlist_has_text(dl0_fresh, "Pick winner B"));
}

fn main() {
    test_computes_deltas_and_confirms_winner();
    test_honors_lower_is_better_metrics();
    test_unfolded_card_animates_winner_spotlight_and_metric_switch();
    test_hover_unfold_and_click_trigger();
    test_negative_red_lift_and_all_tones();
    test_zero_control_guard_and_builders();
    test_pointer_workflow_post_confirm_and_toast();
    test_keyboard_navigation();
    test_loading_and_empty_states();
    test_reduced_motion_compliance();
    test_responsive_desktop_and_mobile_layout();
    test_demo_story_defaults_and_session_isolation();
}
