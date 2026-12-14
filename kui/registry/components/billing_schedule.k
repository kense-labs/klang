// BillingSchedule — Interactive SaaS contract billing phase builder with start calendar picker,
// duration selector, product catalog, cadence/timing popovers, discounts, minimum commitments, and live totals.
// Source-to-source pure-K port of KUI registry/src/components/billing_schedule.rs.

namespace kui_billing_schedule;

import std;
import math;
import kgpui;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.editor;
import primitives.pro_icons;
import components.pro_chrome;

let SVG_REPEAT: const u8[:] = "<path d=\"M17 3.5 19.5 6 17 8.5M19.5 6H9a5 5 0 0 0-5 5M7 20.5 4.5 18 7 15.5M4.5 18H15a5 5 0 0 0 5-5\" stroke=\"currentColor\" stroke-width=\"1.75\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>";
let SVG_DISCOUNT: const u8[:] = "<path d=\"M9 15 15 9M9.5 9.5h.01M14.5 14.5h.01M12 3l2.1 1.6 2.6-.2.9 2.5 2.3 1.2-.4 2.6L21 12.6l-1.5 2.1.4 2.6-2.3 1.2-.9 2.5-2.6-.2L12 21.4l-2.1-1.6-2.6.2-.9-2.5L4.1 16.3l.4-2.6L3 12l1.5-2.1-.4-2.6 2.3-1.2.9-2.5 2.6.2Z\" stroke=\"currentColor\" stroke-width=\"1.65\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>";
let SVG_MINIMUM: const u8[:] = "<path d=\"M5 19.5h14M7 15.5h10M9 11.5h6M10 7.5h4M12 4v1\" stroke=\"currentColor\" stroke-width=\"1.75\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>";

/// Simple `YYYY-MM-DD` calendar date used by `BillingSchedule`.
struct BillingDate {
    year: i64 = 2026,
    month: i64 = 1,
    day: i64 = 1,
}

fn is_leap_year(year: i64) -> bool {
    (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
}

fn days_in_month(year: i64, month: i64) -> i64 {
    if month == 1 || month == 3 || month == 5 || month == 7 || month == 8 || month == 10 || month == 12 { return 31; }
    if month == 4 || month == 6 || month == 9 || month == 11 { return 30; }
    if month == 2 { return if is_leap_year(year) { 29 } else { 28 }; }
    30
}

fn billing_date_new(year: i64, month: i64, day: i64) -> BillingDate {
    let m = max(1, min(12, month));
    let max_d = days_in_month(year, m);
    BillingDate { year: year, month: m, day: max(1, min(max_d, day)) }
}

fn billing_date_add_months(d: BillingDate, delta: i64) -> BillingDate {
    let total = d.year * 12 + (d.month - 1) + delta;
    var y = total / 12;
    var rem = total % 12;
    if rem < 0 { rem += 12; y -= 1; }
    let m = rem + 1;
    let day = min(d.day, days_in_month(y, m));
    BillingDate { year: y, month: m, day: day }
}

fn weekday_monday_zero(year: i64, month: i64, day: i64) -> i64 {
    let t: i64[12] = [0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4];
    var y = year;
    if month < 3 { y -= 1; }
    let mi = max(0, min(11, month - 1));
    var sun = (y + y / 4 - y / 100 + y / 400 + t[mi] + day) % 7;
    if sun < 0 { sun += 7; }
    (sun + 6) % 7
}

fn en_month_short(m: i64) -> const u8[:] {
    match m {
        1 => "Jan",
        2 => "Feb",
        3 => "Mar",
        4 => "Apr",
        5 => "May",
        6 => "Jun",
        7 => "Jul",
        8 => "Aug",
        9 => "Sep",
        10 => "Oct",
        11 => "Nov",
        _ => "Dec",
    }
}

fn en_month_full(m: i64) -> const u8[:] {
    match m {
        1 => "January",
        2 => "February",
        3 => "March",
        4 => "April",
        5 => "May",
        6 => "June",
        7 => "July",
        8 => "August",
        9 => "September",
        10 => "October",
        11 => "November",
        _ => "December",
    }
}

fn billing_date_display(d: BillingDate, en: bool) -> u8[..48] {
    var out: u8[..48] = [];
    let s = if en {
        str(d.day, " ", en_month_short(d.month), " ", d.year)
    } else {
        str(d.year, "年", d.month, "月", d.day, "日")
    };
    set_u8_48(out, s);
    out
}

/// Phase duration options for `BillingSchedule`.
enum PhaseDuration {
    Milestone,
    OneMonth,
    ThreeMonths,
    SixMonths,
    TwelveMonths,
    TwentyFourMonths,
}

fn duration_months(d: PhaseDuration) -> i64 {
    match d {
        Milestone => 0,
        OneMonth => 1,
        ThreeMonths => 3,
        SixMonths => 6,
        TwelveMonths => 12,
        TwentyFourMonths => 24,
    }
}

fn duration_label(d: PhaseDuration, ui: const kui_ui::Ui&) -> const u8[:] {
    match d {
        Milestone => kui::tr(ui, "Milestone", "里程碑结算"),
        OneMonth => kui::tr(ui, "1 month", "1 个月"),
        ThreeMonths => kui::tr(ui, "3 months", "3 个月"),
        SixMonths => kui::tr(ui, "6 months", "6 个月"),
        TwelveMonths => kui::tr(ui, "12 months", "12 个月"),
        TwentyFourMonths => kui::tr(ui, "24 months", "24 个月"),
    }
}

fn duration_hint(d: PhaseDuration, ui: const kui_ui::Ui&) -> const u8[:] {
    match d {
        Milestone => kui::tr(ui, "Single phase", "单次阶段交付"),
        OneMonth => kui::tr(ui, "1 cycle", "1 个月度周期"),
        ThreeMonths => kui::tr(ui, "1 quarter", "1 个季度周期"),
        SixMonths => kui::tr(ui, "2 quarters", "半年期合同"),
        TwelveMonths => kui::tr(ui, "Annual term", "年度标准合同"),
        TwentyFourMonths => kui::tr(ui, "2-year term", "两年期合同"),
    }
}

/// Billing repeat cadence for a product line.
enum RepeatCadence {
    Once,
    Monthly,
    Quarterly,
    Yearly,
}

fn cadence_occurrences(c: RepeatCadence, dur: PhaseDuration) -> i64 {
    let m = max(1, duration_months(dur));
    match c {
        Once => 1,
        Monthly => m,
        Quarterly => max(1, (m + 2) / 3),
        Yearly => max(1, (m + 11) / 12),
    }
}

fn cadence_short(c: RepeatCadence, ui: const kui_ui::Ui&) -> const u8[:] {
    match c {
        Once => kui::tr(ui, "Once", "一次性"),
        Monthly => kui::tr(ui, "Monthly", "按月"),
        Quarterly => kui::tr(ui, "Quarterly", "按季"),
        Yearly => kui::tr(ui, "Yearly", "按年"),
    }
}

fn cadence_menu(c: RepeatCadence, ui: const kui_ui::Ui&) -> const u8[:] {
    match c {
        Once => kui::tr(ui, "Once", "一次性计费"),
        Monthly => kui::tr(ui, "Every month", "每月重复"),
        Quarterly => kui::tr(ui, "Every quarter", "每季度重复"),
        Yearly => kui::tr(ui, "Every year", "每年重复"),
    }
}

fn cadence_suffix(c: RepeatCadence, ui: const kui_ui::Ui&) -> const u8[:] {
    match c {
        Once => "",
        Monthly => kui::tr(ui, "/ mo", "/ 月"),
        Quarterly => kui::tr(ui, "/ qtr", "/ 季"),
        Yearly => kui::tr(ui, "/ yr", "/ 年"),
    }
}

/// Invoice timing for a product row.
enum BillingTiming {
    InAdvance,
    InArrears,
}

fn timing_inline(t: BillingTiming, ui: const kui_ui::Ui&) -> const u8[:] {
    match t {
        InAdvance => kui::tr(ui, "billed in advance", "预付计费 (In advance)"),
        InArrears => kui::tr(ui, "billed in arrears", "后付计费 (In arrears)"),
    }
}

fn timing_menu(t: BillingTiming, ui: const kui_ui::Ui&) -> const u8[:] {
    match t {
        InAdvance => kui::tr(ui, "In advance", "期初预付 (In advance)"),
        InArrears => kui::tr(ui, "In arrears", "期末后付 (In arrears)"),
    }
}

/// Catalog entry offered under the `+ Add product` menu.
struct BillingCatalogItem {
    id: u8[..32] = [],
    name: u8[..64] = [],
    name_zh: u8[..64] = [],
    repeat: RepeatCadence = RepeatCadence.Monthly,
    price: f64 = 0.0,
}

/// Kind of a row in `BillingSchedule`.
enum ScheduleLineKind {
    Product,
    Discount,
    Minimum,
}

/// One line item inside `BillingSchedule`.
struct ScheduleLine {
    id: u8[..32] = [],
    kind: ScheduleLineKind = ScheduleLineKind.Product,
    name: u8[..64] = [],
    name_zh: u8[..64] = [],
    repeat: RepeatCadence = RepeatCadence.Once,
    timing: BillingTiming = BillingTiming.InAdvance,
    price: f64 = 0.0,
    code: u8[..32] = [],
    percent: f64 = 0.0,
    min_amount: f64 = 0.0,
}

/// Computed financial summary for `BillingSchedule`.
struct BillingTotals {
    first_subtotal: f64 = 0.0,
    first_discount: f64 = 0.0,
    first_invoice: f64 = 0.0,
    phase_subtotal: f64 = 0.0,
    phase_discount: f64 = 0.0,
    phase_total: f64 = 0.0,
    minimum_applied: bool = false,
}

/// Snapshot emitted via `BillingScheduleEvent.Changed`.
struct BillingScheduleSnapshot {
    phase: u8[..64] = [],
    start: BillingDate = BillingDate { .. },
    duration: PhaseDuration = PhaseDuration.Milestone,
    totals: BillingTotals = BillingTotals { .. },
}

/// Typed events emitted by `BillingSchedule`.
enum BillingScheduleEvent {
    None,
    Changed,
    LineAdded,
    LineRemoved,
}

enum ActivePopover {
    None,
    Calendar,
    Duration,
    Catalog,
    LineRepeat,
    LineTiming,
}

struct LineEditorSlot {
    line_id: u8[..32] = [],
    value_editor: kui::Editor = kui::Editor { .. },
    has_code: bool = false,
    code_editor: kui::Editor = kui::Editor { .. },
}

fn set_u8_32(dst: u8[..32]&, src: const u8[:]) {
    dst.resize(0);
    let n = min(src.len, 32);
    for i in 0..n { dst.push(src[i]); }
}

fn set_u8_48(dst: u8[..48]&, src: const u8[:]) {
    dst.resize(0);
    let n = min(src.len, 48);
    for i in 0..n { dst.push(src[i]); }
}

fn set_u8_64(dst: u8[..64]&, src: const u8[:]) {
    dst.resize(0);
    let n = min(src.len, 64);
    for i in 0..n { dst.push(src[i]); }
}

fn bytes_eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len {
        if a[i] != b[i] { return false; }
    }
    true
}

