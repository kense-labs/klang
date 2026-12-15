// Comprehensive parity tests for KUI Pro `settings-subscription` (SettingsSubscriptionScreen):
//   - Port of Rust unit test 1: `monthly_and_annual_plan_pricing_and_upcoming_bill_reconcile`
//   - Port of Rust unit test 2: `default_invoices_match_reference_history` (+ dynamic up to 16 invoices & `Downloaded {ref}.pdf` toast)
//   - Persistent `kui::Editor`s: Address edit/cancel revert & empty-field guards, Payment card 4-digit filter & draft clear on save
//   - Dynamic storage GB formatting (`storage_used_gb`/`storage_limit_gb`), `format_thousands` >= 1,000,000, dynamic `>= 0.85` warning orange bars
//   - All cross-links & actions: Seats `+`, Credits info, Manage members, BYOK Models link, Manage workflows, Upcoming Eye preview, Open docs, Contact sales
//   - Motion & folds: 4 `pro_fold`s, `pro_pill_indicator`, 6 `pro_view_transition`s, `pro_spring_bar_keyed`, `pro_timed_toast` hover-pause & auto-dismiss, reduced_motion
//   - Keyboard shortcut: `Escape` closes all 5 open panels/drawers while respecting AppShell `⌘K` priority
//   - Loading skeleton (`with_loading`/`set_loading`) & Empty history (`with_empty`/`set_empty`)
//   - AppShell Settings preset (`< Settings`, Billing active, custom workspace/user), `standalone()`, desktop/tablet/mobile (<760px & <680px) stacking, dark mode, Chinese i18n, and `preview_slot` session isolation.

import std;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.settings_subscription;

