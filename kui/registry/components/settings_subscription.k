// SettingsSubscription — Workspace subscription billing, capsule Monthly/Yearly (−20%) toggle,
// upcoming invoice breakdown, four quota meters, Team/Business/Workflows add-on cards,
// plan comparison table, editable billing details, payment card, dynamic invoice history,
// loading skeleton, empty history state, and cancel/resume flow inside AppShell (Settings preset)
// or standalone mode.
// 1:1 source-level pure-K port of KUI registry/src/components/settings_subscription.rs.

namespace kui_settings_subscription;

import std;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.text;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.editor;
import primitives.pro_icons;
import components.pro_chrome;
import components.app_shell;

const SVG_INFO_CIRCLE: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"10\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></circle><path d=\"M12 16V12\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M12.125 8.25H12M12.25 8.25C12.25 8.11193 12.1381 8 12 8C11.8619 8 11.75 8.11193 11.75 8.25C11.75 8.38807 11.8619 8.5 12 8.5C12.1381 8.5 12.25 8.38807 12.25 8.25Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

const SVG_STORAGE_RACK: const u8[:] = "<path d=\"M3 12C3 7.75736 3 5.63604 4.31802 4.31802C5.63604 3 7.75736 3 12 3C16.2426 3 18.364 3 19.682 4.31802C21 5.63604 21 7.75736 21 12C21 16.2426 21 18.364 19.682 19.682C18.364 21 16.2426 21 12 21C7.75736 21 5.63604 21 4.31802 19.682C3 18.364 3 16.2426 3 12Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M3 12H21\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M11 7.5L17 7.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M7.125 7.5H7\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"2.2\"></path><path d=\"M11 16.5L17 16.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M7.125 16.5H7\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"2.2\"></path>";

const SVG_AGENT_BRAIN: const u8[:] = "<path d=\"M7 4.5C5.34315 4.5 4 5.84315 4 7.5C4 8.06866 4.15822 8.60037 4.43304 9.0535C3.04727 9.31855 2 10.537 2 12C2 13.463 3.04727 14.6814 4.43304 14.9465M7 4.5C7 3.11929 8.11929 2 9.5 2C10.8807 2 12 3.11929 12 4.5V19.5C12 20.8807 10.8807 22 9.5 22C8.11929 22 7 20.8807 7 19.5C5.34315 19.5 4 18.1569 4 16.5C4 15.9313 4.15822 15.3996 4.43304 14.9465\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M17 19.4999C18.6569 19.4999 20 18.1567 20 16.4999C20 15.9312 19.8418 15.3995 19.567 14.9464C20.9527 14.6813 22 13.4629 22 11.9999C22 10.5369 20.9527 9.31843 19.567 9.05338M17 19.4999C17 20.8806 15.8807 21.9999 14.5 21.9999C13.1193 21.9999 12 20.8806 12 19.4999L12 4.49988C12 3.11917 13.1193 1.99988 14.5 1.99988C15.8807 1.99988 17 3.11917 17 4.49988C18.6569 4.49988 20 5.84302 20 7.49988C20 8.06854 19.8418 8.60024 19.567 9.05338\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

const SVG_WORKFLOW_NODES: const u8[:] = "<path d=\"M21 6.5C21 8.433 19.433 10 17.5 10C15.567 10 14 8.433 14 6.5C14 4.567 15.567 3 17.5 3C19.433 3 21 4.567 21 6.5Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M3 6.5C3 4.85008 3 4.02513 3.51256 3.51256C4.02513 3 4.85008 3 6.5 3C8.14992 3 8.97487 3 9.48744 3.51256C10 4.02513 10 4.85008 10 6.5C10 8.14992 10 8.97487 9.48744 9.48744C8.97487 10 8.14992 10 6.5 10C4.85008 10 4.02513 10 3.51256 9.48744C3 8.97487 3 8.14992 3 6.5Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M3 17.5C3 15.8501 3 15.0251 3.51256 14.5126C4.02513 14 4.85008 14 6.5 14C8.14992 14 8.97487 14 9.48744 14.5126C10 15.0251 10 15.8501 10 17.5C10 19.1499 10 19.9749 9.48744 20.4874C8.97487 21 8.14992 21 6.5 21C4.85008 21 4.02513 21 3.51256 20.4874C3 19.9749 3 19.1499 3 17.5Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M14 17.5C14 15.8501 14 15.0251 14.5126 14.5126C15.0251 14 15.8501 14 17.5 14C19.1499 14 19.9749 14 20.4874 14.5126C21 15.0251 21 15.8501 21 17.5C21 19.1499 21 19.9749 20.4874 20.4874C19.9749 21 19.1499 21 17.5 21C15.8501 21 15.0251 21 14.5126 20.4874C14 19.9749 14 19.1499 14 17.5Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M17.5 10V14M14 17.5H10M10 6.5H14\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

// --- Fixed-Buffer, Unicode & Formatting Helpers ---

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn buf16(s: const u8[:]) -> u8[..16] {
    var out: u8[..16] = [];
    var n = min(s.len, 16);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf32(s: const u8[:]) -> u8[..32] {
    var out: u8[..32] = [];
    var n = min(s.len, 32);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf64(s: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    var n = min(s.len, 64);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf128(s: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    var n = min(s.len, 128);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf256(s: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    var n = min(s.len, 256);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(s[0..n]); }
    out
}

fn is_ws_codepoint(cp: u32) -> bool {
    cp == ' ' || cp == '\t' || cp == '\n' || cp == '\r'
        || cp == 0x0B || cp == 0x0C || cp == 0x00A0
        || cp == 0x1680 || (cp >= 0x2000 && cp <= 0x200A)
        || cp == 0x2028 || cp == 0x2029 || cp == 0x202F
        || cp == 0x205F || cp == 0x3000
}

fn trim_slice(s: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    while lo < s.len {
        let cp, nxt = kui_ui::utf8_next(s, lo);
        if !is_ws_codepoint(cp) { break; }
        if nxt <= lo { lo += 1; } else { lo = nxt; }
    }
    var hi: i64 = s.len;
    while hi > lo {
        var prev = hi - 1;
        while prev > lo && (s[prev] & 0xc0) == 0x80 { prev -= 1; }
        let cp, _ = kui_ui::utf8_next(s, prev);
        if !is_ws_codepoint(cp) { break; }
        hi = prev;
    }
    s[lo..hi]
}

fn extract_card_last4(raw: const u8[:]) -> u8[..16] {
    let trimmed = trim_slice(raw);
    var out: u8[..16] = [];
    for i in 0..trimmed.len {
        let ch = trimmed[i];
        if ch >= '0' && ch <= '9' {
            out.push(ch);
            if out.len == 4 { break; }
        }
    }
    out
}

// Comma-group integer values of any magnitude (including >= 1,000,000).
fn format_thousands(n: i64) -> u8[..32] {
    var out: u8[..32] = [];
    var v = n;
    var neg = false;
    if v < 0 {
        neg = true;
        v = -v;
    }
    if v == 0 {
        out.push('0');
        return out;
    }
    var rev: u8[..32] = [];
    var digits: i64 = 0;
    while v > 0 && rev.len < 30 {
        if digits > 0 && digits % 3 == 0 {
            rev.push(',');
        }
        rev.push(('0' + (v % 10)) as u8);
        v /= 10;
        digits += 1;
    }
    if neg && out.len < 32 { out.push('-'); }
    var i = rev.len - 1;
    while i >= 0 && out.len < 32 {
        out.push(rev[i]);
        i -= 1;
    }
    out
}

fn format_gb_1(val: f32) -> u8[..32] {
    let clamped = max(0.0, val);
    let tenths = (clamped * 10.0 + 0.5) as! i64;
    let whole = tenths / 10;
    let frac = tenths % 10;
    buf32(str(whole, ".", frac, " GB"))
}

fn format_gb_0(val: f32) -> u8[..32] {
    let clamped = max(0.0, val);
    let whole = (clamped + 0.5) as! i64;
    buf32(str(whole, " GB"))
}

// --- Public Data Model & Events (1:1 Rust Parity) ---

// Billing interval selected on the capsule period toggle.
enum BillingInterval {
    Monthly,
    Annual,
}

// Workspace subscription plan tier.
enum SubscriptionPlan {
    Starter,
    Pro,
    Team,
    Business,
    Enterprise,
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

fn price_per_member(pl: SubscriptionPlan, iv: BillingInterval) -> i64 {
    let monthly: i64 = match pl {
        Starter => 0,
        Pro => 49,
        Team => 69,
        Business => 89,
        Enterprise => 119,
    };
    if iv == BillingInterval.Annual { return (monthly * 8 + 5) / 10; }
    monthly
}

fn plan_price_per_member(pl: SubscriptionPlan, iv: BillingInterval) -> i64 {
    price_per_member(pl, iv)
}

// Workflows capacity add-on tier.
enum WorkflowAddonTier {
    StarterIncluded,
    Runs40k,
    Runs100k,
    Runs250k,
}

const PAID_TIERS: WorkflowAddonTier[3] = [
    WorkflowAddonTier.Runs40k,
    WorkflowAddonTier.Runs100k,
    WorkflowAddonTier.Runs250k,
];

fn picker_label(tier: WorkflowAddonTier) -> const u8[:] {
    match tier {
        StarterIncluded => "2.5k workflow runs / month",
        Runs40k => "40k workflow runs / month",
        Runs100k => "100k workflow runs / month",
        Runs250k => "250k workflow runs / month",
    }
}

fn bullet_runs(tier: WorkflowAddonTier) -> const u8[:] {
    match tier {
        StarterIncluded => "2,500 runs / month",
        Runs40k => "40,000 runs / month",
        Runs100k => "100,000 runs / month",
        Runs250k => "250,000 runs / month",
    }
}

fn monthly_price(tier: WorkflowAddonTier, iv: BillingInterval) -> i64 {
    let base_usd: i64 = match tier {
        StarterIncluded => 0,
        Runs40k => 539,
        Runs100k => 1190,
        Runs250k => 2490,
    };
    if iv == BillingInterval.Annual { return (base_usd * 8 + 5) / 10; }
    base_usd
}

fn addon_picker_label(tier: WorkflowAddonTier) -> const u8[:] {
    picker_label(tier)
}

fn addon_bullet_runs(tier: WorkflowAddonTier) -> const u8[:] {
    bullet_runs(tier)
}

fn addon_monthly_price(tier: WorkflowAddonTier, iv: BillingInterval) -> i64 {
    monthly_price(tier, iv)
}

fn addon_from_int(v: i64) -> WorkflowAddonTier {
    if v == 1 { return WorkflowAddonTier.Runs40k; }
    if v == 2 { return WorkflowAddonTier.Runs100k; }
    if v == 3 { return WorkflowAddonTier.Runs250k; }
    WorkflowAddonTier.StarterIncluded
}

fn addon_to_int(tier: WorkflowAddonTier) -> i64 {
    match tier {
        StarterIncluded => 0,
        Runs40k => 1,
        Runs100k => 2,
        Runs250k => 3,
    }
}

// Workspace quota metrics displayed in the four-column usage meter strip.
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

fn usage_default() -> SubscriptionUsage {
    SubscriptionUsage {}
}

// Billing address and tax details printed on workspace invoices.
struct BillingAddress {
    email: u8[..256] = [],
    company: u8[..256] = [],
    address: u8[..256] = [],
    has_vat: bool = false,
    vat_number: u8[..256] = [],
}

fn billing_address_default() -> BillingAddress {
    BillingAddress {
        email: buf256("billing@acme.com"),
        company: buf256("Acme Inc."),
        address: buf256("Mariahilfer Straße 1, 1060 Vienna, Austria"),
        has_vat: false,
        vat_number: [],
    }
}

fn billing_address_new(
    email: const u8[:],
    company: const u8[:],
    address: const u8[:],
    vat_number: const u8[:] = "",
) -> BillingAddress {
    let trimmed_vat = trim_slice(vat_number);
    BillingAddress {
        email: buf256(email),
        company: buf256(company),
        address: buf256(address),
        has_vat: trimmed_vat.len > 0,
        vat_number: buf256(trimmed_vat),
    }
}

// Stored payment card shown in `Billing details`.
struct PaymentCard {
    brand: u8[..64] = [],
    last4: u8[..16] = [],
    expires: u8[..32] = [],
    is_default: bool = true,
}

fn payment_card_default() -> PaymentCard {
    PaymentCard {
        brand: buf64("Visa"),
        last4: buf16("4242"),
        expires: buf32("08/2028"),
        is_default: true,
    }
}

fn payment_card_new(
    brand: const u8[:],
    last4: const u8[:],
    expires: const u8[:],
    is_default: bool = true,
) -> PaymentCard {
    PaymentCard {
        brand: buf64(brand),
        last4: buf16(last4),
        expires: buf32(expires),
        is_default: is_default,
    }
}

// Status of a billing history row.
enum InvoiceStatus {
    Upcoming,
    Paid,
}

// One row in the `History` invoices table.
struct BillingInvoice {
    reference: u8[..64] = [],
    total_usd: i64 = 0,
    date: u8[..64] = [],
    status: InvoiceStatus = InvoiceStatus.Paid,
}

fn billing_invoice_new(
    reference: const u8[:],
    total_usd: i64,
    date: const u8[:],
    status: InvoiceStatus = InvoiceStatus.Paid,
) -> BillingInvoice {
    BillingInvoice {
        reference: buf64(reference),
        total_usd: total_usd,
        date: buf64(date),
        status: status,
    }
}

// Sample invoice history matching the reference `Settings / Billing` DOM.
fn default_billing_invoices() -> BillingInvoice[..16] {
    var out: BillingInvoice[..16] = [];
    out.push(billing_invoice_new("INV-2026-0011", 294, "Nov 6, 2026", InvoiceStatus.Paid));
    out.push(billing_invoice_new("INV-2026-0010", 294, "Oct 6, 2026", InvoiceStatus.Paid));
    out.push(billing_invoice_new("INV-2026-0009", 245, "Sep 6, 2026", InvoiceStatus.Paid));
    out.push(billing_invoice_new("INV-2026-0008", 245, "Aug 6, 2026", InvoiceStatus.Paid));
    out
}

// Breakdown of the next scheduled renewal invoice.
struct UpcomingBill {
    unit_price: i64 = 0,
    seat_monthly: i64 = 0,
    addon_monthly: i64 = 0,
    monthly_sum: i64 = 0,
    total_usd: i64 = 0,
}

// Compute upcoming renewal bill total in USD from seats, active plan, interval, and workflow add-on.
fn compute_upcoming_bill(
    seats: i64,
    plan: SubscriptionPlan,
    interval: BillingInterval,
    addon: WorkflowAddonTier,
) -> i64 {
    let seat_monthly = seats * price_per_member(plan, interval);
    let addon_monthly = monthly_price(addon, interval);
    let monthly_sum = seat_monthly + addon_monthly;
    if interval == BillingInterval.Annual { return monthly_sum * 12; }
    monthly_sum
}

fn upcoming_bill_breakdown(
    seats: i64,
    plan: SubscriptionPlan,
    interval: BillingInterval,
    addon: WorkflowAddonTier,
) -> UpcomingBill {
    let unit_p = price_per_member(plan, interval);
    let seat_m = seats * unit_p;
    let addon_m = monthly_price(addon, interval);
    let sum_m = seat_m + addon_m;
    let tot = if interval == BillingInterval.Annual { sum_m * 12 } else { sum_m };
    UpcomingBill {
        unit_price: unit_p,
        seat_monthly: seat_m,
        addon_monthly: addon_m,
        monthly_sum: sum_m,
        total_usd: tot,
    }
}

// Events emitted by SettingsSubscriptionScreen (all 8 Rust variants).
enum SettingsSubscriptionEvent {
    Navigate { label: u8[..64] },
    IntervalChanged { interval: BillingInterval },
    PlanChanged { plan: SubscriptionPlan, interval: BillingInterval },
    AddonChanged { tier: WorkflowAddonTier },
    AddressUpdated { address: BillingAddress },
    PaymentMethodUpdated { card: PaymentCard },
    InvoiceAction { reference: u8[..64] },
    SubscriptionCanceled { canceled: bool },
}

// KUI Pro `Settings / Billing` screen (`settings-subscription`).
struct SettingsSubscriptionScreen {
    id_str: const u8[:] = "settings-subscription",
    shell: kui::AppShell = kui::AppShell {
        id_str: "settings-subscription-shell",
        preset: kui::AppShellPreset.Settings,
        active_nav: 8,
        back_label: "Settings",
        side_cards: false,
        has_work_area: false,
        panel_open: false,
        ..
    },
    workspace: u8[..128] = [],
    user_name: u8[..128] = [],
    user_email: u8[..128] = [],
    standalone: bool = false,
    loading: bool = false,
    empty: bool = false,
    plan: SubscriptionPlan = SubscriptionPlan.Pro,
    interval: BillingInterval = BillingInterval.Monthly,
    addon_active: bool = false,
    addon_choice: WorkflowAddonTier = WorkflowAddonTier.Runs40k,
    addon_menu_open: bool = false,
    usage: SubscriptionUsage = SubscriptionUsage {},
    address: BillingAddress = BillingAddress {},
    card: PaymentCard = PaymentCard {},
    invoices: BillingInvoice[..16] = [],
    bill_details_open: bool = false,
    compare_open: bool = false,
    editing_address: bool = false,
    adding_card: bool = false,
    cancel_confirm_open: bool = false,
    canceled: bool = false,
    // Persistent KUI Editors (draft buffers separate from committed address & card)
    addr_email_ed: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Single, .. },
    addr_company_ed: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Single, .. },
    addr_line_ed: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Single, .. },
    addr_vat_ed: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Single, .. },
    card_last4_ed: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Single, .. },
    card_exp_ed: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Single, .. },
    // Auto-dismissing bottom-right toast state
    toast_msg: u8[..128] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    started_at: f64 = -1.0,
    page_width: f32 = 960.0,
    last_vp_w: f32 = 0.0,
    events: SettingsSubscriptionEvent[..16] = [],
}

