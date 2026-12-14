// Pricing section block with a capsule billing toggle, rolling plan prices, and collapsible details.
// Reference: registry/src/components/pricing_plans.rs and pro_chrome.rs.

namespace kui_pricing_plans;

import std;
import math;
import engine.geom;
import engine.motion;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

let SVG_EYE_LIMIT: const u8[:] = "<path d=\"M2 12s3.5-7 10-7 10 7 10 7-3.5 7-10 7S2 12 2 12Z\" stroke=\"currentColor\" stroke-width=\"1.85\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"></path><circle cx=\"12\" cy=\"12\" r=\"3\" stroke=\"currentColor\" stroke-width=\"1.85\" fill=\"none\"></circle>";
let SVG_USERS_LIMIT: const u8[:] = "<circle cx=\"9\" cy=\"8\" r=\"3.5\" stroke=\"currentColor\" stroke-width=\"1.85\" fill=\"none\"></circle><path d=\"M2.5 20c.8-3.5 3.4-5.5 6.5-5.5s5.7 2 6.5 5.5M16 4.8a3.5 3.5 0 0 1 0 6.4M18.5 14.8c1.6.9 2.6 2.6 3 5.2\" stroke=\"currentColor\" stroke-width=\"1.85\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"></path>";
let SVG_FOLDER_LIMIT: const u8[:] = "<path d=\"M3 7.5A2.5 2.5 0 0 1 5.5 5H9l2 2.5h7.5A2.5 2.5 0 0 1 21 10v7.5a2.5 2.5 0 0 1-2.5 2.5h-13A2.5 2.5 0 0 1 3 17.5Z\" stroke=\"currentColor\" stroke-width=\"1.85\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"></path>";
let SVG_CHECK_SM: const u8[:] = "<path d=\"M2.6 8.6 6.1 12.1 13.4 4.3\" stroke=\"currentColor\" stroke-width=\"1.85\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"></path>";
let SVG_DASH_SM: const u8[:] = "<path d=\"M3.5 8h9\" stroke=\"currentColor\" stroke-width=\"1.75\" stroke-linecap=\"round\" fill=\"none\"></path>";
let SVG_CHEVRON_UP: const u8[:] = "<path d=\"m18 15-6-6-6 6\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"></path>";
let SVG_CHEVRON_DOWN: const u8[:] = "<path d=\"m6 9 6 6 6-6\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"></path>";

enum PricingBillingPeriod {
    Monthly,
    Yearly,
}

enum PricingLimitIcon {
    Events,
    Members,
    Workspaces,
}

struct PricingLimit {
    icon: PricingLimitIcon = PricingLimitIcon.Events,
    label: u8[..96],
    value: u8[..96],
}

struct PricingFeature {
    label: u8[..96],
    included: bool = true,
}

struct PricingPlan {
    id: u8[..96],
    name: u8[..96],
    badge: u8[..96] = "",
    monthly_price: f64 = 0, // < 0 means Custom
    yearly_price: f64 = 0,  // < 0 means Custom
    cta_label: u8[..96] = "Start free trial",
    highlighted: bool = false,
    limits: PricingLimit[3],
    sync_label: u8[..96] = "",
    sync_apps_count: i64 = 4,
    features: PricingFeature[6],
}

struct PricingComparisonRow {
    category: const u8[:],
    feature: const u8[:],
    v0: const u8[:],
    v1: const u8[:],
    v2: const u8[:],
}

enum PricingPlansEvent {
    None,
    BillingChanged,
    PlanSelected,
    DetailsToggled,
    ComparisonToggled,
}

struct PricingPlansBlock {
    id_str: const u8[:],
    billing: PricingBillingPeriod = PricingBillingPeriod.Yearly,
    currency: const u8[:] = "$",
    details_open: bool = true,
    comparison_open: bool = false,
    selected_plan_idx: i64 = -1,
    title: const u8[:] = "",
    subtitle: const u8[:] = "",
    plans: PricingPlan[..4] = [],
    custom_plans: bool = false,
    event: PricingPlansEvent = PricingPlansEvent.None,
    selected_billing: PricingBillingPeriod = PricingBillingPeriod.Yearly,
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    boot_at: f64 = 0.0,
    loading: bool = false,
    empty: bool = false,
}

fn new(id: const u8[:] = "pricing-plans") -> PricingPlansBlock {
    PricingPlansBlock {
        id_str: id,
        billing: PricingBillingPeriod.Yearly,
        currency: "$",
        details_open: true,
        comparison_open: false,
        selected_plan_idx: -1,
        boot_at: kui_ui::now_secs(),
        loading: false,
        empty: false,
    }
}