fn format_money(val: f64) -> u8[..32] {
    var out: u8[..32] = [];
    let safe = max(0.0, val);
    let cents = ((safe * 100.0 + 0.5) as i64);
    let whole = cents / 100;
    let frac = cents % 100;
    // Group thousands
    var digits: u8[..20] = [];
    if whole == 0 {
        digits.push('0');
    } else {
        var tmp = whole;
        var grp: i64 = 0;
        while tmp > 0 {
            if grp > 0 && (grp % 3) == 0 { digits.push(','); }
            digits.push(('0' + (tmp % 10)) as u8);
            tmp /= 10;
            grp += 1;
        }
    }
    var i = digits.len - 1;
    while i >= 0 {
        out.push(digits[i]);
        i -= 1;
    }
    out.push('.');
    out.push(('0' + (frac / 10)) as u8);
    out.push(('0' + (frac % 10)) as u8);
    out
}

fn format_pct(val: f64) -> u8[..16] {
    var out: u8[..16] = [];
    let tenths = ((max(0.0, min(100.0, val)) * 10.0 + 0.5) as i64);
    let w = tenths / 10;
    let f = tenths % 10;
    let s = if f == 0 { str(w) } else { str(w, ".", f) };
    let n = min(s.len, 16);
    for i in 0..n { out.push(s[i]); }
    out
}

struct ParsedNum {
    ok: bool = false,
    val: f64 = 0.0,
}

fn parse_amount(raw: const u8[:]) -> ParsedNum {
    var int_p: f64 = 0.0;
    var frac_p: f64 = 0.0;
    var frac_d: f64 = 1.0;
    var in_frac = false;
    var digits: i64 = 0;
    for i in 0..raw.len {
        let c = raw[i];
        if c == ',' || c == ' ' || c == '$' || c == '%' { continue; }
        if c == '.' && !in_frac { in_frac = true; continue; }
        if c >= '0' && c <= '9' {
            if in_frac { frac_p = frac_p * 10.0 + (c - '0'); frac_d *= 10.0; }
            else { int_p = int_p * 10.0 + (c - '0'); }
            digits += 1;
        } else {
            return ParsedNum { ok: false, val: 0.0 };
        }
    }
    if digits == 0 { return ParsedNum { ok: false, val: 0.0 }; }
    ParsedNum { ok: true, val: int_p + frac_p / frac_d }
}

root struct BillingSchedule {
    initialized: bool = false,
    id_str: u8[..64] = [],
    title: u8[..64] = [],
    title_zh: u8[..64] = [],
    phase: u8[..64] = [],
    currency: u8[..8] = [],
    start: BillingDate = BillingDate { .. },
    duration: PhaseDuration = PhaseDuration.Milestone,
    catalog: BillingCatalogItem[>..] = [],
    lines: ScheduleLine[>..] = [],
    line_editors: LineEditorSlot[>..] = [],
    next_seq: i64 = 10,
    popover: ActivePopover = ActivePopover.None,
    popover_line_idx: i64 = -1,
    cal_year: i64 = 2026,
    cal_month: i64 = 1,
    phase_editor: kui::Editor = kui::Editor { .. },
    loading: bool = false,
    empty: bool = false,
    last_event: BillingScheduleEvent = BillingScheduleEvent.None,
}

fn seed_catalog(st: BillingSchedule&) {
    st.catalog.resize(0);
    var c0 = BillingCatalogItem { .. };
    set_u8_32(c0.id, "platform");
    set_u8_64(c0.name, "Platform license");
    set_u8_64(c0.name_zh, "平台基础订阅许可");
    c0.repeat = RepeatCadence.Monthly;
    c0.price = 1200.0;
    st.catalog.push(c0);

    var c1 = BillingCatalogItem { .. };
    set_u8_32(c1.id, "seats");
    set_u8_64(c1.name, "Enterprise seats (25)");
    set_u8_64(c1.name_zh, "企业版席位包 (25 席)");
    c1.repeat = RepeatCadence.Monthly;
    c1.price = 750.0;
    st.catalog.push(c1);

    var c2 = BillingCatalogItem { .. };
    set_u8_32(c2.id, "support");
    set_u8_64(c2.name, "Dedicated support");
    set_u8_64(c2.name_zh, "专属技术支持");
    c2.repeat = RepeatCadence.Quarterly;
    c2.price = 2400.0;
    st.catalog.push(c2);

    var c3 = BillingCatalogItem { .. };
    set_u8_32(c3.id, "setup-kit");
    set_u8_64(c3.name, "Set-up & onboarding");
    set_u8_64(c3.name_zh, "实施与导入服务");
    c3.repeat = RepeatCadence.Once;
    c3.price = 4999.0;
    st.catalog.push(c3);

    var c4 = BillingCatalogItem { .. };
    set_u8_32(c4.id, "soc2");
    set_u8_64(c4.name, "Compliance & SSO");
    set_u8_64(c4.name_zh, "合规审计与单点登录");
    c4.repeat = RepeatCadence.Yearly;
    c4.price = 3600.0;
    st.catalog.push(c4);
}

