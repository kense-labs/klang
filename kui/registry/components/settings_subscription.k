// SettingsSubscription — Workspace subscription billing, capsule Monthly/Yearly (-20%) toggle,
// upcoming invoice breakdown, four quota meters, Team/Business/Workflows add-on cards,
// plan comparison table, editable billing details, Visa card, invoice history, and cancel/resume flow.
// Faithful pure-K source-to-source port of KUI registry/src/components/settings_subscription.rs.

namespace kui_settings_subscription;

import std;
import math;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.editor;
import primitives.pro_icons;
import components.pro_chrome;
import components.app_shell;

let SVG_INFO_CIRCLE: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"10\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></circle><path d=\"M12 16V12\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M12.125 8.25H12M12.25 8.25C12.25 8.11193 12.1381 8 12 8C11.8619 8 11.75 8.11193 11.75 8.25C11.75 8.38807 11.8619 8.5 12 8.5C12.1381 8.5 12.25 8.38807 12.25 8.25Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let SVG_STORAGE_RACK: const u8[:] = "<path d=\"M3 12C3 7.75736 3 5.63604 4.31802 4.31802C5.63604 3 7.75736 3 12 3C16.2426 3 18.364 3 19.682 4.31802C21 5.63604 21 7.75736 21 12C21 16.2426 21 18.364 19.682 19.682C18.364 21 16.2426 21 12 21C7.75736 21 5.63604 21 4.31802 19.682C3 18.364 3 16.2426 3 12Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M3 12H21\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M11 7.5L17 7.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M11 16.5L17 16.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let SVG_AGENT_BRAIN: const u8[:] = "<path d=\"M7 4.5C5.34315 4.5 4 5.84315 4 7.5C4 8.06866 4.15822 8.60037 4.43304 9.0535C3.04727 9.31855 2 10.537 2 12C2 13.463 3.04727 14.6814 4.43304 14.9465M7 4.5C7 3.11929 8.11929 2 9.5 2C10.8807 2 12 3.11929 12 4.5V19.5C12 20.8807 10.8807 22 9.5 22C8.11929 22 7 20.8807 7 19.5C5.34315 19.5 4 18.1569 4 16.5C4 15.9313 4.15822 15.3996 4.43304 14.9465\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M17 19.4999C18.6569 19.4999 20 18.1567 20 16.4999C20 15.9312 19.8418 15.3995 19.567 14.9464C20.9527 14.6813 22 13.4629 22 11.9999C22 10.5369 20.9527 9.31843 19.567 9.05338M17 19.4999C17 20.8806 15.8807 21.9999 14.5 21.9999C13.1193 21.9999 12 20.8806 12 19.4999L12 4.49988C12 3.11917 13.1193 1.99988 14.5 1.99988C15.8807 1.99988 17 3.11917 17 4.49988C18.6569 4.49988 20 5.84302 20 7.49988C20 8.06854 19.8418 8.60024 19.567 9.05338\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let SVG_WORKFLOW_NODES: const u8[:] = "<path d=\"M21 6.5C21 8.433 19.433 10 17.5 10C15.567 10 14 8.433 14 6.5C14 4.567 15.567 3 17.5 3C19.433 3 21 4.567 21 6.5Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M3 6.5C3 4.85008 3 4.02513 3.51256 3.51256C4.02513 3 4.85008 3 6.5 3C8.14992 3 8.97487 3 9.48744 3.51256C10 4.02513 10 4.85008 10 6.5C10 8.14992 10 8.97487 9.48744 9.48744C8.97487 10 8.14992 10 6.5 10C4.85008 10 4.02513 10 3.51256 9.48744C3 8.97487 3 8.14992 3 6.5Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M3 17.5C3 15.8501 3 15.0251 3.51256 14.5126C4.02513 14 4.85008 14 6.5 14C8.14992 14 8.97487 14 9.48744 14.5126C10 15.0251 10 15.8501 10 17.5C10 19.1499 10 19.9749 9.48744 20.4874C8.97487 21 8.14992 21 6.5 21C4.85008 21 4.02513 21 3.51256 20.4874C3 19.9749 3 19.1499 3 17.5Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M14 17.5C14 15.8501 14 15.0251 14.5126 14.5126C15.0251 14 15.8501 14 17.5 14C19.1499 14 19.9749 14 20.4874 14.5126C21 15.0251 21 15.8501 21 17.5C21 19.1499 21 19.9749 20.4874 20.4874C19.9749 21 19.1499 21 17.5 21C15.8501 21 15.0251 21 14.5126 20.4874C14 19.9749 14 19.1499 14 17.5Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M17.5 10V14M14 17.5H10M10 6.5H14\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

enum BillingInterval {
    Monthly,
    Annual,
}

enum SubscriptionPlan {
    Starter,
    Pro,
    Team,
    Business,
    Enterprise,
}

enum WorkflowAddonTier {
    StarterIncluded,
    Runs40k,
    Runs100k,
    Runs250k,
}

enum InvoiceStatus {
    Upcoming,
    Paid,
}

struct SubscriptionUsage {
    seats_used: i64 = 6,
    seats_limit: i64 = 10,
    credits_used: i64 = 34000,
    credits_limit: i64 = 50000,
    storage_used_gb: f32 = 42.6,
    storage_limit_gb: f32 = 100.0,
    runs_used: i64 = 2310,
    runs_limit: i64 = 2500,
}

struct BillingInvoice {
    reference: const u8[:],
    total_usd: i64,
    date: const u8[:],
    status: InvoiceStatus,
}

struct State {
    id_str: const u8[:],
    plan: SubscriptionPlan = SubscriptionPlan.Pro,
    interval: BillingInterval = BillingInterval.Monthly,
    addon_active: bool = false,
    addon_choice: WorkflowAddonTier = WorkflowAddonTier.Runs40k,
    addon_menu_open: bool = false,
    usage: SubscriptionUsage = SubscriptionUsage {},
    bill_details_open: bool = false,
    compare_open: bool = false,
    editing_address: bool = false,
    adding_card: bool = false,
    cancel_confirm_open: bool = false,
    canceled: bool = false,
    addr_email: u8[..256] = [],
    addr_company: u8[..256] = [],
    addr_line: u8[..256] = [],
    addr_vat: u8[..256] = [],
    card_last4: u8[..256] = [],
    card_exp: u8[..256] = [],
    toast_kind: i64 = 0, // 0=none,1=team,2=biz,3=addon_on,4=addon_off,5=addr,6=card,7=cancel,8=resume,9=sales,10=dl,11=docs
    active_nav: i64 = 8, // 8=Billing
    sidebar_open: bool = true,
}

fn plan_name(ui: const kui_ui::Ui&, pl: SubscriptionPlan) -> const u8[:] {
    match pl {
        Starter => kui::tr(ui, "Starter", "入门版"),
        Pro => kui::tr(ui, "Pro", "专业版"),
        Team => kui::tr(ui, "Team", "团队版"),
        Business => kui::tr(ui, "Business", "商业版"),
        Enterprise => kui::tr(ui, "Enterprise", "企业版"),
    }
}

fn plan_price_per_member(pl: SubscriptionPlan, iv: BillingInterval) -> i64 {
    let m: i64 = match pl {
        Starter => 0,
        Pro => 49,
        Team => 69,
        Business => 89,
        Enterprise => 119,
    };
    if iv == BillingInterval.Annual { return (m * 8 + 5) / 10; }
    m
}

fn addon_monthly_price(t: WorkflowAddonTier, iv: BillingInterval) -> i64 {
    let b: i64 = match t {
        StarterIncluded => 0,
        Runs40k => 539,
        Runs100k => 1190,
        Runs250k => 2490,
    };
    if iv == BillingInterval.Annual { return (b * 8 + 5) / 10; }
    b
}