fn ss_frame(
    s: kui_settings_subscription::SettingsSubscriptionScreen&,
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

fn demo_frame(
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_settings_subscription::demo(ui);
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

fn has_quad_with_bg_in_bounds(dl: const kui_ui::DrawList&, bounds: kui_ui::Bounds, color: kgpui::Hsla) -> bool {
    for q in dl.quads {
        if q.rect.size.width > 1.0 && q.rect.size.height > 1.0
            && q.rect.origin.x >= bounds.origin.x - 1.5
            && q.rect.origin.y >= bounds.origin.y - 1.5
            && q.rect.origin.x + q.rect.size.width <= bounds.origin.x + bounds.size.width + 1.5
            && q.rect.origin.y + q.rect.size.height <= bounds.origin.y + bounds.size.height + 1.5
            && kui_ui::hsla_eq(q.fill, color)
        {
            return true;
        }
    }
    false
}

// 1. Direct port of Rust unit test 1: `monthly_and_annual_plan_pricing_and_upcoming_bill_reconcile`
//    plus formatting (>= 1,000,000, GB formatting) and `WorkflowAddonTier` helpers.
fn test_monthly_and_annual_plan_pricing_and_upcoming_bill_reconcile() {
    // Default 6 members on Pro ($49/mo) with Starter Included workflows = $294
    assert(kui_settings_subscription::price_per_member(kui_settings_subscription::SubscriptionPlan.Starter, kui_settings_subscription::BillingInterval.Monthly) == 0);
    assert(kui_settings_subscription::price_per_member(kui_settings_subscription::SubscriptionPlan.Pro, kui_settings_subscription::BillingInterval.Monthly) == 49);
    assert(kui_settings_subscription::price_per_member(kui_settings_subscription::SubscriptionPlan.Team, kui_settings_subscription::BillingInterval.Monthly) == 69);
    assert(kui_settings_subscription::price_per_member(kui_settings_subscription::SubscriptionPlan.Business, kui_settings_subscription::BillingInterval.Monthly) == 89);
    assert(kui_settings_subscription::price_per_member(kui_settings_subscription::SubscriptionPlan.Enterprise, kui_settings_subscription::BillingInterval.Monthly) == 119);
    assert(kui_settings_subscription::compute_upcoming_bill(
        6,
        kui_settings_subscription::SubscriptionPlan.Pro,
        kui_settings_subscription::BillingInterval.Monthly,
        kui_settings_subscription::WorkflowAddonTier.StarterIncluded,
    ) == 294);

    // Annual applies -20% ($39/seat/mo * 6 seats * 12 months = $2,808)
    assert(kui_settings_subscription::price_per_member(kui_settings_subscription::SubscriptionPlan.Pro, kui_settings_subscription::BillingInterval.Annual) == 39);
    assert(kui_settings_subscription::price_per_member(kui_settings_subscription::SubscriptionPlan.Team, kui_settings_subscription::BillingInterval.Annual) == 55);
    assert(kui_settings_subscription::price_per_member(kui_settings_subscription::SubscriptionPlan.Business, kui_settings_subscription::BillingInterval.Annual) == 71);
    assert(kui_settings_subscription::compute_upcoming_bill(
        6,
        kui_settings_subscription::SubscriptionPlan.Pro,
        kui_settings_subscription::BillingInterval.Annual,
        kui_settings_subscription::WorkflowAddonTier.StarterIncluded,
    ) == 2808);

    // Adding 40k workflow runs ($539/mo) to 6 Business seats ($89 * 6 = $534) = $1,073/mo
    assert(kui_settings_subscription::compute_upcoming_bill(
        6,
        kui_settings_subscription::SubscriptionPlan.Business,
        kui_settings_subscription::BillingInterval.Monthly,
        kui_settings_subscription::WorkflowAddonTier.Runs40k,
    ) == 1073);

    // PAID_TIERS & StarterIncluded round-trip
    assert(kui_settings_subscription::PAID_TIERS.len == 3);
    assert(kui_settings_subscription::PAID_TIERS[0] == kui_settings_subscription::WorkflowAddonTier.Runs40k);
    assert(kui_settings_subscription::PAID_TIERS[1] == kui_settings_subscription::WorkflowAddonTier.Runs100k);
    assert(kui_settings_subscription::PAID_TIERS[2] == kui_settings_subscription::WorkflowAddonTier.Runs250k);
    assert(kui_settings_subscription::addon_from_int(0) == kui_settings_subscription::WorkflowAddonTier.StarterIncluded);
    assert(kui_settings_subscription::addon_from_int(1) == kui_settings_subscription::WorkflowAddonTier.Runs40k);
    assert(kui_settings_subscription::addon_from_int(2) == kui_settings_subscription::WorkflowAddonTier.Runs100k);
    assert(kui_settings_subscription::addon_from_int(3) == kui_settings_subscription::WorkflowAddonTier.Runs250k);
    assert(kui_settings_subscription::monthly_price(kui_settings_subscription::WorkflowAddonTier.Runs40k, kui_settings_subscription::BillingInterval.Annual) == 431);
    assert(kui_settings_subscription::monthly_price(kui_settings_subscription::WorkflowAddonTier.Runs100k, kui_settings_subscription::BillingInterval.Annual) == 952);
    assert(kui_settings_subscription::monthly_price(kui_settings_subscription::WorkflowAddonTier.Runs250k, kui_settings_subscription::BillingInterval.Annual) == 1992);

    // UpcomingBill structured breakdown
    let bd = kui_settings_subscription::upcoming_bill_breakdown(
        6,
        kui_settings_subscription::SubscriptionPlan.Business,
        kui_settings_subscription::BillingInterval.Monthly,
        kui_settings_subscription::WorkflowAddonTier.Runs40k,
    );
    assert(bd.unit_price == 89 && bd.seat_monthly == 534 && bd.addon_monthly == 539 && bd.monthly_sum == 1073 && bd.total_usd == 1073);

    // format_thousands works across all scales including >= 1,000,000
    assert(kui_settings_subscription::format_thousands(0) == "0");
    assert(kui_settings_subscription::format_thousands(294) == "294");
    assert(kui_settings_subscription::format_thousands(1000) == "1,000");
    assert(kui_settings_subscription::format_thousands(34000) == "34,000");
    assert(kui_settings_subscription::format_thousands(1000000) == "1,000,000");
    assert(kui_settings_subscription::format_thousands(12345678) == "12,345,678");

    // Dynamic storage formatting helpers
    assert(kui_settings_subscription::format_gb_1(42.6) == "42.6 GB");
    assert(kui_settings_subscription::format_gb_1(87.0) == "87.0 GB");
    assert(kui_settings_subscription::format_gb_0(100.0) == "100 GB");
    assert(kui_settings_subscription::format_gb_0(250.0) == "250 GB");
}

// 2. Direct port of Rust unit test 2: `default_invoices_match_reference_history`
//    plus dynamic `with_invoices` and `"Downloaded {ref_id}.pdf"` toast + `InvoiceAction` event.
fn test_default_invoices_match_reference_history_and_dynamic_downloads() {
    let history = kui_settings_subscription::default_billing_invoices();
    assert(history.len == 4);
    assert(history[0].reference == "INV-2026-0011");
    assert(history[0].total_usd == 294);
    assert(history[0].status == kui_settings_subscription::InvoiceStatus.Paid);
    assert(history[3].reference == "INV-2026-0008");
    assert(history[3].total_usd == 245);

    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    // Custom dynamic invoices list (6 invoices)
    var custom: kui_settings_subscription::BillingInvoice[6] = [
        kui_settings_subscription::billing_invoice_new("INV-9901", 1250, "Dec 1, 2026"),
        kui_settings_subscription::billing_invoice_new("INV-9902", 1250, "Nov 1, 2026"),
        kui_settings_subscription::billing_invoice_new("INV-9903", 980, "Oct 1, 2026"),
        kui_settings_subscription::billing_invoice_new("INV-9904", 980, "Sep 1, 2026"),
        kui_settings_subscription::billing_invoice_new("INV-9905", 740, "Aug 1, 2026"),
        kui_settings_subscription::billing_invoice_new("INV-9906", 740, "Jul 1, 2026"),
    ];
    var s = kui_settings_subscription::new("ss-inv").with_invoices(custom).standalone();
    let base = kui_ui::eid_hash("ss-inv");
    ss_frame(s, ui, dl, 1000.0, 2400.0);
    assert(kui_ui::drawlist_has_text(dl, "INV-9901"));
    assert(kui_ui::drawlist_has_text(dl, "INV-9906"));
    assert(!kui_ui::drawlist_has_text(dl, "INV-2026-0011"));

    // Click download on 6th invoice -> emits InvoiceAction("INV-9906") & exact "Downloaded INV-9906.pdf" toast
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(base, 400 + 5)));
    ss_frame(s, ui, dl, 1000.0, 2400.0);
    kui_ui::advance_test_clock(0.22);
    ss_frame(s, ui, dl, 1000.0, 2400.0);
    assert(kui_ui::drawlist_has_text(dl, "Downloaded INV-9906.pdf"));
    assert(s.events().len == 1);
    let inv_ok = match s.events()[0] {
        InvoiceAction ia => ia.reference == "INV-9906",
        _ => false,
    };
    assert(inv_ok);
}