fn ensure_line_editor(st: BillingSchedule&, line: const ScheduleLine&) {
    for i in 0..st.line_editors.len {
        if bytes_eq(st.line_editors[i].line_id, line.id) { return; }
    }
    var slot = LineEditorSlot { .. };
    set_u8_32(slot.line_id, line.id);
    slot.value_editor = kui::editor_new(str(st.id_str, "-val-", line.id), kui::InputMode.InlineSingle, "0.00");
    match line.kind {
        Product => {
            slot.value_editor.set_text(format_money(line.price));
        },
        Discount => {
            slot.value_editor.set_text(format_pct(line.percent));
            slot.has_code = true;
            slot.code_editor = kui::editor_new(str(st.id_str, "-code-", line.id), kui::InputMode.InlineSingle, "COUPON");
            slot.code_editor.set_text(line.code);
        },
        Minimum => {
            slot.value_editor.set_text(format_money(line.min_amount));
        },
    }
    st.line_editors.push(slot);
}

fn find_editor_slot(st: const BillingSchedule&, lid: const u8[:]) -> i64 {
    for i in 0..st.line_editors.len {
        if bytes_eq(st.line_editors[i].line_id, lid) { return i; }
    }
    -1
}

fn init_billing_schedule(st: BillingSchedule&, id: const u8[:]) {
    if st.initialized { return; }
    st.initialized = true;
    set_u8_64(st.id_str, id);
    set_u8_64(st.title, "Create a billing schedule");
    set_u8_64(st.title_zh, "创建计费排期阶段");
    set_u8_64(st.phase, "Build-out phase");
    st.currency.resize(0);
    st.currency.push('$');
    st.start = billing_date_new(2026, 1, 1);
    st.duration = PhaseDuration.Milestone;
    st.next_seq = 10;
    st.popover = ActivePopover.None;
    st.popover_line_idx = -1;
    st.cal_year = 2026;
    st.cal_month = 1;
    st.phase_editor = kui::editor_new(str(id, "-phase-ed"), kui::InputMode.InlineSingle, "Phase name");
    st.phase_editor.set_text(st.phase);
    st.loading = false;
    st.empty = false;
    st.last_event = BillingScheduleEvent.None;
    seed_catalog(st);

    st.lines.resize(0);
    st.line_editors.resize(0);
    var l0 = ScheduleLine { .. };
    set_u8_32(l0.id, "setup");
    l0.kind = ScheduleLineKind.Product;
    set_u8_64(l0.name, "Set-up fee");
    set_u8_64(l0.name_zh, "实施部署费");
    l0.repeat = RepeatCadence.Once;
    l0.timing = BillingTiming.InAdvance;
    l0.price = 4999.0;
    st.lines.push(l0);
    ensure_line_editor(st, l0);
}

fn has_discount(st: const BillingSchedule&) -> bool {
    for i in 0..st.lines.len {
        if st.lines[i].kind == ScheduleLineKind.Discount { return true; }
    }
    false
}

fn has_minimum(st: const BillingSchedule&) -> bool {
    for i in 0..st.lines.len {
        if st.lines[i].kind == ScheduleLineKind.Minimum { return true; }
    }
    false
}

fn compute_totals(st: const BillingSchedule&) -> BillingTotals {
    var first_sub: f64 = 0.0;
    var phase_sub: f64 = 0.0;
    var disc_pct: f64 = 0.0;
    var min_floor: f64 = 0.0;
    for i in 0..st.lines.len {
        let ln = st.lines[i];
        match ln.kind {
            Product => {
                let u = max(0.0, ln.price);
                let occ = cadence_occurrences(ln.repeat, st.duration);
                phase_sub += u * occ;
                if ln.timing == BillingTiming.InAdvance { first_sub += u; }
            },
            Discount => {
                disc_pct = min(100.0, disc_pct + max(0.0, min(100.0, ln.percent)));
            },
            Minimum => {
                min_floor = max(min_floor, max(0.0, ln.min_amount));
            },
        }
    }
    let rate = disc_pct / 100.0;
    let first_disc = first_sub * rate;
    let first_inv = max(0.0, first_sub - first_disc);
    let phase_disc = phase_sub * rate;
    let disc_phase = max(0.0, phase_sub - phase_disc);
    let min_applied = min_floor > disc_phase + 0.004;
    let phase_tot = max(disc_phase, min_floor);
    BillingTotals {
        first_subtotal: first_sub,
        first_discount: first_disc,
        first_invoice: first_inv,
        phase_subtotal: phase_sub,
        phase_discount: phase_disc,
        phase_total: phase_tot,
        minimum_applied: min_applied,
    }
}

fn add_catalog_product(st: BillingSchedule&, idx: i64) {
    if idx < 0 || idx >= st.catalog.len { return; }
    let cat = st.catalog[idx];
    st.next_seq += 1;
    var ln = ScheduleLine { .. };
    set_u8_32(ln.id, str("prod-", st.next_seq));
    ln.kind = ScheduleLineKind.Product;
    set_u8_64(ln.name, cat.name);
    set_u8_64(ln.name_zh, cat.name_zh);
    ln.repeat = cat.repeat;
    ln.timing = BillingTiming.InAdvance;
    ln.price = cat.price;
    st.lines.push(ln);
    ensure_line_editor(st, ln);
    st.empty = false;
    st.popover = ActivePopover.None;
    st.last_event = BillingScheduleEvent.LineAdded;
}

fn remove_line_at(st: BillingSchedule&, idx: i64) {
    if idx < 0 || idx >= st.lines.len { return; }
    for i in idx..(st.lines.len - 1) { st.lines[i] = st.lines[i + 1]; }
    st.lines.resize(st.lines.len - 1);
    st.popover = ActivePopover.None;
    st.popover_line_idx = -1;
    st.last_event = BillingScheduleEvent.LineRemoved;
}

fn render_inline_ed(ed: kui::Editor&, ui: kui_ui::Ui&, size_px: f32, ink: kgpui::Hsla, bold: bool) -> kui_ui::El, kui::EditEvent {
    let ev = ed.handle_input(ui);
    let focused = ui.is_focused(ed.id);
    if ui.was_clicked(ed.id) { ui.set_focus(ed.id); }
    let disp = if ed.value.len > 0 { ed.value } else { ed.placeholder };
    var t = kui_ui::text_el(ui, disp).text_size(size_px).text_color(ink).whitespace_nowrap();
    if bold { t = t.font_medium(); }
    var box = kui_ui::div(ui)
        .id_u64(ed.id)
        .role(kgpui::Role.TextInput)
        .tab_index(0)
        .flex_1()
        .min_w(0.0)
        .h(20.0)
        .flex_row()
        .items_center()
        .overflow_hidden()
        .cursor_text()
        .child(t);
    if focused {
        box = box.child(kui_ui::div(ui).w(1.5).h(12.0).ml(1.0).bg(ink));
    }
    return box, ev;
}