fn sync_address_editors(s: SettingsSubscriptionScreen&) {
    kui::set_text(s.addr_email_ed, s.address.email);
    kui::set_text(s.addr_company_ed, s.address.company);
    kui::set_text(s.addr_line_ed, s.address.address);
    if s.address.has_vat {
        kui::set_text(s.addr_vat_ed, s.address.vat_number);
    } else {
        kui::set_text(s.addr_vat_ed, "");
    }
}

fn init_editors(s: SettingsSubscriptionScreen&, base: u64) {
    s.addr_email_ed = kui::Editor { id: key(base, "addr-email-ed"), mode: kui::InputMode.Single, .. };
    s.addr_company_ed = kui::Editor { id: key(base, "addr-company-ed"), mode: kui::InputMode.Single, .. };
    s.addr_line_ed = kui::Editor { id: key(base, "addr-line-ed"), mode: kui::InputMode.Single, .. };
    s.addr_vat_ed = kui::Editor { id: key(base, "addr-vat-ed"), mode: kui::InputMode.Single, .. };
    s.card_last4_ed = kui::Editor { id: key(base, "card-last4-ed"), mode: kui::InputMode.Single, .. };
    s.card_exp_ed = kui::Editor { id: key(base, "card-exp-ed"), mode: kui::InputMode.Single, .. };
    sync_address_editors(s);
    kui::set_text(s.card_last4_ed, "");
    kui::set_text(s.card_exp_ed, "");
}

fn init_screen(s: SettingsSubscriptionScreen&, id: const u8[:]) {
    let base = kui_ui::eid_hash(id);
    s.id_str = id;
    s.shell = kui::app_shell_with_active(
        kui::app_shell_with_preset(
            kui::app_shell_new("settings-subscription-shell", kui::AppShellLayout.Inset),
            kui::AppShellPreset.Settings,
        ),
        8,
    );
    s.workspace = buf128("Acme");
    s.user_name = buf128("Alex Morgan");
    s.user_email = buf128("alex@acme.ai");
    s.standalone = false;
    s.loading = false;
    s.empty = false;
    s.plan = SubscriptionPlan.Pro;
    s.interval = BillingInterval.Monthly;
    s.addon_active = false;
    s.addon_choice = WorkflowAddonTier.Runs40k;
    s.addon_menu_open = false;
    s.usage = usage_default();
    s.address = billing_address_default();
    s.card = payment_card_default();
    s.invoices = default_billing_invoices();
    s.bill_details_open = false;
    s.compare_open = false;
    s.editing_address = false;
    s.adding_card = false;
    s.cancel_confirm_open = false;
    s.canceled = false;
    s.toast_msg.resize(0);
    s.toast_timer = kui::ProToastTimer {};
    s.started_at = -1.0;
    s.page_width = 960.0;
    s.last_vp_w = 0.0;
    s.events.resize(0);
    init_editors(s, base);
}

fn new(id: const u8[:] = "settings-subscription") -> SettingsSubscriptionScreen {
    var s = SettingsSubscriptionScreen {};
    init_screen(s, id);
    s
}

// --- Builders & Runtime Mutators (1:1 Rust Parity) ---

fn standalone(s: SettingsSubscriptionScreen) -> SettingsSubscriptionScreen {
    var out = s;
    out.standalone = true;
    out
}

fn with_standalone(s: SettingsSubscriptionScreen, value: bool) -> SettingsSubscriptionScreen {
    var out = s;
    out.standalone = value;
    out
}

fn with_workspace(s: SettingsSubscriptionScreen, workspace: const u8[:]) -> SettingsSubscriptionScreen {
    var out = s;
    out.workspace = buf128(workspace);
    out
}

fn with_user(s: SettingsSubscriptionScreen, name: const u8[:], email: const u8[:]) -> SettingsSubscriptionScreen {
    var out = s;
    out.user_name = buf128(name);
    out.user_email = buf128(email);
    out
}

fn with_plan(s: SettingsSubscriptionScreen, plan: SubscriptionPlan) -> SettingsSubscriptionScreen {
    var out = s;
    out.plan = plan;
    out
}

fn with_interval(s: SettingsSubscriptionScreen, interval: BillingInterval) -> SettingsSubscriptionScreen {
    var out = s;
    out.interval = interval;
    out
}

fn with_usage(s: SettingsSubscriptionScreen, usage: SubscriptionUsage) -> SettingsSubscriptionScreen {
    var out = s;
    out.usage = usage;
    out
}

fn with_invoices(s: SettingsSubscriptionScreen, invoices: const BillingInvoice[:]) -> SettingsSubscriptionScreen {
    var out = s;
    out.invoices.resize(0);
    let n = min(invoices.len, 16);
    for i in 0..n {
        out.invoices.push(invoices[i]);
    }
    out
}

fn with_address(s: SettingsSubscriptionScreen, addr: BillingAddress) -> SettingsSubscriptionScreen {
    var out = s;
    out.address = addr;
    sync_address_editors(out);
    out
}

fn with_card(s: SettingsSubscriptionScreen, card: PaymentCard) -> SettingsSubscriptionScreen {
    var out = s;
    out.card = card;
    out
}

fn with_loading(s: SettingsSubscriptionScreen, loading: bool) -> SettingsSubscriptionScreen {
    var out = s;
    out.loading = loading;
    out
}

fn set_loading(s: SettingsSubscriptionScreen&, loading: bool) {
    s.loading = loading;
}

fn is_loading(s: const SettingsSubscriptionScreen&) -> bool {
    s.loading
}

fn with_empty(s: SettingsSubscriptionScreen, empty: bool) -> SettingsSubscriptionScreen {
    var out = s;
    out.empty = empty;
    out
}

fn set_empty(s: SettingsSubscriptionScreen&, empty: bool) {
    s.empty = empty;
}

fn is_empty(s: const SettingsSubscriptionScreen&) -> bool {
    s.empty
}

fn active_addon(s: const SettingsSubscriptionScreen&) -> WorkflowAddonTier {
    if s.addon_active { return s.addon_choice; }
    WorkflowAddonTier.StarterIncluded
}

fn emit(s: SettingsSubscriptionScreen&, ev: SettingsSubscriptionEvent) {
    if s.events.len >= 16 {
        for i in 1..s.events.len {
            s.events[i - 1] = s.events[i];
        }
        s.events[s.events.len - 1] = ev;
        return;
    }
    s.events.push(ev);
}

fn events(s: const SettingsSubscriptionScreen&) -> const SettingsSubscriptionEvent[:] {
    s.events
}

fn clear_events(s: SettingsSubscriptionScreen&) {
    s.events.resize(0);
}

