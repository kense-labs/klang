// Comprehensive unit, layout, motion, and interaction parity tests for KUI Pro `compact-breakdown`:
//   1. Port of Rust unit test 1: `switching_periods_reorders_ranked_rows_and_updates_totals`
//   2. Port of Rust unit test 2: `tactile_row_selection_highlights_segment_with_snappy_spring`
//   3. Full multi-comma number formatter (`>= 1M`, Unicode minus `−`, prefix/suffix/decimals, NaN/Inf, negative zero)
//   4. Public API builders, custom datasets, custom colors, 5th dark ramp `0.18`, swatch-mixed selection tint,
//      SVG `ProIcon.ArrowUp`/`ChevronDown` delta badge, full-bleed `min_h(40)` footer, `with_footer(false)`
//   5. Motion primitives: `pro_pill_indicator`, `pro_rolling_value` (`0.28s` + `2.5px`), `pro_swap_label`,
//      `pro_view_transition`, `0.32s` bar & `0.36s` row Y springs
//   6. Pointer hover/click & native keyboard (`Left`/`Right`/`Home`/`End`/`Escape`, focus guard, `tab_index(0)`)
//   7. Responsive layout: Desktop 1280px, Mobile 390px, `very_narrow < 260px` hiding `%` col without bar overflow,
//      Light/Dark & Chinese i18n
//   8. Loading skeleton (6 shimmer bars) & empty state (`"Load channel data"` CTA + dataset recovery)
//   9. Strict reduced-motion compliance (`ui.reduced_motion` AND `kui::disabled_motion()`)
//  10. Session-isolated `demo(ui)` across `previews[16]` slots via `kui_ui::begin_demo`.

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.compact_breakdown;

fn cb_frame(
    cb: kui_compact_breakdown::CompactBreakdown&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = cb.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn cb_boxed_frame(
    cb: kui_compact_breakdown::CompactBreakdown&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    box_w: f32,
    vp_w: f32 = 390.0,
    vp_h: f32 = 844.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(vp_w, vp_h);
    let el = cb.render(ui);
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
    let el = kui_compact_breakdown::demo(ui);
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

fn hover_eid(ui: kui_ui::Ui&, id: u64) {
    let b = ui.bounds_of(id);
    assert(b.size.width > 0.5 && b.size.height > 0.5);
    let cx = b.origin.x + b.size.width * 0.5;
    let cy = b.origin.y + b.size.height * 0.5;
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: cx, y: cy, .. }, "");
}

fn press_key(ui: kui_ui::Ui&, name: const u8[:]) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, .. }, name);
}

// 1. Direct port of Rust `switching_periods_reorders_ranked_rows_and_updates_totals`
fn test_switching_periods_reorders_ranked_rows_and_updates_totals() {
    kui::reset_theme();
    var cb = kui_compact_breakdown::new("test-compact-breakdown");

    assert(cb.active_period() == "7d");
    assert(abs(cb.current_total() - 57600.0) < 0.0001);
    let r7 = cb.ranked_items();
    assert(r7.len == 5);
    assert(r7[0].id == "organic");
    assert(r7[1].id == "direct");
    assert(r7[2].id == "social");
    assert(r7[3].id == "referrals");
    assert(r7[4].id == "email");

    // Switch to 30d: Direct overtakes Organic search at #1, Referrals overtakes Social at #3
    assert(cb.set_period("30d"));
    assert(cb.active_period() == "30d");
    assert(abs(cb.current_total() - 204800.0) < 0.0001);
    let r30 = cb.ranked_items();
    assert(r30.len == 5);
    assert(r30[0].id == "direct");
    assert(r30[1].id == "organic");
    assert(r30[2].id == "referrals");
    assert(r30[3].id == "social");
    assert(r30[4].id == "email");

    // Switch to 90d: Organic #1, Referrals #2, Direct #3, Email #4, Social #5
    assert(cb.set_period("90d"));
    assert(cb.active_period() == "90d");
    assert(abs(cb.current_total() - 579000.0) < 0.0001);
    let r90 = cb.ranked_items();
    assert(r90.len == 5);
    assert(r90[0].id == "organic");
    assert(r90[1].id == "referrals");
    assert(r90[2].id == "direct");
    assert(r90[3].id == "email");
    assert(r90[4].id == "social");

    // Invalid period returns false; idempotent set returns true without emitting duplicate event
    assert(!cb.set_period("1y"));
    assert(cb.active_period() == "90d");
    assert(cb.set_period("90d"));

    let evs = cb.take_events();
    assert(evs.len == 2);
    var saw_30d = false;
    var saw_90d = false;
    var ei: i64 = 0;
    while ei < evs.len {
        match evs[ei] {
            PeriodChanged pc => {
                if pc.period == "30d" { saw_30d = true; }
                if pc.period == "90d" { saw_90d = true; }
            },
            _ => {},
        }
        ei += 1;
    }
    assert(saw_30d && saw_90d);
}

