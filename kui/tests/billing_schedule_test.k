// Comprehensive parity tests for KUI Pro `billing-schedule` (BillingSchedule):
//   1. Port of Rust unit test 1: `date_math_clamps_month_ends_and_formats_iso` + `format_number` + enums (`ALL`, `months`, `occurrences`)
//   2. Port of Rust unit test 2: `adding_products_discounts_and_minimum_updates_first_and_phase_totals`
//   3. Full public builders, getters, `snapshot()` (with `lines` & ISO date), and typed `BillingScheduleEvent` payloads
//   4. All 5 floating popovers (Calendar, Duration 236px list, LineRepeat, LineTiming, Catalog ABOVE `+ Add product` at bottom(34)):
//      zero layout shift, same-frame updates, click-outside & Escape dismissal
//   5. Real `kui::input_line` editors (Phase, Amount, Discount %, Coupon code, Minimum spend):
//      blur/submit formatting, invalid-input restore, Escape revert, coupon trim+uppercase+Changed
//   6. Stable-ID line removal & editor compaction (zero leaks), row hover remove-button opacity,
//      `pro_fold` enter/exit animations, `pro_rolling_value` totals & line subtotals, floating `pro_timed_toast`
//   7. Loading skeleton (with 2-col fields row), Empty state + CTA, and reduced-motion compliance
//   8. Responsive layout (Desktop 1280, Mobile 390, narrow container < 500px), Light/Dark & ZH i18n, and `demo(ui)` session isolation.

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.billing_schedule;

fn bs_frame(
    s: kui_billing_schedule::BillingSchedule&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = s.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn bs_boxed_frame(
    s: kui_billing_schedule::BillingSchedule&,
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
    let el = kui_billing_schedule::demo(ui);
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

fn click_xy(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: x, y: y, button: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: x, y: y, button: 1, .. }, "");
}