// 3. Persistent Editors: Address edit/cancel revert, empty-field guard, Card 4-digit filter & draft clearing
fn test_address_edit_cancel_revert_and_card_4digit_filter() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_subscription::new("ss-ed")
        .with_card(kui_settings_subscription::payment_card_new("Mastercard", "7731", "04/2027", false))
        .standalone();
    let base = kui_ui::eid_hash("ss-ed");
    ss_frame(s, ui, dl, 1000.0, 2400.0);

    // Custom payment card renders dynamic brand and hides Default badge when is_default == false
    assert(kui_ui::drawlist_has_text(dl, "Mastercard •••• 7731"));
    assert(kui_ui::drawlist_has_text(dl, "Expires 04/2027"));
    assert(!kui_ui::drawlist_has_text(dl, "Default"));

    // Enter Address edit mode
    assert(kui_ui::click_eid(ui, kui_settings_subscription::key(base, "btn-edit-address")));
    ss_frame(s, ui, dl, 1000.0, 2400.0);
    assert(s.editing_address);

    // Mutate email & company editors via real persistent Editor input (mid-string + typing)
    ui.set_focus(s.addr_email_ed.id, false);
    kui_ui::press_key(ui, "a", false, false, true); // Cmd+A select all
    kui_ui::type_text(ui, "temp@wrong.io");
    ss_frame(s, ui, dl, 1000.0, 2400.0);
    assert(s.addr_email_ed.value == "temp@wrong.io");
    // Committed address MUST NOT be mutated before Save!
    assert(s.address.email == "billing@acme.com");

    // Clicking Cancel MUST revert draft editor buffers AND preserve committed address!
    assert(kui_ui::click_eid(ui, kui_settings_subscription::key(base, "addr-cancel")));
    ss_frame(s, ui, dl, 1000.0, 2400.0);
    assert(!s.editing_address);
    assert(s.address.email == "billing@acme.com");
    assert(s.addr_email_ed.value == "billing@acme.com");
    assert(kui_ui::drawlist_has_text(dl, "billing@acme.com"));
    assert(!kui_ui::drawlist_has_text(dl, "temp@wrong.io"));
    assert(s.events().len == 0);

    // Re-open Address edit: test empty-field guard on email & saving new company + VAT
    assert(kui_ui::click_eid(ui, kui_settings_subscription::key(base, "btn-edit-address")));
    ss_frame(s, ui, dl, 1000.0, 2400.0);
    ui.set_focus(s.addr_email_ed.id, false);
    kui_ui::press_key(ui, "a", false, false, true);
    kui_ui::type_text(ui, "   "); // whitespace-only -> guarded!
    ss_frame(s, ui, dl, 1000.0, 2400.0);

    ui.set_focus(s.addr_company_ed.id, false);
    kui_ui::press_key(ui, "a", false, false, true);
    kui_ui::type_text(ui, "  Northwind GmbH  ");
    ss_frame(s, ui, dl, 1000.0, 2400.0);

    ui.set_focus(s.addr_vat_ed.id, false);
    kui_ui::type_text(ui, "ATU99887766");
    ss_frame(s, ui, dl, 1000.0, 2400.0);

    assert(kui_ui::click_eid(ui, kui_settings_subscription::key(base, "addr-save")));
    ss_frame(s, ui, dl, 1000.0, 2400.0);
    assert(!s.editing_address);
    // Email stayed "billing@acme.com" (empty-field guard), company trimmed, VAT saved
    assert(s.address.email == "billing@acme.com");
    assert(s.address.company == "Northwind GmbH");
    assert(s.address.has_vat && s.address.vat_number == "ATU99887766");
    assert(kui_ui::drawlist_has_text(dl, "Northwind GmbH"));
    assert(kui_ui::drawlist_has_text(dl, "ATU99887766"));
    let addr_ev_ok = match s.events()[s.events().len - 1] {
        AddressUpdated au => au.address.company == "Northwind GmbH" && au.address.vat_number == "ATU99887766",
        _ => false,
    };
    assert(addr_ev_ok);

    // Open Add Payment Card form (pro_fold)
    assert(kui_ui::click_eid(ui, kui_settings_subscription::key(base, "btn-add-payment")));
    ss_frame(s, ui, dl, 1000.0, 2400.0);
    assert(s.adding_card);
    kui_ui::advance_test_clock(0.30);
    ss_frame(s, ui, dl, 1000.0, 2400.0);

    // Enter < 4 digits ("ab12") -> MUST NOT overwrite existing last4 ("7731")
    ui.set_focus(s.card_last4_ed.id, false);
    kui_ui::type_text(ui, "ab12");
    ss_frame(s, ui, dl, 1000.0, 2400.0);
    assert(kui_ui::click_eid(ui, kui_settings_subscription::key(base, "card-save")));
    ss_frame(s, ui, dl, 1000.0, 2400.0);
    assert(!s.adding_card);
    assert(s.card.last4 == "7731");
    assert(s.card_last4_ed.value == ""); // draft cleared on save!

    // Re-open and enter mixed chars with >= 4 digits ("xx-88a19z5") + expiry ("11/2029") -> filters to "8819"!
    assert(kui_ui::click_eid(ui, kui_settings_subscription::key(base, "btn-add-payment")));
    ss_frame(s, ui, dl, 1000.0, 2400.0);
    kui_ui::advance_test_clock(0.30);
    ss_frame(s, ui, dl, 1000.0, 2400.0);
    ui.set_focus(s.card_last4_ed.id, false);
    kui_ui::type_text(ui, "xx-88a19z5");
    ss_frame(s, ui, dl, 1000.0, 2400.0);
    ui.set_focus(s.card_exp_ed.id, false);
    kui_ui::type_text(ui, "11/2029");
    ss_frame(s, ui, dl, 1000.0, 2400.0);
    assert(kui_ui::click_eid(ui, kui_settings_subscription::key(base, "card-save")));
    ss_frame(s, ui, dl, 1000.0, 2400.0);
    assert(!s.adding_card);
    assert(s.card.last4 == "8819");
    assert(s.card.expires == "11/2029");
    assert(s.card_last4_ed.value == "");
    assert(s.card_exp_ed.value == "");
    assert(kui_ui::drawlist_has_text(dl, "Mastercard •••• 8819"));
    assert(kui_ui::drawlist_has_text(dl, "Expires 11/2029"));
    let card_ev_ok = match s.events()[s.events().len - 1] {
        PaymentMethodUpdated pm => pm.card.last4 == "8819" && pm.card.expires == "11/2029",
        _ => false,
    };
    assert(card_ev_ok);
}