fn render_calendar_popover(st: BillingSchedule&, ui: kui_ui::Ui&, p: kui::ProPalette, base: u64) -> kui_ui::El {
    let en = !ui.chinese;
    let heading = if en {
        str(en_month_full(st.cal_month), " ", st.cal_year)
    } else {
        str(st.cal_year, "年 ", st.cal_month, "月")
    };
    let prev_id = kui_ui::eid_index(base, 700);
    let next_id = kui_ui::eid_index(base, 701);
    if ui.was_clicked(prev_id) {
        let pm = billing_date_add_months(billing_date_new(st.cal_year, st.cal_month, 1), -1);
        st.cal_year = pm.year;
        st.cal_month = pm.month;
    }
    if ui.was_clicked(next_id) {
        let nm = billing_date_add_months(billing_date_new(st.cal_year, st.cal_month, 1), 1);
        st.cal_year = nm.year;
        st.cal_month = nm.month;
    }

    let dows_en: const u8[:][7] = ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"];
    let dows_zh: const u8[:][7] = ["一", "二", "三", "四", "五", "六", "日"];
    var dow_row = kui_ui::div(ui).w_full().flex_row().items_center();
    for di in 0..7 {
        dow_row = dow_row.child(
            kui_ui::div(ui)
                .flex_1()
                .h(22.0)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::text_el(ui, if en { dows_en[di] } else { dows_zh[di] }).text_size(11.0).text_color(p.muted))
        );
    }

    let start_off = weekday_monday_zero(st.cal_year, st.cal_month, 1);
    let cur_days = days_in_month(st.cal_year, st.cal_month);
    let prev_m = billing_date_add_months(billing_date_new(st.cal_year, st.cal_month, 1), -1);
    let prev_days = days_in_month(prev_m.year, prev_m.month);
    let next_m = billing_date_add_months(billing_date_new(st.cal_year, st.cal_month, 1), 1);

    var grid = kui_ui::div(ui).w_full().flex_col().gap(2.0);
    for wk in 0..6 {
        var wrow = kui_ui::div(ui).w_full().flex_row().items_center().gap(2.0);
        for col in 0..7 {
            let ci = wk * 7 + col;
            var cd = billing_date_new(st.cal_year, st.cal_month, 1);
            var in_m = true;
            if ci < start_off {
                let d = prev_days - (start_off - 1 - ci);
                cd = billing_date_new(prev_m.year, prev_m.month, d);
                in_m = false;
            } else if ci - start_off < cur_days {
                let d = ci - start_off + 1;
                cd = billing_date_new(st.cal_year, st.cal_month, d);
                in_m = true;
            } else {
                let d = ci - start_off - cur_days + 1;
                cd = billing_date_new(next_m.year, next_m.month, d);
                in_m = false;
            }
            let picked = cd.year == st.start.year && cd.month == st.start.month && cd.day == st.start.day;
            let did = kui_ui::eid_index(base, 710 + ci);
            if ui.was_clicked(did) {
                st.start = cd;
                st.popover = ActivePopover.None;
                st.last_event = BillingScheduleEvent.Changed;
            }
            var dtxt = kui_ui::text_el(ui, str(cd.day))
                .text_size(12.0)
                .text_color(if picked { p.on_primary } else if in_m { p.ink } else { p.faint });
            if picked { dtxt = dtxt.font_semibold(); }
            wrow = wrow.child(
                kui_ui::div(ui)
                    .id_u64(did)
                    .role(kgpui::Role.Button)
                    .aria_label(str(cd.year, "-", cd.month, "-", cd.day))
                    .tab_index(0)
                    .flex_1()
                    .h(28.0)
                    .rounded(6.0)
                    .bg(if picked { p.primary } else { kgpui::transparent_black() })
                    .hover_bg(if picked { p.primary } else { p.hover })
                    .cursor_pointer()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(dtxt)
            );
        }
        grid = grid.child(wrow);
    }

    kui_ui::div(ui)
        .w(252.0)
        .mt(6.0)
        .p(8.0)
        .rounded(10.0)
        .bg(p.panel)
        .border_1()
        .border_color(p.line_strong)
        .shadow_md()
        .flex_col()
        .gap(4.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .pl(6.0)
                .flex_row()
                .items_center()
                .justify_between()
                .child(kui_ui::text_el(ui, heading).text_size(12.5).font_medium().text_color(p.ink))
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(2.0)
                        .child(
                            kui_ui::div(ui)
                                .id_u64(prev_id)
                                .role(kgpui::Role.Button)
                                .aria_label(kui::tr(ui, "Previous month", "上个月"))
                                .tab_index(0)
                                .size(26.0)
                                .rounded(6.0)
                                .hover_bg(p.hover)
                                .cursor_pointer()
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .child(kui::pro_icon(ui, kui::ProIcon.ChevronLeft, 14.0, p.muted))
                        )
                        .child(
                            kui_ui::div(ui)
                                .id_u64(next_id)
                                .role(kgpui::Role.Button)
                                .aria_label(kui::tr(ui, "Next month", "下个月"))
                                .tab_index(0)
                                .size(26.0)
                                .rounded(6.0)
                                .hover_bg(p.hover)
                                .cursor_pointer()
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 14.0, p.muted))
                        )
                )
        )
        .child(dow_row)
        .child(grid)
}