fn move_mouse(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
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

// 1. Direct port of Rust `date_math_clamps_month_ends_and_formats_iso` + enum/format tests
fn test_date_math_clamps_month_ends_and_formats_iso() {
    let jan_end, ok_jan = kui_billing_schedule::parse_iso("2026-01-31");
    assert(ok_jan);
    assert(jan_end.to_iso() == "2026-01-31");

    let feb_end = jan_end.add_months(1);
    assert(feb_end.to_iso() == "2026-02-28");

    let leap = kui_billing_schedule::billing_date_new(2028, 1, 31).add_months(1);
    assert(leap.to_iso() == "2028-02-29");

    // Negative month arithmetic across year boundary
    let prev_dec = kui_billing_schedule::billing_date_new(2026, 1, 31).add_months(-1);
    assert(prev_dec.to_iso() == "2025-12-31");
    let prev_feb = kui_billing_schedule::billing_date_new(2026, 3, 31).add_months(-1);
    assert(prev_feb.to_iso() == "2026-02-28");

    // Invalid ISO dates rejected cleanly
    let _, bad1 = kui_billing_schedule::parse_iso("2026-02-29");
    let _, bad2 = kui_billing_schedule::parse_iso("2026-13-01");
    let _, bad3 = kui_billing_schedule::parse_iso("2026-00-10");
    let _, bad4 = kui_billing_schedule::parse_iso("2026-01-00");
    let _, bad5 = kui_billing_schedule::parse_iso("2026-01-01-01");
    let _, bad6 = kui_billing_schedule::parse_iso("not-a-date");
    let _, ok_leap = kui_billing_schedule::parse_iso(" 2028-02-29 ");
    assert(!bad1 && !bad2 && !bad3 && !bad4 && !bad5 && !bad6 && ok_leap);

    // Formatting parity
    assert(kui_billing_schedule::format_number(4999.0, 2) == "4,999.00");
    assert(kui_billing_schedule::format_number(16489.15, 2) == "16,489.15");
    assert(kui_billing_schedule::format_number(0.0, 2) == "0.00");
    assert(kui_billing_schedule::format_number(1234567.89, 2) == "1,234,567.89");
    assert(kui_billing_schedule::format_clean_pct(15.0) == "15");
    assert(kui_billing_schedule::format_clean_pct(12.5) == "12.5");

    // Enums: ALL arrays, Option-like months, occurrences
    let durs = kui_billing_schedule::phase_duration_all();
    assert(durs.len == 6);
    let m0, has0 = kui_billing_schedule::PhaseDuration.Milestone.months();
    let m12, has12 = kui_billing_schedule::PhaseDuration.TwelveMonths.months();
    assert(m0 == 0 && !has0);
    assert(m12 == 12 && has12);

    let reps = kui_billing_schedule::repeat_cadence_all();
    assert(reps.len == 4);
    assert(kui_billing_schedule::RepeatCadence.Once.occurrences(kui_billing_schedule::PhaseDuration.TwelveMonths) == 1);
    assert(kui_billing_schedule::RepeatCadence.Monthly.occurrences(kui_billing_schedule::PhaseDuration.TwelveMonths) == 12);
    assert(kui_billing_schedule::RepeatCadence.Quarterly.occurrences(kui_billing_schedule::PhaseDuration.TwelveMonths) == 4);
    assert(kui_billing_schedule::RepeatCadence.Yearly.occurrences(kui_billing_schedule::PhaseDuration.TwentyFourMonths) == 2);
    assert(kui_billing_schedule::RepeatCadence.Monthly.occurrences(kui_billing_schedule::PhaseDuration.Milestone) == 1);

    let tims = kui_billing_schedule::billing_timing_all();
    assert(tims.len == 2);
}

// 2. Direct port of Rust `adding_products_discounts_and_minimum_updates_first_and_phase_totals`
fn test_adding_products_discounts_and_minimum_updates_totals() {
    var bs = kui_billing_schedule::new("test-billing-schedule");

    let init = bs.totals();
    assert(abs(init.first_invoice - 4999.0) < 0.0001);
    assert(abs(init.phase_total - 4999.0) < 0.0001);
    assert(!init.minimum_applied);

    // Switch to 12-month term and add Platform license ($1,200 / mo -> $14,400 phase)
    bs.set_duration(kui_billing_schedule::PhaseDuration.TwelveMonths);
    assert(bs.add_catalog_product(0));
    let after_prod = bs.totals();
    assert(abs(after_prod.first_invoice - 6199.0) < 0.0001);
    assert(abs(after_prod.phase_total - 19399.0) < 0.0001);

    // Defer set-up fee to in-arrears: drops off day-one first invoice
    assert(bs.set_line_timing("setup", kui_billing_schedule::BillingTiming.InArrears));
    assert(abs(bs.totals().first_invoice - 1200.0) < 0.0001);
    assert(abs(bs.totals().phase_total - 19399.0) < 0.0001);

    // Add 15% discount -> 19,399 * 0.85 = 16,489.15 (duplicate rejected)
    assert(bs.add_discount_line());
    assert(!bs.add_discount_line());
    assert(kui_billing_schedule::RepeatCadence.Quarterly.occurrences(kui_billing_schedule::PhaseDuration.TwelveMonths) == 4);
    assert(abs(bs.totals().phase_total - 16489.15) < 0.001);
    assert(abs(bs.totals().first_invoice - 1020.0) < 0.001);

    // Add minimum floor and raise it to $25,000 (duplicate rejected)
    assert(bs.add_minimum_line());
    assert(!bs.add_minimum_line());
    let lines_slice = bs.lines();
    assert(lines_slice.len == 4);
    let min_id = lines_slice[lines_slice.len - 1].id;
    assert(bs.set_line_amount(min_id, 25000.0));
    let floored = bs.totals();
    assert(floored.minimum_applied);
    assert(abs(floored.phase_total - 25000.0) < 0.0001);
}

// 3. Full Builders, Getters, Snapshot & Typed Event Payloads
fn test_builders_snapshot_and_typed_events() {
    let custom_cat: kui_billing_schedule::BillingCatalogItem[2] = [
        kui_billing_schedule::catalog_item_new("core", "Core Seat", kui_billing_schedule::RepeatCadence.Monthly, 500.0).with_name_zh("核心席位"),
        kui_billing_schedule::catalog_item_new("audit", "Audit Pack", kui_billing_schedule::RepeatCadence.Yearly, 1800.0).with_name_zh("审计包"),
    ];
    let custom_lines: kui_billing_schedule::ScheduleLine[1] = [
        kui_billing_schedule::product("base-1", "Onboarding", kui_billing_schedule::RepeatCadence.Once, kui_billing_schedule::BillingTiming.InAdvance, 1000.0).with_name_zh("导入服务"),
    ];

    var bs = kui_billing_schedule::new("bs-api")
        .with_title("Enterprise Rollout")
        .with_phase("Phase 1")
        .with_currency("€")
        .with_default_start("2026-06-15")
        .with_duration(kui_billing_schedule::PhaseDuration.SixMonths)
        .with_catalog(custom_cat)
        .with_lines(custom_lines)
        .with_loading(false)
        .with_empty(false);

    assert(bs.phase() == "Phase 1");
    assert(bs.start_date().to_iso() == "2026-06-15");
    assert(bs.duration() == kui_billing_schedule::PhaseDuration.SixMonths);
    assert(bs.lines().len == 1);
    assert(bs.catalog().len == 2);
    assert(bs.events().len == 0);

    let snap0 = bs.snapshot();
    assert(snap0.phase == "Phase 1");
    assert(snap0.start == "2026-06-15");
    assert(snap0.duration == kui_billing_schedule::PhaseDuration.SixMonths);
    assert(snap0.lines.len == 1);
    assert(abs(snap0.totals.phase_total - 1000.0) < 0.001);

    // Add via add_product_line, update cadence, set start date, remove line -> inspect typed events
    assert(bs.add_product_line(0)); // Core Seat: 500/mo * 6 = 3000 -> total 4000
    let added_id = bs.lines()[1].id;
    assert(bs.set_line_repeat(added_id, kui_billing_schedule::RepeatCadence.Quarterly)); // 2 occ * 500 = 1000 -> total 2000
    bs.set_start_date(kui_billing_schedule::billing_date_new(2026, 7, 1));
    assert(bs.remove_line(added_id));

    let evs = bs.take_events();
    // Sequence: LineAdded, Changed (add), Changed (repeat), Changed (start), LineRemoved, Changed (remove) = 6
    assert(evs.len == 6);
    let ok0 = match evs[0] { LineAdded ev => ev.line.name == "Core Seat", _ => false };
    let ok1 = match evs[1] { Changed ev => abs(ev.snapshot.totals.phase_total - 4000.0) < 0.001 && ev.snapshot.lines.len == 2, _ => false };
    let ok2 = match evs[2] { Changed ev => abs(ev.snapshot.totals.phase_total - 2000.0) < 0.001, _ => false };
    let ok3 = match evs[3] { Changed ev => ev.snapshot.start == "2026-07-01", _ => false };
    let ok4 = match evs[4] { LineRemoved ev => ev.id == added_id, _ => false };
    let ok5 = match evs[5] { Changed ev => ev.snapshot.lines.len == 1 && abs(ev.snapshot.totals.phase_total - 1000.0) < 0.001, _ => false };
    assert(ok0 && ok1 && ok2 && ok3 && ok4 && ok5);
    assert(bs.events().len == 0);
}

// 4. All 5 Floating Popovers: Zero Layout Shift, Same-Frame Updates, Click-Outside & Escape
fn test_all_five_floating_popovers_zero_layout_shift() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var bs = kui_billing_schedule::new("bs-pop");
    let base = kui_ui::eid_hash("bs-pop");

    // Settle initial layout
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    bs_frame(bs, ui, dl, 1280.0, 760.0);

    let card_h0 = ui.bounds_of(kui_billing_schedule::card_eid(base)).size.height;
    let totals_y0 = ui.bounds_of(kui_billing_schedule::totals_bar_eid(base)).origin.y;
    assert(card_h0 > 200.0);
    assert(totals_y0 > 150.0);

    // 4a. Calendar popover: open -> floating overlay, ZERO layout shift, zero-padded ISO aria, next/prev month, pick day -> same-frame update
    click_eid(ui, kui_billing_schedule::start_btn_eid(base));
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(bs.popover == kui_billing_schedule::ActivePopover.Calendar);
    assert(ui.needs_redraw); // Popover presence animation active!
    kui_ui::set_test_clock(true, 1.30);
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(has_node_eid(ui, kui_billing_schedule::cal_pop_eid(base)));
    assert(kui_ui::drawlist_has_text(dl, "January 2026"));
    let cal_b = ui.bounds_of(kui_billing_schedule::cal_pop_eid(base));
    assert(cal_b.size.width >= 250.0 && cal_b.size.height > 180.0);
    // ZERO layout shift!
    assert(abs(ui.bounds_of(kui_billing_schedule::card_eid(base)).size.height - card_h0) < 0.5);
    assert(abs(ui.bounds_of(kui_billing_schedule::totals_bar_eid(base)).origin.y - totals_y0) < 0.5);

    // Verify zero-padded ISO aria label on calendar day cell (2026-01-01 is Thursday -> cell_idx 3)
    let d3_idx = find_node_idx(ui, kui_billing_schedule::cal_day_eid(base, 3));
    assert(d3_idx >= 0);
    let d3_aria = ui.node_str(ui.nodes[d3_idx].aria_offset, ui.nodes[d3_idx].aria_len);
    assert(d3_aria == "2026-01-01");

    // Next month -> February 2026 (same frame!)
    click_eid(ui, kui_billing_schedule::cal_next_eid(base));
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(bs.cal_year == 2026 && bs.cal_month == 2);
    assert(kui_ui::drawlist_has_text(dl, "February 2026"));

    // Pick Feb 15, 2026 (2026-02-01 is Sunday -> offset 6 -> Feb 15 is cell_idx 20)
    click_eid(ui, kui_billing_schedule::cal_day_eid(base, 20));
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(bs.start_date().to_iso() == "2026-02-15");
    assert(bs.popover == kui_billing_schedule::ActivePopover.None);
    assert(kui_ui::drawlist_has_text(dl, "15 Feb 2026")); // Same-frame update!
    kui_ui::set_test_clock(true, 1.60);
    bs_frame(bs, ui, dl, 1280.0, 760.0);

    // 4b. Duration popover: open -> 236px vertical list, ZERO layout shift, pick 12 months
    click_eid(ui, kui_billing_schedule::dur_btn_eid(base));
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(bs.popover == kui_billing_schedule::ActivePopover.Duration);
    kui_ui::set_test_clock(true, 1.90);
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    let dur_b = ui.bounds_of(kui_billing_schedule::dur_pop_eid(base));
    assert(abs(dur_b.size.width - 236.0) < 2.0);
    assert(dur_b.size.height > 180.0); // Vertical list of 6 items
    assert(abs(ui.bounds_of(kui_billing_schedule::card_eid(base)).size.height - card_h0) < 0.5);
    assert(abs(ui.bounds_of(kui_billing_schedule::totals_bar_eid(base)).origin.y - totals_y0) < 0.5);

    click_eid(ui, kui_billing_schedule::dur_opt_eid(base, kui_billing_schedule::PhaseDuration.TwelveMonths));
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(bs.duration() == kui_billing_schedule::PhaseDuration.TwelveMonths);
    assert(bs.popover == kui_billing_schedule::ActivePopover.None);
    assert(kui_ui::drawlist_has_text(dl, "15 Feb 2027")); // End date updated in same frame!
    kui_ui::set_test_clock(true, 2.20);
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "12 months"));

    // 4c. LineRepeat popover: open -> ZERO layout shift, pick Quarterly
    click_eid(ui, kui_billing_schedule::rep_btn_eid(base, "setup"));
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(bs.popover == kui_billing_schedule::ActivePopover.LineRepeat);
    kui_ui::set_test_clock(true, 2.50);
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    let rep_pop_b = ui.bounds_of(kui_billing_schedule::rep_pop_eid(base, "setup"));
    assert(abs(rep_pop_b.size.width - 180.0) < 2.0);
    assert(abs(ui.bounds_of(kui_billing_schedule::card_eid(base)).size.height - card_h0) < 0.5);

    click_eid(ui, kui_billing_schedule::rep_opt_eid(base, "setup", kui_billing_schedule::RepeatCadence.Quarterly));
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(bs.lines()[0].repeat == kui_billing_schedule::RepeatCadence.Quarterly);
    assert(bs.popover == kui_billing_schedule::ActivePopover.None);
    assert(kui_ui::drawlist_has_text(dl, "4× ·"));
    assert(abs(bs.totals().phase_total - 19996.0) < 0.01);
    kui_ui::set_test_clock(true, 2.90);
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Quarterly"));

    // Measure card height after 4× subtitle appeared on setup row
    let card_h1 = ui.bounds_of(kui_billing_schedule::card_eid(base)).size.height;

    // 4d. LineTiming popover: open -> ZERO layout shift, pick InArrears
    click_eid(ui, kui_billing_schedule::tim_btn_eid(base, "setup"));
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(bs.popover == kui_billing_schedule::ActivePopover.LineTiming);
    kui_ui::set_test_clock(true, 3.20);
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    let tim_pop_b = ui.bounds_of(kui_billing_schedule::tim_pop_eid(base, "setup"));
    assert(abs(tim_pop_b.size.width - 176.0) < 2.0);
    assert(abs(ui.bounds_of(kui_billing_schedule::card_eid(base)).size.height - card_h1) < 0.5);

    click_eid(ui, kui_billing_schedule::tim_opt_eid(base, "setup", kui_billing_schedule::BillingTiming.InArrears));
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(bs.lines()[0].timing == kui_billing_schedule::BillingTiming.InArrears);
    assert(abs(bs.totals().first_invoice) < 0.001);
    kui_ui::set_test_clock(true, 3.60);
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "billed in arrears"));

    // 4e. Catalog popover: floats ABOVE `+ Add product` at bottom(34), ZERO layout shift!
    let add_btn_b = ui.bounds_of(kui_billing_schedule::add_prod_btn_eid(base));
    click_eid(ui, kui_billing_schedule::add_prod_btn_eid(base));
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(bs.popover == kui_billing_schedule::ActivePopover.Catalog);
    kui_ui::set_test_clock(true, 3.90);
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    let cat_b = ui.bounds_of(kui_billing_schedule::cat_pop_eid(base));
    assert(abs(cat_b.size.width - 264.0) < 2.0);
    assert(cat_b.origin.y + cat_b.size.height <= add_btn_b.origin.y + 1.0); // Floats ABOVE button!
    assert(abs(ui.bounds_of(kui_billing_schedule::card_eid(base)).size.height - card_h1) < 0.5);

    // Pick Platform license (index 0) -> added immediately in same frame, folds in over 0.24s!
    click_eid(ui, kui_billing_schedule::cat_item_eid(base, 0));
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(bs.popover == kui_billing_schedule::ActivePopover.None);
    assert(bs.lines().len == 2);
    assert(ui.needs_redraw);
    kui_ui::set_test_clock(true, 3.92);
    bs_frame(bs, ui, dl, 1280.0, 760.0); // Starts 0.24s fold expansion
    kui_ui::set_test_clock(true, 4.30);
    bs_frame(bs, ui, dl, 1280.0, 760.0); // Fold settled at 1.0
    assert(kui_ui::drawlist_has_text(dl, "Platform license"));
    assert(kui_ui::drawlist_has_text(dl, "12× ·"));
    assert(kui_ui::drawlist_has_text(dl, "$14,400.00"));

    // 4f. Click-outside closes active popover cleanly
    click_eid(ui, kui_billing_schedule::start_btn_eid(base));
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    kui_ui::set_test_clock(true, 4.60);
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(bs.popover == kui_billing_schedule::ActivePopover.Calendar);
    click_xy(ui, 20.0, 20.0); // Outside card & popover
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(bs.popover == kui_billing_schedule::ActivePopover.None);

    // 4g. Escape closes active popover cleanly
    click_eid(ui, kui_billing_schedule::dur_btn_eid(base));
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    kui_ui::set_test_clock(true, 4.90);
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(bs.popover == kui_billing_schedule::ActivePopover.Duration);
    press_key(ui, "Escape");
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(bs.popover == kui_billing_schedule::ActivePopover.None);
}

