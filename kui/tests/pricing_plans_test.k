// Reference: PricingPlansBlock, ProRollingNumber and ProFold in Rust GPUI.
import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.pricing_plans;

fn draw_plans(st: kui_pricing_plans::PricingPlansBlock&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, w: f32 = 894.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, 1600.0);
    let root = st.render(ui);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn test_pricing_geometry_shortcuts_and_trial_lifetime() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui_ui::set_test_clock(true, 32.0);
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui);
    var st = kui_pricing_plans::new();
    let base = kui_ui::eid_hash(st.id_str);
    let starter = kui_ui::eid_child(base, "starter");
    draw_plans(st, ui, dl);
    draw_plans(st, ui, dl);
    let first = ui.bounds_of(starter);
    assert(abs(first.origin.x - 42.0) < 1.0 && abs(first.origin.y - 177.0) < 1.0);
    assert(abs(first.size.height - 595.0) < 2.0 && abs(first.size.width - 267.0) < 1.0);
    assert(kui_ui::drawlist_has_text(dl, "$79"));
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "bill-monthly")));
    draw_plans(st, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "$99") && st.event == kui_pricing_plans::PricingPlansEvent.BillingChanged);
    assert(kui_ui::click_id(ui, "pricing-plans:cta:growth"));
    draw_plans(st, ui, dl);
    assert(st.selected_plan_idx == 1 && st.event == kui_pricing_plans::PricingPlansEvent.PlanSelected);
    assert(kui_ui::drawlist_has_text(dl, "Started 14-day trial · Growth (Monthly)"));
    kui_ui::press_key(ui, "Right");
    draw_plans(st, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "$79") && kui_ui::drawlist_has_text(dl, "Growth (Monthly)"));
    kui_ui::advance_test_clock(2.46);
    kui_ui::press_key(ui, "d");
    draw_plans(st, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "Started 14-day trial") && kui_ui::drawlist_has_text(dl, "Selected"));
    assert(!st.details_open && ui.bounds_of(starter).size.height < 340.0);
    kui_ui::type_text(ui, "c");
    draw_plans(st, ui, dl);
    assert(st.comparison_open && kui_ui::drawlist_has_text(dl, "Monthly tracked events"));
    draw_plans(st, ui, dl, 390.0);
    let mobile = ui.bounds_of(starter);
    assert(mobile.origin.x == 16.0 && mobile.size.width == 358.0);
    assert(ui.bounds_of(kui_ui::eid_child(base, "growth")).origin.y > mobile.bottom());
    kui_ui::set_test_clock(false);
}

fn test_price_roll_reversal_and_measured_fold() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui_ui::set_test_clock(true, 60.0);
    kui::reset_theme();
    kui::init(ui);
    var st = kui_pricing_plans::new();
    let base = kui_ui::eid_hash(st.id_str);
    let starter = kui_ui::eid_child(base, "starter");
    draw_plans(st, ui, dl);
    draw_plans(st, ui, dl);
    let full = ui.bounds_of(starter).size.height;
    kui_ui::press_key(ui, "Left");
    kui_ui::press_key(ui, "d");
    draw_plans(st, ui, dl);
    kui_ui::advance_test_clock(0.055);
    draw_plans(st, ui, dl);
    let half = ui.bounds_of(starter).size.height;
    assert(half < full && half > 340.0);
    let value, dy = kui::pro_rolling_value(ui, kui_ui::eid_child(starter, "price"), 30.0);
    assert(value > 24.0 && value < 30.0 && dy > 0.0);
    kui_ui::press_key(ui, "Right");
    draw_plans(st, ui, dl);
    let reversed, next_y = kui::pro_rolling_value(ui, kui_ui::eid_child(starter, "price"), 24.0);
    assert(abs(value - reversed) < 0.001 && next_y < 0.0);
    kui_ui::advance_test_clock(1.0);
    draw_plans(st, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "$24") && !kui_ui::drawlist_has_text(dl, "Syncs with"));
    kui_ui::set_test_clock(false);
}

fn test_four_tiers_currency_and_recovery() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui);
    let plans = kui_pricing_plans::default_pricing_plans();
    var enterprise = plans[2];
    enterprise.id = "enterprise";
    enterprise.name = "Enterprise";
    enterprise.yearly_price = -1.0;
    var first = plans[0];
    first.yearly_price = 19.50;
    let tiers: kui_pricing_plans::PricingPlan[4] = [first, plans[1], plans[2], enterprise];
    var st = kui_pricing_plans::new().with_plans(tiers).with_currency(" eur ").with_title("Plans");
    assert(kui_pricing_plans::resolve_currency_prefix("gbp") == "£");
    assert(kui_pricing_plans::price_decimals(79.0) == 0 && kui_pricing_plans::price_decimals(19.50) == 2);
    st.loading = true;
    draw_plans(st, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "Enterprise"));
    st.loading = false;
    st.empty = true;
    draw_plans(st, ui, dl);
    assert(kui_ui::click_id(ui, "pricing-plans:restore"));
    draw_plans(st, ui, dl);
    assert(!st.empty && kui_ui::drawlist_has_text(dl, "€19.50") && kui_ui::drawlist_has_text(dl, "Custom"));
    let id = kui_ui::eid_hash(st.id_str);
    let a = ui.bounds_of(kui_ui::eid_child(id, "starter"));
    let b = ui.bounds_of(kui_ui::eid_child(id, "enterprise"));
    assert(b.origin.x > a.origin.x && b.origin.y > a.bottom());
}