fn show_toast(s: SettingsSubscriptionScreen&, msg: const u8[:]) {
    s.toast_msg = buf128(msg);
    s.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

fn ensure_editors(s: SettingsSubscriptionScreen&, base: u64) {
    let expected = key(base, "addr-email-ed");
    if s.addr_email_ed.id != expected {
        init_editors(s, base);
    }
}

fn clear_editor_focus(s: const SettingsSubscriptionScreen&, ui: kui_ui::Ui&) {
    if ui.is_focused(s.addr_email_ed.id)
        || ui.is_focused(s.addr_company_ed.id)
        || ui.is_focused(s.addr_line_ed.id)
        || ui.is_focused(s.addr_vat_ed.id)
        || ui.is_focused(s.card_last4_ed.id)
        || ui.is_focused(s.card_exp_ed.id)
    {
        ui.clear_focus();
    }
}

fn commit_address(s: SettingsSubscriptionScreen&) {
    let ev_email = trim_slice(s.addr_email_ed.value);
    if ev_email.len > 0 {
        s.address.email = buf256(ev_email);
    }
    let ev_company = trim_slice(s.addr_company_ed.value);
    if ev_company.len > 0 {
        s.address.company = buf256(ev_company);
    }
    let ev_line = trim_slice(s.addr_line_ed.value);
    if ev_line.len > 0 {
        s.address.address = buf256(ev_line);
    }
    let ev_vat = trim_slice(s.addr_vat_ed.value);
    if ev_vat.len > 0 {
        s.address.has_vat = true;
        s.address.vat_number = buf256(ev_vat);
    } else {
        s.address.has_vat = false;
        s.address.vat_number.resize(0);
    }
    sync_address_editors(s);
    s.editing_address = false;
    s.emit(SettingsSubscriptionEvent.AddressUpdated { address: s.address });
    s.show_toast("Saved billing address");
}

fn cancel_address_edit(s: SettingsSubscriptionScreen&) {
    s.editing_address = false;
    sync_address_editors(s);
}

fn commit_card(s: SettingsSubscriptionScreen&) {
    let digits = extract_card_last4(s.card_last4_ed.value);
    if digits.len == 4 {
        s.card.last4 = digits;
    }
    let exp = trim_slice(s.card_exp_ed.value);
    if exp.len > 0 {
        s.card.expires = buf32(exp);
    }
    kui::set_text(s.card_last4_ed, "");
    kui::set_text(s.card_exp_ed, "");
    s.adding_card = false;
    s.emit(SettingsSubscriptionEvent.PaymentMethodUpdated { card: s.card });
    s.show_toast("Updated default payment card");
}

// --- Frame Input Processing ---

fn update(s: SettingsSubscriptionScreen&, ui: kui_ui::Ui&, base: u64) {
    s.ensure_editors(base);
    if s.started_at < 0.0 {
        s.started_at = kui_ui::now_secs();
    }

    let shell_overlay_open = !s.standalone && (
        s.shell.cmd_open
        || s.shell.ws_menu_open
        || s.shell.user_menu_open
        || s.shell.mobile_side_open
    );

    // Header "Open docs" works even while loading
    if ui.was_clicked(key(base, "btn-open-docs")) {
        s.show_toast("Opened billing & seat proration guide");
    }

    if s.loading {
        return;
    }

    // Outer box clicks focus embedded persistent editors
    if s.editing_address {
        if ui.was_clicked(key(base, "addr-email-box")) { ui.set_focus(s.addr_email_ed.id, false); }
        if ui.was_clicked(key(base, "addr-company-box")) { ui.set_focus(s.addr_company_ed.id, false); }
        if ui.was_clicked(key(base, "addr-line-box")) { ui.set_focus(s.addr_line_ed.id, false); }
        if ui.was_clicked(key(base, "addr-vat-box")) { ui.set_focus(s.addr_vat_ed.id, false); }

        let _ = kui::edit_input(s.addr_email_ed, ui);
        let _ = kui::edit_input(s.addr_company_ed, ui);
        let _ = kui::edit_input(s.addr_line_ed, ui);
        let _ = kui::edit_input(s.addr_vat_ed, ui);
    }

    if s.adding_card {
        if ui.was_clicked(key(base, "card-last4-box")) { ui.set_focus(s.card_last4_ed.id, false); }
        if ui.was_clicked(key(base, "card-exp-box")) { ui.set_focus(s.card_exp_ed.id, false); }

        let _ = kui::edit_input(s.card_last4_ed, ui);
        let _ = kui::edit_input(s.card_exp_ed, ui);
    }

    // Overview interactions
    if ui.was_clicked(key(base, "btn-explore-plans")) {
        s.compare_open = !s.compare_open;
    }
    if ui.was_clicked(key(base, "btn-bill-details")) {
        s.bill_details_open = !s.bill_details_open;
    }
    if ui.was_clicked(key(base, "btn-add-seats")) {
        s.emit(SettingsSubscriptionEvent.Navigate { label: buf64("Members") });
    }

    // Capsule interval toggle
    if ui.was_clicked(key(base, "period-monthly")) {
        s.interval = BillingInterval.Monthly;
        s.emit(SettingsSubscriptionEvent.IntervalChanged { interval: BillingInterval.Monthly });
    }
    if ui.was_clicked(key(base, "period-annual")) {
        s.interval = BillingInterval.Annual;
        s.emit(SettingsSubscriptionEvent.IntervalChanged { interval: BillingInterval.Annual });
    }

    // Plan tray interactions
    if ui.was_clicked(key(base, "btn-manage-members")) {
        s.emit(SettingsSubscriptionEvent.Navigate { label: buf64("Members") });
    }
    if ui.was_clicked(key(base, "btn-upgrade-team")) {
        s.plan = SubscriptionPlan.Team;
        s.emit(SettingsSubscriptionEvent.PlanChanged { plan: SubscriptionPlan.Team, interval: s.interval });
        s.show_toast("Switched workspace to Team plan");
    }
    if ui.was_clicked(key(base, "btn-upgrade-business")) {
        s.plan = SubscriptionPlan.Business;
        s.emit(SettingsSubscriptionEvent.PlanChanged { plan: SubscriptionPlan.Business, interval: s.interval });
        s.show_toast("Upgraded workspace to Business plan");
    }
    if ui.was_clicked(key(base, "link-byok-pricing")) {
        s.emit(SettingsSubscriptionEvent.Navigate { label: buf64("Models") });
    }
    if ui.was_clicked(key(base, "btn-contact-sales")) {
        s.show_toast("Requested Enterprise consultation");
    }
    if ui.was_clicked(key(base, "btn-compare-plans")) {
        s.compare_open = !s.compare_open;
    }

    // Workflows add-on interactions
    if ui.was_clicked(key(base, "btn-manage-workflows")) {
        s.emit(SettingsSubscriptionEvent.Navigate { label: buf64("Workflows") });
    }
    if ui.was_clicked(key(base, "btn-addon-starter")) {
        s.addon_active = false;
        s.emit(SettingsSubscriptionEvent.AddonChanged { tier: WorkflowAddonTier.StarterIncluded });
        s.show_toast("Switched Workflows add-on to Starter");
    }
    if ui.was_clicked(key(base, "btn-workflow-runs-tier")) {
        s.addon_menu_open = !s.addon_menu_open;
    }
    for ti in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(base, 120 + ti)) {
            let chosen = PAID_TIERS[ti];
            s.addon_choice = chosen;
            s.addon_menu_open = false;
            if s.addon_active {
                s.emit(SettingsSubscriptionEvent.AddonChanged { tier: chosen });
            }
        }
    }
    if ui.was_clicked(key(base, "btn-addon-upgrade")) {
        s.addon_active = true;
        s.emit(SettingsSubscriptionEvent.AddonChanged { tier: s.addon_choice });
        s.show_toast("Enabled Workflows Business add-on");
    }

    // Billing details: Address & Payment
    if ui.was_clicked(key(base, "btn-edit-address")) {
        if s.editing_address {
            s.cancel_address_edit();
            s.clear_editor_focus(ui);
        } else {
            sync_address_editors(s);
            s.editing_address = true;
        }
    }
    if ui.was_clicked(key(base, "addr-cancel")) {
        s.cancel_address_edit();
        s.clear_editor_focus(ui);
    }
    if ui.was_clicked(key(base, "addr-save")) {
        s.commit_address();
        s.clear_editor_focus(ui);
    }

    if ui.was_clicked(key(base, "btn-add-payment")) {
        s.adding_card = !s.adding_card;
        if !s.adding_card {
            s.clear_editor_focus(ui);
        }
    }
    if ui.was_clicked(key(base, "card-cancel")) {
        s.adding_card = false;
        s.clear_editor_focus(ui);
    }
    if ui.was_clicked(key(base, "card-save")) {
        s.commit_card();
        s.clear_editor_focus(ui);
    }

    // History interactions (empty CTA, upcoming eye preview, dynamic paid downloads)
    if ui.was_clicked(key(base, "empty-preview-bill")) {
        s.bill_details_open = true;
        s.emit(SettingsSubscriptionEvent.InvoiceAction { reference: buf64("Upcoming") });
        s.show_toast("Opened upcoming bill breakdown");
    }
    if ui.was_clicked(key(base, "inv-preview-upcoming")) {
        s.bill_details_open = true;
        s.emit(SettingsSubscriptionEvent.InvoiceAction { reference: buf64("Upcoming") });
        s.show_toast("Previewing Dec 6, 2026 bill");
    }
    for ii in 0..s.invoices.len {
        if ui.was_clicked(kui_ui::eid_index(base, 400 + ii)) {
            let inv_ref = s.invoices[ii].reference;
            s.emit(SettingsSubscriptionEvent.InvoiceAction { reference: inv_ref });
            s.show_toast(str("Downloaded ", inv_ref, ".pdf"));
        }
    }

    // Cancel / Confirm / Resume flow
    if ui.was_clicked(key(base, "btn-cancel-sub")) {
        s.cancel_confirm_open = true;
    }
    if ui.was_clicked(key(base, "cancel-keep")) {
        s.cancel_confirm_open = false;
    }
    if ui.was_clicked(key(base, "cancel-confirm")) {
        s.canceled = true;
        s.cancel_confirm_open = false;
        s.emit(SettingsSubscriptionEvent.SubscriptionCanceled { canceled: true });
        s.show_toast("Subscription will end on Dec 6, 2026");
    }
    if ui.was_clicked(key(base, "btn-resume-sub")) {
        s.canceled = false;
        s.emit(SettingsSubscriptionEvent.SubscriptionCanceled { canceled: false });
        s.show_toast("Resumed automatic renewal");
    }

    // Keyboard shortcut: Escape dismisses all open drawers/menus/forms (1:1 Rust handle_key)
    if !shell_overlay_open {
        var esc = false;
        for ev in ui.events {
            if ev.kind == kui_ui::UiEventKind.KeyDown && ui.event_key_name(ev) == "Escape" {
                esc = true;
            }
        }
        if esc && (
            s.addon_menu_open
            || s.compare_open
            || s.editing_address
            || s.adding_card
            || s.cancel_confirm_open
        ) {
            if s.editing_address {
                sync_address_editors(s);
            }
            s.addon_menu_open = false;
            s.compare_open = false;
            s.editing_address = false;
            s.adding_card = false;
            s.cancel_confirm_open = false;
            s.clear_editor_focus(ui);
        }
    }
}

// --- Shared Button, Icon Button & Row Helpers ---

fn sub_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    label: const u8[:],
    has_icon: bool,
    icon: kui::ProIcon,
    style_kind: kui::ProBtnStyle,
    small: bool,
    full_width: bool,
) -> kui_ui::El {
    let p = kui::pro_palette();
    let height_px: f32 = if small { 28.0 } else { 32.0 };
    let pad_x: f32 = if small { 9.0 } else { 12.0 };
    let fs: f32 = if small { 12.5 } else { 13.0 };
    let isz: f32 = if small { 13.0 } else { 14.0 };
    let bg_c = match style_kind {
        Primary => p.primary,
        Secondary => p.card,
        Ghost => kgpui::transparent_black(),
        Danger => p.red_soft,
        Subtle => p.subtle,
    };
    let hov_c = match style_kind {
        Primary => kui::pro_mix_color(p.primary, p.on_primary, 0.12),
        Secondary => p.chip_hover,
        Ghost => p.hover,
        Danger => p.red.opacity(0.22),
        Subtle => p.hover,
    };
    let fg_c = match style_kind {
        Primary => p.on_primary,
        Danger => p.red_ink,
        Ghost => p.text,
        _ => p.ink,
    };
    let bc = match style_kind {
        Primary => kgpui::transparent_black(),
        Ghost => kgpui::transparent_black(),
        Danger => p.red.opacity(0.28),
        _ => p.line_strong,
    };
    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(0)
        .h(height_px)
        .px_pad(pad_x)
        .flex_row()
        .items_center()
        .justify_center()
        .gap(5.0)
        .rounded(7.0)
        .bg(bg_c)
        .hover_bg(hov_c)
        .cursor_pointer()
        .focus_ring(p.focus);
    if full_width {
        btn = btn.w_full();
    } else {
        btn = btn.flex_none();
    }
    if bc.a > 0.001 {
        btn = btn.border_1().border_color(bc);
    }
    if has_icon {
        btn = btn.child(kui::pro_icon(ui, icon, isz, fg_c));
    }
    btn.child(kui_ui::text_el(ui, label).text_size(fs).font_medium().text_color(fg_c).whitespace_nowrap())
}

fn sub_icon_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    icon: kui::ProIcon,
    size_px: f32,
    active: bool,
) -> kui_ui::El {
    let p = kui::pro_palette();
    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .tab_index(0)
        .size(size_px)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .rounded(7.0)
        .bg(if active { p.select } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui::pro_icon(ui, icon, max(13.0, size_px * 0.52), if active { p.ink } else { p.muted }))
}