// 5. Real `kui::input_line` Editors: Format on Blur/Submit, Restore Invalid, Escape Revert, Coupon Uppercase
fn test_real_editors_format_revert_and_coupon_uppercase() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var bs = kui_billing_schedule::new("bs-ed");
    let base = kui_ui::eid_hash("bs-ed");
    bs_frame(bs, ui, dl, 1280.0, 760.0);

    // 5a. Phase editor: edit + Return commits; empty + Blur restores; Escape reverts
    ui.set_focus(bs.phase_editor.id);
    press_key(ui, "a", true, false); // Select all
    type_ascii(ui, "Rollout phase");
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(bs.phase() == "Rollout phase");
    press_key(ui, "Return");
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(bs.phase() == "Rollout phase");
    assert(ui.focused_eid == base);

    // Clear phase to empty & blur -> restores previous valid phase
    ui.set_focus(bs.phase_editor.id);
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    press_key(ui, "a", true, false);
    press_key(ui, "Backspace");
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(bs.phase_editor.text_value() == "");
    ui.set_focus(base); // Trigger blur
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(bs.phase() == "Rollout phase");
    assert(bs.phase_editor.text_value() == "Rollout phase");

    // Edit phase then press Escape -> reverts cleanly
    ui.set_focus(bs.phase_editor.id);
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    press_key(ui, "a", true, false);
    type_ascii(ui, "Aborted");
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(bs.phase() == "Aborted");
    press_key(ui, "Escape");
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(bs.phase() == "Rollout phase");
    assert(bs.phase_editor.text_value() == "Rollout phase");

    // 5b. Amount editor: type "2500" + Return -> formatted "2,500.00"; invalid "abc" + Blur -> restores "2,500.00"; Escape reverts
    let val_ed_id = bs.line_editors[0].value_editor.id;
    ui.set_focus(val_ed_id);
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    press_key(ui, "a", true, false);
    type_ascii(ui, "2500");
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(abs(bs.totals().phase_total - 2500.0) < 0.001); // Live update while typing
    press_key(ui, "Return");
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(bs.line_editors[0].value_editor.text_value() == "2,500.00");

    // Invalid input + Blur -> restores "2,500.00"
    ui.set_focus(val_ed_id);
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    press_key(ui, "a", true, false);
    type_ascii(ui, "abc");
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    ui.set_focus(base); // Blur
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(bs.line_editors[0].value_editor.text_value() == "2,500.00");
    assert(abs(bs.lines()[0].price - 2500.0) < 0.001);

    // Edit to "777" then Escape -> reverts to "2,500.00"
    ui.set_focus(val_ed_id);
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    press_key(ui, "a", true, false);
    type_ascii(ui, "777");
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(abs(bs.lines()[0].price - 777.0) < 0.001);
    press_key(ui, "Escape");
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(bs.line_editors[0].value_editor.text_value() == "2,500.00");
    assert(abs(bs.lines()[0].price - 2500.0) < 0.001);

    // 5c. Discount row: Coupon code trim + uppercase on commit + Changed event; % formatting
    assert(bs.add_discount_line());
    bs.clear_events();
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    let disc_slot = bs.line_editors.len - 1;
    let code_ed_id = bs.line_editors[disc_slot].code_editor.id;
    let pct_ed_id = bs.line_editors[disc_slot].value_editor.id;

    ui.set_focus(code_ed_id);
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    press_key(ui, "a", true, false);
    type_ascii(ui, "  vip25  ");
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(bs.lines()[1].code == "VIP25");
    assert(bs.events().len == 0); // Changed event only on commit!
    press_key(ui, "Return");
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(bs.lines()[1].code == "VIP25");
    assert(bs.line_editors[disc_slot].code_editor.text_value() == "VIP25");
    assert(bs.events().len == 1);

    // Edit discount percent -> 20% -> 2500 * 0.8 = 2000
    ui.set_focus(pct_ed_id);
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    press_key(ui, "a", true, false);
    type_ascii(ui, "20.0");
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    ui.set_focus(base); // Blur formats clean pct "20"
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(bs.line_editors[disc_slot].value_editor.text_value() == "20");
    assert(abs(bs.totals().phase_total - 2000.0) < 0.001);

    // 5d. Minimum spend editor: format & floor trigger
    assert(bs.add_minimum_line());
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    let min_slot = bs.line_editors.len - 1;
    ui.set_focus(bs.line_editors[min_slot].value_editor.id);
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    press_key(ui, "a", true, false);
    type_ascii(ui, "15000");
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    press_key(ui, "Return");
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(bs.line_editors[min_slot].value_editor.text_value() == "15,000.00");
    assert(bs.totals().minimum_applied);
    assert(abs(bs.totals().phase_total - 15000.0) < 0.001);
    kui_ui::set_test_clock(true, 1.40);
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Subtotal"));
    assert(kui_ui::drawlist_has_text(dl, "Saved"));
    assert(kui_ui::drawlist_has_text(dl, "Min floor active"));
    assert(kui_ui::drawlist_has_text(dl, "$15,000.00"));
}