fn render(st: BillingSchedule&, ui: kui_ui::Ui&) -> kui_ui::El {
    init_billing_schedule(st, "billing-schedule");
    let p = kui::pro_palette();
    let en = !ui.chinese;
    let narrow = ui.viewport_w < 540.0;
    let base = kui_ui::eid_hash(st.id_str);

    if ui.key_pressed_named("Escape") && st.popover != ActivePopover.None {
        st.popover = ActivePopover.None;
    }

    if st.loading {
        return kui_ui::div(ui)
            .w_full()
            .max_w(560.0)
            .rounded(10.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .p(14.0)
            .flex_col()
            .gap(12.0)
            .child(kui::pro_skeleton_bar(ui, 190.0, 16.0))
            .child(kui::pro_skeleton_bar(ui, 260.0, 12.0))
            .child(kui::pro_skeleton_bar(ui, 500.0, 56.0))
            .child(kui::pro_skeleton_bar(ui, 500.0, 38.0));
    }

    // Header: Title + editable phase name + start -> end summary
    let phase_ed, phase_ev = render_inline_ed(st.phase_editor, ui, 13.0, p.ink, true);
    if phase_ev == kui::EditEvent.Changed || phase_ev == kui::EditEvent.Submitted {
        if st.phase_editor.text_value().len > 0 {
            set_u8_64(st.phase, st.phase_editor.text_value());
            st.last_event = BillingScheduleEvent.Changed;
        }
    }
    let start_disp = billing_date_display(st.start, en);
    let dur_m = duration_months(st.duration);
    var end_disp: u8[..48] = [];
    if dur_m > 0 {
        end_disp = billing_date_display(billing_date_add_months(st.start, dur_m), en);
    } else {
        set_u8_48(end_disp, duration_label(st.duration, ui));
    }

    let header = kui_ui::div(ui)
        .w_full()
        .pt(14.0)
        .px_pad(14.0)
        .pb(12.0)
        .flex_col()
        .gap(4.0)
        .child(kui_ui::text_el(ui, if en { st.title } else { st.title_zh }).text_size(15.0).font_medium().text_color(p.strong))
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .w(128.0)
                        .h(22.0)
                        .px_pad(5.0)
                        .rounded(5.0)
                        .hover_bg(p.hover)
                        .flex_row()
                        .items_center()
                        .child(phase_ed)
                )
                .child(kui_ui::text_el(ui, "·").text_size(13.0).text_color(p.faint))
                .child(kui_ui::text_el(ui, start_disp).text_size(13.0).text_color(p.text).whitespace_nowrap())
                .child(kui::pro_icon(ui, kui::ProIcon.ArrowRight, 13.5, p.faint))
                .child(kui_ui::text_el(ui, end_disp).text_size(13.0).text_color(p.text).whitespace_nowrap())
        );

    // Start date & Duration pickers
    let cal_open = st.popover == ActivePopover.Calendar;
    let dur_open = st.popover == ActivePopover.Duration;
    let start_btn_id = kui_ui::eid_index(base, 1);
    let dur_btn_id = kui_ui::eid_index(base, 2);
    if ui.was_clicked(start_btn_id) {
        if cal_open { st.popover = ActivePopover.None; }
        else {
            st.popover = ActivePopover.Calendar;
            st.cal_year = st.start.year;
            st.cal_month = st.start.month;
        }
    }
    if ui.was_clicked(dur_btn_id) {
        st.popover = if dur_open { ActivePopover.None } else { ActivePopover.Duration };
    }

    let start_field = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .flex_col()
        .gap(5.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Start date", "开始日期")).text_size(12.0).text_color(p.text))
        .child(
            kui_ui::div(ui)
                .id_u64(start_btn_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Start date", "开始日期"))
                .tab_index(0)
                .w_full()
                .h(32.0)
                .pl(10.0)
                .pr(8.0)
                .rounded(8.0)
                .bg(p.card)
                .hover_bg(p.hover)
                .border_1()
                .border_color(if cal_open { p.focus } else { p.line_strong })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_between()
                .child(kui_ui::text_el(ui, start_disp).text_size(13.0).text_color(p.ink).whitespace_nowrap())
                .child(kui::pro_icon(ui, kui::ProIcon.Calendar, 15.0, p.muted))
        );

    let dur_active = st.duration != PhaseDuration.Milestone;
    let dur_field = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .flex_col()
        .gap(5.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Duration", "持续周期")).text_size(12.0).text_color(p.text))
        .child(
            kui_ui::div(ui)
                .id_u64(dur_btn_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Duration", "持续周期"))
                .tab_index(0)
                .w_full()
                .h(32.0)
                .pl(10.0)
                .pr(8.0)
                .rounded(8.0)
                .bg(if dur_active { p.accent_soft } else { p.card })
                .hover_bg(if dur_active { p.accent_soft } else { p.hover })
                .border_1()
                .border_color(if dur_open { p.focus } else if dur_active { p.blue.opacity(0.38) } else { p.line_strong })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_between()
                .child(kui_ui::text_el(ui, duration_label(st.duration, ui)).text_size(13.0).text_color(p.ink).whitespace_nowrap())
                .child(kui::pro_icon(ui, if dur_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 14.5, p.muted))
        );

    var fields_row = kui_ui::div(ui).w_full().px_pad(14.0).pb(12.0).gap(10.0);
    if narrow { fields_row = fields_row.flex_col().child(start_field).child(dur_field); }
    else { fields_row = fields_row.flex_row().child(start_field).child(dur_field); }

    // Popover drawer for Calendar or Duration
    var top_pop = kui_ui::div(ui);
    if cal_open {
        top_pop = kui_ui::div(ui)
            .w_full()
            .px_pad(14.0)
            .pb(12.0)
            .child(render_calendar_popover(st, ui, p, base));
    } else if dur_open {
        let all_durs: PhaseDuration[6] = [
            PhaseDuration.Milestone,
            PhaseDuration.OneMonth,
            PhaseDuration.ThreeMonths,
            PhaseDuration.SixMonths,
            PhaseDuration.TwelveMonths,
            PhaseDuration.TwentyFourMonths,
        ];
        var dmenu = kui_ui::div(ui)
            .w_full()
            .p(5.0)
            .rounded(9.0)
            .bg(p.panel)
            .border_1()
            .border_color(p.line_strong)
            .shadow_md()
            .flex_row()
            .flex_wrap()
            .gap(4.0);
        for di in 0..6 {
            let opt = all_durs[di];
            let sel = opt == st.duration;
            let did = kui_ui::eid_index(base, 20 + di);
            if ui.was_clicked(did) {
                st.duration = opt;
                st.popover = ActivePopover.None;
                st.last_event = BillingScheduleEvent.Changed;
            }
            var item = kui_ui::div(ui)
                .id_u64(did)
                .role(kgpui::Role.Button)
                .aria_label(duration_label(opt, ui))
                .tab_index(0)
                .px_pad(9.0)
                .py_pad(5.0)
                .rounded(6.0)
                .bg(if sel { p.accent_soft } else { p.card })
                .hover_bg(if sel { p.accent_soft } else { p.hover })
                .border_1()
                .border_color(if sel { p.blue.opacity(0.45) } else { p.line })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .child(kui_ui::text_el(ui, duration_label(opt, ui)).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, duration_hint(opt, ui)).text_size(10.5).text_color(p.muted).whitespace_nowrap())
                );
            if sel { item = item.child(kui::pro_icon(ui, kui::ProIcon.Check, 12.5, p.blue)); }
            dmenu = dmenu.child(item);
        }
        top_pop = kui_ui::div(ui).w_full().px_pad(14.0).pb(12.0).child(dmenu);
    }

    // Schedule lines table
    var rm_line_idx: i64 = -1;
    var table_section = kui_ui::div(ui).w_full();
    if st.empty || st.lines.len == 0 {
        let eadd_btn, eadd_hit = kui::pro_btn(
            ui,
            str(st.id_str, "-empty-add"),
            kui::tr(ui, "Add product", "添加产品"),
            kui::ProBtnStyle.Primary,
            28.0,
        );
        if eadd_hit { add_catalog_product(st, 0); }
        table_section = kui_ui::div(ui)
            .w_full()
            .border_t_1()
            .border_b_1()
            .border_color(p.line)
            .p(16.0)
            .flex_col()
            .items_center()
            .gap(10.0)
            .child(kui::pro_empty_state(
                ui,
                kui::ProIcon.Coins,
                kui::tr(ui, "No billing lines yet", "暂无计费明细行"),
                kui::tr(ui, "Add a product, discount, or minimum commitment to build this billing phase.", "点击下方按钮添加订阅产品、优惠折扣或最低消费承诺。"),
            ))
            .child(eadd_btn);
    } else {
        var rows_col = kui_ui::div(ui).w_full().flex_col();
        if !narrow {
            rows_col = rows_col.child(
                kui_ui::div(ui)
                    .w_full()
                    .h(30.0)
                    .pl(14.0)
                    .pr(40.0)
                    .border_t_1()
                    .border_b_1()
                    .border_color(p.line)
                    .flex_row()
                    .items_center()
                    .gap(10.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "NAME", "计费项目")).flex_1().text_size(10.5).font_medium().text_color(p.muted))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "REPEATS", "周期")).w(124.0).flex_none().text_size(10.5).font_medium().text_color(p.muted))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "PRICE", "单价")).w(176.0).flex_none().text_size(10.5).font_medium().text_color(p.muted))
            );
        }

        for li in 0..st.lines.len {
            let ln = st.lines[li];
            let slot_i = find_editor_slot(st, ln.id);
            let rm_btn, rm_hit = kui::pro_icon_btn(
                ui,
                str(st.id_str, "-rm-line-", li),
                kui::ProIcon.Close,
                kui::tr(ui, "Remove", "移除"),
                24.0,
                false,
            );
            if rm_hit { rm_line_idx = li; }

            var line_block = kui_ui::div(ui)
                .w_full()
                .border_b_1()
                .border_color(p.line)
                .flex_col();

            if ln.kind == ScheduleLineKind.Product {
                let occ = cadence_occurrences(ln.repeat, st.duration);
                let line_sub = max(0.0, ln.price) * occ;
                var name_cell = kui_ui::div(ui)
                    .flex_1()
                    .min_w(0.0)
                    .flex_col()
                    .gap(2.0)
                    .child(kui_ui::text_el(ui, if en { ln.name } else { ln.name_zh }).text_size(13.0).font_medium().text_color(p.ink));
                if occ > 1 {
                    name_cell = name_cell.child(
                        kui_ui::text_el(ui, str(occ, "× · ", st.currency, format_money(line_sub)))
                            .text_size(11.0)
                            .font_medium()
                            .text_color(p.muted)
                    );
                }

                let rep_open = st.popover == ActivePopover.LineRepeat && st.popover_line_idx == li;
                let rep_btn_id = kui_ui::eid_index(base, 100 + li * 10);
                if ui.was_clicked(rep_btn_id) {
                    if rep_open { st.popover = ActivePopover.None; }
                    else { st.popover = ActivePopover.LineRepeat; st.popover_line_idx = li; }
                }
                let rep_cell = kui_ui::div(ui)
                    .w(124.0)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .child(
                        kui_ui::div(ui)
                            .id_u64(rep_btn_id)
                            .role(kgpui::Role.Button)
                            .aria_label(cadence_short(ln.repeat, ui))
                            .tab_index(0)
                            .h(24.0)
                            .px_pad(6.0)
                            .rounded(6.0)
                            .bg(if rep_open { p.chip } else { kgpui::transparent_black() })
                            .hover_bg(p.chip)
                            .cursor_pointer()
                            .flex_row()
                            .items_center()
                            .gap(5.0)
                            .child(kui_ui::svg_el(ui, SVG_REPEAT, 13.0, 24.0, p.muted))
                            .child(kui_ui::text_el(ui, cadence_short(ln.repeat, ui)).text_size(12.0).text_color(if rep_open { p.ink } else { p.text }).whitespace_nowrap())
                            .child(kui::pro_icon(ui, if rep_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 11.5, p.muted))
                    );

                var val_box = kui_ui::div(ui);
                if slot_i >= 0 {
                    let ved, vev = render_inline_ed(st.line_editors[slot_i].value_editor, ui, 12.5, p.ink, false);
                    if vev == kui::EditEvent.Changed || vev == kui::EditEvent.Submitted {
                        let pr = parse_amount(st.line_editors[slot_i].value_editor.text_value());
                        if pr.ok {
                            st.lines[li].price = max(0.0, min(9999999.0, pr.val));
                            st.last_event = BillingScheduleEvent.Changed;
                        }
                    }
                    val_box = kui_ui::div(ui)
                        .w(74.0)
                        .h(24.0)
                        .px_pad(5.0)
                        .rounded(5.0)
                        .bg(p.subtle)
                        .border_1()
                        .border_color(p.line)
                        .flex_row()
                        .items_center()
                        .child(ved);
                }

                let tim_open = st.popover == ActivePopover.LineTiming && st.popover_line_idx == li;
                let tim_btn_id = kui_ui::eid_index(base, 101 + li * 10);
                if ui.was_clicked(tim_btn_id) {
                    if tim_open { st.popover = ActivePopover.None; }
                    else { st.popover = ActivePopover.LineTiming; st.popover_line_idx = li; }
                }

                let unit_sfx = cadence_suffix(ln.repeat, ui);
                var price_top = kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(4.0)
                    .child(kui_ui::text_el(ui, st.currency).text_size(12.5).font_medium().text_color(p.muted))
                    .child(val_box);
                if unit_sfx.len > 0 {
                    price_top = price_top.child(kui_ui::text_el(ui, unit_sfx).text_size(11.5).text_color(p.muted).whitespace_nowrap());
                }
                price_top = price_top.child(rm_btn);

                let price_cell = kui_ui::div(ui)
                    .w(if narrow { 200.0 } else { 206.0 })
                    .flex_none()
                    .flex_col()
                    .items_end()
                    .gap(2.0)
                    .child(price_top)
                    .child(
                        kui_ui::div(ui)
                            .id_u64(tim_btn_id)
                            .role(kgpui::Role.Button)
                            .aria_label(timing_inline(ln.timing, ui))
                            .tab_index(0)
                            .mr(26.0)
                            .h(19.0)
                            .px_pad(5.0)
                            .rounded(5.0)
                            .bg(if tim_open { p.chip } else { kgpui::transparent_black() })
                            .hover_bg(p.chip)
                            .cursor_pointer()
                            .flex_row()
                            .items_center()
                            .gap(3.0)
                            .child(kui_ui::text_el(ui, timing_inline(ln.timing, ui)).text_size(11.0).text_color(if tim_open { p.ink } else { p.muted }).whitespace_nowrap())
                            .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 10.5, p.muted))
                    );

                var row_main = kui_ui::div(ui)
                    .w_full()
                    .min_h(52.0)
                    .pl(14.0)
                    .pr(10.0)
                    .py_pad(7.0)
                    .hover_bg(p.hover);
                if narrow {
                    row_main = row_main.flex_col().gap(6.0).child(name_cell).child(rep_cell).child(price_cell);
                } else {
                    row_main = row_main.flex_row().items_center().gap(10.0).child(name_cell).child(rep_cell).child(price_cell);
                }
                line_block = line_block.child(row_main);

                // Inline repeat or timing picker popover for this row
                if rep_open {
                    let all_reps: RepeatCadence[4] = [RepeatCadence.Once, RepeatCadence.Monthly, RepeatCadence.Quarterly, RepeatCadence.Yearly];
                    var rbar = kui_ui::div(ui)
                        .w_full()
                        .px_pad(14.0)
                        .py_pad(7.0)
                        .bg(p.subtle)
                        .border_t_1()
                        .border_color(p.line)
                        .flex_row()
                        .flex_wrap()
                        .items_center()
                        .gap(5.0);
                    for ri in 0..4 {
                        let ropt = all_reps[ri];
                        let rsel = ropt == ln.repeat;
                        let roid = kui_ui::eid_index(base, 300 + li * 10 + ri);
                        if ui.was_clicked(roid) {
                            st.lines[li].repeat = ropt;
                            st.popover = ActivePopover.None;
                            st.last_event = BillingScheduleEvent.Changed;
                        }
                        rbar = rbar.child(
                            kui_ui::div(ui)
                                .id_u64(roid)
                                .role(kgpui::Role.Button)
                                .aria_label(cadence_menu(ropt, ui))
                                .tab_index(0)
                                .h(24.0)
                                .px_pad(8.0)
                                .rounded(6.0)
                                .bg(if rsel { p.accent_soft } else { p.card })
                                .hover_bg(if rsel { p.accent_soft } else { p.hover })
                                .border_1()
                                .border_color(if rsel { p.blue.opacity(0.45) } else { p.line })
                                .cursor_pointer()
                                .flex_row()
                                .items_center()
                                .gap(4.0)
                                .child(kui_ui::text_el(ui, cadence_menu(ropt, ui)).text_size(11.5).font_medium().text_color(if rsel { p.blue } else { p.ink }).whitespace_nowrap())
                        );
                    }
                    line_block = line_block.child(rbar);
                } else if tim_open {
                    let all_tims: BillingTiming[2] = [BillingTiming.InAdvance, BillingTiming.InArrears];
                    var tbar = kui_ui::div(ui)
                        .w_full()
                        .px_pad(14.0)
                        .py_pad(7.0)
                        .bg(p.subtle)
                        .border_t_1()
                        .border_color(p.line)
                        .flex_row()
                        .flex_wrap()
                        .items_center()
                        .gap(5.0);
                    for ti in 0..2 {
                        let topt = all_tims[ti];
                        let tsel = topt == ln.timing;
                        let toid = kui_ui::eid_index(base, 400 + li * 10 + ti);
                        if ui.was_clicked(toid) {
                            st.lines[li].timing = topt;
                            st.popover = ActivePopover.None;
                            st.last_event = BillingScheduleEvent.Changed;
                        }
                        tbar = tbar.child(
                            kui_ui::div(ui)
                                .id_u64(toid)
                                .role(kgpui::Role.Button)
                                .aria_label(timing_menu(topt, ui))
                                .tab_index(0)
                                .h(24.0)
                                .px_pad(8.0)
                                .rounded(6.0)
                                .bg(if tsel { p.accent_soft } else { p.card })
                                .hover_bg(if tsel { p.accent_soft } else { p.hover })
                                .border_1()
                                .border_color(if tsel { p.blue.opacity(0.45) } else { p.line })
                                .cursor_pointer()
                                .flex_row()
                                .items_center()
                                .gap(4.0)
                                .child(kui_ui::text_el(ui, timing_menu(topt, ui)).text_size(11.5).font_medium().text_color(if tsel { p.blue } else { p.ink }).whitespace_nowrap())
                        );
                    }
                    line_block = line_block.child(tbar);
                }
            } else if ln.kind == ScheduleLineKind.Discount {
                var code_chip = kui_ui::div(ui);
                if slot_i >= 0 && st.line_editors[slot_i].has_code {
                    let ced, cev = render_inline_ed(st.line_editors[slot_i].code_editor, ui, 11.0, p.blue, true);
                    if cev == kui::EditEvent.Changed || cev == kui::EditEvent.Submitted {
                        set_u8_32(st.lines[li].code, st.line_editors[slot_i].code_editor.text_value());
                    }
                    code_chip = kui_ui::div(ui)
                        .w(78.0)
                        .h(21.0)
                        .px_pad(5.0)
                        .rounded(5.0)
                        .bg(p.accent_soft)
                        .border_1()
                        .border_color(p.blue.opacity(0.32))
                        .flex_row()
                        .items_center()
                        .child(ced);
                }
                var val_box = kui_ui::div(ui);
                if slot_i >= 0 {
                    let ved, vev = render_inline_ed(st.line_editors[slot_i].value_editor, ui, 12.5, p.ink, false);
                    if vev == kui::EditEvent.Changed || vev == kui::EditEvent.Submitted {
                        let pr = parse_amount(st.line_editors[slot_i].value_editor.text_value());
                        if pr.ok {
                            st.lines[li].percent = max(0.0, min(100.0, pr.val));
                            st.last_event = BillingScheduleEvent.Changed;
                        }
                    }
                    val_box = kui_ui::div(ui)
                        .w(48.0)
                        .h(24.0)
                        .px_pad(5.0)
                        .rounded(5.0)
                        .bg(p.subtle)
                        .border_1()
                        .border_color(p.line)
                        .flex_row()
                        .items_center()
                        .child(ved);
                }

                let name_cell = kui_ui::div(ui)
                    .flex_1()
                    .min_w(0.0)
                    .flex_row()
                    .items_center()
                    .gap(7.0)
                    .child(
                        kui_ui::div(ui)
                            .size(20.0)
                            .flex_none()
                            .rounded(5.0)
                            .bg(p.chip)
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .child(kui_ui::svg_el(ui, SVG_DISCOUNT, 13.5, 24.0, p.blue))
                    )
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Discount", "优惠折扣")).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
                    .child(code_chip);

                let rep_cell = kui_ui::text_el(ui, kui::tr(ui, "Entire phase", "整个阶段")).w(124.0).flex_none().text_size(12.0).text_color(p.muted).whitespace_nowrap();
                let price_cell = kui_ui::div(ui)
                    .w(if narrow { 190.0 } else { 206.0 })
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .justify_end()
                    .gap(4.0)
                    .child(val_box)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "% off", "% 折扣")).text_size(12.0).font_medium().text_color(p.muted).whitespace_nowrap())
                    .child(rm_btn);

                var row_main = kui_ui::div(ui).w_full().min_h(48.0).pl(14.0).pr(10.0).py_pad(7.0).hover_bg(p.hover);
                if narrow { row_main = row_main.flex_col().gap(6.0).child(name_cell).child(price_cell); }
                else { row_main = row_main.flex_row().items_center().gap(10.0).child(name_cell).child(rep_cell).child(price_cell); }
                line_block = line_block.child(row_main);
            } else {
                // Minimum spend row
                var val_box = kui_ui::div(ui);
                if slot_i >= 0 {
                    let ved, vev = render_inline_ed(st.line_editors[slot_i].value_editor, ui, 12.5, p.ink, false);
                    if vev == kui::EditEvent.Changed || vev == kui::EditEvent.Submitted {
                        let pr = parse_amount(st.line_editors[slot_i].value_editor.text_value());
                        if pr.ok {
                            st.lines[li].min_amount = max(0.0, min(9999999.0, pr.val));
                            st.last_event = BillingScheduleEvent.Changed;
                        }
                    }
                    val_box = kui_ui::div(ui)
                        .w(78.0)
                        .h(24.0)
                        .px_pad(5.0)
                        .rounded(5.0)
                        .bg(p.subtle)
                        .border_1()
                        .border_color(p.line)
                        .flex_row()
                        .items_center()
                        .child(ved);
                }

                let name_cell = kui_ui::div(ui)
                    .flex_1()
                    .min_w(0.0)
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .child(
                        kui_ui::div(ui)
                            .size(20.0)
                            .flex_none()
                            .rounded(5.0)
                            .bg(p.chip)
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .child(kui_ui::svg_el(ui, SVG_MINIMUM, 13.5, 24.0, p.muted))
                    )
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Minimum spend", "最低消费承诺")).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap());

                let rep_cell = kui_ui::text_el(ui, kui::tr(ui, "Phase floor", "阶段保底")).w(124.0).flex_none().text_size(12.0).text_color(p.muted).whitespace_nowrap();
                let price_cell = kui_ui::div(ui)
                    .w(if narrow { 190.0 } else { 206.0 })
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .justify_end()
                    .gap(4.0)
                    .child(kui_ui::text_el(ui, st.currency).text_size(12.5).font_medium().text_color(p.muted))
                    .child(val_box)
                    .child(rm_btn);

                var row_main = kui_ui::div(ui).w_full().min_h(48.0).pl(14.0).pr(10.0).py_pad(7.0).hover_bg(p.hover);
                if narrow { row_main = row_main.flex_col().gap(6.0).child(name_cell).child(price_cell); }
                else { row_main = row_main.flex_row().items_center().gap(10.0).child(name_cell).child(rep_cell).child(price_cell); }
                line_block = line_block.child(row_main);
            }

            rows_col = rows_col.child(line_block);
        }
        table_section = rows_col;
    }

    if rm_line_idx >= 0 { remove_line_at(st, rm_line_idx); }

    // Actions row: + Add product (with catalog menu), Add discount, Add minimum
    let cat_open = st.popover == ActivePopover.Catalog;
    let add_prod_id = kui_ui::eid_index(base, 500);
    let add_disc_id = kui_ui::eid_index(base, 501);
    let add_min_id = kui_ui::eid_index(base, 502);
    let disc_dis = has_discount(st);
    let min_dis = has_minimum(st);

    if ui.was_clicked(add_prod_id) {
        st.popover = if cat_open { ActivePopover.None } else { ActivePopover.Catalog };
    }
    if !disc_dis && ui.was_clicked(add_disc_id) {
        st.next_seq += 1;
        var dl = ScheduleLine { .. };
        set_u8_32(dl.id, str("disc-", st.next_seq));
        dl.kind = ScheduleLineKind.Discount;
        set_u8_32(dl.code, "ANNUAL15");
        dl.percent = 15.0;
        st.lines.push(dl);
        ensure_line_editor(st, dl);
        st.empty = false;
        st.popover = ActivePopover.None;
        st.last_event = BillingScheduleEvent.LineAdded;
    }
    if !min_dis && ui.was_clicked(add_min_id) {
        st.next_seq += 1;
        var ml = ScheduleLine { .. };
        set_u8_32(ml.id, str("min-", st.next_seq));
        ml.kind = ScheduleLineKind.Minimum;
        ml.min_amount = 10000.0;
        st.lines.push(ml);
        ensure_line_editor(st, ml);
        st.empty = false;
        st.popover = ActivePopover.None;
        st.last_event = BillingScheduleEvent.LineAdded;
    }

    var actions_row = kui_ui::div(ui)
        .w_full()
        .px_pad(14.0)
        .py_pad(10.0)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .id_u64(add_prod_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Add product", "添加产品"))
                .tab_index(0)
                .h(28.0)
                .pl(8.0)
                .pr(10.0)
                .flex_none()
                .rounded(6.0)
                .bg(if cat_open { p.accent_soft } else { p.card })
                .hover_bg(p.hover)
                .border_1()
                .border_color(if cat_open { p.blue.opacity(0.45) } else { p.line_strong })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Plus, 14.0, p.muted))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Add product", "添加产品")).text_size(12.5).font_medium().text_color(p.strong).whitespace_nowrap())
        );
    if !narrow { actions_row = actions_row.child(kui_ui::div(ui).flex_1()); }
    actions_row = actions_row
        .child(
            kui_ui::div(ui)
                .id_u64(add_disc_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Add discount", "添加折扣"))
                .tab_index(if disc_dis { -1 } else { 0 })
                .h(28.0)
                .pl(8.0)
                .pr(10.0)
                .flex_none()
                .rounded(6.0)
                .bg(p.card)
                .hover_bg(if disc_dis { p.card } else { p.hover })
                .border_1()
                .border_color(p.line)
                .opacity(if disc_dis { 0.42 } else { 1.0 })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(kui_ui::svg_el(ui, SVG_DISCOUNT, 14.0, 24.0, p.muted))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Add discount", "添加折扣")).text_size(12.5).font_medium().text_color(p.strong).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .id_u64(add_min_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Add minimum", "添加保底"))
                .tab_index(if min_dis { -1 } else { 0 })
                .h(28.0)
                .pl(8.0)
                .pr(10.0)
                .flex_none()
                .rounded(6.0)
                .bg(p.card)
                .hover_bg(if min_dis { p.card } else { p.hover })
                .border_1()
                .border_color(p.line)
                .opacity(if min_dis { 0.42 } else { 1.0 })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(kui_ui::svg_el(ui, SVG_MINIMUM, 14.0, 24.0, p.muted))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Add minimum", "添加保底")).text_size(12.5).font_medium().text_color(p.strong).whitespace_nowrap())
        );

    // Product catalog drawer when open
    var cat_drawer = kui_ui::div(ui);
    if cat_open {
        var cbox = kui_ui::div(ui)
            .w_full()
            .p(6.0)
            .rounded(9.0)
            .bg(p.panel)
            .border_1()
            .border_color(p.line_strong)
            .shadow_md()
            .flex_col()
            .gap(2.0);
        for ci in 0..st.catalog.len {
            let item = st.catalog[ci];
            let cid = kui_ui::eid_index(base, 520 + ci);
            if ui.was_clicked(cid) { add_catalog_product(st, ci); }
            let cname = if en { item.name } else { item.name_zh };
            let ptag = str(st.currency, format_money(item.price), " ", cadence_short(item.repeat, ui));
            cbox = cbox.child(
                kui_ui::div(ui)
                    .id_u64(cid)
                    .role(kgpui::Role.Button)
                    .aria_label(cname)
                    .tab_index(0)
                    .h(30.0)
                    .px_pad(8.0)
                    .rounded(6.0)
                    .hover_bg(p.hover)
                    .cursor_pointer()
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .gap(8.0)
                    .child(kui_ui::text_el(ui, cname).text_size(12.5).font_medium().text_color(p.ink))
                    .child(kui_ui::text_el(ui, ptag).text_size(11.5).text_color(p.muted).whitespace_nowrap())
            );
        }
        cat_drawer = kui_ui::div(ui).w_full().px_pad(14.0).pb(10.0).child(cbox);
    }

    // Live totals bar
    let totals = compute_totals(st);
    let show_disc_pill = totals.phase_discount > 0.005;
    let show_min_pill = totals.minimum_applied;
    let show_sub = show_disc_pill || show_min_pill;

    var totals_bar = kui_ui::div(ui)
        .w_full()
        .px_pad(14.0)
        .py_pad(11.0)
        .border_t_1()
        .border_color(p.line)
        .gap(10.0);
    if narrow { totals_bar = totals_bar.flex_col(); }
    else { totals_bar = totals_bar.flex_row().flex_wrap().items_center().justify_between(); }

    totals_bar = totals_bar.child(
        kui_ui::div(ui)
            .flex_row()
            .items_center()
            .gap(8.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "First invoice", "首期账单")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
            .child(kui_ui::text_el(ui, str(st.currency, format_money(totals.first_invoice))).text_size(15.0).font_medium().text_color(p.strong).whitespace_nowrap())
    );

    if show_sub {
        var pills = kui_ui::div(ui)
            .flex_row()
            .flex_wrap()
            .items_center()
            .gap(6.0)
            .child(
                kui_ui::div(ui)
                    .px_pad(6.0)
                    .py_pad(2.0)
                    .rounded(5.0)
                    .bg(p.chip)
                    .flex_row()
                    .items_center()
                    .gap(4.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Subtotal", "阶段小计")).text_size(11.0).text_color(p.muted).whitespace_nowrap())
                    .child(kui_ui::text_el(ui, str(st.currency, format_money(totals.phase_subtotal))).text_size(11.0).font_medium().text_color(p.text).whitespace_nowrap())
            );
        if show_disc_pill {
            pills = pills.child(
                kui_ui::div(ui)
                    .px_pad(6.0)
                    .py_pad(2.0)
                    .rounded(5.0)
                    .bg(p.accent_soft)
                    .flex_row()
                    .items_center()
                    .gap(4.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Saved", "已减免")).text_size(11.0).font_medium().text_color(p.blue).whitespace_nowrap())
                    .child(kui_ui::text_el(ui, str(st.currency, format_money(totals.phase_discount))).text_size(11.0).font_medium().text_color(p.blue).whitespace_nowrap())
            );
        }
        if show_min_pill {
            pills = pills.child(
                kui_ui::div(ui)
                    .px_pad(6.0)
                    .py_pad(2.0)
                    .rounded(5.0)
                    .bg(p.accent_soft)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Min floor active", "已触发保底额")).text_size(11.0).font_medium().text_color(p.blue).whitespace_nowrap())
            );
        }
        totals_bar = totals_bar.child(pills);
    }

    totals_bar = totals_bar.child(
        kui_ui::div(ui)
            .flex_row()
            .items_center()
            .gap(8.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Phase total", "阶段总计")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
            .child(kui_ui::text_el(ui, str(st.currency, format_money(totals.phase_total))).text_size(15.0).font_medium().text_color(p.strong).whitespace_nowrap())
    );

    kui_ui::div(ui)
        .w_full()
        .max_w(560.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .shadow_sm()
        .flex_col()
        .child(header)
        .child(fields_row)
        .child(top_pop)
        .child(table_section)
        .child(actions_row)
        .child(cat_drawer)
        .child(totals_bar)
}

var g_demo: BillingSchedule = BillingSchedule { .. };

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    init_billing_schedule(g_demo, "story-billing-schedule");
    render(g_demo, ui)
}
