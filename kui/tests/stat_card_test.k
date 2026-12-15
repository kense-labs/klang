// Comprehensive unit, layout, motion, and interaction parity tests for KUI Pro `stat-card`:
//   1. Port of Rust unit test 1: `lower_is_better_inverts_good_and_bad_delta_semantics`
//      + neutral `0.0%` & absent-change semantics
//   2. Port of Rust unit test 2: `standalone_single_card_supports_inline_layout_and_link_mode`
//      + Inline 44% layout, Role.Link, floating "Opened {href}" pro_timed_toast, footer, icon,
//        text_override, interactive=false, selected=false dim, StatSparkKind.Line, custom labels
//   3. Click bug fix on lower sparkline half (`spark_wrap`), CursorStyle.Crosshair, real label
//      hover tag + animated presence, Escape/Return/Space keyboard interactions
//   4. Neutral `0.0%` delta badge (gray badge WITHOUT triangle arrow in light & dark modes)
//   5. Tokens (`257.7M <-> 1.08B`) & all 4 cards rolling number + delta roll + 0.32s resampled
//      spark morph + `pro_swap_label` + `pro_pill_indicator` on `7D <-> 30D`
//   6. Vertical linear gradient area fill (`0.22/0.16 -> 0.0`, NOT flat), Line-only stroke,
//      Bars hover dimming, and hover lift / press depression tactile springs
//   7. Responsive layout: Desktop 1280px (2x2 grid, 640px) & Mobile 390px (1-column wrap, NO 154px squeeze)
//   8. Loading skeleton, empty state (`ProIcon.UsageChart`), Light/Dark border tokens & ZH i18n
//   9. Strict reduced-motion compliance (`ui.reduced_motion` AND `kui::disabled_motion()`)
//  10. Session-isolated `demo(ui)` across preview slots (`previews[16]` + `begin_demo`).

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.stat_card;