// 2. Direct port of Rust `tactile_row_selection_highlights_segment_with_snappy_spring`
fn test_tactile_row_selection_highlights_segment_with_snappy_spring() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var cb = kui_compact_breakdown::new("cb-sel");
    let base = kui_ui::eid_hash("cb-sel");
    cb_frame(cb, ui, dl, 400.0, 380.0);
    cb_frame(cb, ui, dl, 400.0, 380.0);

    cb.toggle_select_part("direct");
    assert(cb.selected_part() == "direct");

    // Verify PartSelected event payload
    let evs = cb.take_events();
    assert(evs.len == 1);
    var saw_sel = false;
    match evs[0] {
        PartSelected ps => {
            if ps.period == "7d" && ps.part_id == "direct" { saw_sel = true; }
        },
        _ => {},
    }
    assert(saw_sel);

    // Trigger snappy spring retarget at t = 10.0
    cb_frame(cb, ui, dl, 400.0, 380.0);
    assert(ui.needs_redraw);

    // Advance clock by 60ms (exact Rust test step)
    kui_ui::advance_test_clock(0.060);
    cb_frame(cb, ui, dl, 400.0, 380.0);

    let sel_alpha, sel_h = cb.spotlight_values("direct", false);
    let dim_alpha, dim_h = cb.spotlight_values("organic", false);
    assert(sel_h > 6.5 && sel_h < 10.0);
    assert(sel_alpha > dim_alpha);
    assert(dim_h <= 6.05);

    // Bar segment bounds also reflect the spring expansion
    let seg_dir = ui.bounds_of(kui_compact_breakdown::bar_seg_eid(base, "direct"));
    let seg_org = ui.bounds_of(kui_compact_breakdown::bar_seg_eid(base, "organic"));
    assert(seg_dir.size.height > 6.5);
    assert(seg_dir.size.height > seg_org.size.height);

    // Advance 400ms to settle
    kui_ui::advance_test_clock(0.400);
    cb_frame(cb, ui, dl, 400.0, 380.0);
    let settled_a, settled_h = cb.spotlight_values("direct", false);
    let settled_dim_a, _ = cb.spotlight_values("organic", false);
    assert(abs(settled_h - 10.0) < 0.05);
    assert(abs(settled_a - 1.0) < 0.02);
    assert(abs(settled_dim_a - 0.26) < 0.03);
}

// 3. Full multi-comma number formatter (`>= 1M`, Unicode minus `−`, prefix/suffix/decimals)
fn test_number_formatter_multi_comma_negatives_and_decimals() {
    let usd = kui_compact_breakdown::number_format_new("$", "", 0);
    assert(usd.format_number(0.0) == "$0");
    assert(usd.format_number(999.0) == "$999");
    assert(usd.format_number(1000.0) == "$1,000");
    assert(usd.format_number(57600.0) == "$57,600");
    assert(usd.format_number(1000000.0) == "$1,000,000");
    assert(usd.format_number(1234567.0) == "$1,234,567");
    assert(usd.format_number(1234567890.0) == "$1,234,567,890");

    // Negatives use real Unicode minus `−` (U+2212)
    assert(usd.format_number(-57600.0) == "−$57,600");
    assert(usd.format_number(-1234567.0) == "−$1,234,567");
    assert(kui_compact_breakdown::format_comma_f64(-1234567.89, 2) == "−1,234,567.89");
    assert(kui_compact_breakdown::format_comma_f64(1000000.0, 0) == "1,000,000");

    // Prefix, suffix & decimals + rounding carry + negative zero suppression
    let eur = kui_compact_breakdown::number_format_new("€", " EUR", 2);
    assert(eur.format_number(1234567.89) == "€1,234,567.89 EUR");
    assert(eur.format_number(-1234567.89) == "−€1,234,567.89 EUR");
    assert(eur.format_number(999.996) == "€1,000.00 EUR");
    assert(eur.format_number(-0.0001) == "€0.00 EUR");

    let ms_fmt = kui_compact_breakdown::number_format_new("", " ms", 1);
    assert(ms_fmt.format_number(1425.36) == "1,425.4 ms");
    assert(ms_fmt.format_number(-42.05) == "−42.1 ms");

    // Non-finite values sanitize to 0
    let zero_f: f64 = 0.0;
    let nan_v = zero_f / zero_f;
    let inf_v = 1.0 / zero_f;
    assert(usd.format_number(nan_v) == "$0");
    assert(usd.format_number(inf_v) == "$0");
    assert(eur.format_number(nan_v) == "€0.00 EUR");

    // CompactPart & CompactPeriodData value sanitization and total()
    let p_ok = kui_compact_breakdown::part_new("a", "Alpha", 1250000.5);
    let p_neg = kui_compact_breakdown::part_new("b", "Beta", -500.0);
    let p_nan = kui_compact_breakdown::part_new("c", "Gamma", nan_v);
    assert(abs(p_ok.value - 1250000.5) < 0.001);
    assert(p_neg.value == 0.0);
    assert(p_nan.value == 0.0);
    let ds_parts: kui_compact_breakdown::CompactPart[3] = [p_ok, p_neg, p_nan];
    let ds = kui_compact_breakdown::period_data_with_delta(ds_parts, 4.2);
    assert(abs(ds.total() - 1250000.5) < 0.001);
}