fn render_plan_bullet(
    ui: kui_ui::Ui&,
    limited: bool,
    prefix: const u8[:],
    body: const u8[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    var txt_row = kui_ui::div(ui).flex_1().min_w_0().flex_row().flex_wrap().gap(4.0);
    if prefix.len > 0 {
        txt_row = txt_row.child(
            kui_ui::text_el(ui, prefix)
                .text_size(13.0)
                .line_height(19.0)
                .font_medium()
                .text_color(p.ink)
        );
    }
    txt_row = txt_row.child(
        kui_ui::text_el(ui, body)
            .text_size(13.0)
            .line_height(19.0)
            .text_color(p.text)
    );
    kui_ui::div(ui)
        .flex_row()
        .items_start()
        .gap(9.0)
        .child(
            kui_ui::div(ui)
                .mt(1.5)
                .size(16.0)
                .flex_none()
                .rounded_full()
                .bg(p.chip)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(
                    ui,
                    if limited { kui::ProIcon.Minus } else { kui::ProIcon.Check },
                    10.5,
                    if limited { p.muted } else { p.ink },
                ))
        )
        .child(txt_row)
}

fn render_meter_card(
    ui: kui_ui::Ui&,
    bar_eid: u64,
    lead: kui_ui::El,
    title: const u8[:],
    has_trailing: bool,
    trailing_push_right: bool,
    trailing: kui_ui::El,
    used: const u8[:],
    cap: const u8[:],
    ratio: f32,
    p: kui::ProPalette,
    full_width: bool = false,
) -> kui_ui::El {
    let clamped = kui_ui::clamp01(ratio);
    let fill = if clamped >= 0.85 { kui_ui::rgb(0xe8740e) } else { p.blue };
    var head = kui_ui::div(ui)
        .h(24.0)
        .w_full()
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(lead)
        .child(kui_ui::text_el(ui, title).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap());
    if has_trailing {
        if trailing_push_right {
            head = head.child(kui_ui::div(ui).flex_1());
        }
        head = head.child(trailing);
    }
    var card = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(bar_eid, "card"))
        .min_w_0()
        .flex_col()
        .gap(7.0);
    card = if full_width { card.w_full() } else { card.flex_1() };
    card
        .child(head)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(4.0)
                .child(kui_ui::text_el(ui, used).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
                .child(kui_ui::text_el(ui, str("/ ", cap)).text_size(12.5).text_color(p.muted).whitespace_nowrap())
        )
        .child(kui::pro_spring_bar_keyed(ui, bar_eid, clamped, fill, p.chip, 4.0, 2.0))
}

fn render_addon_tier_option(
    ui: kui_ui::Ui&,
    opt_eid: u64,
    tier: WorkflowAddonTier,
    interval: BillingInterval,
    picked: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let price_str = str("$", format_thousands(monthly_price(tier, interval)), "/mo");
    kui_ui::div(ui)
        .id_u64(opt_eid)
        .role(kgpui::Role.MenuItem)
        .aria_label(picker_label(tier))
        .tab_index(0)
        .selected(picked)
        .h(28.0)
        .px_pad(8.0)
        .rounded(6.0)
        .bg(if picked { p.select } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .cursor_pointer()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(kui_ui::text_el(ui, picker_label(tier)).text_size(12.5).text_color(p.ink).truncate())
        .child(kui_ui::text_el(ui, price_str).text_size(12.5).text_color(p.muted).whitespace_nowrap())
}

fn render_compare_row(
    ui: kui_ui::Ui&,
    feat: const u8[:],
    c1: const u8[:],
    c2: const u8[:],
    c3: const u8[:],
    c4: const u8[:],
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let cw: f32 = if narrow { 46.0 } else { 76.0 };
    let bw: f32 = if narrow { 62.0 } else { 92.0 };
    let fs: f32 = if narrow { 11.0 } else { 12.5 };
    kui_ui::div(ui)
        .w_full()
        .min_h(38.0)
        .px_pad(if narrow { 10.0 } else { 16.0 })
        .border_t_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(if narrow { 4.0 } else { 8.0 })
        .child(kui_ui::text_el(ui, feat).flex_1().min_w_0().text_size(fs).text_color(p.muted).truncate())
        .child(kui_ui::text_el(ui, c1).w(cw).flex_none().text_size(fs).text_color(p.text).whitespace_nowrap())
        .child(kui_ui::text_el(ui, c2).w(cw).flex_none().text_size(fs).text_color(p.text).whitespace_nowrap())
        .child(kui_ui::text_el(ui, c3).w(cw).flex_none().text_size(fs).text_color(p.text).whitespace_nowrap())
        .child(kui_ui::text_el(ui, c4).w(bw).flex_none().text_size(fs).text_color(p.ink).whitespace_nowrap())
}

fn render_fact_row(
    ui: kui_ui::Ui&,
    label: const u8[:],
    val: const u8[:],
    is_empty: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_start()
        .gap(12.0)
        .child(kui_ui::text_el(ui, label).w(96.0).flex_none().text_size(13.0).text_color(p.muted))
        .child(kui_ui::text_el(ui, val).flex_1().min_w_0().text_size(13.0).text_color(if is_empty { p.faint } else { p.ink }))
}

fn render_field_box(
    ui: kui_ui::Ui&,
    box_eid: u64,
    ed: const kui::Editor&,
    placeholder: const u8[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    let focused = ui.is_focused(ed.id);
    kui_ui::div(ui)
        .id_u64(box_eid)
        .w_full()
        .h(30.0)
        .px_pad(9.0)
        .rounded(6.0)
        .bg(p.subtle)
        .border_1()
        .border_color(if focused { p.focus } else { p.line_strong })
        .flex_row()
        .items_center()
        .child(kui::input_line(
            ui,
            ed,
            placeholder,
            13.0,
            28.0,
            p.ink,
            p.muted,
            p.accent_soft,
        ))
}

fn render_invoice_row(
    ui: kui_ui::Ui&,
    dl_eid: u64,
    inv: const BillingInvoice&,
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let amt_w: f32 = if narrow { 80.0 } else { 140.0 };
    let act_w: f32 = if narrow { 92.0 } else { 116.0 };
    let amt_str = str("$", format_thousands(inv.total_usd));
    let dl_aria = str("Download ", inv.reference);
    var row = kui_ui::div(ui)
        .w_full()
        .min_h(48.0)
        .pl(if narrow { 14.0 } else { 18.0 })
        .pr(10.0)
        .border_t_1()
        .border_color(p.line)
        .hover_bg(p.hover)
        .flex_row()
        .items_center()
        .gap(12.0)
        .child(kui_ui::text_el(ui, inv.reference).flex_1().min_w_0().text_size(13.0).text_color(p.ink).truncate())
        .child(kui_ui::text_el(ui, amt_str).w(amt_w).flex_none().text_size(13.0).text_color(p.ink).whitespace_nowrap());
    if !narrow {
        row = row.child(kui_ui::text_el(ui, inv.date).w(140.0).flex_none().text_size(13.0).text_color(p.ink).whitespace_nowrap());
    }
    row.child(
        kui_ui::div(ui)
            .w(act_w)
            .flex_none()
            .flex_row()
            .items_center()
            .justify_end()
            .gap(6.0)
            .child(kui::pro_badge(ui, kui::tr(ui, "Paid", "已支付"), kui::ProTone.Green, false))
            .child(sub_icon_btn(ui, dl_eid, dl_aria, kui::ProIcon.Download, 28.0, false))
    )
}

// --- Loading Skeleton Sub-Builders (Extracted Outside Loops) ---

fn render_skel_meter(ui: kui_ui::Ui&, phase: f32, idx: i64, full_width: bool = false) -> kui_ui::El {
    let off = idx * 0.06;
    var el = kui_ui::div(ui)
        .min_w_0()
        .flex_col()
        .gap(8.0);
    el = if full_width { el.w_full() } else { el.flex_1() };
    el
        .child(kui::pro_skeleton_bar_shimmer(ui, 80.0, 13.0, 4.0, phase + off))
        .child(kui::pro_skeleton_bar_shimmer(ui, 96.0, 11.0, 4.0, phase + off + 0.04))
        .child(kui::pro_skeleton_bar_shimmer(ui, 110.0, 4.0, 2.0, phase + off + 0.08).w_full())
}

fn render_skel_plan_card(ui: kui_ui::Ui&, phase: f32, idx: i64, p: kui::ProPalette) -> kui_ui::El {
    let off = 0.12 + idx * 0.08;
    kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .p(20.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(12.0)
        .child(kui::pro_skeleton_bar_shimmer(ui, 110.0, 18.0, 4.0, phase + off))
        .child(kui::pro_skeleton_bar_shimmer(ui, 72.0, 28.0, 5.0, phase + off + 0.04))
        .child(kui::pro_skeleton_bar_shimmer(ui, 190.0, 12.0, 4.0, phase + off + 0.08))
        .child(kui::pro_skeleton_bar_shimmer(ui, 170.0, 12.0, 4.0, phase + off + 0.12))
        .child(kui::pro_skeleton_bar_shimmer(ui, 180.0, 30.0, 7.0, phase + off + 0.16).w_full())
}

fn render_skel_invoice_row(ui: kui_ui::Ui&, phase: f32, idx: i64, p: kui::ProPalette) -> kui_ui::El {
    let off = 0.24 + idx * 0.05;
    var row = kui_ui::div(ui)
        .w_full()
        .h(48.0)
        .px_pad(18.0)
        .flex_row()
        .items_center()
        .justify_between()
        .child(kui::pro_skeleton_bar_shimmer(ui, 130.0, 13.0, 4.0, phase + off))
        .child(kui::pro_skeleton_bar_shimmer(ui, 64.0, 18.0, 5.0, phase + off + 0.04));
    if idx > 0 {
        row = row.border_t_1().border_color(p.line);
    }
    row
}

fn render_loading_skeleton(
    ui: kui_ui::Ui&,
    base: u64,
    narrow: bool,
    compact: bool,
    phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let meter_row = if compact {
        kui_ui::div(ui).w_full().flex_col().gap(14.0)
            .child(render_skel_meter(ui, phase, 0, true))
            .child(render_skel_meter(ui, phase, 1, true))
            .child(render_skel_meter(ui, phase, 2, true))
            .child(render_skel_meter(ui, phase, 3, true))
    } else if narrow {
        kui_ui::div(ui).w_full().flex_col().gap(14.0)
            .child(kui_ui::div(ui).w_full().flex_row().gap(16.0).child(render_skel_meter(ui, phase, 0)).child(render_skel_meter(ui, phase, 1)))
            .child(kui_ui::div(ui).w_full().flex_row().gap(16.0).child(render_skel_meter(ui, phase, 2)).child(render_skel_meter(ui, phase, 3)))
    } else {
        kui_ui::div(ui).w_full().flex_row().gap(16.0)
            .child(render_skel_meter(ui, phase, 0))
            .child(render_skel_meter(ui, phase, 1))
            .child(render_skel_meter(ui, phase, 2))
            .child(render_skel_meter(ui, phase, 3))
    };

    var cards_row = kui_ui::div(ui).w_full().gap(12.0);
    cards_row = if narrow { cards_row.flex_col() } else { cards_row.flex_row() };
    for ci in 0..2 {
        cards_row = cards_row.child(render_skel_plan_card(ui, phase, ci, p));
    }

    var hist_skel = kui_ui::div(ui)
        .w_full()
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col();
    for ri in 0..4 {
        hist_skel = hist_skel.child(render_skel_invoice_row(ui, phase, ri, p));
    }

    let top_left_w: f32 = if narrow { 150.0 } else { 220.0 };
    let top_right_w: f32 = if narrow { 84.0 } else { 120.0 };

    kui_ui::div(ui)
        .id_u64(key(base, "loading-skeleton"))
        .w_full()
        .mt(28.0)
        .flex_col()
        .gap(24.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .p(20.0)
                .rounded(14.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .flex_col()
                .gap(18.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(12.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, top_left_w, 36.0, 8.0, phase))
                        .child(kui::pro_skeleton_bar_shimmer(ui, top_right_w, 32.0, 8.0, phase + 0.08))
                )
                .child(meter_row)
        )
        .child(cards_row)
        .child(hist_skel)
}

// --- Main Content Section Renderers (1:1 Rust Parity) ---

fn render_overview_section(
    s: const SettingsSubscriptionScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    narrow: bool,
    compact: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let frame_tint = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.03) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.022) };
    let bill = upcoming_bill_breakdown(s.usage.seats_used, s.plan, s.interval, s.active_addon());
    let billed_cadence = match s.interval {
        Monthly => kui::tr(ui, "billed monthly", "按月计费"),
        Annual => kui::tr(ui, "billed annually (−20%)", "按年计费 (−20%)"),
    };

    var plan_title_row = kui_ui::div(ui)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(8.0)
        .child(
            kui_ui::text_el(ui, str(plan_name(ui, s.plan), " ", kui::tr(ui, "plan", "方案")))
                .text_size(15.0)
                .line_height(22.0)
                .font_medium()
                .text_color(p.strong)
        );
    if s.canceled {
        plan_title_row = plan_title_row.child(kui::pro_badge(
            ui,
            kui::tr(ui, "Cancels Dec 6", "12月6日到期"),
            kui::ProTone.Amber,
            false,
        ));
    }

    var left_card = kui_ui::div(ui)
        .id_u64(key(base, "overview-left"))
        .flex_1()
        .min_w_0()
        .p(20.0)
        .bg(p.card)
        .flex_col()
        .justify_between()
        .gap(20.0);
    if narrow {
        left_card = left_card.rounded_tl(11.0).rounded_tr(11.0);
    } else {
        left_card = left_card.rounded_tl(11.0).rounded_bl(11.0);
    }
    left_card = left_card
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(12.0)
                .child(
                    kui_ui::div(ui)
                        .size(38.0)
                        .flex_none()
                        .rounded(10.0)
                        .bg(p.accent_soft)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 18.0, p.blue))
                )
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .gap(2.0)
                        .child(plan_title_row)
                        .child(
                            kui_ui::text_el(
                                ui,
                                str("$", bill.unit_price, " ", kui::tr(ui, "per member / month", "每位成员 / 月"), ", ", billed_cadence),
                            )
                            .text_size(13.0)
                            .text_color(p.muted)
                        )
                )
        )
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .child(sub_btn(
                    ui,
                    key(base, "btn-explore-plans"),
                    kui::tr(ui, "Explore plans", "查看所有方案"),
                    false,
                    kui::ProIcon.Sparkles,
                    kui::ProBtnStyle.Primary,
                    true,
                    false,
                ))
        );

    let details_eid = key(base, "btn-bill-details");
    let details_hov = ui.is_hovered(details_eid);
    let shown_total = if s.canceled { 0 } else { bill.total_usd };

    var right_card = kui_ui::div(ui)
        .id_u64(key(base, "overview-right"))
        .flex_1()
        .min_w_0()
        .p(20.0)
        .bg(p.card)
        .flex_col();
    if narrow {
        right_card = right_card.rounded_bl(11.0).rounded_br(11.0).border_t_1().border_color(p.line);
    } else {
        right_card = right_card.rounded_tr(11.0).rounded_br(11.0).border_l_1().border_color(p.line);
    }
    right_card = right_card
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Upcoming bill", "下期账单")).text_size(14.0).font_medium().text_color(p.strong))
                .child(kui_ui::svg_el(ui, SVG_INFO_CIRCLE, 14.0, 24.0, p.faint))
        )
        .child(
            kui_ui::text_el(
                ui,
                if s.canceled {
                    kui::tr(ui, "No renewal — active through Dec 6, 2026", "已取消自动续费，有效期至 2026 年 12 月 6 日")
                } else {
                    kui::tr(ui, "Renews on Dec 6, 2026", "将于 2026 年 12 月 6 日续费")
                },
            )
            .mt(2.0)
            .text_size(13.0)
            .text_color(p.muted)
        )
        .child(
            kui_ui::div(ui)
                .mt(18.0)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .child(
                    kui_ui::div(ui)
                        .id_u64(details_eid)
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Show details", "账单明细"))
                        .tab_index(0)
                        .h(26.0)
                        .flex_row()
                        .items_center()
                        .gap(4.0)
                        .cursor_pointer()
                        .focus_ring(p.focus)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Show details", "账单明细")).text_size(13.0).text_color(if details_hov { p.ink } else { p.text }))
                        .child(kui::pro_icon(
                            ui,
                            if s.bill_details_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown },
                            13.0,
                            p.faint,
                        ))
                )
                .child(
                    kui_ui::text_el(ui, str("$", format_thousands(shown_total)))
                        .text_size(22.0)
                        .line_height(28.0)
                        .font_medium()
                        .text_color(p.strong)
                )
        );

    // Fold #1: Bill details breakdown
    let bill_amt = kui::pro_phase(ui, key(base, "bill-details-fold-phase"), s.bill_details_open, 0.22, 0.16);
    if bill_amt > 0.001 {
        let bill_details_el = kui_ui::div(ui)
            .w_full()
            .pt(12.0)
            .flex_col()
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .pt(12.0)
                    .border_t_1()
                    .border_color(p.line)
                    .flex_col()
                    .gap(6.0)
                    .child(
                        kui_ui::div(ui)
                            .w_full()
                            .flex_row()
                            .items_center()
                            .justify_between()
                            .gap(8.0)
                            .child(
                                kui_ui::text_el(ui, str(s.usage.seats_used, " × ", plan_name(ui, s.plan), " ($", bill.unit_price, "/mo)"))
                                    .text_size(12.5)
                                    .text_color(p.muted)
                            )
                            .child(
                                kui_ui::text_el(ui, str("$", format_thousands(bill.seat_monthly)))
                                    .text_size(12.5)
                                    .text_color(p.ink)
                            )
                    )
                    .child(
                        kui_ui::div(ui)
                            .w_full()
                            .flex_row()
                            .items_center()
                            .justify_between()
                            .gap(8.0)
                            .child(
                                kui_ui::text_el(ui, kui::tr(ui, "Workflows add-on", "工作流附加包"))
                                    .text_size(12.5)
                                    .text_color(p.muted)
                            )
                            .child(
                                kui_ui::text_el(ui, str("$", format_thousands(bill.addon_monthly)))
                                    .text_size(12.5)
                                    .text_color(p.ink)
                            )
                    )
            );
        right_card = right_card.child(kui::pro_fold(
            ui,
            key(base, "bill-details-fold"),
            bill_amt,
            66.0,
            bill_details_el,
        ));
    }

    // 4 Usage meters (dynamic formatting + dynamic >=0.85 warning orange + spring bar)
    let u = s.usage;
    let seats_ratio: f32 = (u.seats_used * 1.0) / max(1, u.seats_limit);
    let credits_ratio: f32 = (u.credits_used * 1.0) / max(1, u.credits_limit);
    let storage_ratio: f32 = u.storage_used_gb / max(1.0, u.storage_limit_gb);
    let runs_ratio: f32 = (u.runs_used * 1.0) / max(1, u.runs_limit);

    let add_seat_btn = sub_icon_btn(
        ui,
        key(base, "btn-add-seats"),
        kui::tr(ui, "Add seats", "增加席位"),
        kui::ProIcon.Plus,
        24.0,
        false,
    );
    let credits_info = kui_ui::svg_el(ui, SVG_INFO_CIRCLE, 13.0, 24.0, p.faint);

    let m_seats = render_meter_card(
        ui,
        key(base, "meter-seats"),
        kui::pro_icon(ui, kui::ProIcon.Users, 15.0, p.muted),
        kui::tr(ui, "Seats", "席位"),
        true,
        true,
        add_seat_btn,
        str(u.seats_used),
        str(u.seats_limit),
        seats_ratio,
        p,
        compact,
    );
    let m_credits = render_meter_card(
        ui,
        key(base, "meter-credits"),
        kui::pro_icon(ui, kui::ProIcon.Sparkles, 15.0, p.muted),
        kui::tr(ui, "Credits", "模型点数"),
        true,
        false,
        credits_info,
        format_thousands(u.credits_used),
        format_thousands(u.credits_limit),
        credits_ratio,
        p,
        compact,
    );
    let m_storage = render_meter_card(
        ui,
        key(base, "meter-storage"),
        kui_ui::svg_el(ui, SVG_STORAGE_RACK, 15.0, 24.0, p.muted),
        kui::tr(ui, "Storage", "存储空间"),
        false,
        false,
        kui_ui::div(ui),
        format_gb_1(u.storage_used_gb),
        format_gb_0(u.storage_limit_gb),
        storage_ratio,
        p,
        compact,
    );
    let m_runs = render_meter_card(
        ui,
        key(base, "meter-runs"),
        kui_ui::svg_el(ui, SVG_AGENT_BRAIN, 15.0, 24.0, p.muted),
        kui::tr(ui, "Agent runs", "智能体运行"),
        false,
        false,
        kui_ui::div(ui),
        format_thousands(u.runs_used),
        format_thousands(u.runs_limit),
        runs_ratio,
        p,
        compact,
    );

    var top_split = kui_ui::div(ui).id_u64(key(base, "overview-top")).w_full();
    top_split = if narrow { top_split.flex_col() } else { top_split.flex_row() };
    top_split = top_split.child(left_card).child(right_card);

    let meters_strip = if compact {
        kui_ui::div(ui)
            .id_u64(key(base, "meters-strip"))
            .w_full()
            .px_pad(18.0)
            .pt(16.0)
            .pb(14.0)
            .flex_col()
            .gap(16.0)
            .child(m_seats)
            .child(m_credits)
            .child(m_storage)
            .child(m_runs)
    } else if narrow {
        kui_ui::div(ui)
            .id_u64(key(base, "meters-strip"))
            .w_full()
            .px_pad(18.0)
            .pt(16.0)
            .pb(14.0)
            .flex_col()
            .gap(16.0)
            .child(kui_ui::div(ui).w_full().flex_row().gap(20.0).child(m_seats).child(m_credits))
            .child(kui_ui::div(ui).w_full().flex_row().gap(20.0).child(m_storage).child(m_runs))
    } else {
        kui_ui::div(ui)
            .id_u64(key(base, "meters-strip"))
            .w_full()
            .px_pad(18.0)
            .pt(16.0)
            .pb(14.0)
            .flex_row()
            .gap(20.0)
            .child(m_seats)
            .child(m_credits)
            .child(m_storage)
            .child(m_runs)
    };

    kui_ui::div(ui)
        .id_u64(key(base, "overview-card"))
        .w_full()
        .mt(28.0)
        .p(3.0)
        .rounded(14.0)
        .bg(frame_tint)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .child(top_split)
        .child(meters_strip)
}