fn sc_frame(
    sc: kui_stat_card::StatCard&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 800.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = sc.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn sc_boxed_frame(
    sc: kui_stat_card::StatCard&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    box_w: f32,
    vp_w: f32 = 390.0,
    vp_h: f32 = 844.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(vp_w, vp_h);
    let el = sc.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_start()
        .child(kui_ui::div(ui).w(box_w).flex_col().child(el));
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn demo_frame(
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 800.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_stat_card::demo(ui);
    let root = kui_ui::div(ui).size_full().flex_col().child(el);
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

fn has_node_eid(ui: const kui_ui::Ui&, id: u64) -> bool {
    find_node_idx(ui, id) >= 0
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

fn move_mouse(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
}

fn count_svg_descendants(ui: const kui_ui::Ui&, root_idx: i64) -> i64 {
    var stack: i64[>..] = [];
    stack.push(root_idx);
    var count: i64 = 0;
    while stack.len > 0 {
        let cur = stack[stack.len - 1];
        stack.resize(stack.len - 1);
        if ui.nodes[cur].payload == kui_ui::NodePayloadKind.Svg {
            count += 1;
        }
        var c = ui.nodes[cur].first_child as i64;
        while c >= 0 {
            stack.push(c);
            c = ui.nodes[c].next_sibling;
        }
    }
    count
}

// 1. Direct port of Rust unit test 1: `lower_is_better_inverts_good_and_bad_delta_semantics`
fn test_lower_is_better_inverts_good_and_bad_delta_semantics() {
    let spend = kui_stat_card::item_new("spend", "Spend", 2741.0)
        .with_change(16.5, "vs last week");
    let sp_good, sp_ok = spend.is_change_good();
    assert(sp_ok && sp_good);

    let latency = kui_stat_card::item_new("lat", "Avg. latency", 1.18)
        .with_change(-6.1, "vs last week")
        .with_lower_is_better(true);
    let lat_good, lat_ok = latency.is_change_good();
    assert(lat_ok && lat_good);

    let errors = kui_stat_card::item_new("err", "Error rate", 0.35)
        .with_change(12.3, "vs last week")
        .with_lower_is_better(true);
    let err_good, err_ok = errors.is_change_good();
    assert(err_ok && !err_good);

    // Neutral 0.0% delta returns None regardless of lower_is_better
    let flat_up = kui_stat_card::item_new("flat1", "Flat", 100.0).with_change(0.0, "vs last week");
    let _, flat1_ok = flat_up.is_change_good();
    assert(!flat1_ok);

    let flat_down = kui_stat_card::item_new("flat2", "Flat", 100.0)
        .with_change(-0.0000001, "vs last week")
        .with_lower_is_better(true);
    let _, flat2_ok = flat_down.is_change_good();
    assert(!flat2_ok);

    // Absent change returns None
    let no_chg = kui_stat_card::item_new("plain", "Plain", 42.0);
    let _, no_ok = no_chg.is_change_good();
    assert(!no_ok);
}

// 2. Direct port of Rust unit test 2: `standalone_single_card_supports_inline_layout_and_link_mode`
//    plus full standalone builder coverage (icon, footer, text_override, interactive, selected, Line, custom labels)
fn test_standalone_single_card_supports_inline_layout_and_link_mode() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    let q_labels: (const u8[:])[4] = ["Q1", "Q2", "Q3", "Q4"];
    let q_vals: f64[4] = [412.0, 455.0, 398.0, 470.0];
    let spark = kui_stat_card::spark_spec_new(kui_stat_card::StatSparkKind.Area, q_labels, q_vals)
        .with_format(1.0, 0, "$", "");

    var card = kui_stat_card::single("spend-card", "Spend", 2741.0)
        .with_format(1000.0, 1, "$", "k")
        .with_change(16.5, "vs last week")
        .with_icon(kui::ProIcon.Coins)
        .with_spark(spark)
        .with_layout(kui_stat_card::StatCardLayout.Inline)
        .with_footer("Billing cycle closes Mar 31")
        .with_href("/analytics/spend");

    let spec = card.item();
    assert(spec.label == "Spend");
    assert(spec.layout == kui_stat_card::StatCardLayout.Inline);
    assert(spec.has_href && spec.href == "/analytics/spend");
    assert(spec.has_icon && spec.icon == kui::ProIcon.Coins);
    assert(spec.has_footer && spec.footer == "Billing cycle closes Mar 31");
    assert(spec.interactive);

    let base = kui_ui::eid_hash("spend-card");
    let tile_id = kui_stat_card::tile_card_eid(base, "single");
    let spark_id = kui_stat_card::tile_spark_eid(tile_id);

    sc_frame(card, ui, dl);
    sc_frame(card, ui, dl);

    // Standalone card max_w(340), Role.Link, leading icon SVG, footer & headline text
    let card_b = ui.bounds_of(tile_id);
    assert(card_b.size.width <= 340.5 && card_b.size.width >= 338.0);
    let tile_idx = find_node_idx(ui, tile_id);
    assert(tile_idx >= 0);
    assert(ui.nodes[tile_idx].style.has_explicit_role && ui.nodes[tile_idx].style.role == kgpui::Role.Link);
    assert(ui.nodes[tile_idx].style.tab_index == 0);
    assert(kui_ui::drawlist_has_text(dl, "Spend"));
    assert(kui_ui::drawlist_has_text(dl, "$2.7k"));
    assert(kui_ui::drawlist_has_text(dl, "16.5%"));
    assert(kui_ui::drawlist_has_text(dl, "vs last week"));
    assert(kui_ui::drawlist_has_text(dl, "Billing cycle closes Mar 31"));
    // Leading icon SVG + delta triangle SVG = 2 SVGs inside tile
    assert(count_svg_descendants(ui, tile_idx) == 2);

    // Inline layout places sparkline on the RIGHT side (NOT below full-width stacked)
    let sp_b = ui.bounds_of(spark_id);
    assert(sp_b.origin.x > card_b.origin.x + card_b.size.width * 0.45);
    assert(sp_b.size.width < card_b.size.width * 0.50 && sp_b.size.width >= 95.0);

    // Hovering sparkline displays REAL custom label ("Q4") from StatSparkSpec (NOT hardcoded "Mar ")!
    move_mouse(ui, sp_b.origin.x + sp_b.size.width - 2.0, sp_b.origin.y + 20.0);
    sc_frame(card, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "$470"));
    assert(kui_ui::drawlist_has_text(dl, "Q4"));
    assert(!kui_ui::drawlist_has_text(dl, "Mar 6"));

    // Clicking standalone link card emits Activated with href AND displays floating "Opened /analytics/spend" toast!
    card.clear_events();
    click_eid(ui, tile_id);
    sc_frame(card, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Opened /analytics/spend"));
    assert(has_node_eid(ui, kui_stat_card::toast_eid(base)));

    let evs = card.take_events();
    assert(evs.len >= 1);
    var act_ok = false;
    var saw_leave = false;
    var ev_i: i64 = 0;
    while ev_i < evs.len {
        match evs[ev_i] {
            Activated ev => {
                if ev.id == "single" && ev.has_href && ev.href == "/analytics/spend" {
                    act_ok = true;
                }
            },
            SparkHoverChanged ev => {
                if ev.card_id == "single" && !ev.has_index {
                    saw_leave = true;
                }
            },
            _ => {},
        }
        ev_i += 1;
    }
    assert(act_ok && saw_leave);

    // Advance past 2.60s toast lifetime -> toast dismisses cleanly
    kui_ui::advance_test_clock(2.8);
    sc_frame(card, ui, dl);
    assert(!has_node_eid(ui, kui_stat_card::toast_eid(base)));

    // Verify with_text_value, with_interactive(false), with_selected(false) dimming, and StatSparkKind.Line
    var txt_card = kui_stat_card::new("txt-card")
        .with_label("Uptime")
        .with_text_value("99.98%")
        .with_interactive(false)
        .with_selected(false)
        .with_spark(
            kui_stat_card::spark_spec_new(kui_stat_card::StatSparkKind.Line, q_labels, q_vals)
                .with_color(kui_ui::rgb(0x13b3a0))
        );
    let txt_base = kui_ui::eid_hash("txt-card");
    let txt_tile_id = kui_stat_card::tile_card_eid(txt_base, txt_card.item().id);
    sc_frame(txt_card, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Uptime"));
    assert(kui_ui::drawlist_has_text(dl, "99.98%"));
    let txt_tile_idx = find_node_idx(ui, txt_tile_id);
    assert(txt_tile_idx >= 0);
    // Non-interactive card has no tab_index(0)
    assert(ui.nodes[txt_tile_idx].style.tab_index < 0);
    // selected=Some(false) dims body to 0.46
    let body_idx = ui.nodes[txt_tile_idx].first_child as i64;
    assert(body_idx >= 0 && abs(ui.nodes[body_idx].style.opacity - 0.46) < 0.02);
    // StatSparkKind.Line has stroke-only vertices (zero translucent gradient fill vertices!)
    let txt_sp_idx = find_node_idx(ui, kui_stat_card::tile_spark_eid(txt_tile_id));
    assert(txt_sp_idx >= 0);
    let line_canvas_idx = ui.nodes[txt_sp_idx].first_child as i64;
    assert(line_canvas_idx >= 0 && ui.nodes[line_canvas_idx].tri_count > 0);
    var vi: i64 = 0;
    while vi < ui.nodes[line_canvas_idx].tri_count {
        let vtx = ui.custom_verts[(ui.nodes[line_canvas_idx].tri_start + vi) as i64];
        assert(vtx.a > 0.90);
        vi += 1;
    }
}

// 3. Click Bug Fix on Lower Sparkline Half + Crosshair Cursor + Hover Tag Presence + Keyboard
fn test_click_sparkline_half_crosshair_hover_tag_and_keyboard() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var sc = kui_stat_card::new("sc-click");
    let base = kui_ui::eid_hash("sc-click");
    let spend_tile = kui_stat_card::tile_card_eid(base, "spend");
    let spend_spark = kui_stat_card::tile_spark_eid(spend_tile);
    let tokens_tile = kui_stat_card::tile_card_eid(base, "tokens");

    sc_frame(sc, ui, dl);
    sc_frame(sc, ui, dl);

    // Hover inside spark_wrap of Spend -> Crosshair cursor + SparkHoverChanged event + hover tag
    let sb = ui.bounds_of(spend_spark);
    assert(sb.size.width > 100.0 && abs(sb.size.height - 40.0) < 0.5);
    let sp_node_idx = find_node_idx(ui, spend_spark);
    assert(sp_node_idx >= 0 && ui.nodes[sp_node_idx].style.cursor == kgpui::CursorStyle.Crosshair);
    sc.clear_events();
    move_mouse(ui, sb.origin.x + 2.0, sb.origin.y + 20.0);
    kui_ui::dispatch_events(ui);
    assert(ui.active_cursor == kgpui::CursorStyle.Crosshair);
    sc_frame(sc, ui, dl);
    assert(sc.has_hovered_spark && sc.hovered_spark_id == "spend" && sc.hovered_spark_idx == 0);
    let hov_evs = sc.take_events();
    assert(hov_evs.len == 1);
    let saw_hov = match hov_evs[0] {
        SparkHoverChanged ev => ev.card_id == "spend" && ev.has_index && ev.index == 0,
        _ => false,
    };
    assert(saw_hov);

    // Advance 0.12s into hover tag enter animation -> tag visible with real "Mar 3" & "$435"
    kui_ui::advance_test_clock(0.12);
    sc_frame(sc, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "$435"));
    assert(kui_ui::drawlist_has_text(dl, "Mar 3"));

    // CRITICAL BUG FIX: clicking directly inside the lower sparkline half (`spend_spark`) MUST select Spend!
    sc.clear_events();
    click_eid(ui, spend_spark);
    sc_frame(sc, ui, dl);
    assert(sc.has_selected_showcase && sc.selected_showcase_id == "spend");
    let act_evs = sc.take_events();
    var saw_spend_act = false;
    var ei: i64 = 0;
    while ei < act_evs.len {
        match act_evs[ei] {
            Activated ev => { if ev.id == "spend" { saw_spend_act = true; } },
            _ => {},
        }
        ei += 1;
    }
    assert(saw_spend_act);

    // Verify selected border is p.blue.opacity(0.48) and sibling Tokens dims smoothly toward 0.46
    let spend_idx = find_node_idx(ui, spend_tile);
    assert(spend_idx >= 0 && abs(ui.nodes[spend_idx].style.border_color.a - 0.48) < 0.02);
    kui_ui::advance_test_clock(0.40);
    sc_frame(sc, ui, dl);
    let tok_idx = find_node_idx(ui, tokens_tile);
    assert(tok_idx >= 0);
    let tok_body = ui.nodes[tok_idx].first_child as i64;
    assert(tok_body >= 0 && abs(ui.nodes[tok_body].style.opacity - 0.46) < 0.03);

    // Clicking sparkline half again toggles selection off!
    click_eid(ui, spend_spark);
    sc_frame(sc, ui, dl);
    assert(!sc.has_selected_showcase);

    // Move mouse away -> spark hover clears and tag animates out over 0.15s then vanishes
    move_mouse(ui, 2.0, 2.0);
    sc_frame(sc, ui, dl);
    assert(!sc.has_hovered_spark);
    kui_ui::advance_test_clock(0.30);
    sc_frame(sc, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "Mar 3"));

    // Keyboard: focus Tokens tile and activate via Return, then Space, then Escape
    ui.set_focus(tokens_tile, true);
    sc_frame(sc, ui, dl);
    kui_ui::press_key(ui, "Return");
    sc_frame(sc, ui, dl);
    assert(sc.has_selected_showcase && sc.selected_showcase_id == "tokens");

    kui_ui::press_key(ui, "Escape");
    sc_frame(sc, ui, dl);
    assert(!sc.has_selected_showcase);

    ui.set_focus(tokens_tile, true);
    sc_frame(sc, ui, dl);
    kui_ui::press_key(ui, "Space");
    sc_frame(sc, ui, dl);
    assert(sc.has_selected_showcase && sc.selected_showcase_id == "tokens");
}

// 4. Neutral `0.0%` Delta Badge: Neutral Gray WITHOUT Triangle Arrow (Light & Dark)
fn test_neutral_zero_delta_badge_has_no_arrow() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 30.0);
    defer kui_ui::set_test_clock(false);

    var flat = kui_stat_card::single("flat-card", "Churn", 2.4)
        .with_format(1.0, 1, "", "%")
        .with_change(0.0, "vs last week")
        .with_lower_is_better(true);
    let base = kui_ui::eid_hash("flat-card");
    let tile_id = kui_stat_card::tile_card_eid(base, "single");

    // Light mode
    sc_frame(flat, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "0.0%"));
    assert(kui_ui::drawlist_has_text(dl, "vs last week"));
    let tile_idx_l = find_node_idx(ui, tile_id);
    assert(tile_idx_l >= 0);
    // ZERO SVG triangles inside neutral 0.0% card!
    assert(count_svg_descendants(ui, tile_idx_l) == 0);

    // Dark mode
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui);
    sc_frame(flat, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "0.0%"));
    let tile_idx_d = find_node_idx(ui, tile_id);
    assert(tile_idx_d >= 0);
    assert(count_svg_descendants(ui, tile_idx_d) == 0);

    kui::reset_theme();
}