// 4. Builders, custom datasets, dark 5th ramp `0.18`, swatch-tinted selected row, SVG delta icon & footer
fn test_builders_custom_datasets_and_visual_tokens() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::init(ui);
    ui.reduced_motion = true;

    // Verify default 5th dark ramp alpha is exactly 0.18 (fixing old 0.22 bug) & light ramp colors match Rust
    let p_dark = kui::pro_palette();
    var cb_def = kui_compact_breakdown::new("cb-ramp");
    let email_part = kui_compact_breakdown::part_new("email", "Email", 4000.0);
    let c5 = kui_compact_breakdown::part_color(cb_def, email_part, p_dark);
    assert(abs(c5.a - 0.18) < 0.002);

    kui::theme_global_mut().set_mode(kui::ThemeMode.Light);
    let p_light = kui::pro_palette();
    let direct_part = kui_compact_breakdown::part_new("direct", "Direct", 16900.0);
    let c1_l = kui_compact_breakdown::part_color(cb_def, direct_part, p_light);
    let c5_l = kui_compact_breakdown::part_color(cb_def, email_part, p_light);
    assert(kui_ui::to_hex_rgb(c1_l) == 0x0068dc);
    assert(abs(c5_l.a - 0.16) < 0.002);
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);

    // Render default dark card and verify visual parity details
    let base_def = kui_ui::eid_hash("cb-ramp");
    cb_frame(cb_def, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Revenue by channel"));
    assert(kui_ui::drawlist_has_text(dl, "$57,600"));
    assert(kui_ui::drawlist_has_text(dl, "8.1%"));
    assert(kui_ui::drawlist_has_text(dl, "Total revenue"));
    assert(kui_ui::drawlist_has_text(dl, "Organic search"));
    assert(kui_ui::drawlist_has_text(dl, "$21,400"));
    assert(kui_ui::drawlist_has_text(dl, "37%"));
    assert(kui_ui::drawlist_has_text(dl, "Largest:"));
    // NO `#1..#5` rank prefixes, NO Unicode arrow text in delta badge, NO extra footer hints
    assert(!kui_ui::drawlist_has_text(dl, "#1"));
    assert(!kui_ui::drawlist_has_text(dl, "↑ 8.1%"));
    assert(!kui_ui::drawlist_has_text(dl, "Click any row to pin"));

    // Verify delta badge contains an 11px SVG icon node (ProIcon.ArrowUp)
    let db_idx = find_node_idx(ui, kui_compact_breakdown::delta_badge_eid(base_def));
    assert(db_idx >= 0);
    let first_ch = ui.nodes[db_idx].first_child;
    assert(first_ch >= 0);
    assert(ui.nodes[first_ch].payload == kui_ui::NodePayloadKind.Svg);

    // Verify headline & row numbers are NON-MONO (FontFamily.Sans)
    let card_idx = find_node_idx(ui, kui_compact_breakdown::card_eid(base_def));
    assert(card_idx >= 0);
    var ni: i64 = 0;
    while ni < ui.nodes.len {
        if ui.nodes[ni].payload == kui_ui::NodePayloadKind.Text {
            assert(ui.nodes[ni].style.font_family == kui_ui::FontFamily.Sans);
        }
        ni += 1;
    }

    // Verify negative delta on 90d renders ProIcon.ChevronDown (SVG) and red badge
    assert(cb_def.set_period("90d"));
    cb_frame(cb_def, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "$579,000"));
    assert(kui_ui::drawlist_has_text(dl, "2.6%"));
    assert(!kui_ui::drawlist_has_text(dl, "↓ 2.6%"));
    let db90 = find_node_idx(ui, kui_compact_breakdown::delta_badge_eid(base_def));
    assert(db90 >= 0);
    assert(ui.nodes[ui.nodes[db90].first_child].payload == kui_ui::NodePayloadKind.Svg);

    // Custom datasets with custom swatch color + number format + footer hidden
    let periods: kui_compact_breakdown::CompactPeriodOption[2] = [
        kui_compact_breakdown::period_option_new("q1", "Q1"),
        kui_compact_breakdown::period_option_new("q2", "Q2"),
    ];
    let red_swatch = kui_ui::rgb(0xef4444);
    let q1_parts: kui_compact_breakdown::CompactPart[2] = [
        kui_compact_breakdown::part_new("cloud", "Cloud", 1250000.5).with_color(red_swatch),
        kui_compact_breakdown::part_new("edge", "Edge", 500000.25),
    ];
    let q2_parts: kui_compact_breakdown::CompactPart[2] = [
        kui_compact_breakdown::part_new("edge", "Edge", 1400000.0),
        kui_compact_breakdown::part_new("cloud", "Cloud", 900000.0).with_color(red_swatch),
    ];
    let dsets: kui_compact_breakdown::CompactDatasetEntry[2] = [
        kui_compact_breakdown::dataset_entry("q1", kui_compact_breakdown::period_data_with_delta(q1_parts, 14.5)),
        kui_compact_breakdown::dataset_entry("q2", kui_compact_breakdown::period_data_new(q2_parts)),
    ];

    var cb_custom = kui_compact_breakdown::new("cb-custom")
        .with_title("Infrastructure spend")
        .with_total_label("Quarterly total")
        .with_number_format("€", " EUR", 2)
        .with_datasets(periods, dsets)
        .with_default_period("q1")
        .with_footer(false);

    cb_custom.toggle_select_part("cloud");
    let base_c = kui_ui::eid_hash("cb-custom");
    cb_frame(cb_custom, ui, dl);

    assert(kui_ui::drawlist_has_text(dl, "Infrastructure spend"));
    assert(kui_ui::drawlist_has_text(dl, "€1,250,000.50 EUR"));
    assert(kui_ui::drawlist_has_text(dl, "Selected · Cloud · 71.4%"));
    assert(!has_node_eid(ui, kui_compact_breakdown::footer_eid(base_c)));

    // Verify selected row face background is tinted toward red_swatch (hue near red, NOT blue!)
    let cloud_row_idx = find_node_idx(ui, kui_compact_breakdown::rank_row_eid(base_c, "cloud"));
    assert(cloud_row_idx >= 0);
    let face_idx = ui.nodes[cloud_row_idx].first_child;
    assert(face_idx >= 0);
    let face_bg = ui.nodes[face_idx].style.bg;
    let face_rgba = kui_ui::to_rgba(face_bg);
    assert(face_rgba.a > 0.05);
    assert(face_rgba.r > face_rgba.b + 0.15);

    // Also test CompactNumberFormat overload of with_number_format
    let fmt2 = kui_compact_breakdown::number_format_new("$", " USD", 1);
    var cb_fmt = kui_compact_breakdown::new("cb-fmt").with_number_format(fmt2);
    cb_frame(cb_fmt, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "$57,600.0 USD"));
}