// 6. Stable-ID Delete, Zero Editor Leaks, Row Hover Opacity, Fold Animation, Rolling Totals & Toast
fn test_stable_id_delete_motion_and_rolling_totals() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var bs = kui_billing_schedule::new("bs-life");
    let base = kui_ui::eid_hash("bs-life");
    bs_frame(bs, ui, dl, 1280.0, 760.0);

    // Add 2 more products -> 3 lines total, 3 editor slots
    assert(bs.add_catalog_product(0)); // prod-11
    assert(bs.add_catalog_product(1)); // prod-12
    let mid_id = bs.lines()[1].id;
    let last_id = bs.lines()[2].id;
    assert(bs.lines().len == 3);
    assert(bs.line_editors.len == 3);

    // Entering lines animate in via pro_fold over 2 frames -> settle
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(ui.needs_redraw);
    kui_ui::set_test_clock(true, 1.12);
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    // Mid-roll totals check: phase_total changed 4999 -> 6949, so roll-phase-el has non-zero dy!
    let roll_node = find_node_idx(ui, kui_billing_schedule::eid_key(kui_billing_schedule::eid_key(base, "roll-phase"), "el"));
    assert(roll_node >= 0);
    assert(abs(ui.nodes[roll_node].style.inset_top) > 0.01);

    // Advance past 0.28s -> rolling numbers & folds settle
    kui_ui::set_test_clock(true, 1.50);
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    let roll_settled = find_node_idx(ui, kui_billing_schedule::eid_key(kui_billing_schedule::eid_key(base, "roll-phase"), "el"));
    assert(roll_settled >= 0);
    assert(abs(ui.nodes[roll_settled].style.inset_top) < 0.001);

    // Remove button opacity: dimmed (0.48) when unhovered, 1.0 when row hovered
    let rm_mid_idx = find_node_idx(ui, kui_billing_schedule::rm_eid(base, mid_id));
    assert(rm_mid_idx >= 0);
    let rm_wrap_idx = ui.nodes[rm_mid_idx].parent;
    assert(rm_wrap_idx >= 0);
    assert(abs(ui.nodes[rm_wrap_idx].style.opacity - 0.48) < 0.02);

    let row_b = ui.bounds_of(kui_billing_schedule::row_eid(base, mid_id));
    move_mouse(ui, row_b.origin.x + 12.0, row_b.origin.y + 12.0);
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    let rm_mid_hov_idx = find_node_idx(ui, kui_billing_schedule::rm_eid(base, mid_id));
    let rm_wrap_hov_idx = ui.nodes[rm_mid_hov_idx].parent;
    assert(abs(ui.nodes[rm_wrap_hov_idx].style.opacity - 1.0) < 0.02);

    // Delete middle line by clicking its stable-ID remove button!
    click_eid(ui, kui_billing_schedule::rm_eid(base, mid_id));
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(bs.lines().len == 2);
    assert(bs.lines()[0].id == "setup");
    assert(bs.lines()[1].id == last_id);
    // Editor slot compacted cleanly (zero leaks!)
    assert(bs.line_editors.len == 2);
    assert(bs.line_editors[0].line_id == "setup");
    assert(bs.line_editors[1].line_id == last_id);
    // Exiting line retained for 0.28s fold-out animation
    assert(bs.exiting_lines.len == 1);
    assert(ui.needs_redraw);

    // Advance past 0.28s -> exiting line cleared cleanly
    kui_ui::set_test_clock(true, 1.85);
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(bs.exiting_lines.len == 0);

    // Floating toast renders without shifting card height
    let card_h = ui.bounds_of(kui_billing_schedule::card_eid(base)).size.height;
    bs.set_toast("Schedule saved");
    kui_ui::set_test_clock(true, 1.95);
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Schedule saved"));
    assert(abs(ui.bounds_of(kui_billing_schedule::card_eid(base)).size.height - card_h) < 0.5);
}