fn with_currency(st: PricingPlansBlock, currency: const u8[:]) -> PricingPlansBlock {
    var result = st;
    result.currency = currency;
    result
}

fn with_plans(st: PricingPlansBlock, plans: const PricingPlan[:]) -> PricingPlansBlock {
    var result = st;
    result.plans.clear();
    for i in 0..min(4, plans.len) { result.plans.push(plans[i]); }
    result.custom_plans = true;
    result
}

fn with_title(st: PricingPlansBlock, title: const u8[:]) -> PricingPlansBlock {
    var result = st;
    result.title = title;
    result
}

fn with_subtitle(st: PricingPlansBlock, subtitle: const u8[:]) -> PricingPlansBlock {
    var result = st;
    result.subtitle = subtitle;
    result
}

fn resolve_currency_prefix(code: const u8[:]) -> const u8[:] {
    var i: i64 = 0;
    var end = code.len;
    while i < end && code[i] <= 32 { i += 1; }
    while end > i && code[end - 1] <= 32 { end -= 1; }
    var c: u8[..3] = [];
    if end - i == 3 { for b in code[i..end] { c.push(kui::ascii_upper(b)); } }
    if i == end || c == "USD" { return "$"; }
    if c == "EUR" { return "€"; }
    if c == "GBP" { return "£"; }
    if c == "JPY" || c == "CNY" { return "¥"; }
    if c == "CAD" { return "CA$"; }
    if c == "AUD" { return "A$"; }
    code[i..end]
}

fn price_decimals(value: f64) -> i64 {
    if abs(value - round(value)) > 0.005 { return 2; }
    0
}

fn display_price(prefix: const u8[:], value: f64, dec: i64) -> u8[>..] {
    if dec == 0 { return str(prefix, round(value) as i64); }
    let cents = round(value * 100.0) as i64;
    str(prefix, cents / 100, ".", if cents % 100 < 10 { "0" } else { "" }, cents % 100)
}

fn set_billing(st: PricingPlansBlock&, billing: PricingBillingPeriod) {
    if st.billing == billing { return; }
    st.billing = billing;
    st.event = PricingPlansEvent.BillingChanged;
}

fn toggle_details(st: PricingPlansBlock&) {
    st.details_open = !st.details_open;
    st.event = PricingPlansEvent.DetailsToggled;
}

fn toggle_comparison(st: PricingPlansBlock&) {
    st.comparison_open = !st.comparison_open;
    st.event = PricingPlansEvent.ComparisonToggled;
}

fn select_plan(st: PricingPlansBlock&, index: i64) {
    st.selected_plan_idx = index;
    st.selected_billing = st.billing;
    st.toast_timer = kui::ProToastTimer { started: kui_ui::now_secs() };
    st.event = PricingPlansEvent.PlanSelected;
}

fn with_loading(st: PricingPlansBlock, value: bool) -> PricingPlansBlock {
    var result = st;
    result.loading = value;
    result
}

fn with_empty(st: PricingPlansBlock, value: bool) -> PricingPlansBlock {
    var result = st;
    result.empty = value;
    result
}

fn with_default_billing(st: PricingPlansBlock, value: PricingBillingPeriod) -> PricingPlansBlock {
    var result = st;
    result.billing = value;
    result
}

fn with_details_open(st: PricingPlansBlock, value: bool) -> PricingPlansBlock {
    var result = st;
    result.details_open = value;
    result
}

fn with_comparison_open(st: PricingPlansBlock, value: bool) -> PricingPlansBlock {
    var result = st;
    result.comparison_open = value;
    result
}

fn billing_label(ui: const kui_ui::Ui&, b: PricingBillingPeriod) -> const u8[:] {
    match b {
        Monthly => kui::tr(ui, "Monthly", "按月计费"),
        Yearly => kui::tr(ui, "Yearly", "按年计费"),
    }
}

fn billing_note(ui: const kui_ui::Ui&, b: PricingBillingPeriod) -> const u8[:] {
    match b {
        Monthly => kui::tr(ui, "Billed monthly", "按月扣费"),
        Yearly => kui::tr(ui, "Billed yearly", "按年扣费"),
    }
}

fn render_limit_icon(ui: kui_ui::Ui&, kind: PricingLimitIcon, color: kgpui::Hsla) -> kui_ui::El {
    let frag = match kind {
        Events => SVG_EYE_LIMIT,
        Members => SVG_USERS_LIMIT,
        Workspaces => SVG_FOLDER_LIMIT,
    };
    kui_ui::svg_el(ui, frag, 13.5, 24.0, color)
}