// Capsule (rounded_full) billing interval toggle with sliding pro_pill_indicator.
fn render_billing_capsule_toggle(
    s: const SettingsSubscriptionScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    p: kui::ProPalette,
) -> kui_ui::El {
    let monthly_active = s.interval == BillingInterval.Monthly;
    let annual_active = s.interval == BillingInterval.Annual;
    let track_eid = key(base, "billing-interval-track");
    let monthly_eid = key(base, "period-monthly");
    let annual_eid = key(base, "period-annual");
    let selected_eid = if annual_active { annual_eid } else { monthly_eid };

    kui_ui::div(ui)
        .id_u64(track_eid)
        .role(kgpui::Role.RadioGroup)
        .aria_label(kui::tr(ui, "Billing interval", "计费周期"))
        .relative()
        .p(3.0)
        .rounded_full()
        .bg(p.chip)
        .border_1()
        .border_color(p.line)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(kui::pro_pill_indicator(
            ui,
            track_eid,
            selected_eid,
            999.0,
            p.card,
            p.line,
            true,
        ))
        .child(
            kui_ui::div(ui)
                .id_u64(monthly_eid)
                .role(kgpui::Role.RadioButton)
                .aria_label(kui::tr(ui, "Monthly", "月付"))
                .tab_index(0)
                .selected(monthly_active)
                .relative()
                .h(26.0)
                .px_pad(12.0)
                .rounded_full()
                .flex_row()
                .items_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Monthly", "月付"))
                        .text_size(12.0)
                        .font_medium()
                        .text_color(if monthly_active { p.ink } else { p.text })
                        .whitespace_nowrap()
                )
        )
        .child(
            kui_ui::div(ui)
                .id_u64(annual_eid)
                .role(kgpui::Role.RadioButton)
                .aria_label(kui::tr(ui, "Yearly", "年付"))
                .tab_index(0)
                .selected(annual_active)
                .relative()
                .h(26.0)
                .pl(12.0)
                .pr(8.0)
                .rounded_full()
                .flex_row()
                .items_center()
                .gap(6.0)
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Yearly", "年付"))
                        .text_size(12.0)
                        .font_medium()
                        .text_color(if annual_active { p.ink } else { p.text })
                        .whitespace_nowrap()
                )
                .child(
                    kui_ui::div(ui)
                        .h(18.0)
                        .px_pad(6.0)
                        .rounded_full()
                        .bg(p.accent_soft)
                        .flex_row()
                        .items_center()
                        .child(
                            kui_ui::text_el(ui, "−20%")
                                .text_size(10.5)
                                .font_medium()
                                .text_color(p.blue)
                                .whitespace_nowrap()
                        )
                )
        )
}