// 5. Motion primitives: pill glide, rolling numbers (`0.28s` + `2.5px`), row Y (`0.36s`) & bar (`0.32s`) springs
fn test_motion_springs_rolling_and_pill_glide() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var cb = kui_compact_breakdown::new("cb-motion");
    let base = kui_ui::eid_hash("cb-motion");
    // Prime layout measurement (2 frames so pro_pill_indicator measures bounds and settles)
    cb_frame(cb, ui, dl);
    cb_frame(cb, ui, dl);

    let y_org_7d = ui.bounds_of(kui_compact_breakdown::rank_row_eid(base, "organic")).origin.y;
    let y_dir_7d = ui.bounds_of(kui_compact_breakdown::rank_row_eid(base, "direct")).origin.y;
    assert(abs((y_dir_7d - y_org_7d) - 32.0) < 0.5);

    let w_dir_7d = ui.bounds_of(kui_compact_breakdown::bar_seg_eid(base, "direct")).size.width;
    let x_opt_7d = ui.bounds_of(kui_compact_breakdown::period_opt_eid(base, "7d")).origin.x;
    let x_opt_30d = ui.bounds_of(kui_compact_breakdown::period_opt_eid(base, "30d")).origin.x;
    let strip_idx_0 = find_node_idx(ui, kui_compact_breakdown::period_strip_eid(base));
    assert(strip_idx_0 >= 0 && ui.nodes[strip_idx_0].first_child >= 0);
    let pill_x_7d = ui.nodes[ui.nodes[strip_idx_0].first_child].layout_bounds.origin.x;
    assert(abs(pill_x_7d - x_opt_7d) < 1.0);

    // Switch 7d -> 30d (`direct` trades rank #2 -> #1, `organic` trades #1 -> #2; total $57,600 -> $204,800)
    assert(cb.set_period("30d"));
    cb_frame(cb, ui, dl);
    assert(ui.needs_redraw);

    // Mid-motion at +80ms: pill glides, rows trade places, total rolls, footer view-transitions
    kui_ui::advance_test_clock(0.080);
    cb_frame(cb, ui, dl);
    assert(ui.needs_redraw);

    let strip_idx_mid = find_node_idx(ui, kui_compact_breakdown::period_strip_eid(base));
    assert(strip_idx_mid >= 0 && ui.nodes[strip_idx_mid].first_child >= 0);
    let pill_x_mid = ui.nodes[ui.nodes[strip_idx_mid].first_child].layout_bounds.origin.x;
    assert(pill_x_mid > x_opt_7d + 0.5 && pill_x_mid < x_opt_30d - 0.5);

    let foot_idx_mid = find_node_idx(ui, kui_compact_breakdown::footer_eid(base));
    assert(foot_idx_mid >= 0 && ui.nodes[foot_idx_mid].first_child >= 0);
    let foot_tx_node = ui.nodes[ui.nodes[foot_idx_mid].first_child];
    assert(foot_tx_node.style.opacity < 0.99 && foot_tx_node.style.opacity > 0.40);

    let y_org_mid = ui.bounds_of(kui_compact_breakdown::rank_row_eid(base, "organic")).origin.y;
    let y_dir_mid = ui.bounds_of(kui_compact_breakdown::rank_row_eid(base, "direct")).origin.y;
    assert(y_org_mid > y_org_7d + 1.0 && y_org_mid < y_dir_7d - 1.0);
    assert(y_dir_mid < y_dir_7d - 1.0 && y_dir_mid > y_org_7d + 1.0);

    let w_dir_mid = ui.bounds_of(kui_compact_breakdown::bar_seg_eid(base, "direct")).size.width;
    assert(w_dir_mid > w_dir_7d + 1.0);

    // Headline should be mid-roll (not yet $204,800 and no longer $57,600)
    assert(!kui_ui::drawlist_has_text(dl, "$57,600"));
    assert(!kui_ui::drawlist_has_text(dl, "$204,800"));

    // Advance 900ms to settle all springs, pill glide & rolling clocks
    kui_ui::advance_test_clock(0.900);
    cb_frame(cb, ui, dl);
    cb_frame(cb, ui, dl);

    let strip_idx_end = find_node_idx(ui, kui_compact_breakdown::period_strip_eid(base));
    assert(strip_idx_end >= 0 && ui.nodes[strip_idx_end].first_child >= 0);
    let pill_x_30d = ui.nodes[ui.nodes[strip_idx_end].first_child].layout_bounds.origin.x;
    assert(abs(pill_x_30d - x_opt_30d) < 1.0);

    // Trigger pro_swap_label on caption when selecting a row, confirm transition then settle
    cb.toggle_select_part("direct");
    cb_frame(cb, ui, dl);
    kui_ui::advance_test_clock(0.050);
    cb_frame(cb, ui, dl);
    assert(ui.needs_redraw);
    assert(kui_ui::drawlist_has_text(dl, "Selected · Direct · 36.2%"));
    kui_ui::advance_test_clock(0.500);
    cb_frame(cb, ui, dl);
    let _ = cb.clear_selection();
    cb_frame(cb, ui, dl);
    kui_ui::advance_test_clock(0.500);
    cb_frame(cb, ui, dl);

    let y_org_30d = ui.bounds_of(kui_compact_breakdown::rank_row_eid(base, "organic")).origin.y;
    let y_dir_30d = ui.bounds_of(kui_compact_breakdown::rank_row_eid(base, "direct")).origin.y;
    assert(abs((y_org_30d - y_dir_30d) - 32.0) < 0.5);
    assert(kui_ui::drawlist_has_text(dl, "$204,800"));
    assert(kui_ui::drawlist_has_text(dl, "12.4%"));
    assert(kui_ui::drawlist_has_text(dl, "Direct"));
}