// 5. Tokens `257.7M <-> 1.08B` Smooth Morph + All 4 Cards Rolling + 0.32s Spark Morph + Pill + Swap Label
fn test_tokens_and_all_four_cards_animate_smoothly_on_range_switch() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 40.0);
    defer kui_ui::set_test_clock(false);

    var sc = kui_stat_card::new("sc-morph");
    let base = kui_ui::eid_hash("sc-morph");
    let r7_id = kui_stat_card::rng_btn_eid(base, "7d");
    let r30_id = kui_stat_card::rng_btn_eid(base, "30d");
    let tok_tile = kui_stat_card::tile_card_eid(base, "tokens");
    let tok_val_eid = kui_stat_card::tile_val_eid(tok_tile);
    let spend_val_eid = kui_stat_card::tile_val_eid(kui_stat_card::tile_card_eid(base, "spend"));
    let lat_val_eid = kui_stat_card::tile_val_eid(kui_stat_card::tile_card_eid(base, "latency"));
    let err_val_eid = kui_stat_card::tile_val_eid(kui_stat_card::tile_card_eid(base, "errors"));

    // Initial settle on 7D
    sc_frame(sc, ui, dl);
    sc_frame(sc, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "$2.7k"));
    assert(kui_ui::drawlist_has_text(dl, "257.7M"));
    assert(kui_ui::drawlist_has_text(dl, "1.18s"));
    assert(kui_ui::drawlist_has_text(dl, "0.35%"));
    assert(kui_ui::drawlist_has_text(dl, "vs last week"));

    // Switch 7D -> 30D
    sc.clear_events();
    click_eid(ui, r30_id);
    sc_frame(sc, ui, dl);
    assert(sc.active_range == "30d");
    let rng_evs = sc.take_events();
    assert(rng_evs.len == 1);
    let rng_ok = match rng_evs[0] {
        RangeChanged ev => ev.range == "30d",
        _ => false,
    };
    assert(rng_ok);
    assert(ui.needs_redraw);

    // Mid-transition at +0.08s: ALL 4 rolling numbers (INCLUDING Tokens!) & ALL 4 spark morphs are active!
    kui_ui::advance_test_clock(0.08);
    sc_frame(sc, ui, dl);
    assert(ui.needs_redraw);
    // CRITICAL BUG FIX VERIFIED: Tokens (`idx == 1`) rolls smoothly between 257.7 and 1.08 instead of snapping!
    assert(!kui_ui::drawlist_has_text(dl, "257.7M"));
    assert(!kui_ui::drawlist_has_text(dl, "1.08B"));
    assert(ui.state_of(tok_val_eid).clock.start_secs >= 0.0);
    assert(ui.state_of(spend_val_eid).clock.start_secs >= 0.0);
    assert(ui.state_of(lat_val_eid).clock.start_secs >= 0.0);
    assert(ui.state_of(err_val_eid).clock.start_secs >= 0.0);
    // All 4 sparkline morph clocks (0.32s resampled 7 -> 14 pts) are active!
    assert(sc.morph_slots[0].clock.start_secs >= 0.0 && sc.morph_slots[0].to_vals.len == 14);
    assert(sc.morph_slots[1].clock.start_secs >= 0.0 && sc.morph_slots[1].to_vals.len == 14);
    assert(sc.morph_slots[2].clock.start_secs >= 0.0 && sc.morph_slots[2].to_vals.len == 14);
    assert(sc.morph_slots[3].clock.start_secs >= 0.0 && sc.morph_slots[3].to_vals.len == 14);

    // Settle after +0.85s -> final 30D figures & zero RAF burn
    kui_ui::advance_test_clock(0.85);
    sc_frame(sc, ui, dl);
    sc_frame(sc, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "$11.4k"));
    assert(kui_ui::drawlist_has_text(dl, "1.08B"));
    assert(kui_ui::drawlist_has_text(dl, "1.24s"));
    assert(kui_ui::drawlist_has_text(dl, "0.29%"));
    assert(kui_ui::drawlist_has_text(dl, "21.8%"));
    assert(kui_ui::drawlist_has_text(dl, "14.4%"));
    assert(kui_ui::drawlist_has_text(dl, "4.2%"));
    assert(kui_ui::drawlist_has_text(dl, "8.6%"));
    assert(kui_ui::drawlist_has_text(dl, "vs last month"));
    assert(!ui.needs_redraw);

    // Switch back 30D -> 7D -> Tokens rolls smoothly back to 257.7M!
    click_eid(ui, r7_id);
    sc_frame(sc, ui, dl);
    kui_ui::advance_test_clock(0.08);
    sc_frame(sc, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "1.08B"));
    assert(!kui_ui::drawlist_has_text(dl, "257.7M"));
    kui_ui::advance_test_clock(0.85);
    sc_frame(sc, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "$2.7k"));
    assert(kui_ui::drawlist_has_text(dl, "257.7M"));
    assert(kui_ui::drawlist_has_text(dl, "vs last week"));
}