fn render_plans_tray(
    s: const SettingsSubscriptionScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let frame_tint = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.03) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.022) };
    let current_rate = price_per_member(s.plan, s.interval);
    let team_rate = price_per_member(SubscriptionPlan.Team, s.interval);
    let biz_rate = price_per_member(SubscriptionPlan.Business, s.interval);
    let addon_price = monthly_price(s.addon_choice, s.interval);
    let is_team_current = s.plan == SubscriptionPlan.Team;
    let is_biz_current = s.plan == SubscriptionPlan.Business;

    // Team Plan Card
    let team_price_el = kui::pro_view_transition(
        ui,
        key(base, "team-rate-vtx"),
        team_rate,
        kui_ui::text_el(ui, str("$", team_rate))
            .mt(16.0)
            .text_size(26.0)
            .line_height(32.0)
            .font_medium()
            .text_color(p.strong),
    );
    let team_card = kui_ui::div(ui)
        .id_u64(key(base, "card-team"))
        .flex_1()
        .min_w_0()
        .p(20.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(if is_team_current { p.blue } else { p.line })
        .flex_col()
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Team", "团队版"))
                .text_size(15.0)
                .line_height(22.0)
                .font_medium()
                .text_color(p.strong)
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Chat and agents for your whole team", "面向全团队的统一模型对话与协作智能体"))
                .mt(2.0)
                .text_size(13.0)
                .line_height(19.0)
                .text_color(p.muted)
        )
        .child(team_price_el)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "per member / month · models included", "每位成员 / 月 · 含主流模型额度"))
                .text_size(12.5)
                .text_color(p.muted)
        )
        .child(
            kui_ui::div(ui)
                .mt(16.0)
                .mb(20.0)
                .flex_col()
                .gap(8.0)
                .child(render_plan_bullet(ui, false, "", kui::tr(ui, "Chat with the leading models in one place", "一站式调用前沿大模型"), p))
                .child(render_plan_bullet(ui, false, "", kui::tr(ui, "Your own agents, skills and integrations", "自定义智能体、技能包与第三方集成"), p))
                .child(render_plan_bullet(ui, false, kui::tr(ui, "Workflows:", "工作流："), kui::tr(ui, "2,500 runs per month", "每月 2,500 次运行"), p))
                .child(render_plan_bullet(ui, false, "", "SSO, SCIM and SAML", p))
                .child(render_plan_bullet(ui, true, kui::tr(ui, "Meetings:", "会议纪要："), kui::tr(ui, "10 recordings per member a month", "每位成员每月 10 场录音"), p))
                .child(render_plan_bullet(ui, true, kui::tr(ui, "Apps:", "应用分享："), kui::tr(ui, "share each app with up to 5 people", "每个应用最多共享给 5 人"), p))
        )
        .child(kui_ui::div(ui).flex_1())
        .child(sub_btn(
            ui,
            key(base, "btn-upgrade-team"),
            if is_team_current { kui::tr(ui, "Current plan", "当前方案") } else { kui::tr(ui, "Upgrade to Team", "升级至团队版") },
            false,
            kui::ProIcon.Sparkles,
            kui::ProBtnStyle.Secondary,
            false,
            true,
        ));

    // Business Plan Card
    let biz_price_el = kui::pro_view_transition(
        ui,
        key(base, "biz-rate-vtx"),
        biz_rate,
        kui_ui::text_el(ui, str("$", biz_rate))
            .mt(16.0)
            .text_size(26.0)
            .line_height(32.0)
            .font_medium()
            .text_color(p.strong),
    );
    let biz_card = kui_ui::div(ui)
        .id_u64(key(base, "card-business"))
        .flex_1()
        .min_w_0()
        .p(20.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.blue.opacity(0.32))
        .flex_col()
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Business", "商业版"))
                        .text_size(15.0)
                        .line_height(22.0)
                        .font_medium()
                        .text_color(p.strong)
                )
                .child(kui::pro_badge(ui, kui::tr(ui, "Recommended", "推荐"), kui::ProTone.Blue, false))
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Unlimited meetings and app sharing, for the whole company", "不限次数的会议转录与全公司应用共享及合规治理"))
                .mt(2.0)
                .text_size(13.0)
                .line_height(19.0)
                .text_color(p.muted)
        )
        .child(biz_price_el)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "per member / month · models included", "每位成员 / 月 · 含主流模型额度"))
                .text_size(12.5)
                .text_color(p.muted)
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Everything in Team, plus:", "包含团队版全部能力，另有："))
                .mt(16.0)
                .text_size(13.0)
                .text_color(p.muted)
        )
        .child(
            kui_ui::div(ui)
                .mt(12.0)
                .mb(20.0)
                .flex_col()
                .gap(8.0)
                .child(render_plan_bullet(ui, false, kui::tr(ui, "Unlimited meetings:", "无限会议："), kui::tr(ui, "record, transcribe and sum up every one", "自动录制、转写并总结每场会议"), p))
                .child(render_plan_bullet(ui, false, kui::tr(ui, "Unlimited app sharing:", "无限应用共享："), kui::tr(ui, "with anyone, any group or the whole workspace", "可向任意成员、团队或全工作区发布"), p))
                .child(render_plan_bullet(ui, false, kui::tr(ui, "4× the workflow runs:", "4 倍工作流配额："), kui::tr(ui, "10,000 per month", "每月 10,000 次运行"), p))
                .child(render_plan_bullet(ui, false, kui::tr(ui, "Governance:", "合规审计："), kui::tr(ui, "for compliance and access control", "精细数据留存与访问权限控制"), p))
        )
        .child(kui_ui::div(ui).flex_1())
        .child(sub_btn(
            ui,
            key(base, "btn-upgrade-business"),
            if is_biz_current { kui::tr(ui, "Current plan", "当前方案") } else { kui::tr(ui, "Upgrade to Business", "升级至商业版") },
            false,
            kui::ProIcon.Sparkles,
            kui::ProBtnStyle.Primary,
            false,
            true,
        ));

    // Starter Workflows Add-on Card
    let starter_addon_card = kui_ui::div(ui)
        .id_u64(key(base, "card-addon-starter"))
        .flex_1()
        .min_w_0()
        .p(20.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Starter", "基础包"))
                .text_size(15.0)
                .font_medium()
                .text_color(p.strong)
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Included", "已包含"))
                .mt(6.0)
                .text_size(26.0)
                .line_height(32.0)
                .font_medium()
                .text_color(p.muted)
        )
        .child(
            kui_ui::div(ui)
                .mt(14.0)
                .mb(20.0)
                .flex_col()
                .gap(8.0)
                .child(render_plan_bullet(ui, false, "", "2,500 runs / month", p))
                .child(render_plan_bullet(ui, false, "", kui::tr(ui, "Model use in workflows is billed at API prices", "工作流内模型调用按标准 API 单价计费"), p))
        )
        .child(kui_ui::div(ui).flex_1())
        .child(sub_btn(
            ui,
            key(base, "btn-addon-starter"),
            if !s.addon_active { kui::tr(ui, "Current plan", "当前方案") } else { kui::tr(ui, "Switch to Included", "切换至包含版") },
            false,
            kui::ProIcon.Sparkles,
            kui::ProBtnStyle.Secondary,
            false,
            true,
        ));

    // Business Workflows Add-on Card
    let addon_price_el = kui::pro_view_transition(
        ui,
        key(base, "addon-rate-vtx"),
        addon_price,
        kui_ui::text_el(ui, str("$", format_thousands(addon_price)))
            .mt(6.0)
            .text_size(26.0)
            .line_height(32.0)
            .font_medium()
            .text_color(p.strong),
    );
    var biz_addon_card = kui_ui::div(ui)
        .id_u64(key(base, "card-addon-business"))
        .flex_1()
        .min_w_0()
        .p(20.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(if s.addon_active { p.blue } else { p.line })
        .flex_col()
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Business", "商业扩容包"))
                .text_size(15.0)
                .font_medium()
                .text_color(p.strong)
        )
        .child(addon_price_el)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "per workspace / month", "每工作区 / 月"))
                .text_size(12.5)
                .text_color(p.muted)
        )
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "btn-workflow-runs-tier"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Workflow runs", "工作流运行配额"))
                .tab_index(0)
                .mt(12.0)
                .w_full()
                .h(32.0)
                .px_pad(10.0)
                .rounded(8.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line_strong)
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(kui_ui::text_el(ui, picker_label(s.addon_choice)).text_size(13.0).text_color(p.ink).truncate())
                .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 13.0, p.muted))
        );

    // Fold #2: Workflow tier dropdown menu
    let tier_amt = kui::pro_phase(ui, key(base, "addon-tier-fold-phase"), s.addon_menu_open, 0.22, 0.16);
    if tier_amt > 0.001 {
        var tier_opts = kui_ui::div(ui)
            .w_full()
            .p(4.0)
            .rounded(8.0)
            .bg(p.subtle)
            .border_1()
            .border_color(p.line_strong)
            .flex_col()
            .gap(2.0);
        for ti in 0..3 {
            let tier = PAID_TIERS[ti];
            tier_opts = tier_opts.child(render_addon_tier_option(
                ui,
                kui_ui::eid_index(base, 120 + ti),
                tier,
                s.interval,
                s.addon_choice == tier,
                p,
            ));
        }
        biz_addon_card = biz_addon_card.child(kui::pro_fold(
            ui,
            key(base, "addon-tier-fold"),
            tier_amt,
            102.0,
            kui_ui::div(ui).w_full().pt(6.0).flex_col().child(tier_opts),
        ));
    }

    biz_addon_card = biz_addon_card
        .child(
            kui_ui::div(ui)
                .mt(14.0)
                .mb(20.0)
                .flex_col()
                .gap(8.0)
                .child(render_plan_bullet(ui, false, "", bullet_runs(s.addon_choice), p))
                .child(render_plan_bullet(ui, false, "", kui::tr(ui, "Model use in workflows is billed at API prices", "工作流内模型调用按标准 API 单价计费"), p))
        )
        .child(kui_ui::div(ui).flex_1())
        .child(sub_btn(
            ui,
            key(base, "btn-addon-upgrade"),
            if s.addon_active { kui::tr(ui, "Active add-on", "已启用") } else { kui::tr(ui, "Upgrade", "升级") },
            false,
            kui::ProIcon.Sparkles,
            if s.addon_active { kui::ProBtnStyle.Primary } else { kui::ProBtnStyle.Secondary },
            false,
            true,
        ));

    // Tray header right cluster (member count hidden on narrow + Manage members button)
    var tray_hdr_right = kui_ui::div(ui).flex_row().items_center().gap(12.0);
    if !narrow {
        tray_hdr_right = tray_hdr_right.child(
            kui_ui::text_el(ui, str(s.usage.seats_used, " ", kui::tr(ui, "members", "位成员")))
                .text_size(13.0)
                .text_color(p.muted)
                .whitespace_nowrap()
        );
    }
    tray_hdr_right = tray_hdr_right.child(sub_btn(
        ui,
        key(base, "btn-manage-members"),
        kui::tr(ui, "Manage members", "管理成员"),
        false,
        kui::ProIcon.Users,
        kui::ProBtnStyle.Secondary,
        true,
        false,
    ));

    // Team + Business grid
    var plans_grid = kui_ui::div(ui).id_u64(key(base, "plans-grid")).w_full().gap(12.0);
    plans_grid = if narrow { plans_grid.flex_col() } else { plans_grid.flex_row() };
    plans_grid = plans_grid.child(team_card).child(biz_card);

    // Enterprise row
    var ent_row = kui_ui::div(ui)
        .id_u64(key(base, "enterprise-card"))
        .w_full()
        .px_pad(18.0)
        .py_pad(14.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .gap(14.0);
    ent_row = if narrow {
        ent_row.flex_col().items_start()
    } else {
        ent_row.flex_row().items_center().justify_between()
    };
    ent_row = ent_row
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .gap(2.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Enterprise", "企业版")).text_size(15.0).font_medium().text_color(p.strong))
                .child(kui_ui::text_el(ui, kui::tr(ui, "For large rollouts: volume pricing, a dedicated deployment and personal support", "面向大规模部署：阶梯折扣、专属私有化集群与客户成功支持")).text_size(13.0).text_color(p.muted))
        )
        .child(sub_btn(
            ui,
            key(base, "btn-contact-sales"),
            kui::tr(ui, "Contact sales", "联系商务"),
            false,
            kui::ProIcon.Mail,
            kui::ProBtnStyle.Secondary,
            true,
            false,
        ));

    let cmp_btn_eid = key(base, "btn-compare-plans");
    let cmp_hov = ui.is_hovered(cmp_btn_eid);

    var tray = kui_ui::div(ui)
        .id_u64(key(base, "plans-tray"))
        .w_full()
        .mt(14.0)
        .p(if narrow { 12.0 } else { 16.0 })
        .rounded(16.0)
        .bg(frame_tint)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .px_pad(2.0)
                .pb(4.0)
                .flex_row()
                .flex_wrap()
                .items_center()
                .justify_between()
                .gap(12.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(12.0)
                        .child(
                            kui_ui::div(ui)
                                .size(34.0)
                                .flex_none()
                                .rounded(9.0)
                                .bg(p.card)
                                .border_1()
                                .border_color(p.line)
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 16.0, p.blue))
                        )
                        .child(
                            kui_ui::div(ui)
                                .min_w_0()
                                .flex_col()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Plan", "核心方案")).text_size(12.0).text_color(p.muted))
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Chat, agents, meetings & apps", "对话、智能体、会议与应用")).text_size(15.0).font_medium().text_color(p.strong))
                        )
                )
                .child(tray_hdr_right)
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .px_pad(18.0)
                .py_pad(14.0)
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .flex_wrap()
                .items_center()
                .justify_between()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(10.0)
                        .child(kui_ui::text_el(ui, plan_name(ui, s.plan)).text_size(15.0).font_medium().text_color(p.strong))
                        .child(kui::pro_badge(ui, kui::tr(ui, "Current plan", "当前方案"), kui::ProTone.Neutral, false))
                )
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .child(kui_ui::text_el(ui, str("$", current_rate)).text_size(15.0).font_medium().text_color(p.strong))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "per member / month", "每位成员 / 月")).text_size(13.0).text_color(p.muted))
                )
        )
        .child(plans_grid)
        .child(
            kui_ui::div(ui)
                .w_full()
                .px_pad(2.0)
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(6.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Using your own model keys?", "正在使用自有模型密钥？")).text_size(13.0).text_color(p.muted))
                .child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "link-byok-pricing"))
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "See pricing for your own keys", "查看自有密钥计费说明"))
                        .tab_index(0)
                        .border_b_1()
                        .border_color(p.ink)
                        .cursor_pointer()
                        .focus_ring(p.focus)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "See pricing for your own keys", "查看自有密钥计费说明")).text_size(13.0).text_color(p.ink))
                )
        )
        .child(ent_row)
        .child(
            kui_ui::div(ui)
                .id_u64(cmp_btn_eid)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Compare plans", "对比方案详情"))
                .tab_index(0)
                .h(28.0)
                .px_pad(2.0)
                .flex_row()
                .items_center()
                .gap(5.0)
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Compare plans", "对比方案详情")).text_size(13.0).text_color(if cmp_hov { p.ink } else { p.text }))
                .child(kui::pro_icon(
                    ui,
                    if s.compare_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown },
                    13.0,
                    p.faint,
                ))
        );

    // Fold #3: Compare plans table
    let cmp_amt = kui::pro_phase(ui, key(base, "compare-plans-fold-phase"), s.compare_open, 0.24, 0.18);
    if cmp_amt > 0.001 {
        let feats: (const u8[:])[5] = [
            "Price / seat",
            "Monthly credits",
            "Workflow runs",
            "Meeting recordings",
            "SSO, SCIM & SAML",
        ];
        let col1: (const u8[:])[5] = ["Free", "2,000", "250", "—", "—"];
        let col2: (const u8[:])[5] = ["$49/mo", "50,000", "2,500", "5 / mo", "—"];
        let col3: (const u8[:])[5] = ["$69/mo", "100,000", "2,500", "10 / mo", "Included"];
        let col4: (const u8[:])[5] = ["$89/mo", "250,000", "10,000", "Unlimited", "Included + Audit"];
        let cw: f32 = if narrow { 46.0 } else { 76.0 };
        let bw: f32 = if narrow { 62.0 } else { 92.0 };
        let hfs: f32 = if narrow { 11.0 } else { 12.5 };

        var cmp = kui_ui::div(ui)
            .w_full()
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .overflow_hidden()
            .flex_col()
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .min_h(40.0)
                    .px_pad(if narrow { 10.0 } else { 16.0 })
                    .flex_row()
                    .items_center()
                    .gap(if narrow { 4.0 } else { 8.0 })
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Feature", "能力项")).flex_1().min_w_0().text_size(hfs).font_medium().text_color(p.strong))
                    .child(kui_ui::text_el(ui, "Starter").w(cw).flex_none().text_size(hfs).font_medium().text_color(p.strong))
                    .child(kui_ui::text_el(ui, "Pro").w(cw).flex_none().text_size(hfs).font_medium().text_color(p.strong))
                    .child(kui_ui::text_el(ui, "Team").w(cw).flex_none().text_size(hfs).font_medium().text_color(p.strong))
                    .child(kui_ui::text_el(ui, "Business").w(bw).flex_none().text_size(hfs).font_medium().text_color(p.strong))
            );
        for ri in 0..5 {
            cmp = cmp.child(render_compare_row(ui, feats[ri], col1[ri], col2[ri], col3[ri], col4[ri], narrow, p));
        }
        tray = tray.child(kui::pro_fold(
            ui,
            key(base, "compare-plans-fold"),
            cmp_amt,
            232.0,
            cmp,
        ));
    }

    // Workflows add-on header + cards
    var addons_grid = kui_ui::div(ui).id_u64(key(base, "addons-grid")).w_full().gap(12.0);
    addons_grid = if narrow { addons_grid.flex_col() } else { addons_grid.flex_row() };
    addons_grid = addons_grid.child(starter_addon_card).child(biz_addon_card);

    tray
        .child(
            kui_ui::div(ui)
                .w_full()
                .mt(10.0)
                .pt(18.0)
                .border_t_1()
                .border_color(p.line)
                .flex_row()
                .flex_wrap()
                .items_center()
                .justify_between()
                .gap(12.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(12.0)
                        .child(
                            kui_ui::div(ui)
                                .size(34.0)
                                .flex_none()
                                .rounded(9.0)
                                .bg(p.card)
                                .border_1()
                                .border_color(p.line)
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .child(kui_ui::svg_el(ui, SVG_WORKFLOW_NODES, 16.0, 24.0, p.blue))
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_col()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Add-on", "附加包")).text_size(12.0).text_color(p.muted))
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Workflows", "自动化工作流")).text_size(15.0).font_medium().text_color(p.strong))
                        )
                )
                .child(sub_btn(
                    ui,
                    key(base, "btn-manage-workflows"),
                    kui::tr(ui, "Manage workflows", "管理工作流"),
                    false,
                    kui::ProIcon.GitBranch,
                    kui::ProBtnStyle.Secondary,
                    true,
                    false,
                ))
        )
        .child(addons_grid)
}