// 6. Pointer hover/click & native keyboard (`Left`/`Right`/`Home`/`End`/`Escape` + focus guard)
fn test_pointer_and_keyboard_navigation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var cb = kui_compact_breakdown::new("cb-kbd");
    let base = kui_ui::eid_hash("cb-kbd");
    cb_frame(cb, ui, dl);
    cb_frame(cb, ui, dl);

    // Verify tab_index(0) and focus_ring on root, period buttons, bar segments, and rows
    let root_idx = find_node_idx(ui, base);
    assert(root_idx >= 0 && ui.nodes[root_idx].style.tab_index == 0 && ui.nodes[root_idx].style.has_focus_ring);
    let p30_idx = find_node_idx(ui, kui_compact_breakdown::period_opt_eid(base, "30d"));
    assert(p30_idx >= 0 && ui.nodes[p30_idx].style.tab_index == 0 && ui.nodes[p30_idx].style.has_focus_ring);
    let row_idx = find_node_idx(ui, kui_compact_breakdown::rank_row_eid(base, "direct"));
    assert(row_idx >= 0 && ui.nodes[row_idx].style.tab_index == 0 && ui.nodes[row_idx].style.has_focus_ring);
    let seg_idx = find_node_idx(ui, kui_compact_breakdown::bar_seg_eid(base, "direct"));
    assert(seg_idx >= 0 && ui.nodes[seg_idx].style.tab_index == 0 && ui.nodes[seg_idx].style.has_focus_ring);

    // Unfocused keyboard press must NOT hijack period switching
    ui.clear_focus();
    press_key(ui, "Right");
    cb_frame(cb, ui, dl);
    assert(cb.active_period() == "7d");

    // Focus root card: Right -> 30d, Right -> 90d, Right -> 7d (wrap), Left -> 90d, Home -> 7d, End -> 90d
    ui.set_focus(base, true);
    press_key(ui, "Right");
    cb_frame(cb, ui, dl);
    assert(cb.active_period() == "30d");

    press_key(ui, "Right");
    cb_frame(cb, ui, dl);
    assert(cb.active_period() == "90d");

    press_key(ui, "Right");
    cb_frame(cb, ui, dl);
    assert(cb.active_period() == "7d");

    press_key(ui, "Left");
    cb_frame(cb, ui, dl);
    assert(cb.active_period() == "90d");

    press_key(ui, "Home");
    cb_frame(cb, ui, dl);
    assert(cb.active_period() == "7d");

    press_key(ui, "End");
    cb_frame(cb, ui, dl);
    assert(cb.active_period() == "90d");

    // Pointer click on `30d` period pill switches immediately on same frame
    click_eid(ui, kui_compact_breakdown::period_opt_eid(base, "30d"));
    cb_frame(cb, ui, dl);
    assert(cb.active_period() == "30d");
    assert(kui_ui::drawlist_has_text(dl, "$204,800"));

    // Pointer hover on `organic` row spotlights headline and hides delta badge
    hover_eid(ui, kui_compact_breakdown::rank_row_eid(base, "organic"));
    cb_frame(cb, ui, dl);
    assert(cb.hovered_part() == "organic");
    assert(kui_ui::drawlist_has_text(dl, "$61,800"));
    assert(kui_ui::drawlist_has_text(dl, "Organic search · 30.2%"));
    assert(!has_node_eid(ui, kui_compact_breakdown::delta_badge_eid(base)));

    // Clicking bar segment `referrals` selects it; moving mouse away shows `"Selected · Referrals · ..."`
    click_eid(ui, kui_compact_breakdown::bar_seg_eid(base, "referrals"));
    cb_frame(cb, ui, dl);
    assert(cb.selected_part() == "referrals");

    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 2.0, y: 2.0, .. }, "");
    cb_frame(cb, ui, dl);
    assert(cb.hovered_part().len == 0);
    assert(kui_ui::drawlist_has_text(dl, "Selected · Referrals · 15.4%"));
    assert(kui_ui::drawlist_has_text(dl, "$31,500"));

    // Pressing `Escape` while card (segment) is focused clears selection and restores total + delta badge
    press_key(ui, "Escape");
    cb_frame(cb, ui, dl);
    assert(cb.selected_part().len == 0);
    assert(kui_ui::drawlist_has_text(dl, "$204,800"));
    assert(has_node_eid(ui, kui_compact_breakdown::delta_badge_eid(base)));

    // Clicking a row selects it, clicking the same row again toggles selection off
    click_eid(ui, kui_compact_breakdown::rank_row_eid(base, "social"));
    cb_frame(cb, ui, dl);
    assert(cb.selected_part() == "social");
    click_eid(ui, kui_compact_breakdown::rank_row_eid(base, "social"));
    cb_frame(cb, ui, dl);
    assert(cb.selected_part().len == 0);
}