fn addon_picker_label(t: WorkflowAddonTier) -> const u8[:] {
    match t {
        StarterIncluded => "2.5k workflow runs / month",
        Runs40k => "40k workflow runs / month",
        Runs100k => "100k workflow runs / month",
        Runs250k => "250k workflow runs / month",
    }
}

fn addon_bullet_runs(t: WorkflowAddonTier) -> const u8[:] {
    match t {
        StarterIncluded => "2,500 runs / month",
        Runs40k => "40,000 runs / month",
        Runs100k => "100,000 runs / month",
        Runs250k => "250,000 runs / month",
    }
}

fn format_thousands(n: i64) -> u8[>..] {
    if n < 1000 { return str(n); }
    let hi = n / 1000;
    let lo = n % 1000;
    if lo < 10 { return str(hi, ",00", lo); }
    if lo < 100 { return str(hi, ",0", lo); }
    str(hi, ",", lo)
}

fn plan_from_int(v: i64) -> SubscriptionPlan {
    if v == 0 { return SubscriptionPlan.Starter; }
    if v == 2 { return SubscriptionPlan.Team; }
    if v == 3 { return SubscriptionPlan.Business; }
    if v == 4 { return SubscriptionPlan.Enterprise; }
    SubscriptionPlan.Pro
}

fn plan_to_int(pl: SubscriptionPlan) -> i64 {
    match pl { Starter => 0, Pro => 1, Team => 2, Business => 3, Enterprise => 4 }
}

fn addon_from_int(v: i64) -> WorkflowAddonTier {
    if v == 2 { return WorkflowAddonTier.Runs100k; }
    if v == 3 { return WorkflowAddonTier.Runs250k; }
    WorkflowAddonTier.Runs40k
}

fn addon_to_int(t: WorkflowAddonTier) -> i64 {
    match t { StarterIncluded => 0, Runs40k => 1, Runs100k => 2, Runs250k => 3 }
}