// 6. Vertical Linear Gradient Area Fill (`0.22/0.16 -> 0.0`) & Hover Lift / Press Depression Springs
fn test_area_vertical_gradient_and_tactile_hover_press() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::init(ui);
    ui.dark_mode = true;
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 50.0);
    defer kui_ui::set_test_clock(false);

    var sc = kui_stat_card::new("sc-grad");
    let base = kui_ui::eid_hash("sc-grad");
    let spend_tile = kui_stat_card::tile_card_eid(base, "spend");
    let spend_spark = kui_stat_card::tile_spark_eid(spend_tile);

    sc_frame(sc, ui, dl);
    sc_frame(sc, ui, dl);

    // Verify Spend Area canvas has vertical linear gradient vertices: a == 0.0 at bottom AND a ~= 0.22 at top!
    let sp_idx = find_node_idx(ui, spend_spark);
    assert(sp_idx >= 0);
    let canvas_idx = ui.nodes[sp_idx].first_child as i64;
    assert(canvas_idx >= 0 && ui.nodes[canvas_idx].tri_count > 12);
    var has_zero_a = false;
    var has_grad_top_a = false;
    var vi: i64 = 0;
    while vi < ui.nodes[canvas_idx].tri_count {
        let vtx = ui.custom_verts[(ui.nodes[canvas_idx].tri_start + vi) as i64];
        if vtx.a <= 0.001 { has_zero_a = true; }
        if vtx.a >= 0.20 && vtx.a <= 0.24 { has_grad_top_a = true; }
        vi += 1;
    }
    assert(has_zero_a && has_grad_top_a);

    // Hover Spend tile -> lifts upward toward dy = -2.0px
    let tb = ui.bounds_of(spend_tile);
    move_mouse(ui, tb.origin.x + 20.0, tb.origin.y + 20.0);
    sc_frame(sc, ui, dl);
    kui_ui::advance_test_clock(0.30);
    sc_frame(sc, ui, dl);
    let t_idx_hov = find_node_idx(ui, spend_tile);
    assert(t_idx_hov >= 0 && ui.nodes[t_idx_hov].style.inset_top < -1.5);

    // MouseDown (press) on Spend tile -> depresses downward (+1.6 * press_amt -> dy around -0.4px!)
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: tb.origin.x + 20.0, y: tb.origin.y + 20.0, button: 1, .. }, "");
    sc_frame(sc, ui, dl);
    kui_ui::advance_test_clock(0.20);
    sc_frame(sc, ui, dl);
    let t_idx_prs = find_node_idx(ui, spend_tile);
    assert(t_idx_prs >= 0 && ui.nodes[t_idx_prs].style.inset_top > -0.9);

    kui::reset_theme();
}