// 7. Responsive Desktop 1280px, Mobile 390px, `very_narrow < 260px` & ZH i18n
fn test_responsive_desktop_mobile_very_narrow_and_i18n() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var cb = kui_compact_breakdown::new("cb-resp");
    let base = kui_ui::eid_hash("cb-resp");

    // Desktop 1280x760: max_w(380), row_h = 32, full-bleed mx(-8) rows, footer min_h 40, bar zero overflow
    cb_frame(cb, ui, dl, 1280.0, 760.0);
    cb_frame(cb, ui, dl, 1280.0, 760.0);

    let card_d = ui.bounds_of(kui_compact_breakdown::card_eid(base));
    let bar_d = ui.bounds_of(kui_compact_breakdown::prop_bar_eid(base));
    let stage_d = ui.bounds_of(kui_compact_breakdown::rows_stage_eid(base));
    let row_d = ui.bounds_of(kui_compact_breakdown::rank_row_eid(base, "organic"));
    let foot_d = ui.bounds_of(kui_compact_breakdown::footer_eid(base));

    assert(abs(card_d.size.width - 380.0) < 1.0);
    assert(abs(bar_d.size.height - 10.0) < 0.5);
    assert(bar_d.origin.x >= card_d.origin.x && bar_d.origin.x + bar_d.size.width <= card_d.origin.x + card_d.size.width + 0.5);
    assert(abs(row_d.size.height - 32.0) < 0.5);
    assert(abs((row_d.size.width - stage_d.size.width) - 16.0) < 1.0); // left(-8) + right(-8) bleed!
    assert(foot_d.size.height >= 39.5);
    assert(abs(foot_d.size.width - (card_d.size.width - 2.0)) < 1.0); // full-bleed inside 1px card border
    assert(abs(foot_d.origin.x - (card_d.origin.x + 1.0)) < 0.5);
    assert(kui_ui::drawlist_has_text(dl, "37%"));

    // All 5 bar segments must stay strictly inside `prop_bar` bounds
    let seg_ids: const u8[:][5] = ["direct", "organic", "referrals", "social", "email"];
    var si: i64 = 0;
    while si < 5 {
        let sb = ui.bounds_of(kui_compact_breakdown::bar_seg_eid(base, seg_ids[si]));
        assert(sb.size.width > 1.0);
        assert(sb.origin.x >= bar_d.origin.x - 0.5);
        assert(sb.origin.x + sb.size.width <= bar_d.origin.x + bar_d.size.width + 0.5);
        si += 1;
    }

    // Mobile 390x844 (inside 358px content container): zero overflow, `%` column visible
    cb_boxed_frame(cb, ui, dl, 358.0, 390.0, 844.0);
    cb_boxed_frame(cb, ui, dl, 358.0, 390.0, 844.0);
    let card_m = ui.bounds_of(kui_compact_breakdown::card_eid(base));
    let bar_m = ui.bounds_of(kui_compact_breakdown::prop_bar_eid(base));
    assert(card_m.size.width <= 358.5);
    assert(bar_m.origin.x + bar_m.size.width <= card_m.origin.x + card_m.size.width + 0.5);
    assert(kui_ui::drawlist_has_text(dl, "37%"));

    // Very narrow `< 260px` (230px card): `%` column HIDDEN and segmented bar fits with ZERO overflow!
    cb_boxed_frame(cb, ui, dl, 230.0, 390.0, 844.0);
    cb_boxed_frame(cb, ui, dl, 230.0, 390.0, 844.0);
    let card_n = ui.bounds_of(kui_compact_breakdown::card_eid(base));
    let bar_n = ui.bounds_of(kui_compact_breakdown::prop_bar_eid(base));
    let strip_n = ui.bounds_of(kui_compact_breakdown::period_strip_eid(base));
    assert(card_n.size.width <= 230.5);
    assert(cb.measured_width < 260.0);
    assert(strip_n.origin.x + strip_n.size.width <= card_n.origin.x + card_n.size.width + 0.5);
    assert(bar_n.size.width <= card_n.size.width - 30.0);
    assert(bar_n.origin.x + bar_n.size.width <= card_n.origin.x + card_n.size.width + 0.5);
    si = 0;
    while si < 5 {
        let sb = ui.bounds_of(kui_compact_breakdown::bar_seg_eid(base, seg_ids[si]));
        assert(sb.size.width > 1.0);
        assert(sb.origin.x + sb.size.width <= bar_n.origin.x + bar_n.size.width + 0.5);
        si += 1;
    }
    assert(!kui_ui::drawlist_has_text(dl, "37%"));
    assert(!kui_ui::drawlist_has_text(dl, "29%"));
    assert(kui_ui::drawlist_has_text(dl, "$21,400"));

    // Chinese localization + Light mode
    ui.chinese = true;
    cb_frame(cb, ui, dl, 1280.0, 760.0);
    cb_frame(cb, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "各渠道收入构成"));
    assert(kui_ui::drawlist_has_text(dl, "总计收入"));
    assert(kui_ui::drawlist_has_text(dl, "自然搜索"));
    assert(kui_ui::drawlist_has_text(dl, "最大占比:"));
}