fn render_details_section(
    s: const SettingsSubscriptionScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let frame_tint = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.03) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.022) };

    // Address card
    let addr_body = if s.editing_address {
        kui_ui::div(ui)
            .w_full()
            .mt(14.0)
            .flex_col()
            .gap(8.0)
            .child(render_field_box(ui, key(base, "addr-email-box"), s.addr_email_ed, "billing@acme.com", p))
            .child(render_field_box(ui, key(base, "addr-company-box"), s.addr_company_ed, "Acme Inc.", p))
            .child(render_field_box(ui, key(base, "addr-line-box"), s.addr_line_ed, "Street, postal code, city, country", p))
            .child(render_field_box(ui, key(base, "addr-vat-box"), s.addr_vat_ed, "ATU12345678 (optional)", p))
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .mt(4.0)
                    .flex_row()
                    .justify_end()
                    .gap(6.0)
                    .child(sub_btn(ui, key(base, "addr-cancel"), kui::tr(ui, "Cancel", "取消"), false, kui::ProIcon.Close, kui::ProBtnStyle.Ghost, true, false))
                    .child(sub_btn(ui, key(base, "addr-save"), kui::tr(ui, "Save", "保存"), false, kui::ProIcon.Check, kui::ProBtnStyle.Primary, true, false))
            )
    } else {
        let vat_display: const u8[:] = if s.address.has_vat && s.address.vat_number.len > 0 {
            s.address.vat_number
        } else {
            kui::tr(ui, "Not provided", "未填写")
        };
        kui_ui::div(ui)
            .w_full()
            .mt(16.0)
            .flex_col()
            .gap(10.0)
            .child(render_fact_row(ui, kui::tr(ui, "Email", "邮箱"), s.address.email, false, p))
            .child(render_fact_row(ui, kui::tr(ui, "Company", "公司"), s.address.company, false, p))
            .child(render_fact_row(ui, kui::tr(ui, "Address", "地址"), s.address.address, false, p))
            .child(render_fact_row(ui, kui::tr(ui, "VAT number", "税号"), vat_display, !s.address.has_vat || s.address.vat_number.len == 0, p))
    };

    let address_box = kui_ui::div(ui)
        .id_u64(key(base, "card-address"))
        .flex_1()
        .min_w_0()
        .p(18.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_start()
                .justify_between()
                .gap(12.0)
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(1.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Address", "账单地址")).text_size(14.0).font_medium().text_color(p.strong))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Shown on every invoice", "显示在每一张正式发票上")).text_size(12.5).text_color(p.muted))
                )
                .child(sub_icon_btn(
                    ui,
                    key(base, "btn-edit-address"),
                    kui::tr(ui, "Edit address", "编辑账单地址"),
                    kui::ProIcon.NewChat,
                    28.0,
                    s.editing_address,
                ))
        )
        .child(kui::pro_view_transition(
            ui,
            key(base, "address-mode-vtx"),
            if s.editing_address { 1 } else { 0 },
            addr_body,
        ));

    // Payment card
    let card_title = str(s.card.brand, " •••• ", s.card.last4);
    let card_exp_line = str(kui::tr(ui, "Expires", "有效期至"), " ", s.card.expires);
    var card_tile = kui_ui::div(ui)
        .w_full()
        .mt(16.0)
        .px_pad(12.0)
        .py_pad(10.0)
        .rounded(10.0)
        .bg(frame_tint)
        .border_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .w(40.0)
                .h(26.0)
                .flex_none()
                .rounded(5.0)
                .bg(kui_ui::rgb(0x1a1f71))
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::text_el(ui, "VISA").text_size(10.0).font_bold().text_color(kgpui::white()))
        )
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .child(kui_ui::text_el(ui, card_title).text_size(13.0).font_medium().text_color(p.strong))
                .child(kui_ui::text_el(ui, card_exp_line).text_size(12.0).text_color(p.muted))
        );
    if s.card.is_default {
        card_tile = card_tile.child(kui::pro_badge(ui, kui::tr(ui, "Default", "默认"), kui::ProTone.Neutral, false));
    }

    var payment_box = kui_ui::div(ui)
        .id_u64(key(base, "card-payment"))
        .flex_1()
        .min_w_0()
        .p(18.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_start()
                .justify_between()
                .gap(12.0)
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(1.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Payment", "支付方式")).text_size(14.0).font_medium().text_color(p.strong))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Charged on every renewal", "每次到期自动扣款")).text_size(12.5).text_color(p.muted))
                )
                .child(sub_icon_btn(
                    ui,
                    key(base, "btn-add-payment"),
                    kui::tr(ui, "Add payment method", "更换或添加银行卡"),
                    kui::ProIcon.Plus,
                    28.0,
                    s.adding_card,
                ))
        )
        .child(card_tile);

    // Fold #4: Add/update payment card form
    let card_amt = kui::pro_phase(ui, key(base, "adding-card-fold-phase"), s.adding_card, 0.22, 0.16);
    if card_amt > 0.001 {
        let card_form_el = kui_ui::div(ui)
            .w_full()
            .pt(10.0)
            .flex_col()
            .gap(8.0)
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .gap(8.0)
                    .child(kui_ui::div(ui).flex_1().min_w_0().child(render_field_box(ui, key(base, "card-last4-box"), s.card_last4_ed, "Last 4 digits (e.g. 8819)", p)))
                    .child(kui_ui::div(ui).flex_1().min_w_0().child(render_field_box(ui, key(base, "card-exp-box"), s.card_exp_ed, "MM/YYYY (e.g. 11/2029)", p)))
            )
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .justify_end()
                    .gap(6.0)
                    .child(sub_btn(ui, key(base, "card-cancel"), kui::tr(ui, "Cancel", "取消"), false, kui::ProIcon.Close, kui::ProBtnStyle.Ghost, true, false))
                    .child(sub_btn(ui, key(base, "card-save"), kui::tr(ui, "Update card", "更新银行卡"), false, kui::ProIcon.Check, kui::ProBtnStyle.Primary, true, false))
            );
        payment_box = payment_box.child(kui::pro_fold(
            ui,
            key(base, "adding-card-fold"),
            card_amt,
            82.0,
            card_form_el,
        ));
    }

    payment_box = payment_box
        .child(kui_ui::div(ui).flex_1())
        .child(
            kui_ui::div(ui)
                .w_full()
                .pt(16.0)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui::pro_icon(ui, kui::ProIcon.CreditCard, 14.0, p.faint))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Cards are stored by our payment provider – never on our servers.", "卡片信息由认证支付服务商加密托管，从不落盘我方服务器。"))
                        .flex_1()
                        .min_w_0()
                        .text_size(12.0)
                        .text_color(p.muted)
                )
        );

    var grid = kui_ui::div(ui).id_u64(key(base, "details-grid")).w_full().mt(14.0).gap(12.0);
    grid = if narrow { grid.flex_col() } else { grid.flex_row() };
    grid.child(address_box).child(payment_box)
}