// 7. Responsive Layout: Desktop 1280px (2x2 Grid, 640px) & Mobile 390px (1-Column Wrap, NO 154px Squeeze!)
fn test_responsive_desktop_1280_and_mobile_390_wrap() {
    var ui_d = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui_d);
    ui_d.reduced_motion = true;
    kui_ui::set_test_clock(true, 60.0);
    defer kui_ui::set_test_clock(false);

    var sc_d = kui_stat_card::new("sc-desk");
    let base_d = kui_ui::eid_hash("sc-desk");
    let d0_id = kui_stat_card::tile_card_eid(base_d, "spend");
    let d1_id = kui_stat_card::tile_card_eid(base_d, "tokens");
    let d2_id = kui_stat_card::tile_card_eid(base_d, "latency");
    let d3_id = kui_stat_card::tile_card_eid(base_d, "errors");

    sc_frame(sc_d, ui_d, dl, 1280.0, 800.0);
    sc_frame(sc_d, ui_d, dl, 1280.0, 800.0);

    let root_d = ui_d.bounds_of(base_d);
    let b0 = ui_d.bounds_of(d0_id);
    let b1 = ui_d.bounds_of(d1_id);
    let b2 = ui_d.bounds_of(d2_id);
    let b3 = ui_d.bounds_of(d3_id);
    assert(root_d.size.width <= 640.5 && root_d.size.width >= 638.0);
    // 2x2 grid on desktop: (0,1) same row, (2,3) same row below, each ~314px wide
    assert(abs(b0.origin.y - b1.origin.y) < 1.0);
    assert(b1.origin.x >= b0.origin.x + b0.size.width + 11.0);
    assert(b0.size.width >= 310.0 && b0.size.width <= 316.0);
    assert(b1.size.width >= 310.0 && b1.size.width <= 316.0);
    assert(abs(b2.origin.y - b3.origin.y) < 1.0);
    assert(b2.origin.y >= b0.origin.y + b0.size.height + 11.0);

    // Mobile 390px (AffectProStage 358px inner width with 16px side padding) -> 1-column wrap!
    var ui_m = kui_ui::Ui { .. };
    kui::init(ui_m);
    ui_m.reduced_motion = true;
    var sc_m = kui_stat_card::new("sc-mob");
    let base_m = kui_ui::eid_hash("sc-mob");
    let m0_id = kui_stat_card::tile_card_eid(base_m, "spend");
    let m1_id = kui_stat_card::tile_card_eid(base_m, "tokens");
    let m2_id = kui_stat_card::tile_card_eid(base_m, "latency");
    let m3_id = kui_stat_card::tile_card_eid(base_m, "errors");

    sc_boxed_frame(sc_m, ui_m, dl, 358.0, 390.0, 844.0);
    sc_boxed_frame(sc_m, ui_m, dl, 358.0, 390.0, 844.0);

    let m0 = ui_m.bounds_of(m0_id);
    let m1 = ui_m.bounds_of(m1_id);
    let m2 = ui_m.bounds_of(m2_id);
    let m3 = ui_m.bounds_of(m3_id);
    // CRITICAL BUG FIX VERIFIED: 1-column vertical stack at 390px mobile, full ~358px width (NOT squeezed to 154px)!
    assert(abs(m0.origin.x - m1.origin.x) < 1.0);
    assert(abs(m1.origin.x - m2.origin.x) < 1.0);
    assert(abs(m2.origin.x - m3.origin.x) < 1.0);
    assert(m1.origin.y >= m0.origin.y + m0.size.height + 11.0);
    assert(m2.origin.y >= m1.origin.y + m1.size.height + 11.0);
    assert(m3.origin.y >= m2.origin.y + m2.size.height + 11.0);
    assert(m0.size.width >= 355.0 && m0.size.width <= 358.5);
    assert(m1.size.width >= 355.0 && m1.size.width <= 358.5);
    assert(m2.size.width >= 355.0 && m2.size.width <= 358.5);
    assert(m3.size.width >= 355.0 && m3.size.width <= 358.5);
    // Sparkline fits cleanly inside mobile tile without overflow
    let m0_sp = ui_m.bounds_of(kui_stat_card::tile_spark_eid(m0_id));
    assert(m0_sp.size.width >= 320.0 && m0_sp.size.width <= m0.size.width - 30.0);
}