// 8. Loading skeleton (6 shimmer bars) & Empty state (`"Load channel data"` CTA)
fn test_loading_skeleton_and_empty_state() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 30.0);
    defer kui_ui::set_test_clock(false);

    // Loading state renders 6 shimmer bars inside max_w(380) and sets busy=true
    var cb_load = kui_compact_breakdown::new("cb-load").with_loading(true);
    let base_l = kui_ui::eid_hash("cb-load");
    cb_frame(cb_load, ui, dl);
    let root_l = find_node_idx(ui, base_l);
    assert(root_l >= 0 && ui.nodes[root_l].style.busy);
    let card_l = find_node_idx(ui, kui_compact_breakdown::loading_card_eid(base_l));
    assert(card_l >= 0);
    assert(ui.nodes[card_l].child_count == 6);
    assert(ui.needs_redraw); // shimmer animating when motion enabled

    // Reduced motion loading skeleton requests zero RAF
    ui.reduced_motion = true;
    cb_frame(cb_load, ui, dl);
    assert(!ui.needs_redraw);

    // Narrow loading card never overflows 230px container
    cb_boxed_frame(cb_load, ui, dl, 230.0, 390.0, 844.0);
    cb_boxed_frame(cb_load, ui, dl, 230.0, 390.0, 844.0);
    let lb = ui.bounds_of(kui_compact_breakdown::loading_card_eid(base_l));
    assert(lb.size.width <= 230.5);

    // Empty state via with_empty(true) + `"Load channel data"` CTA recovery
    var cb_emp = kui_compact_breakdown::new("cb-emp").with_empty(true);
    let base_e = kui_ui::eid_hash("cb-emp");
    cb_frame(cb_emp, ui, dl);
    assert(has_node_eid(ui, kui_compact_breakdown::empty_state_eid(base_e)));
    assert(kui_ui::drawlist_has_text(dl, "No breakdown data"));
    assert(kui_ui::drawlist_has_text(dl, "Load channel data"));

    click_eid(ui, kui_compact_breakdown::empty_cta_eid(base_e));
    cb_frame(cb_emp, ui, dl);
    assert(!cb_emp.empty);
    assert(!has_node_eid(ui, kui_compact_breakdown::empty_state_eid(base_e)));
    assert(kui_ui::drawlist_has_text(dl, "$57,600"));

    // Empty datasets also show empty state and recover default channel datasets on CTA click
    let no_periods: kui_compact_breakdown::CompactPeriodOption[..1] = [];
    let no_datasets: kui_compact_breakdown::CompactDatasetEntry[..1] = [];
    var cb_nodata = kui_compact_breakdown::new("cb-nodata").with_datasets(no_periods, no_datasets);
    let base_nd = kui_ui::eid_hash("cb-nodata");
    cb_frame(cb_nodata, ui, dl);
    assert(has_node_eid(ui, kui_compact_breakdown::empty_state_eid(base_nd)));
    click_eid(ui, kui_compact_breakdown::empty_cta_eid(base_nd));
    cb_frame(cb_nodata, ui, dl);
    assert(abs(cb_nodata.current_total() - 57600.0) < 0.001);
    assert(kui_ui::drawlist_has_text(dl, "$57,600"));
}