fn default_pricing_plans() -> PricingPlan[3] {
    [
        PricingPlan {
            id: "starter",
            name: "Starter",
            badge: "",
            monthly_price: 30,
            yearly_price: 24,
            cta_label: "Start free trial",
            highlighted: false,
            limits: [
                PricingLimit { icon: PricingLimitIcon.Events, label: "Tracked events", value: "10k" },
                PricingLimit { icon: PricingLimitIcon.Members, label: "Team seats", value: "2" },
                PricingLimit { icon: PricingLimitIcon.Workspaces, label: "Workspaces", value: "1" },
            ],
            sync_label: "Hourly sync",
            sync_apps_count: 4,
            features: [
                PricingFeature { label: "Unlimited live boards & funnels", included: true },
                PricingFeature { label: "Weekly Slack & email digests", included: true },
                PricingFeature { label: "CSV & webhook event ingestion", included: true },
                PricingFeature { label: "Role-based access controls", included: false },
                PricingFeature { label: "SAML SSO & SCIM directory sync", included: false },
                PricingFeature { label: "Dedicated SLA & audit log export", included: false },
            ],
        },
        PricingPlan {
            id: "growth",
            name: "Growth",
            badge: "Popular",
            monthly_price: 99,
            yearly_price: 79,
            cta_label: "Start free trial",
            highlighted: true,
            limits: [
                PricingLimit { icon: PricingLimitIcon.Events, label: "Tracked events", value: "100k" },
                PricingLimit { icon: PricingLimitIcon.Members, label: "Team seats", value: "10" },
                PricingLimit { icon: PricingLimitIcon.Workspaces, label: "Workspaces", value: "3" },
            ],
            sync_label: "Real-time",
            sync_apps_count: 7,
            features: [
                PricingFeature { label: "Unlimited live boards & funnels", included: true },
                PricingFeature { label: "Weekly Slack & email digests", included: true },
                PricingFeature { label: "CSV & webhook event ingestion", included: true },
                PricingFeature { label: "Role-based access controls", included: true },
                PricingFeature { label: "SAML SSO & SCIM directory sync", included: false },
                PricingFeature { label: "Dedicated SLA & audit log export", included: false },
            ],
        },
        PricingPlan {
            id: "scale",
            name: "Scale",
            badge: "",
            monthly_price: 249,
            yearly_price: 199,
            cta_label: "Start free trial",
            highlighted: false,
            limits: [
                PricingLimit { icon: PricingLimitIcon.Events, label: "Tracked events", value: "1M" },
                PricingLimit { icon: PricingLimitIcon.Members, label: "Team seats", value: "Unlimited" },
                PricingLimit { icon: PricingLimitIcon.Workspaces, label: "Workspaces", value: "10" },
            ],
            sync_label: "Real-time + Warehouse",
            sync_apps_count: 7,
            features: [
                PricingFeature { label: "Unlimited live boards & funnels", included: true },
                PricingFeature { label: "Weekly Slack & email digests", included: true },
                PricingFeature { label: "CSV & webhook event ingestion", included: true },
                PricingFeature { label: "Role-based access controls", included: true },
                PricingFeature { label: "SAML SSO & SCIM directory sync", included: true },
                PricingFeature { label: "Dedicated SLA & audit log export", included: true },
            ],
        },
    ]
}

fn default_comparison_rows() -> PricingComparisonRow[8] {
    [
        PricingComparisonRow { category: "Usage & quotas", feature: "Monthly tracked events", v0: "10,000", v1: "100,000", v2: "1,000,000" },
        PricingComparisonRow { category: "Usage & quotas", feature: "Included team seats", v0: "2 seats", v1: "10 seats", v2: "Unlimited" },
        PricingComparisonRow { category: "Usage & quotas", feature: "Data retention window", v0: "90 days", v1: "12 months", v2: "36 months" },
        PricingComparisonRow { category: "Integrations", feature: "Stripe, HubSpot & Slack sync", v0: "Hourly", v1: "Real-time", v2: "Real-time" },
        PricingComparisonRow { category: "Integrations", feature: "Snowflake & BigQuery export", v0: "no", v1: "yes", v2: "yes" },
        PricingComparisonRow { category: "Security & governance", feature: "Role-based permissions", v0: "no", v1: "yes", v2: "yes" },
        PricingComparisonRow { category: "Security & governance", feature: "SAML 2.0 SSO & SCIM provisioning", v0: "no", v1: "no", v2: "yes" },
        PricingComparisonRow { category: "Security & governance", feature: "99.95% uptime SLA & priority support", v0: "no", v1: "no", v2: "yes" },
    ]
}