// 7. Loading Skeleton (with 2-col fields row), Empty State (+ CTA), and Reduced Motion
fn test_loading_empty_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    // Loading state
    var loading_bs = kui_billing_schedule::new("bs-load").with_loading(true);
    let load_base = kui_ui::eid_hash("bs-load");
    bs_frame(loading_bs, ui, dl, 1280.0, 760.0);
    assert(has_node_eid(ui, kui_billing_schedule::eid_key(load_base, "skel-fields")));
    let root_idx = find_node_idx(ui, load_base);
    assert(root_idx >= 0 && ui.nodes[root_idx].style.busy);

    // Empty state + CTA click exits empty state & adds product 0 in the SAME frame
    var empty_bs = kui_billing_schedule::new("bs-empty").with_empty(true);
    let empty_base = kui_ui::eid_hash("bs-empty");
    bs_frame(empty_bs, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "No billing lines yet"));
    assert(has_node_eid(ui, kui_billing_schedule::empty_add_eid(empty_base)));
    click_eid(ui, kui_billing_schedule::empty_add_eid(empty_base));
    bs_frame(empty_bs, ui, dl, 1280.0, 760.0);
    assert(!empty_bs.empty);
    assert(empty_bs.lines().len == 2);
    kui_ui::set_test_clock(true, 1.02);
    bs_frame(empty_bs, ui, dl, 1280.0, 760.0);
    kui_ui::set_test_clock(true, 1.40);
    bs_frame(empty_bs, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Platform license"));

    // Reduced motion: instant snap, zero exiting/entering retention, no RAF spin
    ui.reduced_motion = true;
    var rm_bs = kui_billing_schedule::new("bs-rm");
    let rm_base = kui_ui::eid_hash("bs-rm");
    bs_frame(rm_bs, ui, dl, 1280.0, 760.0);
    assert(rm_bs.add_catalog_product(0));
    bs_frame(rm_bs, ui, dl, 1280.0, 760.0);
    assert(rm_bs.entering_ids.len == 0);
    let rm_roll = find_node_idx(ui, kui_billing_schedule::eid_key(kui_billing_schedule::eid_key(rm_base, "roll-phase"), "el"));
    assert(rm_roll >= 0 && abs(ui.nodes[rm_roll].style.inset_top) < 0.001);
    assert(rm_bs.remove_line("setup"));
    bs_frame(rm_bs, ui, dl, 1280.0, 760.0);
    assert(rm_bs.exiting_lines.len == 0);
    assert(!ui.needs_redraw);
}