fn buf_from(s: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    let n = min(s.len, 256);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn new(id: const u8[:] = "settings-subscription") -> State {
    State {
        id_str: id,
        plan: SubscriptionPlan.Pro,
        interval: BillingInterval.Monthly,
        addon_active: false,
        addon_choice: WorkflowAddonTier.Runs40k,
        addon_menu_open: false,
        usage: SubscriptionUsage {},
        bill_details_open: false,
        compare_open: false,
        editing_address: false,
        adding_card: false,
        cancel_confirm_open: false,
        canceled: false,
        addr_email: buf_from("billing@acme.com"),
        addr_company: buf_from("Acme Inc."),
        addr_line: buf_from("Mariahilfer Straße 1, 1060 Vienna, Austria"),
        addr_vat: [],
        card_last4: buf_from("4242"),
        card_exp: buf_from("08/2028"),
        toast_kind: 0,
        active_nav: 8,
        sidebar_open: true,
    }
}

fn render_text_box(ui: kui_ui::Ui&, eid: u64, buf: u8[..256]&, placeholder: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    var ed = kui::Editor { id: eid, mode: kui::InputMode.Single, placeholder: placeholder, value: buf, cursor: buf.len, .. };
    let _ = ed.handle_input(ui);
    buf = ed.value;
    let empty = buf.len == 0;
    let shown: const u8[:] = if empty { placeholder } else { buf };
    kui_ui::div(ui)
        .id_u64(eid).role(kgpui::Role.TextInput).aria_label(placeholder).tab_index(0)
        .flex_1().min_w(0.0).h_full().flex_row().items_center().cursor_text().overflow_hidden()
        .child(kui_ui::text_el(ui, shown).text_size(12.5).text_color(if empty { p.faint } else { p.ink }).whitespace_nowrap().truncate())
}

fn render_bullet(ui: kui_ui::Ui&, limited: bool, prefix: const u8[:], body: const u8[:], p: kui::ProPalette) -> kui_ui::El {
    var txt_row = kui_ui::div(ui).flex_1().min_w(0.0).flex_row().flex_wrap().gap(3.0);
    if prefix.len > 0 {
        txt_row = txt_row.child(kui_ui::text_el(ui, prefix).text_size(12.0).font_medium().text_color(p.ink));
    }
    txt_row = txt_row.child(kui_ui::text_el(ui, body).text_size(12.0).text_color(p.text));
    kui_ui::div(ui).flex_row().items_start().gap(8.0)
        .child(
            kui_ui::div(ui).mt(1.5).size(15.0).flex_none().rounded_full().bg(p.chip)
                .flex_row().items_center().justify_center()
                .child(kui::pro_icon(ui, if limited { kui::ProIcon.Minus } else { kui::ProIcon.Check }, 10.0, if limited { p.muted } else { p.ink }))
        )
        .child(txt_row)
}

fn settings_nav_items(ui: const kui_ui::Ui&) -> kui::ShellNavItem[9] {
    [
        kui::ShellNavItem { id: "profile", label: kui::tr(ui, "Profile", "个人资料"), icon: kui::ProIcon.User, badge: "" },
        kui::ShellNavItem { id: "preferences", label: kui::tr(ui, "Preferences", "偏好设置"), icon: kui::ProIcon.Sliders, badge: "" },
        kui::ShellNavItem { id: "notifications", label: kui::tr(ui, "Notifications", "通知"), icon: kui::ProIcon.Bell, badge: "" },
        kui::ShellNavItem { id: "privacy", label: kui::tr(ui, "Privacy", "隐私"), icon: kui::ProIcon.Shield, badge: "" },
        kui::ShellNavItem { id: "general", label: kui::tr(ui, "General", "常规"), icon: kui::ProIcon.Settings, badge: "" },
        kui::ShellNavItem { id: "members", label: kui::tr(ui, "Members", "成员与团队"), icon: kui::ProIcon.Users, badge: "" },
        kui::ShellNavItem { id: "models", label: kui::tr(ui, "Models", "模型"), icon: kui::ProIcon.Building, badge: "" },
        kui::ShellNavItem { id: "security", label: kui::tr(ui, "Security", "安全"), icon: kui::ProIcon.KeyLock, badge: "" },
        kui::ShellNavItem { id: "billing", label: kui::tr(ui, "Billing", "账单与订阅"), icon: kui::ProIcon.CreditCard, badge: "" },
    ]
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(st.id_str);
    let narrow = ui.viewport_w < 860.0;
    let frame_tint = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.03) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.022) };

    let docs_eid = kui_ui::eid_child(base, "open-docs");
    let details_eid = kui_ui::eid_child(base, "bill-details");
    let monthly_eid = kui_ui::eid_child(base, "period-m");
    let annual_eid = kui_ui::eid_child(base, "period-y");
    let compare_eid = kui_ui::eid_child(base, "cmp-plans");
    let wf_tier_eid = kui_ui::eid_child(base, "wf-tier");
    let edit_addr_eid = kui_ui::eid_child(base, "edit-addr");
    let add_card_eid = kui_ui::eid_child(base, "add-card");

    if ui.was_clicked(docs_eid) { st.toast_kind = 11; }
    if ui.was_clicked(details_eid) { st.bill_details_open = !st.bill_details_open; }
    if ui.was_clicked(monthly_eid) { st.interval = BillingInterval.Monthly; }
    if ui.was_clicked(annual_eid) { st.interval = BillingInterval.Annual; }
    if ui.was_clicked(compare_eid) { st.compare_open = !st.compare_open; }
    if ui.was_clicked(wf_tier_eid) { st.addon_menu_open = !st.addon_menu_open; }
    if ui.was_clicked(edit_addr_eid) { st.editing_address = !st.editing_address; }
    if ui.was_clicked(add_card_eid) { st.adding_card = !st.adding_card; }

    for ti in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(base, 50 + ti)) {
            st.addon_choice = addon_from_int(ti + 1);
            st.addon_menu_open = false;
        }
    }
    for ii in 0..4 {
        if ui.was_clicked(kui_ui::eid_index(base, 80 + ii)) {
            st.toast_kind = 10;
        }
    }

    let explore_btn, explore_hit = kui::pro_btn(ui, str(st.id_str, "-explore"), kui::tr(ui, "Explore plans", "查看所有方案"), kui::ProBtnStyle.Primary, 28.0);
    if explore_hit { st.compare_open = !st.compare_open; }

    let up_team_btn, up_team_hit = kui::pro_btn(
        ui, str(st.id_str, "-up-team"),
        if st.plan == SubscriptionPlan.Team { kui::tr(ui, "Current plan", "当前方案") } else { kui::tr(ui, "Upgrade to Team", "升级至团队版") },
        kui::ProBtnStyle.Secondary, 30.0,
    );
    if up_team_hit { st.plan = SubscriptionPlan.Team; st.toast_kind = 1; }

    let up_biz_btn, up_biz_hit = kui::pro_btn(
        ui, str(st.id_str, "-up-biz"),
        if st.plan == SubscriptionPlan.Business { kui::tr(ui, "Current plan", "当前方案") } else { kui::tr(ui, "Upgrade to Business", "升级至商业版") },
        kui::ProBtnStyle.Primary, 30.0,
    );
    if up_biz_hit { st.plan = SubscriptionPlan.Business; st.toast_kind = 2; }

    let sales_btn, sales_hit = kui::pro_btn(ui, str(st.id_str, "-sales"), kui::tr(ui, "Contact sales", "联系商务"), kui::ProBtnStyle.Secondary, 28.0);
    if sales_hit { st.toast_kind = 9; }

    let addon_start_btn, addon_start_hit = kui::pro_btn(
        ui, str(st.id_str, "-addon-start"),
        if !st.addon_active { kui::tr(ui, "Current plan", "当前方案") } else { kui::tr(ui, "Switch to Included", "切换至包含版") },
        kui::ProBtnStyle.Secondary, 30.0,
    );
    if addon_start_hit { st.addon_active = false; st.toast_kind = 4; }

    let addon_up_btn, addon_up_hit = kui::pro_btn(
        ui, str(st.id_str, "-addon-up"),
        if st.addon_active { kui::tr(ui, "Active add-on", "已启用") } else { kui::tr(ui, "Upgrade", "升级") },
        if st.addon_active { kui::ProBtnStyle.Primary } else { kui::ProBtnStyle.Secondary }, 30.0,
    );
    if addon_up_hit { st.addon_active = true; st.toast_kind = 3; }

    let addr_save, addr_save_hit = kui::pro_btn(ui, str(st.id_str, "-addr-save"), kui::tr(ui, "Save", "保存"), kui::ProBtnStyle.Primary, 26.0);
    let addr_cancel, addr_cancel_hit = kui::pro_btn(ui, str(st.id_str, "-addr-cancel"), kui::tr(ui, "Cancel", "取消"), kui::ProBtnStyle.Ghost, 26.0);
    if addr_save_hit { st.editing_address = false; st.toast_kind = 5; }
    if addr_cancel_hit { st.editing_address = false; }

    let card_save, card_save_hit = kui::pro_btn(ui, str(st.id_str, "-card-save"), kui::tr(ui, "Update card", "更新银行卡"), kui::ProBtnStyle.Primary, 26.0);
    let card_cancel, card_cancel_hit = kui::pro_btn(ui, str(st.id_str, "-card-cancel"), kui::tr(ui, "Cancel", "取消"), kui::ProBtnStyle.Ghost, 26.0);
    if card_save_hit { st.adding_card = false; st.toast_kind = 6; }
    if card_cancel_hit { st.adding_card = false; }

    let cancel_sub_btn, cancel_sub_hit = kui::pro_btn_icon(
        ui, str(st.id_str, "-cancel-sub"),
        if st.canceled { kui::ProIcon.Refresh } else { kui::ProIcon.Close },
        if st.canceled { kui::tr(ui, "Resume subscription", "恢复自动续费") } else { kui::tr(ui, "Cancel subscription", "取消订阅") },
        if st.canceled { kui::ProBtnStyle.Primary } else { kui::ProBtnStyle.Secondary }, 28.0,
    );
    if cancel_sub_hit {
        if st.canceled { st.canceled = false; st.toast_kind = 8; }
        else { st.cancel_confirm_open = true; }
    }
    let keep_btn, keep_hit = kui::pro_btn(ui, str(st.id_str, "-keep"), kui::tr(ui, "Keep plan", "保留当前方案"), kui::ProBtnStyle.Secondary, 28.0);
    let confirm_cancel_btn, confirm_cancel_hit = kui::pro_btn(ui, str(st.id_str, "-confirm-cancel"), kui::tr(ui, "Confirm cancel", "确认取消"), kui::ProBtnStyle.Danger, 28.0);
    if keep_hit { st.cancel_confirm_open = false; }
    if confirm_cancel_hit { st.canceled = true; st.cancel_confirm_open = false; st.toast_kind = 7; }

    let unit_price = plan_price_per_member(st.plan, st.interval);
    let seat_sub = st.usage.seats_used * unit_price;
    let active_addon = if st.addon_active { st.addon_choice } else { WorkflowAddonTier.StarterIncluded };
    let addon_cost = addon_monthly_price(active_addon, st.interval);
    let monthly_sum = seat_sub + addon_cost;
    let upcoming_total = if st.interval == BillingInterval.Annual { monthly_sum * 12 } else { monthly_sum };
    let cadence_lbl = if st.interval == BillingInterval.Annual { kui::tr(ui, "billed annually (−20%)", "按年计费 (−20%)") } else { kui::tr(ui, "billed monthly", "按月计费") };

    // Overview section (Left Plan + Right Upcoming Bill + 4 Quota Meters)
    var plan_title_row = kui_ui::div(ui).flex_row().items_center().gap(8.0)
        .child(kui_ui::text_el(ui, str(plan_name(ui, st.plan), " ", kui::tr(ui, "plan", "方案"))).text_size(15.0).font_medium().text_color(p.strong));
    if st.canceled {
        plan_title_row = plan_title_row.child(kui::pro_badge(ui, kui::tr(ui, "Cancels Dec 6", "12月6日到期"), kui::ProTone.Amber, false));
    }

    let left_card = kui_ui::div(ui).flex_1().min_w(0.0).p(16.0).bg(p.card).rounded_tl(11.0).rounded_bl(11.0)
        .flex_col().justify_between().gap(14.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(11.0)
                .child(kui_ui::div(ui).size(36.0).flex_none().rounded(10.0).bg(p.accent_soft).flex_row().items_center().justify_center().child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 17.0, p.blue)))
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
                        .child(plan_title_row)
                        .child(kui_ui::text_el(ui, str("$", unit_price, " ", kui::tr(ui, "per member / month", "每位成员 / 月"), ", ", cadence_lbl)).text_size(12.0).text_color(p.muted))
                )
        )
        .child(kui_ui::div(ui).flex_row().child(explore_btn));

    var right_card = kui_ui::div(ui).flex_1().min_w(0.0).p(16.0).bg(p.card).rounded_tr(11.0).rounded_br(11.0).border_l_1().border_color(p.line).flex_col()
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(6.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Upcoming bill", "下期账单")).text_size(14.0).font_medium().text_color(p.strong))
                .child(kui_ui::svg_el(ui, SVG_INFO_CIRCLE, 14.0, 24.0, p.faint))
        )
        .child(kui_ui::text_el(ui, if st.canceled { kui::tr(ui, "No renewal — active through Dec 6, 2026", "已取消自动续费，有效期至 2026 年 12 月 6 日") } else { kui::tr(ui, "Renews on Dec 6, 2026", "将于 2026 年 12 月 6 日续费") }).text_size(12.0).text_color(p.muted).mt(2.0))
        .child(
            kui_ui::div(ui).mt(14.0).flex_row().items_center().justify_between()
                .child(
                    kui_ui::div(ui).id_u64(details_eid).role(kgpui::Role.Button).tab_index(0).h(26.0).cursor_pointer()
                        .flex_row().items_center().gap(4.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Show details", "账单明细")).text_size(12.5).text_color(p.text))
                        .child(kui::pro_icon(ui, if st.bill_details_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 13.0, p.faint))
                )
                .child(kui_ui::text_el(ui, str("$", format_thousands(if st.canceled { 0 } else { upcoming_total }))).text_size(22.0).font_medium().text_color(p.strong))
        );

    if st.bill_details_open {
        right_card = right_card.child(
            kui_ui::div(ui).mt(10.0).pt(10.0).border_t_1().border_color(p.line).flex_col().gap(5.0)
                .child(
                    kui_ui::div(ui).flex_row().justify_between()
                        .child(kui_ui::text_el(ui, str(st.usage.seats_used, " × ", plan_name(ui, st.plan), " ($", unit_price, "/mo)")).text_size(12.0).text_color(p.muted))
                        .child(kui_ui::text_el(ui, str("$", format_thousands(seat_sub))).text_size(12.0).text_color(p.ink))
                )
                .child(
                    kui_ui::div(ui).flex_row().justify_between()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Workflows add-on", "工作流附加包")).text_size(12.0).text_color(p.muted))
                        .child(kui_ui::text_el(ui, str("$", format_thousands(addon_cost))).text_size(12.0).text_color(p.ink))
                )
        );
    }

    let u = st.usage;
    let r_seats: f32 = (u.seats_used as f32) / max(1, u.seats_limit);
    let r_creds: f32 = (u.credits_used as f32) / max(1, u.credits_limit);
    let r_stor: f32 = u.storage_used_gb / max(1.0, u.storage_limit_gb);
    let r_runs: f32 = (u.runs_used as f32) / max(1, u.runs_limit);

    let meters = kui_ui::div(ui).px_pad(16.0).pt(14.0).pb(12.0).flex_row().gap(16.0)
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(6.0)
                .child(kui_ui::div(ui).flex_row().items_center().gap(6.0).child(kui::pro_icon(ui, kui::ProIcon.Users, 14.0, p.muted)).child(kui_ui::text_el(ui, kui::tr(ui, "Seats", "席位")).text_size(12.5).font_medium().text_color(p.ink)))
                .child(kui_ui::div(ui).flex_row().gap(4.0).child(kui_ui::text_el(ui, str(u.seats_used)).text_size(12.0).font_medium().text_color(p.ink)).child(kui_ui::text_el(ui, str("/ ", u.seats_limit)).text_size(12.0).text_color(p.muted)))
                .child(kui::pro_spring_bar(ui, r_seats, p.blue, 4.0))
        )
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(6.0)
                .child(kui_ui::div(ui).flex_row().items_center().gap(6.0).child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 14.0, p.muted)).child(kui_ui::text_el(ui, kui::tr(ui, "Credits", "模型点数")).text_size(12.5).font_medium().text_color(p.ink)))
                .child(kui_ui::div(ui).flex_row().gap(4.0).child(kui_ui::text_el(ui, format_thousands(u.credits_used)).text_size(12.0).font_medium().text_color(p.ink)).child(kui_ui::text_el(ui, str("/ ", format_thousands(u.credits_limit))).text_size(12.0).text_color(p.muted)))
                .child(kui::pro_spring_bar(ui, r_creds, p.blue, 4.0))
        )
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(6.0)
                .child(kui_ui::div(ui).flex_row().items_center().gap(6.0).child(kui_ui::svg_el(ui, SVG_STORAGE_RACK, 14.0, 24.0, p.muted)).child(kui_ui::text_el(ui, kui::tr(ui, "Storage", "存储空间")).text_size(12.5).font_medium().text_color(p.ink)))
                .child(kui_ui::div(ui).flex_row().gap(4.0).child(kui_ui::text_el(ui, "42.6 GB").text_size(12.0).font_medium().text_color(p.ink)).child(kui_ui::text_el(ui, "/ 100 GB").text_size(12.0).text_color(p.muted)))
                .child(kui::pro_spring_bar(ui, r_stor, p.blue, 4.0))
        )
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(6.0)
                .child(kui_ui::div(ui).flex_row().items_center().gap(6.0).child(kui_ui::svg_el(ui, SVG_AGENT_BRAIN, 14.0, 24.0, p.muted)).child(kui_ui::text_el(ui, kui::tr(ui, "Agent runs", "智能体运行")).text_size(12.5).font_medium().text_color(p.ink)))
                .child(kui_ui::div(ui).flex_row().gap(4.0).child(kui_ui::text_el(ui, format_thousands(u.runs_used)).text_size(12.0).font_medium().text_color(p.ink)).child(kui_ui::text_el(ui, str("/ ", format_thousands(u.runs_limit))).text_size(12.0).text_color(p.muted)))
                .child(kui::pro_spring_bar(ui, r_runs, kui_ui::rgb(0xe8740e), 4.0))
        );

    let overview_box = kui_ui::div(ui).w_full().mt(18.0).p(3.0).rounded(14.0).bg(frame_tint).border_1().border_color(p.line).flex_col()
        .child(kui_ui::div(ui).w_full().flex_row().child(left_card).child(right_card))
        .child(meters);

    // Capsule Monthly / Yearly (-20%) toggle
    let is_m = st.interval == BillingInterval.Monthly;
    let is_y = st.interval == BillingInterval.Annual;
    var cap_m = kui_ui::div(ui).id_u64(monthly_eid).role(kgpui::Role.RadioButton).tab_index(0).selected(is_m)
        .h(26.0).px_pad(12.0).rounded_full().cursor_pointer()
        .bg(if is_m { p.card } else { kgpui::transparent_black() })
        .flex_row().items_center()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Monthly", "月付")).text_size(12.0).font_medium().text_color(if is_m { p.ink } else { p.text }).whitespace_nowrap());
    if is_m { cap_m = cap_m.border_1().border_color(p.line); }
    var cap_y = kui_ui::div(ui).id_u64(annual_eid).role(kgpui::Role.RadioButton).tab_index(0).selected(is_y)
        .h(26.0).pl(12.0).pr(8.0).rounded_full().cursor_pointer()
        .bg(if is_y { p.card } else { kgpui::transparent_black() })
        .flex_row().items_center().gap(6.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Yearly", "年付")).text_size(12.0).font_medium().text_color(if is_y { p.ink } else { p.text }).whitespace_nowrap())
        .child(kui::pro_badge(ui, "−20%", kui::ProTone.Blue, false));
    if is_y { cap_y = cap_y.border_1().border_color(p.line); }

    let period_toggle = kui_ui::div(ui).p(3.0).rounded_full().bg(p.chip).border_1().border_color(p.line).flex_none()
        .flex_row().items_center().gap(2.0).child(cap_m).child(cap_y);

    // Plans tray
    let team_rate = plan_price_per_member(SubscriptionPlan.Team, st.interval);
    let biz_rate = plan_price_per_member(SubscriptionPlan.Business, st.interval);
    let addon_price = addon_monthly_price(st.addon_choice, st.interval);

    let team_card = kui_ui::div(ui).flex_1().min_w(0.0).p(16.0).rounded(12.0).bg(p.card)
        .border_1().border_color(if st.plan == SubscriptionPlan.Team { p.blue } else { p.line }).flex_col()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Team", "团队版")).text_size(15.0).font_medium().text_color(p.strong))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Chat and agents for your whole team", "面向全团队的统一模型对话与协作智能体")).text_size(12.0).text_color(p.muted).mt(2.0))
        .child(kui_ui::text_el(ui, str("$", team_rate)).text_size(24.0).font_medium().text_color(p.strong).mt(12.0))
        .child(kui_ui::text_el(ui, kui::tr(ui, "per member / month · models included", "每位成员 / 月 · 含主流模型额度")).text_size(11.5).text_color(p.muted))
        .child(
            kui_ui::div(ui).mt(12.0).mb(14.0).flex_col().gap(7.0)
                .child(render_bullet(ui, false, "", kui::tr(ui, "Chat with the leading models in one place", "一站式调用前沿大模型"), p))
                .child(render_bullet(ui, false, "", kui::tr(ui, "Your own agents, skills and integrations", "自定义智能体、技能包与第三方集成"), p))
                .child(render_bullet(ui, false, kui::tr(ui, "Workflows:", "工作流："), kui::tr(ui, "2,500 runs per month", "每月 2,500 次运行"), p))
                .child(render_bullet(ui, false, "", "SSO, SCIM and SAML", p))
                .child(render_bullet(ui, true, kui::tr(ui, "Meetings:", "会议纪要："), kui::tr(ui, "10 recordings per member a month", "每位成员每月 10 场录音"), p))
                .child(render_bullet(ui, true, kui::tr(ui, "Apps:", "应用分享："), kui::tr(ui, "share each app with up to 5 people", "每个应用最多共享给 5 人"), p))
        )
        .child(kui_ui::div(ui).flex_1())
        .child(up_team_btn);

    let biz_card = kui_ui::div(ui).flex_1().min_w(0.0).p(16.0).rounded(12.0).bg(p.card)
        .border_1().border_color(p.blue.opacity(0.35)).flex_col()
        .child(
            kui_ui::div(ui).flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Business", "商业版")).text_size(15.0).font_medium().text_color(p.strong))
                .child(kui::pro_badge(ui, kui::tr(ui, "Recommended", "推荐"), kui::ProTone.Blue, false))
        )
        .child(kui_ui::text_el(ui, kui::tr(ui, "Unlimited meetings and app sharing, for the whole company", "不限次数的会议转录与全公司应用共享及合规治理")).text_size(12.0).text_color(p.muted).mt(2.0))
        .child(kui_ui::text_el(ui, str("$", biz_rate)).text_size(24.0).font_medium().text_color(p.strong).mt(12.0))
        .child(kui_ui::text_el(ui, kui::tr(ui, "per member / month · models included", "每位成员 / 月 · 含主流模型额度")).text_size(11.5).text_color(p.muted))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Everything in Team, plus:", "包含团队版全部能力，另有：")).text_size(12.0).text_color(p.muted).mt(10.0))
        .child(
            kui_ui::div(ui).mt(8.0).mb(14.0).flex_col().gap(7.0)
                .child(render_bullet(ui, false, kui::tr(ui, "Unlimited meetings:", "无限会议："), kui::tr(ui, "record, transcribe and sum up every one", "自动录制、转写并总结每场会议"), p))
                .child(render_bullet(ui, false, kui::tr(ui, "Unlimited app sharing:", "无限应用共享："), kui::tr(ui, "with anyone, any group or the whole workspace", "可向任意成员、团队或全工作区发布"), p))
                .child(render_bullet(ui, false, kui::tr(ui, "4× the workflow runs:", "4 倍工作流配额："), kui::tr(ui, "10,000 per month", "每月 10,000 次运行"), p))
                .child(render_bullet(ui, false, kui::tr(ui, "Governance:", "合规审计："), kui::tr(ui, "for compliance and access control", "精细数据留存与访问权限控制"), p))
        )
        .child(kui_ui::div(ui).flex_1())
        .child(up_biz_btn);

    var biz_addon_card = kui_ui::div(ui).flex_1().min_w(0.0).p(16.0).rounded(12.0).bg(p.card)
        .border_1().border_color(if st.addon_active { p.blue } else { p.line }).flex_col()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Business", "商业扩容包")).text_size(15.0).font_medium().text_color(p.strong))
        .child(kui_ui::text_el(ui, str("$", format_thousands(addon_price))).text_size(24.0).font_medium().text_color(p.strong).mt(6.0))
        .child(kui_ui::text_el(ui, kui::tr(ui, "per workspace / month", "每工作区 / 月")).text_size(11.5).text_color(p.muted))
        .child(
            kui_ui::div(ui).id_u64(wf_tier_eid).role(kgpui::Role.Button).tab_index(0).mt(10.0)
                .w_full().h(30.0).px_pad(10.0).rounded(8.0).bg(p.card).border_1().border_color(p.line_strong).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, addon_picker_label(st.addon_choice)).text_size(12.0).text_color(p.ink).truncate())
                .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 12.0, p.muted))
        );
    if st.addon_menu_open {
        let tiers: WorkflowAddonTier[3] = [WorkflowAddonTier.Runs40k, WorkflowAddonTier.Runs100k, WorkflowAddonTier.Runs250k];
        var tlist = kui_ui::div(ui).w_full().mt(5.0).p(4.0).rounded(8.0).bg(p.subtle).border_1().border_color(p.line_strong).flex_col().gap(2.0);
        for ti in 0..3 {
            let tr_i = tiers[ti];
            let sel = st.addon_choice == tr_i;
            tlist = tlist.child(
                kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 50 + ti)).h(26.0).px_pad(8.0).rounded(6.0)
                    .bg(if sel { p.select } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().justify_between()
                    .child(kui_ui::text_el(ui, addon_picker_label(tr_i)).text_size(11.5).text_color(p.ink))
                    .child(kui_ui::text_el(ui, str("$", format_thousands(addon_monthly_price(tr_i, st.interval)), "/mo")).text_size(11.5).font_mono().text_color(p.muted))
            );
        }
        biz_addon_card = biz_addon_card.child(tlist);
    }
    biz_addon_card = biz_addon_card
        .child(
            kui_ui::div(ui).mt(12.0).mb(14.0).flex_col().gap(7.0)
                .child(render_bullet(ui, false, "", addon_bullet_runs(st.addon_choice), p))
                .child(render_bullet(ui, false, "", kui::tr(ui, "Model use in workflows is billed at API prices", "工作流内模型调用按标准 API 单价计费"), p))
        )
        .child(kui_ui::div(ui).flex_1())
        .child(addon_up_btn);

    let starter_addon_card = kui_ui::div(ui).flex_1().min_w(0.0).p(16.0).rounded(12.0).bg(p.card).border_1().border_color(p.line).flex_col()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Starter", "基础包")).text_size(15.0).font_medium().text_color(p.strong))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Included", "已包含")).text_size(24.0).font_medium().text_color(p.muted).mt(6.0))
        .child(
            kui_ui::div(ui).mt(12.0).mb(14.0).flex_col().gap(7.0)
                .child(render_bullet(ui, false, "", "2,500 runs / month", p))
                .child(render_bullet(ui, false, "", kui::tr(ui, "Model use in workflows is billed at API prices", "工作流内模型调用按标准 API 单价计费"), p))
        )
        .child(kui_ui::div(ui).flex_1())
        .child(addon_start_btn);

    var plans_tray = kui_ui::div(ui).w_full().mt(12.0).p(14.0).rounded(16.0).bg(frame_tint).border_1().border_color(p.line).flex_col().gap(10.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().justify_between()
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(10.0)
                        .child(kui_ui::div(ui).size(32.0).flex_none().rounded(9.0).bg(p.card).border_1().border_color(p.line).flex_row().items_center().justify_center().child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 15.0, p.blue)))
                        .child(
                            kui_ui::div(ui).flex_col()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Plan", "核心方案")).text_size(11.5).text_color(p.muted))
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Chat, agents, meetings & apps", "对话、智能体、会议与应用")).text_size(14.0).font_medium().text_color(p.strong))
                        )
                )
                .child(kui_ui::text_el(ui, str(u.seats_used, " ", kui::tr(ui, "members", "位成员"))).text_size(12.5).text_color(p.muted))
        )
        .child(
            kui_ui::div(ui).px_pad(16.0).py_pad(12.0).rounded(12.0).bg(p.card).border_1().border_color(p.line).flex_row().items_center().justify_between()
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(8.0)
                        .child(kui_ui::text_el(ui, plan_name(ui, st.plan)).text_size(14.0).font_medium().text_color(p.strong))
                        .child(kui::pro_badge(ui, kui::tr(ui, "Current plan", "当前方案"), kui::ProTone.Neutral, false))
                )
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(5.0)
                        .child(kui_ui::text_el(ui, str("$", unit_price)).text_size(14.0).font_medium().text_color(p.strong))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "per member / month", "每位成员 / 月")).text_size(12.0).text_color(p.muted))
                )
        )
        .child(kui_ui::div(ui).w_full().flex_row().gap(10.0).child(team_card).child(biz_card))
        .child(
            kui_ui::div(ui).px_pad(16.0).py_pad(12.0).rounded(12.0).bg(p.card).border_1().border_color(p.line)
                .flex_row().items_center().justify_between().gap(12.0)
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Enterprise", "企业版")).text_size(14.0).font_medium().text_color(p.strong))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "For large rollouts: volume pricing, a dedicated deployment and personal support", "面向大规模部署：阶梯折扣、专属私有化集群与客户成功支持")).text_size(12.0).text_color(p.muted))
                )
                .child(sales_btn)
        )
        .child(
            kui_ui::div(ui).id_u64(compare_eid).role(kgpui::Role.Button).tab_index(0).h(26.0).cursor_pointer()
                .flex_row().items_center().gap(5.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Compare plans", "对比方案详情")).text_size(12.5).text_color(p.text))
                .child(kui::pro_icon(ui, if st.compare_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 13.0, p.faint))
        );

    if st.compare_open {
        let feats: const u8[:][5] = ["Price / seat", "Monthly credits", "Workflow runs", "Meeting recordings", "SSO, SCIM & SAML"];
        let c1: const u8[:][5] = ["Free", "2,000", "250", "—", "—"];
        let c2: const u8[:][5] = ["$49/mo", "50,000", "2,500", "5 / mo", "—"];
        let c3: const u8[:][5] = ["$69/mo", "100,000", "2,500", "10 / mo", "Included"];
        let c4: const u8[:][5] = ["$89/mo", "250,000", "10,000", "Unlimited", "Included + Audit"];
        var cmp = kui_ui::div(ui).w_full().rounded(12.0).bg(p.card).border_1().border_color(p.line).overflow_hidden().flex_col()
            .child(
                kui_ui::div(ui).min_h(36.0).px_pad(14.0).flex_row().items_center().gap(6.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Feature", "能力项")).flex_1().text_size(12.0).font_medium().text_color(p.strong))
                    .child(kui_ui::text_el(ui, "Starter").w(66.0).flex_none().text_size(12.0).font_medium().text_color(p.strong))
                    .child(kui_ui::text_el(ui, "Pro").w(66.0).flex_none().text_size(12.0).font_medium().text_color(p.strong))
                    .child(kui_ui::text_el(ui, "Team").w(66.0).flex_none().text_size(12.0).font_medium().text_color(p.strong))
                    .child(kui_ui::text_el(ui, "Business").w(92.0).flex_none().text_size(12.0).font_medium().text_color(p.strong))
            );
        for ri in 0..5 {
            cmp = cmp.child(
                kui_ui::div(ui).min_h(34.0).px_pad(14.0).border_t_1().border_color(p.line).flex_row().items_center().gap(6.0)
                    .child(kui_ui::text_el(ui, feats[ri]).flex_1().text_size(12.0).text_color(p.muted))
                    .child(kui_ui::text_el(ui, c1[ri]).w(66.0).flex_none().text_size(11.5).text_color(p.text))
                    .child(kui_ui::text_el(ui, c2[ri]).w(66.0).flex_none().text_size(11.5).text_color(p.text))
                    .child(kui_ui::text_el(ui, c3[ri]).w(66.0).flex_none().text_size(11.5).text_color(p.text))
                    .child(kui_ui::text_el(ui, c4[ri]).w(92.0).flex_none().text_size(11.5).text_color(p.ink))
            );
        }
        plans_tray = plans_tray.child(cmp);
    }

    // Workflows add-on header + cards
    plans_tray = plans_tray
        .child(
            kui_ui::div(ui).mt(6.0).pt(14.0).border_t_1().border_color(p.line).flex_row().items_center().gap(10.0)
                .child(kui_ui::div(ui).size(32.0).flex_none().rounded(9.0).bg(p.card).border_1().border_color(p.line).flex_row().items_center().justify_center().child(kui_ui::svg_el(ui, SVG_WORKFLOW_NODES, 15.0, 24.0, p.blue)))
                .child(
                    kui_ui::div(ui).flex_col()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Add-on", "附加包")).text_size(11.5).text_color(p.muted))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Workflows", "自动化工作流")).text_size(14.0).font_medium().text_color(p.strong))
                )
        )
        .child(kui_ui::div(ui).w_full().flex_row().gap(10.0).child(starter_addon_card).child(biz_addon_card));

    // Billing details: Address + Payment card
    let ae_el = render_text_box(ui, kui_ui::eid_child(base, "ae"), st.addr_email, "billing@acme.com");
    let ac_el = render_text_box(ui, kui_ui::eid_child(base, "ac"), st.addr_company, "Acme Inc.");
    let al_el = render_text_box(ui, kui_ui::eid_child(base, "al"), st.addr_line, "Street, city, country");
    let av_el = render_text_box(ui, kui_ui::eid_child(base, "av"), st.addr_vat, "ATU12345678 (optional)");
    let c4_el = render_text_box(ui, kui_ui::eid_child(base, "c4"), st.card_last4, "4242");
    let ce_el = render_text_box(ui, kui_ui::eid_child(base, "ce"), st.card_exp, "08/2028");

    var addr_box = kui_ui::div(ui).flex_1().min_w(0.0).p(16.0).rounded(12.0).bg(p.card).border_1().border_color(p.line).flex_col()
        .child(
            kui_ui::div(ui).flex_row().items_start().justify_between()
                .child(
                    kui_ui::div(ui).flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Address", "账单地址")).text_size(13.5).font_medium().text_color(p.strong))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Shown on every invoice", "显示在每一张正式发票上")).text_size(12.0).text_color(p.muted))
                )
                .child(kui_ui::div(ui).id_u64(edit_addr_eid).size(28.0).rounded(7.0).bg(if st.editing_address { p.select } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer().flex_row().items_center().justify_center().child(kui::pro_icon(ui, kui::ProIcon.NewChat, 14.0, p.muted)))
        );
    if st.editing_address {
        addr_box = addr_box.child(
            kui_ui::div(ui).mt(12.0).flex_col().gap(7.0)
                .child(kui_ui::div(ui).h(28.0).px_pad(8.0).rounded(6.0).bg(p.subtle).border_1().border_color(p.line_strong).flex_row().items_center().child(ae_el))
                .child(kui_ui::div(ui).h(28.0).px_pad(8.0).rounded(6.0).bg(p.subtle).border_1().border_color(p.line_strong).flex_row().items_center().child(ac_el))
                .child(kui_ui::div(ui).h(28.0).px_pad(8.0).rounded(6.0).bg(p.subtle).border_1().border_color(p.line_strong).flex_row().items_center().child(al_el))
                .child(kui_ui::div(ui).h(28.0).px_pad(8.0).rounded(6.0).bg(p.subtle).border_1().border_color(p.line_strong).flex_row().items_center().child(av_el))
                .child(kui_ui::div(ui).flex_row().justify_end().gap(6.0).child(addr_cancel).child(addr_save))
        );
    } else {
        let vat_str: const u8[:] = if st.addr_vat.len > 0 { st.addr_vat } else { kui::tr(ui, "Not provided", "未填写") };
        addr_box = addr_box.child(
            kui_ui::div(ui).mt(12.0).flex_col().gap(8.0)
                .child(kui_ui::div(ui).flex_row().gap(10.0).child(kui_ui::text_el(ui, kui::tr(ui, "Email", "邮箱")).w(84.0).flex_none().text_size(12.0).text_color(p.muted)).child(kui_ui::text_el(ui, st.addr_email).flex_1().min_w(0.0).text_size(12.0).text_color(p.ink).truncate()))
                .child(kui_ui::div(ui).flex_row().gap(10.0).child(kui_ui::text_el(ui, kui::tr(ui, "Company", "公司")).w(84.0).flex_none().text_size(12.0).text_color(p.muted)).child(kui_ui::text_el(ui, st.addr_company).flex_1().min_w(0.0).text_size(12.0).text_color(p.ink).truncate()))
                .child(kui_ui::div(ui).flex_row().gap(10.0).child(kui_ui::text_el(ui, kui::tr(ui, "Address", "地址")).w(84.0).flex_none().text_size(12.0).text_color(p.muted)).child(kui_ui::text_el(ui, st.addr_line).flex_1().min_w(0.0).text_size(12.0).text_color(p.ink)))
                .child(kui_ui::div(ui).flex_row().gap(10.0).child(kui_ui::text_el(ui, kui::tr(ui, "VAT number", "税号")).w(84.0).flex_none().text_size(12.0).text_color(p.muted)).child(kui_ui::text_el(ui, vat_str).flex_1().min_w(0.0).text_size(12.0).text_color(if st.addr_vat.len == 0 { p.faint } else { p.ink })))
        );
    }

    var pay_box = kui_ui::div(ui).flex_1().min_w(0.0).p(16.0).rounded(12.0).bg(p.card).border_1().border_color(p.line).flex_col()
        .child(
            kui_ui::div(ui).flex_row().items_start().justify_between()
                .child(
                    kui_ui::div(ui).flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Payment", "支付方式")).text_size(13.5).font_medium().text_color(p.strong))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Charged on every renewal", "每次到期自动扣款")).text_size(12.0).text_color(p.muted))
                )
                .child(kui_ui::div(ui).id_u64(add_card_eid).size(28.0).rounded(7.0).bg(if st.adding_card { p.select } else { kgpui::transparent_black() }).hover_bg(p.hover).cursor_pointer().flex_row().items_center().justify_center().child(kui::pro_icon(ui, kui::ProIcon.Plus, 14.0, p.muted)))
        )
        .child(
            kui_ui::div(ui).mt(12.0).px_pad(12.0).py_pad(9.0).rounded(10.0).bg(frame_tint).border_1().border_color(p.line)
                .flex_row().items_center().gap(10.0)
                .child(kui_ui::div(ui).w(38.0).h(24.0).flex_none().rounded(5.0).bg(kui_ui::rgb(0x1a1f71)).flex_row().items_center().justify_center().child(kui_ui::text_el(ui, "VISA").text_size(9.5).font_bold().text_color(kgpui::white())))
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col()
                        .child(kui_ui::text_el(ui, str("Visa •••• ", st.card_last4)).text_size(12.5).font_medium().text_color(p.strong))
                        .child(kui_ui::text_el(ui, str(kui::tr(ui, "Expires ", "有效期至 "), st.card_exp)).text_size(11.5).text_color(p.muted))
                )
                .child(kui::pro_badge(ui, kui::tr(ui, "Default", "默认"), kui::ProTone.Neutral, false))
        );
    if st.adding_card {
        pay_box = pay_box.child(
            kui_ui::div(ui).mt(10.0).flex_col().gap(7.0)
                .child(
                    kui_ui::div(ui).flex_row().gap(6.0)
                        .child(kui_ui::div(ui).flex_1().h(28.0).px_pad(8.0).rounded(6.0).bg(p.subtle).border_1().border_color(p.line_strong).flex_row().items_center().child(c4_el))
                        .child(kui_ui::div(ui).flex_1().h(28.0).px_pad(8.0).rounded(6.0).bg(p.subtle).border_1().border_color(p.line_strong).flex_row().items_center().child(ce_el))
                )
                .child(kui_ui::div(ui).flex_row().justify_end().gap(6.0).child(card_cancel).child(card_save))
        );
    }
    pay_box = pay_box
        .child(kui_ui::div(ui).flex_1())
        .child(
            kui_ui::div(ui).mt(12.0).flex_row().items_center().gap(6.0)
                .child(kui::pro_icon(ui, kui::ProIcon.CreditCard, 13.0, p.faint))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Cards are stored by our payment provider – never on our servers.", "卡片信息由认证支付服务商加密托管，从不落盘我方服务器。")).flex_1().min_w(0.0).text_size(11.0).text_color(p.muted))
        );

    // History invoices table
    let invs: BillingInvoice[4] = [
        BillingInvoice { reference: "INV-2026-0011", total_usd: 294, date: "Nov 6, 2026", status: InvoiceStatus.Paid },
        BillingInvoice { reference: "INV-2026-0010", total_usd: 294, date: "Oct 6, 2026", status: InvoiceStatus.Paid },
        BillingInvoice { reference: "INV-2026-0009", total_usd: 245, date: "Sep 6, 2026", status: InvoiceStatus.Paid },
        BillingInvoice { reference: "INV-2026-0008", total_usd: 245, date: "Aug 6, 2026", status: InvoiceStatus.Paid },
    ];
    var hist = kui_ui::div(ui).w_full().mt(12.0).rounded(12.0).bg(p.card).border_1().border_color(p.line).overflow_hidden().flex_col()
        .child(
            kui_ui::div(ui).min_h(36.0).pl(16.0).pr(10.0).flex_row().items_center().gap(10.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Invoice", "发票编号")).flex_1().text_size(11.5).text_color(p.muted))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Total incl. tax", "含税总额")).w(110.0).flex_none().text_size(11.5).text_color(p.muted))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Date", "日期")).w(110.0).flex_none().text_size(11.5).text_color(p.muted))
                .child(kui_ui::div(ui).w(104.0).flex_none())
        );
    if !st.canceled {
        hist = hist.child(
            kui_ui::div(ui).min_h(44.0).pl(16.0).pr(10.0).border_t_1().border_color(p.line).flex_row().items_center().gap(10.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Next renewal", "下期续费")).flex_1().text_size(12.5).text_color(p.muted))
                .child(kui_ui::text_el(ui, str("$", format_thousands(upcoming_total))).w(110.0).flex_none().text_size(12.5).text_color(p.muted))
                .child(kui_ui::text_el(ui, "Dec 6, 2026").w(110.0).flex_none().text_size(12.5).text_color(p.muted))
                .child(kui_ui::div(ui).w(104.0).flex_none().flex_row().justify_end().child(kui::pro_badge(ui, kui::tr(ui, "Upcoming", "待出账"), kui::ProTone.Neutral, false)))
        );
    }
    for ii in 0..4 {
        let inv = invs[ii];
        hist = hist.child(
            kui_ui::div(ui).min_h(44.0).pl(16.0).pr(10.0).border_t_1().border_color(p.line).hover_bg(p.hover).flex_row().items_center().gap(10.0)
                .child(kui_ui::text_el(ui, inv.reference).flex_1().text_size(12.5).font_mono().text_color(p.ink))
                .child(kui_ui::text_el(ui, str("$", format_thousands(inv.total_usd))).w(110.0).flex_none().text_size(12.5).text_color(p.ink))
                .child(kui_ui::text_el(ui, inv.date).w(110.0).flex_none().text_size(12.5).text_color(p.ink))
                .child(
                    kui_ui::div(ui).w(104.0).flex_none().flex_row().items_center().justify_end().gap(6.0)
                        .child(kui::pro_badge(ui, kui::tr(ui, "Paid", "已支付"), kui::ProTone.Green, false))
                        .child(kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 80 + ii)).size(26.0).rounded(6.0).hover_bg(p.hover).cursor_pointer().flex_row().items_center().justify_center().child(kui::pro_icon(ui, kui::ProIcon.Download, 13.5, p.muted)))
                )
        );
    }

    var cancel_area = kui_ui::div(ui).w_full().mt(20.0);
    if st.cancel_confirm_open {
        cancel_area = cancel_area.child(
            kui_ui::div(ui).max_w(380.0).p(14.0).rounded(12.0).bg(p.card).border_1().border_color(p.line_strong).flex_col().gap(7.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Cancel subscription?", "确认取消订阅？")).text_size(13.5).font_medium().text_color(p.strong))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Your workspace keeps full access until Dec 6, 2026. No further renewals will be charged.", "工作区全部权益将保留至 2026 年 12 月 6 日，到期后不再扣费。")).text_size(12.0).text_color(p.muted))
                .child(kui_ui::div(ui).mt(4.0).flex_row().gap(6.0).child(keep_btn).child(confirm_cancel_btn))
        );
    } else {
        cancel_area = cancel_area.child(kui_ui::div(ui).flex_row().child(cancel_sub_btn));
    }

    let scroll_col = kui_ui::div(ui).w_full().max_w(820.0).flex_col()
        .child(
            kui_ui::div(ui).w_full().flex_row().items_start().justify_between().gap(12.0)
                .child(
                    kui_ui::div(ui).flex_col()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Billing", "账单与订阅")).text_size(22.0).font_medium().text_color(p.strong))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "See your plan, what you pay and what you've used.", "查看当前套餐、续费账单与团队资源用量。")).text_size(13.0).text_color(p.text).mt(3.0))
                )
                .child(
                    kui_ui::div(ui).id_u64(docs_eid).role(kgpui::Role.Button).tab_index(0).h(28.0).cursor_pointer()
                        .flex_row().items_center().gap(4.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Open docs", "计费文档")).text_size(12.5).text_color(p.text).whitespace_nowrap())
                        .child(kui::pro_icon(ui, kui::ProIcon.ExternalArrow, 13.5, p.muted))
                )
        )
        .child(overview_box)
        .child(
            kui_ui::div(ui).w_full().mt(28.0).flex_row().items_end().justify_between().gap(12.0)
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Plans & add-ons", "方案与附加包")).text_size(14.0).font_medium().text_color(p.strong))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Change your plan any time – we prorate the difference.", "随时升级或调整方案，系统将自动按天折算差价。")).text_size(12.5).text_color(p.muted))
                )
                .child(period_toggle)
        )
        .child(plans_tray)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Billing details", "开票与支付信息")).text_size(14.0).font_medium().text_color(p.strong).mt(28.0))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Where the invoices go and how they're paid.", "管理账单接收信息及默认续费银行卡。")).text_size(12.5).text_color(p.muted).mt(2.0))
        .child(kui_ui::div(ui).w_full().mt(12.0).flex_row().gap(10.0).child(addr_box).child(pay_box))
        .child(kui_ui::text_el(ui, kui::tr(ui, "History", "历史账单")).text_size(14.0).font_medium().text_color(p.strong).mt(28.0))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Your past invoices and payments.", "过往全部账单、税票及付款记录。")).text_size(12.5).text_color(p.muted).mt(2.0))
        .child(hist)
        .child(cancel_area);

    var page = kui_ui::div(ui)
        .relative().size_full().bg(p.panel).overflow_hidden()
        .child(
            kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "scroll")).size_full().overflow_y_scroll()
                .pt(22.0).pb(36.0).px_pad(if narrow { 18.0 } else { 28.0 })
                .flex_col().items_center().child(scroll_col)
        );

    if st.toast_kind != 0 {
        let tmsg = if st.toast_kind == 1 { "Switched workspace to Team plan" }
            else if st.toast_kind == 2 { "Upgraded workspace to Business plan" }
            else if st.toast_kind == 3 { "Enabled Workflows Business add-on" }
            else if st.toast_kind == 4 { "Switched Workflows add-on to Starter" }
            else if st.toast_kind == 5 { "Saved billing address" }
            else if st.toast_kind == 6 { "Updated default payment card" }
            else if st.toast_kind == 7 { "Subscription will end on Dec 6, 2026" }
            else if st.toast_kind == 8 { "Resumed automatic renewal" }
            else if st.toast_kind == 9 { "Requested Enterprise consultation" }
            else if st.toast_kind == 10 { "Downloaded invoice PDF" }
            else { "Opened billing & seat proration guide" };
        page = page.child(kui_ui::div(ui).absolute().top(12.0).right(14.0).child(kui::pro_toast_banner(ui, tmsg, p.green)));
    }

    let navs = settings_nav_items(ui);
    let shell, _ = kui::render_app_shell(ui, str(st.id_str, "-shell"), "Acme", navs, st.active_nav, st.sidebar_open, page, false);
    shell
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:settings-subscription");
    let ae_id = kui_ui::eid_child(sid, "ae");
    let ac_id = kui_ui::eid_child(sid, "ac");
    let al_id = kui_ui::eid_child(sid, "al");
    let av_id = kui_ui::eid_child(sid, "av");
    let c4_id = kui_ui::eid_child(sid, "c4");
    let ce_id = kui_ui::eid_child(sid, "ce");

    var b: i64 = 0;
    var side_closed = false;
    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            // plan=Pro(1), interval=Monthly(0), addon_choice=Runs40k(1)
            r.int_val = 1 | (1 << 5);
        }
        b = r.int_val;
        side_closed = r.bool_val;
    }

    var st = State {
        id_str: "settings-subscription",
        plan: plan_from_int(b & 7),
        interval: if ((b >> 3) & 1) != 0 { BillingInterval.Annual } else { BillingInterval.Monthly },
        addon_active: ((b >> 4) & 1) != 0,
        addon_choice: addon_from_int((b >> 5) & 3),
        addon_menu_open: ((b >> 7) & 1) != 0,
        usage: SubscriptionUsage {},
        bill_details_open: ((b >> 8) & 1) != 0,
        compare_open: ((b >> 9) & 1) != 0,
        editing_address: ((b >> 10) & 1) != 0,
        adding_card: ((b >> 11) & 1) != 0,
        cancel_confirm_open: ((b >> 12) & 1) != 0,
        canceled: ((b >> 13) & 1) != 0,
        addr_email: ui.read_text_state(ae_id, "billing@acme.com"),
        addr_company: ui.read_text_state(ac_id, "Acme Inc."),
        addr_line: ui.read_text_state(al_id, "Mariahilfer Straße 1, 1060 Vienna, Austria"),
        addr_vat: ui.read_text_state(av_id, ""),
        card_last4: ui.read_text_state(c4_id, "4242"),
        card_exp: ui.read_text_state(ce_id, "08/2028"),
        toast_kind: (b >> 14) & 15,
        active_nav: 8,
        sidebar_open: !side_closed,
    };

    let el = st.render(ui);

    ui.write_text_state(ae_id, st.addr_email);
    ui.write_text_state(ac_id, st.addr_company);
    ui.write_text_state(al_id, st.addr_line);
    ui.write_text_state(av_id, st.addr_vat);
    ui.write_text_state(c4_id, st.card_last4);
    ui.write_text_state(ce_id, st.card_exp);
    {
        let rw .= ui.state_of(sid);
        rw.int_val = (plan_to_int(st.plan) & 7)
            | (if st.interval == BillingInterval.Annual { 1 << 3 } else { 0 })
            | (if st.addon_active { 1 << 4 } else { 0 })
            | ((addon_to_int(st.addon_choice) & 3) << 5)
            | (if st.addon_menu_open { 1 << 7 } else { 0 })
            | (if st.bill_details_open { 1 << 8 } else { 0 })
            | (if st.compare_open { 1 << 9 } else { 0 })
            | (if st.editing_address { 1 << 10 } else { 0 })
            | (if st.adding_card { 1 << 11 } else { 0 })
            | (if st.cancel_confirm_open { 1 << 12 } else { 0 })
            | (if st.canceled { 1 << 13 } else { 0 })
            | ((st.toast_kind & 15) << 14);
        rw.bool_val = !st.sidebar_open;
    }
    el
}