fn render_comparison_cell(
    ui: kui_ui::Ui&,
    cell: const u8[:],
    col_w: f32,
    chk_ink: kgpui::Hsla,
    dash_ink: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    var box = kui_ui::div(ui).w(col_w).flex_none().flex_row().items_center().justify_center();
    if cell == "yes" {
        box = box.child(kui_ui::svg_el(ui, SVG_CHECK_SM, 13.5, 16.0, chk_ink));
    } else if cell == "no" {
        box = box.child(kui_ui::svg_el(ui, SVG_DASH_SM, 12.5, 16.0, dash_ink));
    } else {
        box = box.child(kui_ui::text_el(ui, cell).text_size(if ui.viewport_w < 760.0 { 11.0 } else { 12.0 }).text_color(p.text).text_center().truncate());
    }
    box
}

fn pricing_body(st: PricingPlansBlock&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(st.id_str);
    let narrow = ui.viewport_w < 760.0;

    let monthly_id = kui_ui::eid_child(base, "bill-monthly");
    let yearly_id = kui_ui::eid_child(base, "bill-yearly");
    let compare_id = kui_ui::eid_child(base, "compare-matrix-toggle");
    let restore_id = kui_ui::eid_child(base, "restore-plans");

    st.event = PricingPlansEvent.None;
    if st.loading { return st.skeleton(ui, narrow); }
    if ui.was_clicked(restore_id) || ui.was_clicked(kui_ui::eid_hash(str(st.id_str, ":restore"))) {
        st.empty = false;
        if st.plans.len == 0 { st.custom_plans = false; }
    }
    if st.empty || (st.custom_plans && st.plans.len == 0) {
        let restore_btn, _ = kui::pro_btn(ui, str(st.id_str, ":restore"), kui::tr(ui, "Load default plans", "载入默认方案"), kui::ProBtnStyle.Primary, 32.0);
        return kui::pro_empty_state(ui, kui::ProIcon.CreditCard,
            kui::tr(ui, "No pricing plans configured", "暂无可用订阅方案"),
            kui::tr(ui, "Add up to three or four tiers to compare quotas, integrations, and annual savings.", "添加订阅档位即可展示月付/年付切换、配额对比与功能明细。"))
            .child(restore_btn);
    }
    var plans: PricingPlan[..4] = [];
    if st.custom_plans { plans.append(st.plans); }
    else { plans.append(default_pricing_plans()); }
    if ui.was_clicked(monthly_id) || ui.key_pressed_named("Left") { st.set_billing(PricingBillingPeriod.Monthly); }
    if ui.was_clicked(yearly_id) || ui.key_pressed_named("Right") { st.set_billing(PricingBillingPeriod.Yearly); }
    if ui.was_clicked(compare_id) || ui.key_pressed_named("c") { st.toggle_comparison(); }
    if ui.key_pressed_named("d") { st.toggle_details(); }
    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.TextInput {
            if ev.codepoint == 'c' { st.toggle_comparison(); }
            if ev.codepoint == 'd' { st.toggle_details(); }
        }
    }
    for pi in 0..plans.len {
        if ui.was_clicked(kui_ui::eid_index(base, 40 + pi)) { st.toggle_details(); }
        if ui.was_clicked(kui_ui::eid_hash(str(st.id_str, ":cta:", plans[pi].id))) { st.select_plan(pi); }
    }
    let prefix = str(resolve_currency_prefix(st.currency));
    let sync_apps: const u8[:][7] = ["hubspot", "stripe", "gmail", "slack", "github", "drive", "calendar"];
    let is_yearly = st.billing == PricingBillingPeriod.Yearly;

    // Capsule billing toggle (Monthly / Yearly -20%)
    let pill_fill = if p.dark { kui_ui::rgb(0x2c2c30) } else { p.card };
    let tint = kui::pro_phase(ui, kui_ui::eid_child(base, "yearly-tint"), is_yearly, 0.24, 0.24);
    let badge_bg = kui::pro_mix_color(p.chip_hover, p.accent_soft, tint);
    let badge_fg = kui::pro_mix_color(p.muted, p.blue, tint);
    let group = kui_ui::eid_child(base, "billing-group");

    var m_btn = kui_ui::div(ui)
        .id_u64(monthly_id).role(kgpui::Role.Tab).tab_index(0).selected(!is_yearly)
        .h(28.0).px_pad(13.0).rounded_full().cursor_pointer().flex_none()
        .focus_ring(p.focus)
        .flex_row().items_center().justify_center()
        .child(kui_ui::text_el(ui, billing_label(ui, PricingBillingPeriod.Monthly)).text_size(13.0).font_medium().text_color(if !is_yearly { p.ink } else { p.text }).whitespace_nowrap());
    if !(!is_yearly) { m_btn = m_btn.hover_bg(p.hover); }

    var y_btn = kui_ui::div(ui)
        .id_u64(yearly_id).role(kgpui::Role.Tab).tab_index(0).selected(is_yearly)
        .h(28.0).px_pad(13.0).rounded_full().cursor_pointer().flex_none()
        .focus_ring(p.focus)
        .flex_row().items_center().justify_center().gap(6.0)
        .child(kui_ui::text_el(ui, billing_label(ui, PricingBillingPeriod.Yearly)).text_size(13.0).font_medium().text_color(if is_yearly { p.ink } else { p.text }).whitespace_nowrap())
        .child(
            kui_ui::div(ui).h(18.0).px_pad(6.0).rounded_full().bg(badge_bg).flex_none()
                .flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, "-20%").text_size(11.0).font_medium().text_color(badge_fg).whitespace_nowrap())
        );
    if !(is_yearly) { y_btn = y_btn.hover_bg(p.hover); }

    let billing_capsule = kui_ui::div(ui)
        .id_u64(group).relative().role(kgpui::Role.Group).aria_label(kui::tr(ui, "Billing period", "计费周期"))
        .mt(18.0).p(3.0).rounded_full().bg(p.chip).border_1().border_color(p.line_soft)
        .flex_none().flex_row().items_center().gap(2.0)
        .child(kui::pro_pill_indicator(ui, group, if is_yearly { yearly_id } else { monthly_id }, 999.0, pill_fill, p.line, true))
        .child(m_btn)
        .child(y_btn);

    // The tray holds one to three cards. Four tiers form two rows on desktop.
    let tray_bg = if p.dark { kui_ui::rgb(0x161619) } else { kui_ui::rgb(0xf3f3f6) };
    let limit_icon_col = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.58) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.48) };
    let check_ink = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.88) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.84) };
    let dash_ink = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.36) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.32) };
    let chev_col = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.52) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.46) };

    var grid = if narrow {
        kui_ui::div(ui).mt(26.0).w_full().max_w(420.0).flex_col().gap(12.0)
    } else if plans.len == 4 {
        kui_ui::div(ui).mt(26.0).w_full().flex_col().gap(12.0)
    } else {
        kui_ui::div(ui)
            .mt(26.0).w_full().p(4.0).rounded(8.0).shadow_sm().bg(tray_bg).border_1().border_color(p.line)
            .flex_row().items_stretch().gap(4.0)
    };

    var pair = kui_ui::div(ui).w_full().flex_row().items_start().gap(12.0);
    for pi in 0..plans.len {
        let pl = plans[pi];
        let id = kui_ui::eid_child(base, pl.id);
        let bounds = ui.bounds_of(id);
        let over = bounds.size.width > 0.0 && bounds.contains(ui.mouse_pos);
        let hov = kui::pro_snappy(ui, kui_ui::eid_child(id, "hover"), over);
        let is_sel = st.selected_plan_idx == pi;
        let is_feat = pl.highlighted;
        let price_val = if is_yearly { pl.yearly_price } else { pl.monthly_price };
        let bdr = if is_sel {
            p.blue
        } else if is_feat {
            if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.14) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.10) }
        } else {
            p.line
        };
        let card_bg = if p.dark {
            if is_feat { kui_ui::rgb(0x202024) } else { kui_ui::rgb(0x1a1a1d) }
        } else {
            kui_ui::rgb(0xffffff)
        };

        // Plan title row
        var head_row = kui_ui::div(ui).w_full().h(21.0).flex_row().items_center().justify_between().gap(8.0)
            .child(kui_ui::text_el(ui, pl.name).text_size(13.5).font_medium().text_color(p.text).truncate());
        if pl.badge.len > 0 {
            head_row = head_row.child(
                kui_ui::div(ui).flex_none().h(19.0).px_pad(6.5).rounded(5.0).bg(p.accent_soft)
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, pl.badge).text_size(11.0).font_medium().text_color(p.blue).whitespace_nowrap())
            );
        }

        // Price display
        let shown, dy = kui::pro_rolling_value(ui, kui_ui::eid_child(id, "price"), price_val);
        let price_row = if price_val >= 0 {
            kui_ui::div(ui).mt(10.0).h(42.0).flex_row().items_end().gap(6.0)
                .child(kui_ui::text_el(ui, display_price(prefix, shown, price_decimals(price_val))).relative().top(dy).text_size(26.0).line_height(42.0).font_medium().text_color(p.strong).whitespace_nowrap())
                .child(kui_ui::text_el(ui, kui::tr(ui, "per month", "/ 月")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
        } else {
            kui_ui::div(ui).mt(10.0).h(42.0).flex_row().items_end().gap(6.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Custom", "定制报价")).text_size(26.0).font_medium().text_color(p.strong).whitespace_nowrap())
        };
        let billed_cap = if price_val >= 0 { billing_note(ui, st.billing) } else { kui::tr(ui, "Annual volume contract", "按年度企业合同计费") };

        // CTA button
        let cta_lbl = if is_sel { kui::tr(ui, "Selected", "已选择") } else { pl.cta_label };
        let cta_style = if is_feat { kui::ProBtnStyle.Primary } else { kui::ProBtnStyle.Secondary };
        let cta_id_str = str(st.id_str, ":cta:", pl.id);
        var cta_btn = kui_ui::div(ui);
        if is_sel {
            let b, _ = kui::pro_btn_icon(ui, cta_id_str, kui::ProIcon.Check, cta_lbl, cta_style, 32.0);
            cta_btn = b;
        } else {
            let b, _ = kui::pro_btn(ui, cta_id_str, cta_lbl, cta_style, 32.0);
            cta_btn = b;
        }

        // Quota limits list
        var limits_list = kui_ui::div(ui).mt(18.0).pt(14.0).border_t_1().border_color(p.line).w_full().flex_col().gap(9.0);
        for li in 0..3 {
            let lim = pl.limits[li];
            limits_list = limits_list.child(
                kui_ui::div(ui).w_full().h(21.0).flex_row().items_center().justify_between().gap(10.0)
                    .child(
                        kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(7.0)
                            .child(render_limit_icon(ui, lim.icon, limit_icon_col))
                            .child(kui_ui::text_el(ui, lim.label).text_size(13.0).text_color(p.text).truncate())
                    )
                    .child(kui_ui::text_el(ui, lim.value).flex_none().text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
            );
        }

        // Details toggle
        let det_lbl = if st.details_open { kui::tr(ui, "Hide details", "收起详情") } else { kui::tr(ui, "Show details", "展开详情") };
        let toggle_det = kui_ui::div(ui)
            .w_full().mt(12.0).flex_row().justify_center()
            .child(
                kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(base, 40 + pi)).role(kgpui::Role.Button).tab_index(0)
                    .h(24.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().justify_center().gap(4.0)
                    .child(kui::pro_swap_label(ui, kui_ui::eid_child(id, "detail-text"), det_lbl, 12.0, p.muted, true))
                    .child(kui_ui::svg_el(ui, if st.details_open { SVG_CHEVRON_UP } else { SVG_CHEVRON_DOWN }, 12.0, 24.0, chev_col))
            );

        var surface = kui_ui::div(ui).id_u64(id).min_w_0().p(19.0).rounded(8.0).flex_col()
            .bg(kui::pro_mix_color(card_bg, p.ink, 0.016 * hov)).border_1()
            .border_color(kui::pro_mix_color(bdr, if is_sel { p.blue } else { p.line_strong }, hov));
        if narrow { surface = surface.w_full().flex_none(); } else { surface = surface.flex_1(); }
        var card = kui_ui::div(ui).w_full().relative().top(-0.6 * hov)
            .flex_col()
            .child(head_row)
            .child(price_row)
            .child(kui::pro_swap_label(ui, kui_ui::eid_child(id, "caption"), billed_cap, 12.0, p.muted).mt(2.0).h(20.0))
            .child(kui_ui::div(ui).mt(16.0).w_full().child(cta_btn.w_full()))
            .child(limits_list)
            .child(toggle_det);

        if !p.dark || is_feat { surface = surface.shadow_sm(); }

        let fold = kui::pro_phase(ui, kui_ui::eid_child(id, "details"), st.details_open, 0.24, 0.24);
        if st.details_open || fold > 0.002 {
            var tiles_row = kui_ui::div(ui).mt(8.0).w_full().flex_row().flex_wrap().items_center().gap(6.0);
            for ai in 0..min(7, pl.sync_apps_count) {
                tiles_row = tiles_row.child(kui::pro_app_tile(ui, sync_apps[ai], 20.0));
            }
            var feat_list = kui_ui::div(ui).mt(16.0).w_full().flex_col().gap(8.0);
            for fi in 0..6 {
                let ft = pl.features[fi];
                let lead = if ft.included {
                    kui_ui::svg_el(ui, SVG_CHECK_SM, 12.5, 16.0, check_ink)
                } else {
                    kui_ui::svg_el(ui, SVG_DASH_SM, 12.0, 16.0, dash_ink)
                };
                feat_list = feat_list.child(
                    kui_ui::div(ui).w_full().flex_row().items_start().gap(8.0)
                        .child(kui_ui::div(ui).mt(2.0).flex_none().child(lead))
                        .child(kui_ui::text_el(ui, ft.label).flex_1().min_w(0.0).text_size(12.5).line_height(18.0).text_color(if ft.included { p.ink } else { p.muted }))
                );
            }

            var integ_head = kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(6.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "INTEGRATIONS", "应用连接")).text_size(10.5).font_medium().text_color(p.muted));
            if pl.sync_label.len > 0 {
                integ_head = integ_head.child(
                    kui_ui::div(ui).flex_none().px_pad(6.0).h(18.0).rounded(5.0).bg(p.accent_soft)
                        .flex_row().items_center().justify_center()
                        .child(kui_ui::text_el(ui, pl.sync_label).text_size(11.0).font_medium().text_color(p.blue).whitespace_nowrap())
                );
            }

            card = card.child(kui::pro_fold(ui, kui_ui::eid_child(id, "measure"), fold, 210.0,
                kui_ui::div(ui).mt(12.0).pt(14.0).border_t_1().border_color(p.line).w_full().flex_col()
                    .child(integ_head)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Syncs with", "支持同步")).mt(6.0).text_size(12.0).line_height(19.0).text_color(p.muted))
                    .child(tiles_row)
                    .child(feat_list)
            ));
        }

        surface = surface.child(card);
        if !narrow && plans.len == 4 {
            pair = pair.child(surface);
            if pi == 1 || pi == 3 {
                grid = grid.child(pair);
                pair = kui_ui::div(ui).w_full().flex_row().items_start().gap(12.0);
            }
        } else { grid = grid.child(surface); }
    }

    // Collapsible cross-tier feature comparison section
    let cmp_lbl = if st.comparison_open {
        kui::tr(ui, "Hide feature comparison", "收起功能对比表")
    } else {
        kui::tr(ui, "Compare all features", "展开完整功能对比表")
    };
    var cmp_section = kui_ui::div(ui).mt(24.0).w_full().flex_col().items_center()
        .child(kui_ui::div(ui).id_u64(compare_id).role(kgpui::Role.Button).tab_index(0).expanded(st.comparison_open)
            .aria_label(cmp_lbl).h(32.0).px_pad(14.0).rounded_full().bg(p.card).border_1().border_color(p.line_strong)
            .hover_bg(p.chip_hover).cursor_pointer().focus_ring(p.focus).flex_row().items_center().justify_center().gap(6.0)
            .child(kui::pro_swap_label(ui, kui_ui::eid_child(base, "matrix-label"), cmp_lbl, 12.5, p.ink, true))
            .child(kui_ui::svg_el(ui, if st.comparison_open { SVG_CHEVRON_UP } else { SVG_CHEVRON_DOWN }, 13.0, 24.0, chev_col)));
    let amount = kui::pro_phase(ui, kui_ui::eid_child(base, "matrix"), st.comparison_open, 0.24, 0.24);
    if st.comparison_open || amount > 0.002 {
        let rows = default_comparison_rows();
        let col_w: f32 = if narrow { 62.0 } else { 128.0 };
        let inset: f32 = if narrow { 10.0 } else { 16.0 };
        var header = kui_ui::div(ui).w_full().px_pad(inset).py_pad(10.0).bg(p.subtle).border_b_1().border_color(p.line)
            .flex_row().items_center().gap(8.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Feature", "功能项")).flex_1().min_w_0().text_size(12.0).line_height(20.0).font_medium().text_color(p.muted));
        for pl in plans {
            header = header.child(kui_ui::text_el(ui, pl.name).w(col_w).flex_none().text_size(12.5).font_medium()
                .text_color(if pl.highlighted { p.blue } else { p.strong }).text_center().truncate());
        }
        var table = kui_ui::div(ui).mt(14.0).w_full().role(kgpui::Role.Table).rounded(8.0).bg(p.card)
            .border_1().border_color(p.line).shadow_sm().overflow_hidden().flex_col().child(header);
        for ri in 0..rows.len {
            let rw = rows[ri];
            if ri == 0 || rw.category != rows[ri - 1].category {
                var cat = kui_ui::div(ui).w_full().px_pad(inset).py_pad(7.0).bg(p.chip.opacity(0.55))
                    .child(kui_ui::text_el(ui, rw.category).text_size(11.0).line_height(19.0).font_semibold().text_color(p.muted));
                if ri > 0 { cat = cat.border_t_1().border_color(p.line); }
                table = table.child(cat);
            }
            var line = kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 70 + ri)).role(kgpui::Role.Row)
                .w_full().px_pad(inset).py_pad(9.0).border_t_1().border_color(p.line_soft).flex_row().items_center().gap(8.0)
                .child(kui_ui::text_el(ui, rw.feature).flex_1().min_w_0().text_size(12.5).line_height(20.0).text_color(p.ink));
            let cells: (const u8[:])[4] = [rw.v0, rw.v1, rw.v2, "no"];
            for j in 0..plans.len {
                line = line.child(render_comparison_cell(ui, cells[j], col_w, check_ink, dash_ink, p));
            }
            table = table.child(line);
        }
        cmp_section = cmp_section.child(kui::pro_fold(ui, kui_ui::eid_child(base, "table"), amount, 340.0, table));
    }
    let heading = if st.title.len > 0 { st.title } else { kui::tr(ui, "Choose your plan", "选择适合团队的方案") };
    let sub = if st.subtitle.len > 0 { st.subtitle } else {
        kui::tr(ui, "Find the right plan for your team. Start with a 14-day free trial.", "为团队挑选合适的配额与集成方案，立即开启 14 天免费试用。")
    };
    kui_ui::div(ui).w_full().max_w(820.0).flex_col().items_center().flex_none()
        .child(kui_ui::text_el(ui, heading).w_full().text_size(24.0).line_height(32.0).font_medium().text_color(p.strong).text_center())
        .child(kui_ui::text_el(ui, sub).mt(4.0).w_full().text_size(13.0).line_height(20.0).text_color(p.text).text_center())
        .child(billing_capsule).child(grid).child(cmp_section)
}