fn render_history_section(
    s: const SettingsSubscriptionScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    if s.empty {
        return kui_ui::div(ui)
            .id_u64(key(base, "history-empty"))
            .w_full()
            .mt(14.0)
            .py_pad(36.0)
            .px_pad(24.0)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .flex_col()
            .items_center()
            .justify_center()
            .gap(10.0)
            .child(
                kui_ui::div(ui)
                    .size(40.0)
                    .rounded(10.0)
                    .bg(p.subtle)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.PageDoc, 20.0, p.muted))
            )
            .child(kui_ui::text_el(ui, kui::tr(ui, "No invoices yet", "尚无历史账单")).text_size(14.0).font_medium().text_color(p.ink))
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Your first invoice will appear here after your next renewal.", "首次续费结算完成后，所有电子发票与收据将在此归档。"))
                    .text_size(13.0)
                    .text_color(p.muted)
                    .text_center()
            )
            .child(
                kui_ui::div(ui)
                    .mt(4.0)
                    .child(sub_btn(
                        ui,
                        key(base, "empty-preview-bill"),
                        kui::tr(ui, "Preview first bill", "预览首期账单"),
                        false,
                        kui::ProIcon.Eye,
                        kui::ProBtnStyle.Secondary,
                        true,
                        false,
                    ))
            );
    }

    let upcoming_total = compute_upcoming_bill(s.usage.seats_used, s.plan, s.interval, s.active_addon());
    let amt_w: f32 = if narrow { 80.0 } else { 140.0 };
    let act_w: f32 = if narrow { 92.0 } else { 116.0 };

    var hdr = kui_ui::div(ui)
        .w_full()
        .min_h(40.0)
        .pl(if narrow { 14.0 } else { 18.0 })
        .pr(10.0)
        .flex_row()
        .items_center()
        .gap(12.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Invoice", "发票编号")).flex_1().min_w_0().text_size(12.0).text_color(p.muted))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Total incl. tax", "含税总额")).w(amt_w).flex_none().text_size(12.0).text_color(p.muted));
    if !narrow {
        hdr = hdr.child(kui_ui::text_el(ui, kui::tr(ui, "Date", "日期")).w(140.0).flex_none().text_size(12.0).text_color(p.muted));
    }
    hdr = hdr.child(kui_ui::div(ui).w(act_w).flex_none());

    var table = kui_ui::div(ui)
        .id_u64(key(base, "history-table"))
        .w_full()
        .mt(14.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .overflow_hidden()
        .flex_col()
        .child(hdr);

    // Upcoming renewal row
    if !s.canceled {
        var up_act = kui_ui::div(ui)
            .w(act_w)
            .flex_none()
            .flex_row()
            .items_center()
            .justify_end()
            .gap(6.0);
        if !narrow {
            up_act = up_act.child(
                kui::pro_badge(ui, kui::tr(ui, "Upcoming", "待出账"), kui::ProTone.Neutral, false)
                    .id_u64(key(base, "history-upcoming-badge"))
            );
        }
        up_act = up_act.child(sub_icon_btn(
            ui,
            key(base, "inv-preview-upcoming"),
            kui::tr(ui, "Preview upcoming invoice", "预览下期账单"),
            kui::ProIcon.Eye,
            28.0,
            false,
        ));

        var up_row = kui_ui::div(ui)
            .id_u64(key(base, "history-upcoming-row"))
            .w_full()
            .min_h(48.0)
            .pl(if narrow { 14.0 } else { 18.0 })
            .pr(10.0)
            .border_t_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .gap(12.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Next renewal", "下期续费")).flex_1().min_w_0().text_size(13.0).text_color(p.muted).truncate())
            .child(kui_ui::text_el(ui, str("$", format_thousands(upcoming_total))).w(amt_w).flex_none().text_size(13.0).text_color(p.muted).whitespace_nowrap());
        if !narrow {
            up_row = up_row.child(kui_ui::text_el(ui, "Dec 6, 2026").w(140.0).flex_none().text_size(13.0).text_color(p.muted).whitespace_nowrap());
        }
        table = table.child(up_row.child(up_act));
    }

    // Dynamic paid invoice rows (up to 16)
    for ii in 0..s.invoices.len {
        table = table.child(render_invoice_row(ui, kui_ui::eid_index(base, 400 + ii), s.invoices[ii], narrow, p));
    }
    table
}

fn render_page(s: SettingsSubscriptionScreen&, ui: kui_ui::Ui&, base: u64, page_w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;

    let elapsed: f32 = max(0.0, (kui_ui::now_secs() - s.started_at) as f32);
    let scaled = elapsed * 0.9;
    var frac = scaled - (scaled as! i64);
    if frac < 0.0 { frac += 1.0; }
    let skel_phase: f32 = if rm { 0.25 } else { frac };
    if s.loading && !rm {
        ui.request_animation_frame();
    }

    let narrow = page_w < 760.0;
    let compact = page_w < 460.0;
    let docs_eid = key(base, "btn-open-docs");
    let docs_hov = ui.is_hovered(docs_eid);

    var content = kui_ui::div(ui)
        .id_u64(key(base, "page-content"))
        .w_full()
        .max_w(880.0)
        .pt(if narrow { 32.0 } else { 46.0 })
        .pb(56.0)
        .px_pad(if narrow { 20.0 } else { 32.0 })
        .flex_col()
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_start()
                .justify_between()
                .gap(16.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Billing", "账单与订阅"))
                                .text_size(24.0)
                                .line_height(32.0)
                                .font_medium()
                                .text_color(p.strong)
                        )
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "See your plan, what you pay and what you've used.", "查看当前套餐、续费账单与团队资源用量。"))
                                .mt(4.0)
                                .text_size(13.0)
                                .line_height(20.0)
                                .text_color(p.text)
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(docs_eid)
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Open docs", "计费文档"))
                        .tab_index(0)
                        .h(28.0)
                        .mt(2.0)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .gap(4.0)
                        .cursor_pointer()
                        .focus_ring(p.focus)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Open docs", "计费文档")).text_size(13.0).text_color(if docs_hov { p.ink } else { p.text }).whitespace_nowrap())
                        .child(kui::pro_icon(ui, kui::ProIcon.ExternalArrow, 14.0, p.muted))
                )
        );

    if s.loading {
        content = content.child(render_loading_skeleton(ui, base, narrow, compact, skel_phase, p));
    } else {
        var plans_hdr = kui_ui::div(ui).id_u64(key(base, "plans-header")).w_full().mt(44.0);
        plans_hdr = if narrow {
            plans_hdr.flex_col().items_start().gap(12.0)
        } else {
            plans_hdr.flex_row().items_end().justify_between().gap(16.0)
        };
        plans_hdr = plans_hdr
            .child(
                kui_ui::div(ui)
                    .flex_col()
                    .gap(2.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Plans & add-ons", "方案与附加包")).text_size(14.0).line_height(20.0).font_medium().text_color(p.strong))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Change your plan any time – we prorate the difference.", "随时升级或调整方案，系统将自动按天折算差价。")).text_size(13.0).line_height(20.0).text_color(p.muted))
            )
            .child(render_billing_capsule_toggle(s, ui, base, p));

        let cancel_key: i64 = if s.cancel_confirm_open { 2 } else if s.canceled { 1 } else { 0 };
        let cancel_el = if s.cancel_confirm_open {
            kui_ui::div(ui)
                .id_u64(key(base, "cancel-confirm-card"))
                .w_full()
                .mt(28.0)
                .max_w(380.0)
                .p(16.0)
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line_strong)
                .flex_col()
                .gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Cancel subscription?", "确认取消订阅？")).text_size(13.5).font_medium().text_color(p.strong))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Your workspace keeps full access until Dec 6, 2026. No further renewals will be charged.", "工作区全部权益将保留至 2026 年 12 月 6 日，到期后不再扣费。"))
                        .text_size(12.5)
                        .line_height(18.0)
                        .text_color(p.muted)
                )
                .child(
                    kui_ui::div(ui)
                        .mt(4.0)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(sub_btn(ui, key(base, "cancel-keep"), kui::tr(ui, "Keep plan", "保留当前方案"), false, kui::ProIcon.Close, kui::ProBtnStyle.Secondary, true, false))
                        .child(sub_btn(ui, key(base, "cancel-confirm"), kui::tr(ui, "Confirm cancel", "确认取消"), false, kui::ProIcon.Close, kui::ProBtnStyle.Danger, true, false))
                )
        } else {
            kui_ui::div(ui)
                .w_full()
                .mt(32.0)
                .flex_row()
                .child(if s.canceled {
                    sub_btn(
                        ui,
                        key(base, "btn-resume-sub"),
                        kui::tr(ui, "Resume subscription", "恢复自动续费"),
                        true,
                        kui::ProIcon.Refresh,
                        kui::ProBtnStyle.Primary,
                        true,
                        false,
                    )
                } else {
                    sub_btn(
                        ui,
                        key(base, "btn-cancel-sub"),
                        kui::tr(ui, "Cancel subscription", "取消订阅"),
                        true,
                        kui::ProIcon.Close,
                        kui::ProBtnStyle.Secondary,
                        true,
                        false,
                    )
                })
        };

        content = content
            .child(render_overview_section(s, ui, base, narrow, compact, p))
            .child(plans_hdr)
            .child(render_plans_tray(s, ui, base, narrow, p))
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .mt(44.0)
                    .flex_col()
                    .gap(2.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Billing details", "开票与支付信息")).text_size(14.0).font_medium().text_color(p.strong))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Where the invoices go and how they're paid.", "管理账单接收信息及默认续费银行卡。")).text_size(13.0).text_color(p.muted))
            )
            .child(render_details_section(s, ui, base, narrow, p))
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .mt(44.0)
                    .flex_col()
                    .gap(2.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "History", "历史账单")).text_size(14.0).font_medium().text_color(p.strong))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Your past invoices and payments.", "过往全部账单、税票及付款记录。")).text_size(13.0).text_color(p.muted))
            )
            .child(kui::pro_view_transition(
                ui,
                key(base, "history-vtx"),
                if s.empty { 1 } else { 0 },
                render_history_section(s, ui, base, narrow, p),
            ))
            .child(kui::pro_view_transition(
                ui,
                key(base, "cancel-sub-vtx"),
                cancel_key,
                cancel_el,
            ));
    }

    var page = kui_ui::div(ui)
        .id_u64(key(base, "page-root"))
        .relative()
        .size_full()
        .min_h(520.0)
        .bg(p.panel)
        .overflow_hidden()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "scroll"))
                .flex_1()
                .min_h_0()
                .w_full()
                .overflow_y_scroll()
                .flex_col()
                .items_center()
                .child(content)
        );

    // Bottom-right timed toast with hover pause & auto-dismiss
    if s.toast_msg.len > 0 {
        page = page.child(kui::pro_timed_toast(ui, key(base, "toast"), s.toast_timer, s.toast_msg));
    }

    page
}

// --- Top-Level Screen Render (Full AppShell Settings Preset + Standalone Mode) ---

fn render(s: SettingsSubscriptionScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let base = kui_ui::eid_hash(s.id_str);
    let shell_base = key(base, "shell");

    s.update(ui, base);

    let fallback_w: f32 = if s.standalone {
        ui.viewport_w
    } else {
        let side_w = s.shell.page_sidebar_width(ui, shell_base);
        let inset: f32 = if side_w == 0.0 { 16.0 } else { 8.0 };
        max(1.0, ui.viewport_w - side_w - inset - 2.0)
    };
    let measured = ui.bounds_of(key(base, "page-root")).size.width;
    let vp_changed = abs(ui.viewport_w - s.last_vp_w) > 0.5;
    s.last_vp_w = ui.viewport_w;
    if s.standalone && measured <= 1.0 {
        ui.request_animation_frame();
    }
    let page_w = if measured > 1.0 && !vp_changed { measured } else { fallback_w };
    s.page_width = page_w;

    let page = s.render_page(ui, base, page_w);
    if s.standalone {
        return page;
    }

    let ws_str: const u8[:] = if s.workspace.len > 0 { s.workspace } else { "Acme" };
    let uname_str: const u8[:] = if s.user_name.len > 0 { s.user_name } else { "Alex Morgan" };
    let uemail_str: const u8[:] = if s.user_email.len > 0 { s.user_email } else { "alex@acme.ai" };

    // Uses AppShellPreset.Settings directly: < Settings back, Personal(4) + Workspace(5: General=Building, Models=Sparkles, Billing active)
    let root = s.shell.app_shell_page(
        ui,
        page,
        true,
        shell_base,
        ws_str,
        uname_str,
        uemail_str,
    );

    if s.shell.last_event == kui::AppShellEvent.Navigate {
        s.emit(SettingsSubscriptionEvent.Navigate { label: buf64(s.shell.last_event_arg) });
    } else if s.shell.last_event == kui::AppShellEvent.Back {
        s.emit(SettingsSubscriptionEvent.Navigate { label: buf64("Back to app") });
    }
    root
}

// --- Session-Isolated Preview Demo ---

var previews: SettingsSubscriptionScreen[16] = [SettingsSubscriptionScreen {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if ui.begin_demo("settings-subscription:preview") {
        init_screen(s, "settings-subscription");
    }
    s.render(ui)
}