// 4. Dynamic storage formatting & dynamic >= 85% warning orange meter bar colors
fn test_dynamic_storage_and_warning_meter_colors() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 30.0);
    defer kui_ui::set_test_clock(false);

    // Custom usage: Storage = 91.4 / 100 GB (>= 0.85 -> orange!), Agent runs = 500 / 2500 (0.20 -> blue!)
    let u = kui_settings_subscription::SubscriptionUsage {
        seats_used: 9,
        seats_limit: 10,     // 0.90 -> orange
        credits_used: 12000,
        credits_limit: 50000,// 0.24 -> blue
        storage_used_gb: 91.4,
        storage_limit_gb: 100.0, // 0.914 -> orange!
        runs_used: 500,
        runs_limit: 2500,    // 0.20 -> blue!
    };
    var s = kui_settings_subscription::new("ss-usage").with_usage(u).standalone();
    let base = kui_ui::eid_hash("ss-usage");
    ss_frame(s, ui, dl, 1000.0, 900.0);

    // Dynamic storage text (NOT hardcoded "42.6 GB")
    assert(kui_ui::drawlist_has_text(dl, "91.4 GB"));
    assert(kui_ui::drawlist_has_text(dl, "/ 100 GB"));
    assert(!kui_ui::drawlist_has_text(dl, "42.6 GB"));

    let p = kui::pro_palette();
    let warn_orange = kui_ui::rgb(0xe8740e);
    let seats_b = ui.bounds_of(kui_ui::eid_child(kui_settings_subscription::key(base, "meter-seats"), "card"));
    let creds_b = ui.bounds_of(kui_ui::eid_child(kui_settings_subscription::key(base, "meter-credits"), "card"));
    let stor_b = ui.bounds_of(kui_ui::eid_child(kui_settings_subscription::key(base, "meter-storage"), "card"));
    let runs_b = ui.bounds_of(kui_ui::eid_child(kui_settings_subscription::key(base, "meter-runs"), "card"));

    assert(has_quad_with_bg_in_bounds(dl, seats_b, warn_orange));
    assert(has_quad_with_bg_in_bounds(dl, creds_b, p.blue));
    assert(has_quad_with_bg_in_bounds(dl, stor_b, warn_orange));
    assert(has_quad_with_bg_in_bounds(dl, runs_b, p.blue));
}