// 8. Loading Skeleton, Empty State (`ProIcon.UsageChart`), Light Border Parity & ZH Localization
fn test_loading_empty_borders_and_i18n() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 70.0);
    defer kui_ui::set_test_clock(false);

    // Light border token exact parity (0.065 rest)
    var sc_light = kui_stat_card::new("sc-light");
    let lbase = kui_ui::eid_hash("sc-light");
    sc_frame(sc_light, ui, dl);
    let lt_idx = find_node_idx(ui, kui_stat_card::tile_card_eid(lbase, "spend"));
    assert(lt_idx >= 0 && abs(ui.nodes[lt_idx].style.border_color.a - 0.065) < 0.003);

    // Loading skeleton state
    var sc_load = kui_stat_card::new("sc-load").with_loading(true);
    let load_base = kui_ui::eid_hash("sc-load");
    sc_frame(sc_load, ui, dl);
    sc_frame(sc_load, ui, dl);
    let load_tile = find_node_idx(ui, kui_stat_card::tile_card_eid(load_base, "spend"));
    assert(load_tile >= 0 && ui.nodes[load_tile].style.busy);
    assert(!kui_ui::drawlist_has_text(dl, "$2.7k"));
    // Zero RAF in loading state under reduced motion once pill bounds measured
    assert(!ui.needs_redraw);
    // With motion enabled, loading shimmer requests animation frames
    ui.reduced_motion = false;
    sc_frame(sc_load, ui, dl);
    assert(ui.needs_redraw);
    ui.reduced_motion = true;

    // Empty state (showcase & standalone)
    var sc_emp = kui_stat_card::new("sc-emp").with_empty(true);
    let emp_base = kui_ui::eid_hash("sc-emp");
    sc_frame(sc_emp, ui, dl);
    assert(has_node_eid(ui, kui_stat_card::empty_state_eid(emp_base)));
    assert(kui_ui::drawlist_has_text(dl, "No metric available"));
    assert(ui.bounds_of(emp_base).size.width <= 640.5);

    var single_emp = kui_stat_card::single("sc-semp", "Spend", 10.0).with_empty(true);
    let semp_base = kui_ui::eid_hash("sc-semp");
    sc_frame(single_emp, ui, dl);
    assert(ui.bounds_of(semp_base).size.width <= 320.5);

    // Chinese localization
    ui.chinese = true;
    kui::set_ui_language(kui::UiLanguage.Chinese);
    sc_frame(sc_emp, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "暂无指标数据"));
    sc_frame(sc_light, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "用量"));
    assert(kui_ui::drawlist_has_text(dl, "费用"));
    assert(kui_ui::drawlist_has_text(dl, "Token 用量"));
    assert(kui_ui::drawlist_has_text(dl, "平均延迟"));
    assert(kui_ui::drawlist_has_text(dl, "错误率"));
    assert(kui_ui::drawlist_has_text(dl, "较上周"));

    kui::set_ui_language(kui::UiLanguage.English);
    kui::reset_theme();
}