// 8. Responsive Layout (Desktop 1280, Mobile 390, Narrow < 500px), Light/Dark & ZH i18n, and Demo Isolation
fn test_responsive_layout_i18n_and_demo_isolation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var bs = kui_billing_schedule::new("bs-resp");
    let base = kui_ui::eid_hash("bs-resp");

    // 8a. Desktop 1280x760: centered 560px card, 32px header, right-aligned PRICE, repeat_cell visible
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    let card_b = ui.bounds_of(kui_billing_schedule::card_eid(base));
    assert(abs(card_b.size.width - 560.0) < 2.0);
    let left_margin = card_b.origin.x;
    let right_margin = 1280.0 - (card_b.origin.x + card_b.size.width);
    assert(abs(left_margin - right_margin) < 2.0); // Centered (mx_auto parity)

    let head_b = ui.bounds_of(kui_billing_schedule::table_head_eid(base));
    assert(abs(head_b.size.height - 32.0) < 1.0);
    let price_hdr_idx = find_node_idx(ui, kui_billing_schedule::table_price_hdr_eid(base));
    assert(price_hdr_idx >= 0);
    assert(ui.nodes[price_hdr_idx].style.justify_content == kui_ui::Justify.End); // PRICE right-aligned!
    assert(has_node_eid(ui, kui_billing_schedule::rep_btn_eid(base, "setup")));
    let row_b = ui.bounds_of(kui_billing_schedule::row_eid(base, "setup"));
    assert(row_b.size.height >= 52.0);

    // 8b. Mobile 390x844: table header hidden, repeat_cell hidden, zero overflow
    bs_frame(bs, ui, dl, 390.0, 844.0);
    bs_frame(bs, ui, dl, 390.0, 844.0);
    let mob_card_b = ui.bounds_of(kui_billing_schedule::card_eid(base));
    assert(mob_card_b.size.width <= 390.5);
    assert(!has_node_eid(ui, kui_billing_schedule::table_head_eid(base)));
    assert(!has_node_eid(ui, kui_billing_schedule::rep_btn_eid(base, "setup"))); // Hidden on narrow!
    assert(kui_ui::drawlist_has_text(dl, "Set-up fee"));
    assert(kui_ui::drawlist_has_text(dl, "First invoice"));
    assert(kui_ui::drawlist_has_text(dl, "Phase total"));

    // 8c. Narrow boxed container (460px) inside Desktop 1280px triggers narrow (< 500.0) via bounds_of!
    bs_boxed_frame(bs, ui, dl, 460.0, 1280.0, 760.0);
    bs_boxed_frame(bs, ui, dl, 460.0, 1280.0, 760.0);
    assert(!has_node_eid(ui, kui_billing_schedule::table_head_eid(base)));
    assert(!has_node_eid(ui, kui_billing_schedule::rep_btn_eid(base, "setup")));

    // 8d. Dark mode + ZH i18n
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui);
    ui.chinese = true;
    bs_frame(bs, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "创建计费排期阶段"));
    assert(kui_ui::drawlist_has_text(dl, "开始日期"));
    assert(kui_ui::drawlist_has_text(dl, "持续周期"));
    assert(kui_ui::drawlist_has_text(dl, "首期账单"));
    assert(kui_ui::drawlist_has_text(dl, "阶段总计"));
    kui::reset_theme();

    // 8e. Demo session isolation via preview_slot (previews[16] + unique per-slot editor IDs)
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
    assert(kui_billing_schedule::previews[0].phase_editor.id != kui_billing_schedule::previews[1].phase_editor.id);

    // Mutate slot 0 via Add discount button -> slot 1 must remain completely untouched!
    let base_a = kui_ui::eid_hash("billing-schedule");
    click_eid(ui_a, kui_billing_schedule::add_disc_btn_eid(base_a));
    demo_frame(ui_a, dl_a, 1280.0, 760.0);
    demo_frame(ui_b, dl_b, 1280.0, 760.0);
    assert(kui_billing_schedule::previews[0].has_discount());
    assert(!kui_billing_schedule::previews[1].has_discount());
}

fn main() {
    test_date_math_clamps_month_ends_and_formats_iso();
    test_adding_products_discounts_and_minimum_updates_totals();
    test_builders_snapshot_and_typed_events();
    test_all_five_floating_popovers_zero_layout_shift();
    test_real_editors_format_revert_and_coupon_uppercase();
    test_stable_id_delete_motion_and_rolling_totals();
    test_loading_empty_and_reduced_motion();
    test_responsive_layout_i18n_and_demo_isolation();
    print("billing_schedule_test: all 8 suites passed\n");
}