// 5. Cross-links (Seats+, Manage members, BYOK Models, Manage workflows, Upcoming Eye preview),
//    capsule toggle, plan/addon upgrades, full-width CTA buttons, cancel/resume, and Escape closing drawers
fn test_cross_links_plans_addons_cancel_and_escape_shortcuts() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 40.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_subscription::new("ss-act");
    let base = kui_ui::eid_hash("ss-act");
    ss_frame(s, ui, dl, 1280.0, 2600.0);
    ss_frame(s, ui, dl, 1280.0, 2600.0);

    // Full-width CTA buttons on Team/Business/Starter/Business add-on cards (within card padding)
    let team_card_b = ui.bounds_of(kui_settings_subscription::key(base, "card-team"));
    let team_btn_b = ui.bounds_of(kui_settings_subscription::key(base, "btn-upgrade-team"));
    assert(team_btn_b.size.width >= team_card_b.size.width - 44.0);
    let addon_card_b = ui.bounds_of(kui_settings_subscription::key(base, "card-addon-business"));
    let addon_btn_b = ui.bounds_of(kui_settings_subscription::key(base, "btn-addon-upgrade"));
    assert(addon_btn_b.size.width >= addon_card_b.size.width - 44.0);

    // Open docs & Contact sales toasts + Explore plans & Compare plans fold
    assert(kui_ui::click_eid(ui, kui_settings_subscription::key(base, "btn-open-docs")));
    ss_frame(s, ui, dl, 1280.0, 2600.0);
    kui_ui::advance_test_clock(0.22);
    ss_frame(s, ui, dl, 1280.0, 2600.0);
    assert(kui_ui::drawlist_has_text(dl, "Opened billing & seat proration guide"));

    assert(kui_ui::click_eid(ui, kui_settings_subscription::key(base, "btn-contact-sales")));
    ss_frame(s, ui, dl, 1280.0, 2600.0);
    kui_ui::advance_test_clock(0.22);
    ss_frame(s, ui, dl, 1280.0, 2600.0);
    assert(kui_ui::drawlist_has_text(dl, "Requested Enterprise consultation"));

    assert(!s.compare_open);
    assert(kui_ui::click_eid(ui, kui_settings_subscription::key(base, "btn-explore-plans")));
    ss_frame(s, ui, dl, 1280.0, 2600.0);
    assert(s.compare_open);
    kui_ui::advance_test_clock(0.30);
    ss_frame(s, ui, dl, 1280.0, 2600.0);
    assert(kui_ui::drawlist_has_text(dl, "SSO, SCIM & SAML"));
    assert(kui_ui::drawlist_has_text(dl, "Included + Audit"));
    assert(kui_ui::click_eid(ui, kui_settings_subscription::key(base, "btn-compare-plans")));
    ss_frame(s, ui, dl, 1280.0, 2600.0);
    assert(!s.compare_open);

    // Seats `+` button -> Navigate("Members")
    assert(kui_ui::click_eid(ui, kui_settings_subscription::key(base, "btn-add-seats")));
    ss_frame(s, ui, dl, 1280.0, 2600.0);
    let nav_seats = match s.events()[s.events().len - 1] { Navigate nv => nv.label == "Members", _ => false };
    assert(nav_seats);

    // Manage members button -> Navigate("Members")
    assert(kui_ui::click_eid(ui, kui_settings_subscription::key(base, "btn-manage-members")));
    ss_frame(s, ui, dl, 1280.0, 2600.0);
    let nav_mm = match s.events()[s.events().len - 1] { Navigate nv => nv.label == "Members", _ => false };
    assert(nav_mm);

    // BYOK link ("Using your own model keys?" / "See pricing for your own keys") -> Navigate("Models")
    assert(kui_ui::drawlist_has_text(dl, "Using your own model keys?"));
    assert(kui_ui::click_eid(ui, kui_settings_subscription::key(base, "link-byok-pricing")));
    ss_frame(s, ui, dl, 1280.0, 2600.0);
    let nav_byok = match s.events()[s.events().len - 1] { Navigate nv => nv.label == "Models", _ => false };
    assert(nav_byok);

    // Manage workflows button -> Navigate("Workflows")
    assert(kui_ui::click_eid(ui, kui_settings_subscription::key(base, "btn-manage-workflows")));
    ss_frame(s, ui, dl, 1280.0, 2600.0);
    let nav_wf = match s.events()[s.events().len - 1] { Navigate nv => nv.label == "Workflows", _ => false };
    assert(nav_wf);

    // Upcoming Eye icon button -> opens bill_details_open + emits InvoiceAction("Upcoming")
    assert(!s.bill_details_open);
    assert(kui_ui::click_eid(ui, kui_settings_subscription::key(base, "inv-preview-upcoming")));
    ss_frame(s, ui, dl, 1280.0, 2600.0);
    assert(s.bill_details_open);
    let up_ev = match s.events()[s.events().len - 1] { InvoiceAction ia => ia.reference == "Upcoming", _ => false };
    assert(up_ev);
    kui_ui::advance_test_clock(0.25);
    ss_frame(s, ui, dl, 1280.0, 2600.0);
    assert(kui_ui::drawlist_has_text(dl, "Previewing Dec 6, 2026 bill"));
    assert(kui_ui::drawlist_has_text(dl, "Workflows add-on"));

    // Toggle Yearly capsule -> emits IntervalChanged(Annual) and updates prices ($55 / $71 / $2,808)
    assert(kui_ui::click_eid(ui, kui_settings_subscription::key(base, "period-annual")));
    ss_frame(s, ui, dl, 1280.0, 2600.0);
    assert(s.interval == kui_settings_subscription::BillingInterval.Annual);
    assert(kui_ui::drawlist_has_text(dl, "$2,808"));
    assert(kui_ui::drawlist_has_text(dl, "$55"));
    assert(kui_ui::drawlist_has_text(dl, "$71"));
    let iv_ev = match s.events()[s.events().len - 1] {
        IntervalChanged ic => ic.interval == kui_settings_subscription::BillingInterval.Annual,
        _ => false,
    };
    assert(iv_ev);

    // Upgrade to Business -> emits PlanChanged(Business, Annual)
    assert(kui_ui::click_eid(ui, kui_settings_subscription::key(base, "btn-upgrade-business")));
    ss_frame(s, ui, dl, 1280.0, 2600.0);
    assert(s.plan == kui_settings_subscription::SubscriptionPlan.Business);
    let pl_ev = match s.events()[s.events().len - 1] {
        PlanChanged pc => pc.plan == kui_settings_subscription::SubscriptionPlan.Business
            && pc.interval == kui_settings_subscription::BillingInterval.Annual,
        _ => false,
    };
    assert(pl_ev);

    // Open workflows tier dropdown fold, select 100k, upgrade add-on -> AddonChanged(Runs100k)
    assert(kui_ui::click_eid(ui, kui_settings_subscription::key(base, "btn-workflow-runs-tier")));
    ss_frame(s, ui, dl, 1280.0, 2600.0);
    assert(s.addon_menu_open);
    kui_ui::advance_test_clock(0.30);
    ss_frame(s, ui, dl, 1280.0, 2600.0);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(base, 120 + 1))); // Runs100k
    ss_frame(s, ui, dl, 1280.0, 2600.0);
    assert(!s.addon_menu_open);
    assert(s.addon_choice == kui_settings_subscription::WorkflowAddonTier.Runs100k);
    assert(kui_ui::click_eid(ui, kui_settings_subscription::key(base, "btn-addon-upgrade")));
    ss_frame(s, ui, dl, 1280.0, 2600.0);
    assert(s.addon_active);
    let ad_ev = match s.events()[s.events().len - 1] {
        AddonChanged ac => ac.tier == kui_settings_subscription::WorkflowAddonTier.Runs100k,
        _ => false,
    };
    assert(ad_ev);

    // Open ALL 5 Escape-dismissible panels/drawers at once, verify Escape respects ⌘K first, then closes all 5!
    s.addon_menu_open = true;
    s.compare_open = true;
    s.editing_address = true;
    s.adding_card = true;
    s.cancel_confirm_open = true;
    kui::set_text(s.addr_email_ed, "unsaved@tmp.io");
    ss_frame(s, ui, dl, 1280.0, 2600.0);

    // Open AppShell ⌘K -> first Escape closes ⌘K ONLY
    kui_ui::press_key(ui, "k", false, false, true);
    ss_frame(s, ui, dl, 1280.0, 2600.0);
    assert(s.shell.cmd_open && s.compare_open);
    kui_ui::press_key(ui, "Escape");
    ss_frame(s, ui, dl, 1280.0, 2600.0);
    assert(!s.shell.cmd_open && s.compare_open && s.editing_address);

    // Second Escape closes all 5 drawers & reverts unsaved address edit!
    kui_ui::press_key(ui, "Escape");
    ss_frame(s, ui, dl, 1280.0, 2600.0);
    assert(!s.addon_menu_open);
    assert(!s.compare_open);
    assert(!s.editing_address);
    assert(!s.adding_card);
    assert(!s.cancel_confirm_open);
    assert(s.addr_email_ed.value == "billing@acme.com");

    // Cancel subscription -> Confirm -> Resume flow
    assert(kui_ui::click_eid(ui, kui_settings_subscription::key(base, "btn-cancel-sub")));
    ss_frame(s, ui, dl, 1280.0, 2600.0);
    assert(s.cancel_confirm_open);
    assert(kui_ui::drawlist_has_text(dl, "Cancel subscription?"));

    assert(kui_ui::click_eid(ui, kui_settings_subscription::key(base, "cancel-confirm")));
    ss_frame(s, ui, dl, 1280.0, 2600.0);
    assert(s.canceled && !s.cancel_confirm_open);
    assert(kui_ui::drawlist_has_text(dl, "Cancels Dec 6"));
    assert(!has_node_eid(ui, kui_settings_subscription::key(base, "history-upcoming-row")));
    let c_ev = match s.events()[s.events().len - 1] { SubscriptionCanceled sc => sc.canceled, _ => false };
    assert(c_ev);

    assert(kui_ui::click_eid(ui, kui_settings_subscription::key(base, "btn-resume-sub")));
    ss_frame(s, ui, dl, 1280.0, 2600.0);
    assert(!s.canceled);
    assert(has_node_eid(ui, kui_settings_subscription::key(base, "history-upcoming-row")));
    let r_ev = match s.events()[s.events().len - 1] { SubscriptionCanceled sc => !sc.canceled, _ => false };
    assert(r_ev);
}