// 9. Strict Reduced-Motion Compliance (`kui::disabled_motion()` AND `ui.reduced_motion`)
fn test_reduced_motion_snaps_immediately_zero_raf() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    // Test via global theme reduced_motion (`kui::disabled_motion() == true`) even with `ui.reduced_motion = false`!
    ui.reduced_motion = false;
    kui::theme_global_mut().reduced_motion = true;
    assert(kui::disabled_motion());
    kui_ui::set_test_clock(true, 80.0);
    defer kui_ui::set_test_clock(false);

    var sc = kui_stat_card::new("sc-rm");
    let base = kui_ui::eid_hash("sc-rm");
    let r30_id = kui_stat_card::rng_btn_eid(base, "30d");

    sc_frame(sc, ui, dl);
    sc_frame(sc, ui, dl);
    assert(!ui.needs_redraw);

    // Click 30D -> snaps IMMEDIATELY to 1.08B & $11.4k on the SAME frame with ZERO RAF!
    click_eid(ui, r30_id);
    sc_frame(sc, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "$11.4k"));
    assert(kui_ui::drawlist_has_text(dl, "1.08B"));
    assert(kui_ui::drawlist_has_text(dl, "vs last month"));
    assert(!ui.needs_redraw);

    kui::reset_theme();
}