fn skeleton(st: const PricingPlansBlock&, ui: kui_ui::Ui&, narrow: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let phase = if ui.reduced_motion { 0.0 } else { ((kui_ui::now_secs() - st.boot_at) / 1.4) as f32 };
    if !ui.reduced_motion { ui.request_animation_frame(); }
    var row = kui_ui::div(ui).mt(12.0).w_full().gap(12.0);
    if narrow { row = row.flex_col(); } else { row = row.flex_row(); }
    for i in 0..3 {
        var card = kui_ui::div(ui).p(20.0).rounded(8.0).bg(p.card).border_1().border_color(p.line).flex_col().gap(12.0);
        if narrow { card = card.w_full().flex_none(); } else { card = card.flex_1(); }
        row = row.child(card.opacity(0.8 + 0.2 * cos((phase + i * 0.12) * 6.2831853))
            .child(kui::pro_skeleton_bar(ui, 72.0, 13.0))
            .child(kui::pro_skeleton_bar(ui, 110.0, 26.0))
            .child(kui::pro_skeleton_bar(ui, 180.0, 32.0))
            .child(kui_ui::div(ui).w_full().h(1.0).bg(p.line))
            .child(kui::pro_skeleton_bar(ui, 160.0, 12.0))
            .child(kui::pro_skeleton_bar(ui, 140.0, 12.0)));
    }
    kui_ui::div(ui).w_full().flex_col().items_center().gap(16.0)
        .child(kui::pro_skeleton_bar(ui, 210.0, 24.0))
        .child(kui::pro_skeleton_bar(ui, 320.0, 13.0))
        .child(kui::pro_skeleton_bar(ui, 168.0, 34.0)).child(row)
}