// 6. Loading skeleton, Empty history state, and timed toast hover-pause & auto-dismiss
fn test_loading_empty_states_and_timed_toast() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 50.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_subscription::new("ss-load")
        .with_workspace("Starlight")
        .with_user("Jordan Lee", "jordan@starlight.dev")
        .with_loading(true);
    let base = kui_ui::eid_hash("ss-load");

    // Loading state renders shimmer skeleton and requests animation frame
    assert(s.is_loading());
    ss_frame(s, ui, dl, 1280.0, 900.0);
    assert(has_node_eid(ui, kui_settings_subscription::key(base, "loading-skeleton")));
    assert(!has_node_eid(ui, kui_settings_subscription::key(base, "overview-card")));
    assert(kui_ui::drawlist_has_text(dl, "Billing"));
    assert(kui_ui::drawlist_has_text(dl, "Jordan Lee"));
    assert(ui.needs_redraw);

    // Reduced motion freezes loading shimmer
    ui.reduced_motion = true;
    ss_frame(s, ui, dl, 1280.0, 900.0);
    assert(!ui.needs_redraw);
    ui.reduced_motion = false;

    // Runtime set_loading(false) + set_empty(true) -> Empty history with "No invoices yet" + "Preview first bill"
    s.set_loading(false);
    s.set_empty(true);
    assert(!s.is_loading() && s.is_empty());
    ss_frame(s, ui, dl, 1280.0, 2400.0);
    assert(!has_node_eid(ui, kui_settings_subscription::key(base, "loading-skeleton")));
    assert(has_node_eid(ui, kui_settings_subscription::key(base, "history-empty")));
    assert(kui_ui::drawlist_has_text(dl, "No invoices yet"));
    assert(kui_ui::drawlist_has_text(dl, "Preview first bill"));

    // Clicking "Preview first bill" opens bill_details_open, emits InvoiceAction("Upcoming"), shows timed toast
    assert(kui_ui::click_eid(ui, kui_settings_subscription::key(base, "empty-preview-bill")));
    ss_frame(s, ui, dl, 1280.0, 2400.0);
    assert(s.bill_details_open);
    kui_ui::advance_test_clock(0.22);
    ss_frame(s, ui, dl, 1280.0, 2400.0);
    assert(kui_ui::drawlist_has_text(dl, "Opened upcoming bill breakdown"));

    // Hover toast pauses auto-dismiss past 2.60s; unhover lets it auto-dismiss
    let toast_eid = kui_settings_subscription::key(base, "toast");
    assert(kui_ui::hover_eid(ui, toast_eid));
    ss_frame(s, ui, dl, 1280.0, 2400.0);
    kui_ui::advance_test_clock(3.0);
    ss_frame(s, ui, dl, 1280.0, 2400.0);
    assert(kui_ui::drawlist_has_text(dl, "Opened upcoming bill breakdown"));

    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 10.0, y: 10.0, .. }, "");
    ss_frame(s, ui, dl, 1280.0, 2400.0);
    kui_ui::advance_test_clock(2.8);
    ss_frame(s, ui, dl, 1280.0, 2400.0);
    assert(!kui_ui::drawlist_has_text(dl, "Opened upcoming bill breakdown"));
}