// 10. Session-Isolated `demo(ui)` across preview slots (`previews[16]` + `begin_demo`)
fn test_demo_session_isolation() {
    var ui0 = kui_ui::Ui { .. };
    var ui1 = kui_ui::Ui { .. };
    var dl0 = kui_ui::DrawList { .. };
    var dl1 = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui0);
    kui::init(ui1);
    ui0.preview_slot = 0;
    ui1.preview_slot = 1;
    ui0.reduced_motion = true;
    ui1.reduced_motion = true;
    kui_ui::set_test_clock(true, 90.0);
    defer kui_ui::set_test_clock(false);

    demo_frame(ui0, dl0);
    demo_frame(ui0, dl0);
    demo_frame(ui1, dl1);
    demo_frame(ui1, dl1);

    let base0 = kui_ui::eid_hash("stat-card");
    let base1 = kui_ui::eid_hash("stat-card-1");
    assert(kui_ui::drawlist_has_text(dl0, "257.7M"));
    assert(kui_ui::drawlist_has_text(dl1, "257.7M"));

    // Switch slot 0 to 30D and select Spend -> slot 1 must stay cleanly on 7D with nothing selected!
    click_eid(ui0, kui_stat_card::rng_btn_eid(base0, "30d"));
    demo_frame(ui0, dl0);
    click_eid(ui0, kui_stat_card::tile_spark_eid(kui_stat_card::tile_card_eid(base0, "spend")));
    demo_frame(ui0, dl0);
    assert(kui_ui::drawlist_has_text(dl0, "1.08B"));
    assert(kui_ui::drawlist_has_text(dl0, "$11.4k"));

    demo_frame(ui1, dl1);
    assert(kui_ui::drawlist_has_text(dl1, "257.7M"));
    assert(kui_ui::drawlist_has_text(dl1, "$2.7k"));
    let tok1_idx = find_node_idx(ui1, kui_stat_card::tile_card_eid(base1, "tokens"));
    assert(tok1_idx >= 0);
    let tok1_body = ui1.nodes[tok1_idx].first_child as i64;
    assert(tok1_body >= 0 && abs(ui1.nodes[tok1_body].style.opacity - 1.0) < 0.02);
}

fn main() {
    test_lower_is_better_inverts_good_and_bad_delta_semantics();
    test_standalone_single_card_supports_inline_layout_and_link_mode();
    test_click_sparkline_half_crosshair_hover_tag_and_keyboard();
    test_neutral_zero_delta_badge_has_no_arrow();
    test_tokens_and_all_four_cards_animate_smoothly_on_range_switch();
    test_area_vertical_gradient_and_tactile_hover_press();
    test_responsive_desktop_1280_and_mobile_390_wrap();
    test_loading_empty_borders_and_i18n();
    test_reduced_motion_snaps_immediately_zero_raf();
    test_demo_session_isolation();
}