// 9. Strict reduced-motion compliance (`ui.reduced_motion` AND `kui::disabled_motion()`)
fn test_reduced_motion_compliance() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 40.0);
    defer {
        kui_ui::set_test_clock(false);
        kui::reset_theme();
    }

    // Mode A: global `Theme.reduced_motion` (`kui::disabled_motion() == true`) while `ui.reduced_motion == false`
    kui::theme_global_mut().reduced_motion = true;
    ui.reduced_motion = false;
    assert(kui::disabled_motion());

    var cb = kui_compact_breakdown::new("cb-rm");
    let base = kui_ui::eid_hash("cb-rm");
    cb_frame(cb, ui, dl);
    cb_frame(cb, ui, dl);
    assert(!ui.needs_redraw);

    // Switching period & selecting a part snaps immediately with zero animation frames
    assert(cb.set_period("30d"));
    cb.toggle_select_part("direct");
    cb_frame(cb, ui, dl);
    assert(!ui.needs_redraw);
    assert(kui_ui::drawlist_has_text(dl, "$74,200"));
    let sa, sh = cb.spotlight_values("direct", true);
    let da, _ = cb.spotlight_values("organic", true);
    assert(abs(sh - 10.0) < 0.01);
    assert(abs(sa - 1.0) < 0.01);
    assert(abs(da - 0.26) < 0.01);

    // Mode B: `ui.reduced_motion == true` while global `disabled_motion() == false`
    kui::theme_global_mut().reduced_motion = false;
    ui.reduced_motion = true;
    assert(cb.set_period("90d"));
    let _ = cb.clear_selection();
    cb_frame(cb, ui, dl);
    assert(!ui.needs_redraw);
    assert(kui_ui::drawlist_has_text(dl, "$579,000"));
}

// 10. Session-isolated `demo(ui)` across `previews[16]` slots via `kui_ui::begin_demo`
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

    demo_frame(ui0, dl0);
    demo_frame(ui0, dl0);
    demo_frame(ui1, dl1);
    demo_frame(ui1, dl1);

    assert(kui_ui::drawlist_has_text(dl0, "$57,600"));
    assert(kui_ui::drawlist_has_text(dl1, "$57,600"));

    // Click 30d in slot 0 -> slot 0 shows $204,800 while slot 1 stays isolated at $57,600
    let base0 = kui_ui::eid_hash("compact-breakdown");
    click_eid(ui0, kui_compact_breakdown::period_opt_eid(base0, "30d"));
    demo_frame(ui0, dl0);
    demo_frame(ui1, dl1);

    assert(kui_ui::drawlist_has_text(dl0, "$204,800"));
    assert(kui_ui::drawlist_has_text(dl1, "$57,600"));

    // Fresh Ui on slot 0 cleanly reinitializes via `begin_demo` back to 7d ($57,600)
    var ui0_fresh = kui_ui::Ui { .. };
    var dl0_fresh = kui_ui::DrawList { .. };
    kui::init(ui0_fresh);
    ui0_fresh.reduced_motion = true;
    ui0_fresh.preview_slot = 0;
    demo_frame(ui0_fresh, dl0_fresh);
    assert(kui_ui::drawlist_has_text(dl0_fresh, "$57,600"));
}

fn main() {
    test_switching_periods_reorders_ranked_rows_and_updates_totals();
    test_tactile_row_selection_highlights_segment_with_snappy_spring();
    test_number_formatter_multi_comma_negatives_and_decimals();
    test_builders_custom_datasets_and_visual_tokens();
    test_motion_springs_rolling_and_pill_glide();
    test_pointer_and_keyboard_navigation();
    test_responsive_desktop_mobile_very_narrow_and_i18n();
    test_loading_skeleton_and_empty_state();
    test_reduced_motion_compliance();
    test_demo_session_isolation();
    print("compact_breakdown_test: ALL 10 TESTS PASSED\n");
}