// 7. AppShell Settings preset, desktop/tablet/mobile (<760px & <680px) responsive stacking,
//    standalone mode, dark mode, Chinese i18n, and preview_slot session isolation
fn test_appshell_responsive_layout_i18n_and_session_isolation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 60.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_settings_subscription::new("settings-subscription");
    let base = kui_ui::eid_hash("settings-subscription");
    let shell_base = kui_settings_subscription::key(base, "shell");

    // --- Desktop 1280x2400 ---
    ss_frame(s, ui, dl, 1280.0, 2400.0);
    ss_frame(s, ui, dl, 1280.0, 2400.0);

    // Settings sidebar: < Settings back, Personal(4) + Workspace(5, Billing active=8), Search..., Alex Morgan
    assert(kui_ui::drawlist_has_text(dl, "Settings"));
    assert(kui_ui::drawlist_has_text(dl, "Search..."));
    assert(kui_ui::drawlist_has_text(dl, "Personal"));
    assert(kui_ui::drawlist_has_text(dl, "Workspace"));
    assert(kui_ui::drawlist_has_text(dl, "Billing"));
    assert(kui_ui::drawlist_has_text(dl, "Alex Morgan"));
    assert(s.shell.active_nav == 8);

    // Desktop horizontal layouts (overview left/right side by side, Team/Business side by side, History shows Date & Upcoming)
    let ov_l = ui.bounds_of(kui_settings_subscription::key(base, "overview-left"));
    let ov_r = ui.bounds_of(kui_settings_subscription::key(base, "overview-right"));
    assert(ov_r.origin.x > ov_l.origin.x + 100.0);
    assert(abs(ov_r.origin.y - ov_l.origin.y) < 2.0);
    let team_b = ui.bounds_of(kui_settings_subscription::key(base, "card-team"));
    let biz_b = ui.bounds_of(kui_settings_subscription::key(base, "card-business"));
    assert(biz_b.origin.x > team_b.origin.x + 100.0);
    let addr_b = ui.bounds_of(kui_settings_subscription::key(base, "card-address"));
    let pay_b = ui.bounds_of(kui_settings_subscription::key(base, "card-payment"));
    assert(pay_b.origin.x > addr_b.origin.x + 100.0);
    assert(kui_ui::drawlist_has_text(dl, "Nov 6, 2026"));
    assert(has_node_eid(ui, kui_settings_subscription::key(base, "history-upcoming-badge")));

    // Desktop 4 usage meters sit in a single horizontal row
    let d_m0 = ui.bounds_of(kui_ui::eid_child(kui_settings_subscription::key(base, "meter-seats"), "card"));
    let d_m3 = ui.bounds_of(kui_ui::eid_child(kui_settings_subscription::key(base, "meter-runs"), "card"));
    assert(abs(d_m0.origin.y - d_m3.origin.y) < 2.0);
    assert(d_m3.origin.x > d_m0.origin.x + 200.0);

    // Clicking `< Settings` back emits Navigate("Back to app")
    assert(kui_ui::click_eid(ui, kui_settings_subscription::key(shell_base, "back-btn")));
    ss_frame(s, ui, dl, 1280.0, 2400.0);
    let back_ok = match s.events()[s.events().len - 1] { Navigate nv => nv.label == "Back to app", _ => false };
    assert(back_ok);

    // --- Tablet/Container-measured narrow (< 760px): 600px standalone container on 1280px window ---
    var emb = kui_settings_subscription::new("ss-emb").with_standalone(true);
    let emb_base = kui_ui::eid_hash("ss-emb");
    for _ in 0..2 {
        ui.begin_frame(1280.0, 2400.0);
        let emb_el = emb.render(ui);
        let root = kui_ui::div(ui).size_full().flex_row()
            .child(kui_ui::div(ui).w(600.0).h_full().flex_none().child(emb_el));
        kui_ui::finish_frame(ui, dl, root.idx);
        ui.clear_events();
    }
    assert(emb.page_width < 760.0);
    let emb_ov_l = ui.bounds_of(kui_settings_subscription::key(emb_base, "overview-left"));
    let emb_ov_r = ui.bounds_of(kui_settings_subscription::key(emb_base, "overview-right"));
    assert(emb_ov_r.origin.y >= emb_ov_l.origin.y + emb_ov_l.size.height - 2.0);
    let emb_team = ui.bounds_of(kui_settings_subscription::key(emb_base, "card-team"));
    let emb_biz = ui.bounds_of(kui_settings_subscription::key(emb_base, "card-business"));
    assert(emb_biz.origin.y >= emb_team.origin.y + emb_team.size.height);
    // Tablet 600px: 4 usage meters wrap (Seats & Credits row 1, Storage & Agent runs row 2 -> 2x2)
    let t_m0 = ui.bounds_of(kui_ui::eid_child(kui_settings_subscription::key(emb_base, "meter-seats"), "card"));
    let t_m1 = ui.bounds_of(kui_ui::eid_child(kui_settings_subscription::key(emb_base, "meter-credits"), "card"));
    let t_m2 = ui.bounds_of(kui_ui::eid_child(kui_settings_subscription::key(emb_base, "meter-storage"), "card"));
    let t_m3 = ui.bounds_of(kui_ui::eid_child(kui_settings_subscription::key(emb_base, "meter-runs"), "card"));
    assert(t_m2.origin.y > t_m0.origin.y + 20.0);
    assert(t_m3.origin.x + t_m3.size.width <= 600.0);
    assert(t_m1.origin.x > t_m0.origin.x + 100.0);
    assert(!kui_ui::drawlist_has_text(dl, "Personal")); // standalone omits sidebar

    // --- Mobile 390x3800 (< 680px drawer + < 760px narrow stacking + collapsed Date/Upcoming) ---
    ss_frame(s, ui, dl, 390.0, 3800.0);
    ss_frame(s, ui, dl, 390.0, 3800.0);
    assert(!has_node_eid(ui, kui_settings_subscription::key(shell_base, "side-pane")));
    assert(has_node_eid(ui, kui_settings_subscription::key(shell_base, "mobile-open")));

    let m_ov_l = ui.bounds_of(kui_settings_subscription::key(base, "overview-left"));
    let m_ov_r = ui.bounds_of(kui_settings_subscription::key(base, "overview-right"));
    assert(m_ov_r.origin.y >= m_ov_l.origin.y + m_ov_l.size.height - 2.0);
    let m_addr = ui.bounds_of(kui_settings_subscription::key(base, "card-address"));
    let m_pay = ui.bounds_of(kui_settings_subscription::key(base, "card-payment"));
    assert(m_pay.origin.y >= m_addr.origin.y + m_addr.size.height);
    assert(m_ov_l.origin.x >= 0.0 && m_ov_l.origin.x + m_ov_l.size.width <= 390.0);
    // Mobile 390px: meters wrap cleanly within 390px (1x4 stacked matching Rust mobile screenshot)
    let m_m0 = ui.bounds_of(kui_ui::eid_child(kui_settings_subscription::key(base, "meter-seats"), "card"));
    let m_m1 = ui.bounds_of(kui_ui::eid_child(kui_settings_subscription::key(base, "meter-credits"), "card"));
    let m_m3 = ui.bounds_of(kui_ui::eid_child(kui_settings_subscription::key(base, "meter-runs"), "card"));
    assert(m_m1.origin.y > m_m0.origin.y + 20.0);
    assert(m_m3.origin.y > m_m1.origin.y + 20.0);
    assert(m_m3.origin.x + m_m3.size.width <= 390.0);
    // Narrow collapses History Date column & Upcoming badge while keeping Paid & invoice refs
    assert(!kui_ui::drawlist_has_text(dl, "Nov 6, 2026"));
    assert(!has_node_eid(ui, kui_settings_subscription::key(base, "history-upcoming-badge")));
    assert(kui_ui::drawlist_has_text(dl, "INV-2026-0011"));

    // Opening mobile drawer reveals Settings sidebar; Escape closes it
    assert(kui_ui::click_eid(ui, kui_settings_subscription::key(shell_base, "mobile-open")));
    ss_frame(s, ui, dl, 390.0, 3800.0);
    kui_ui::advance_test_clock(0.30);
    ss_frame(s, ui, dl, 390.0, 3800.0);
    assert(s.shell.mobile_side_open);
    assert(kui_ui::drawlist_has_text(dl, "Personal"));
    kui_ui::press_key(ui, "Escape");
    ss_frame(s, ui, dl, 390.0, 3800.0);
    assert(!s.shell.mobile_side_open);

    // Builders: with_plan, with_interval, with_empty + pro_fold smooth animation & reduced_motion snap
    var b_scr = kui_settings_subscription::new("ss-bld")
        .with_plan(kui_settings_subscription::SubscriptionPlan.Team)
        .with_interval(kui_settings_subscription::BillingInterval.Annual)
        .with_empty(true)
        .standalone();
    let b_base = kui_ui::eid_hash("ss-bld");
    ss_frame(b_scr, ui, dl, 1000.0, 2400.0);
    assert(kui_ui::drawlist_has_text(dl, "Team plan"));
    assert(kui_ui::drawlist_has_text(dl, "billed annually (−20%)"));
    assert(kui_ui::drawlist_has_text(dl, "No invoices yet"));

    // Toggle Show details -> bill-details-fold animates smoothly over time
    assert(kui_ui::click_eid(ui, kui_settings_subscription::key(b_base, "btn-bill-details")));
    ss_frame(b_scr, ui, dl, 1000.0, 2400.0);
    assert(b_scr.bill_details_open && ui.needs_redraw);
    kui_ui::advance_test_clock(0.08);
    ss_frame(b_scr, ui, dl, 1000.0, 2400.0);
    assert(ui.needs_redraw);
    // Reduced motion snaps fold immediately on toggle
    ui.reduced_motion = true;
    assert(kui_ui::click_eid(ui, kui_settings_subscription::key(b_base, "btn-bill-details")));
    ss_frame(b_scr, ui, dl, 1000.0, 2400.0);
    assert(!b_scr.bill_details_open);
    assert(!has_node_eid(ui, kui_settings_subscription::key(b_base, "bill-details-fold")));
    ui.reduced_motion = false;

    // --- Dark mode + Chinese i18n ---
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui);
    ui.chinese = true;
    ss_frame(s, ui, dl, 1280.0, 2400.0);
    assert(kui_ui::drawlist_has_text(dl, "账单与订阅"));
    assert(kui_ui::drawlist_has_text(dl, "下期账单"));
    assert(kui_ui::drawlist_has_text(dl, "方案与附加包"));
    assert(kui_ui::drawlist_has_text(dl, "开票与支付信息"));
    assert(kui_ui::drawlist_has_text(dl, "历史账单"));
    ui.chinese = false;
    kui::reset_theme();
    kui::sync_theme_to_ui(ui);

    // --- Session isolation across preview_slot 0 and preview_slot 1 ---
    var ui0 = kui_ui::Ui { .. };
    var ui1 = kui_ui::Ui { .. };
    kui::init(ui0);
    kui::init(ui1);
    ui0.preview_slot = 0;
    ui1.preview_slot = 1;

    demo_frame(ui0, dl, 1280.0, 2400.0);
    demo_frame(ui1, dl, 1280.0, 2400.0);

    // Mutate slot 0: switch to Yearly & upgrade to Business
    assert(kui_ui::click_eid(ui0, kui_settings_subscription::key(base, "period-annual")));
    demo_frame(ui0, dl, 1280.0, 2400.0);
    assert(kui_ui::click_eid(ui0, kui_settings_subscription::key(base, "btn-upgrade-business")));
    demo_frame(ui0, dl, 1280.0, 2400.0);
    assert(kui_ui::drawlist_has_text(dl, "Business plan"));
    assert(kui_ui::drawlist_has_text(dl, "$5,112")); // 6 * $71 * 12

    // Slot 1 remains completely untouched on Monthly Pro ($294)
    demo_frame(ui1, dl, 1280.0, 2400.0);
    assert(kui_ui::drawlist_has_text(dl, "Pro plan"));
    assert(kui_ui::drawlist_has_text(dl, "$294"));
    assert(!kui_ui::drawlist_has_text(dl, "Business plan"));
}