fn render(st: PricingPlansBlock&, ui: kui_ui::Ui&) -> kui_ui::El {
    let base = kui_ui::eid_hash(st.id_str);
    let narrow = ui.viewport_w < 760.0;
    let body = st.pricing_body(ui);
    let mode: i64 = if st.loading { 2 } else if st.empty || (st.custom_plans && st.plans.len == 0) { 1 } else { 0 };
    var root = kui_ui::div(ui).id_u64(base).relative().w_full().min_w_0().flex_none().flex_col()
        .px_pad(if narrow { 16.0 } else { 36.0 }).py_pad(if narrow { 24.0 } else { 36.0 })
        .child(kui::pro_view_transition(ui, kui_ui::eid_child(base, "mode"), mode, body).items_center());
    if st.selected_plan_idx >= 0 && kui_ui::now_secs() - st.toast_timer.started < 2.45 {
        let defaults = default_pricing_plans();
        let index = st.selected_plan_idx;
        let name = if st.custom_plans && index < st.plans.len { st.plans[index].name } else { defaults[min(index, 2)].name };
        let msg = str(kui::tr(ui, "Started 14-day trial", "已开启 14 天试用"), " · ", name, " (", billing_label(ui, st.selected_billing), ")");
        root = root.child(kui::pro_timed_toast(ui, kui_ui::eid_child(base, "toast"), st.toast_timer, msg));
    }
    root
}

var previews: PricingPlansBlock[24] = [PricingPlansBlock { id_str: "pricing-plans" }; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let st .= previews[ui.preview_slot];
    if kui_ui::begin_demo(ui, "demo:pricing-plans:session") { st = new(); }
    st.render(ui)
}
