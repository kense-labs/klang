// Tactile stacked-paper invoice and credit note block with live rolling line adjustments.

namespace kui_invoice_credit;

import std;
import math;
import engine.motion;
import primitives.editor;
import components.pro_series;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

enum BillingSheetView {
    Invoice,
    CreditNote,
}

struct InvoiceParty {
    name: const u8[:],
    line0: const u8[:],
    line1: const u8[:],
    line2: const u8[:],
    line3: const u8[:],
}


struct InvoiceLine {
    id: u8[..64] = [],
    name: u8[..160] = [],
    qty: f64,
    rate: f64,
    tax: f64,
    group: u8[..80] = [],
}

fn line(id: const u8[:], name: const u8[:], qty: f64, rate: f64, tax: f64, group: const u8[:] = "") -> InvoiceLine {
    var item = InvoiceLine { qty: qty, rate: rate, tax: tax, .. };
    item.id.append(id);
    item.name.append(name);
    item.group.append(group);
    item
}

fn has_valid_rate(item: const InvoiceLine&) -> bool { is_finite(item.qty) && is_finite(item.rate) }
fn subtotal(item: const InvoiceLine&) -> f64 { if item.has_valid_rate() { item.qty * item.rate } else { 0.0 } }
fn tax_for(item: const InvoiceLine&, amount: f64) -> f64 { if is_finite(item.tax) { amount * max(0.0, item.tax) } else { 0.0 } }
fn is_creditable(item: const InvoiceLine&) -> bool { item.subtotal() > 0.0 }

struct CreditedLine {
    line_id: u8[..64],
    amount: f64,
    tax_amount: f64,
}

enum InvoiceCreditEvent { None, ViewChanged, LineAdjusted, Issued, Undone, PdfRequested }

struct LineCreditState {
    index: i64,
    checked: bool = true,
    amount: f64,
    max_amount: f64,
    editor: kui::Editor,
}

struct InvoiceCreditBlock {
    id_str: const u8[:],
    seller: InvoiceParty,
    buyer: InvoiceParty,
    invoice_no: const u8[:] = "INV-2041",
    credit_no: const u8[:] = "CN-0117",
    invoice_date: const u8[:] = "1 Oct 2026",
    due_date: const u8[:] = "31 Oct 2026",
    period: const u8[:] = "1 Sep – 30 Sep 2026",
    currency_sym: const u8[:] = "$",
    currency_iso: const u8[:] = "USD",
    decimals: i64 = 2,
    view: BillingSheetView = BillingSheetView.Invoice,
    lines: InvoiceLine[..64] = [],
    credits: LineCreditState[..64] = [],
    addon_count: i64 = 0,
    editing: i64 = -1,
    issued: bool = false,
    loading: bool = false,
    empty: bool = false,
    event: InvoiceCreditEvent = InvoiceCreditEvent.None,
    adjusted: i64 = -1,
    issued_lines: CreditedLine[..64] = [],
    toast_kind: i64 = 0,
    timer: kui::ProToastTimer = kui::ProToastTimer {},
}

fn new(id: const u8[:] = "invoice-credit") -> InvoiceCreditBlock {
    var st = InvoiceCreditBlock { id_str: id, seller: default_seller(), buyer: default_buyer(), .. };
    st.with_lines(default_lines());
    st
}

fn default_lines() -> InvoiceLine[3] {
    [line("plan","Growth plan",1.0,1250.0,0.20),
     line("seats","Additional seats",12.0,40.0,0.20),
     line("api","API calls (per 1k)",18420.0,0.42,0.20,"Metered usage")]
}

fn normalize(c: LineCreditState&, decimals: i64) {
    c.editor.set_text(kui_series::number(c.amount,decimals,false));
    c.editor.select_all = false;
}

fn push_line(st: InvoiceCreditBlock&, item: const InvoiceLine&) {
    let index = st.lines.len;
    st.lines.push(item);
    if !item.is_creditable() { return; }
    let amount = item.subtotal();
    var c = LineCreditState { index: index, max_amount: amount, amount: amount,
        editor: kui::editor_new(str(st.id_str,"-amount-",item.id)), .. };
    c.normalize(st.decimals);
    st.credits.push(c);
}

fn with_lines(st: InvoiceCreditBlock&, lines: const InvoiceLine[:]) -> bool {
    if lines.len > 64 { return false; }
    st.lines.clear();
    st.credits.clear();
    st.issued_lines.clear();
    st.addon_count = 0;
    st.editing = -1;
    st.issued = false;
    st.toast_kind = 0;
    for item in lines { st.push_line(item); }
    true
}

fn with_currency(st: InvoiceCreditBlock&, code: const u8[:]) {
    var iso: u8[..8] = [];
    for c in code {
        if c > 32 && iso.len < 8 { iso.push(if c >= 'a' && c <= 'z' { c-32 } else { c }); }
    }
    if iso == "JPY" || iso == "¥" { st.currency_iso = "JPY"; st.currency_sym = "¥"; }
    else if iso == "GBP" || iso == "£" { st.currency_iso = "GBP"; st.currency_sym = "£"; }
    else if iso == "EUR" || iso == "€" { st.currency_iso = "EUR"; st.currency_sym = "€"; }
    else { st.currency_iso = "USD"; st.currency_sym = "$"; }
    st.decimals = if st.currency_iso == "JPY" { 0 } else { 2 };
    for i in 0..st.credits.len { st.credits[i].normalize(st.decimals); }
}

fn money(st: const InvoiceCreditBlock&, amount: f64) -> u8[>..] {
    str(if amount < -0.0005 { "-" } else { "" },st.currency_sym,kui_series::number(abs(amount),st.decimals))
}

fn invoice_totals(st: const InvoiceCreditBlock&) -> f64, f64, f64 {
    var sub: f64 = 0.0;
    var tax: f64 = 0.0;
    for item in st.lines {
        let v = item.subtotal();
        sub += v;
        tax += item.tax_for(v);
    }
    return sub,tax,sub+tax;
}

fn credit_totals(st: const InvoiceCreditBlock&) -> f64, f64, f64 {
    var sub: f64 = 0.0;
    var tax: f64 = 0.0;
    for c in st.credits {
        if !c.checked || c.amount <= 0.0 { continue; }
        let amount = min(c.amount,c.max_amount);
        sub += amount;
        tax += st.lines[c.index].tax_for(amount);
    }
    return sub,tax,sub+tax;
}

fn set_view(st: InvoiceCreditBlock&, view: BillingSheetView) {
    if st.view == view { return; }
    st.view = view;
    st.event = InvoiceCreditEvent.ViewChanged;
}

fn adjust(st: InvoiceCreditBlock&, i: i64, value: f64, commit: bool) {
    let c .= st.credits[i];
    if is_finite(value) { c.amount = max(0.0,min(c.max_amount,value)); }
    c.checked = c.amount > 0.0005;
    if commit {
        c.normalize(st.decimals);
        st.adjusted = i;
        st.event = InvoiceCreditEvent.LineAdjusted;
    }
}

fn set_credit_amount(st: InvoiceCreditBlock&, id: const u8[:], amount: f64) -> bool {
    if st.issued { return false; }
    for i in 0..st.credits.len {
        if st.lines[st.credits[i].index].id == id { st.adjust(i,amount,true); return true; }
    }
    false
}

fn toggle_credit_line(st: InvoiceCreditBlock&, id: const u8[:]) -> bool {
    if st.issued { return false; }
    for i in 0..st.credits.len {
        let c .= st.credits[i];
        if st.lines[c.index].id != id { continue; }
        c.checked = !c.checked;
        if c.checked && c.amount <= 0.0 {
            c.amount = c.max_amount;
            c.normalize(st.decimals);
        }
        st.event = InvoiceCreditEvent.LineAdjusted;
        st.adjusted = i;
        return true;
    }
    false
}

fn notify(st: InvoiceCreditBlock&, kind: i64) {
    st.toast_kind = kind;
    st.timer = kui::ProToastTimer { started: kui_ui::now_secs(), .. };
}

fn issue_credit_note(st: InvoiceCreditBlock&) -> bool {
    let _,_,total = st.credit_totals();
    if st.issued || total <= 0.0005 { return false; }
    st.editing = -1;
    st.issued = true;
    st.issued_lines.clear();
    for c in st.credits {
        if !c.checked || c.amount <= 0.0 { continue; }
        let item = st.lines[c.index];
        let v = min(c.amount,c.max_amount);
        st.issued_lines.push(CreditedLine { line_id: item.id, amount: v, tax_amount: item.tax_for(v) });
    }
    st.event = InvoiceCreditEvent.Issued;
    st.notify(1);
    true
}

fn undo_credit_note(st: InvoiceCreditBlock&) -> bool {
    if !st.issued { return false; }
    st.issued = false;
    st.issued_lines.clear();
    st.event = InvoiceCreditEvent.Undone;
    st.notify(2);
    true
}

fn append_addon_line(st: InvoiceCreditBlock&) -> bool {
    if st.issued || st.lines.len >= 64 { return false; }
    let n = st.addon_count % 4;
    st.addon_count += 1;
    let id = str("addon-",st.addon_count);
    let names: const u8[:][4] = ["Dedicated SSO & SCIM add-on","Priority SLA support","Webhook burst overage (per 10k)","Warehouse sync connector"];
    let rates: f64[4] = [240.0,350.0,18.0,190.0];
    st.push_line(line(id,names[n],if n == 2 { 6.0 } else { 1.0 },rates[n],0.2,"Add-ons"));
    st.notify(4);
    true
}

fn default_seller() -> InvoiceParty {
    InvoiceParty {
        name: "Lumen Labs, Inc.",
        line0: "48 Harbour Street",
        line1: "Bristol",
        line2: "BS1 4RN",
        line3: "United Kingdom",
    }
}

fn default_buyer() -> InvoiceParty {
    InvoiceParty {
        name: "Northwind Logistics GmbH",
        line0: "Speicherstraße 12",
        line1: "Hamburg",
        line2: "20457",
        line3: "Germany",
    }
}

fn render_seller_brand(ui: kui_ui::Ui&, seller_name: const u8[:], p: kui::ProPalette) -> kui_ui::El {
    kui_ui::div(ui)
        .flex_none().pt(4.0).flex_row().items_center().gap(7.0)
        .child(
            kui_ui::div(ui)
                .size(20.0).flex_none().rounded_full().bg(p.accent_soft).border_1().border_color(p.accent_info.opacity(0.28))
                .flex_row().items_center().justify_center()
                .child(kui::brand_mark_el(ui, kui::BrandMark.Kense, 12.0, p.ink))
        )
        .child(kui_ui::text_el(ui, seller_name).text_size(13.0).font_medium().text_color(p.text).whitespace_nowrap())
}


// Raw input updates the preview. Submit or blur normalizes the value and emits the change.
fn read_amount(st: InvoiceCreditBlock&, i: i64, commit: bool) {
    var s: u8[..256] = [];
    for ch in st.credits[i].editor.value {
        if ch != ',' && ch != ' ' { s.push(ch); }
    }
    let v,ok = parse_flt(s);
    if ok && is_finite(v) { st.adjust(i,v,commit); }
    else if commit { st.credits[i].normalize(st.decimals); }
}

fn update(st: InvoiceCreditBlock&, ui: kui_ui::Ui&, base: u64) {
    st.event = InvoiceCreditEvent.None;
    st.adjusted = -1;
    if st.loading { return; }
    if st.empty || st.lines.len == 0 {
        if ui.was_clicked(kui_ui::eid_hash(str(st.id_str,"-restore"))) {
            st.empty = false;
            if st.lines.len == 0 { st.with_lines(default_lines()); }
        }
        return;
    }
    if st.editing >= 0 && !st.issued && !ui.is_focused(st.credits[st.editing].editor.id) {
        st.read_amount(st.editing,true);
        st.editing = -1;
    }
    let inv = kui_ui::eid_child(base,"tab-invoice");
    let cn = kui_ui::eid_child(base,"tab-credit");
    if ui.is_focused(inv) || ui.is_focused(cn) {
        if ui.key_pressed_named("Left") || ui.key_pressed_named("Home") {
            st.set_view(BillingSheetView.Invoice);
            ui.set_focus(inv,true);
        }
        if ui.key_pressed_named("Right") || ui.key_pressed_named("End") {
            st.set_view(BillingSheetView.CreditNote);
            ui.set_focus(cn,true);
        }
    }
    if ui.was_clicked(inv) || ui.was_clicked(kui_ui::eid_child(base,"cn-for-invoice")) { st.set_view(BillingSheetView.Invoice); }
    if ui.was_clicked(cn) || ui.was_clicked(kui_ui::eid_child(base,"jump-to-cn")) { st.set_view(BillingSheetView.CreditNote); }
    if ui.was_clicked(kui_ui::eid_child(base,"back-sheet-peek")) || ui.was_clicked(kui_ui::eid_hash(str(st.id_str,"-flip"))) {
        st.set_view(if st.view == BillingSheetView.Invoice { BillingSheetView.CreditNote } else { BillingSheetView.Invoice });
    }
    if ui.was_clicked(kui_ui::eid_hash(str(st.id_str,"-pdf"))) {
        st.event = InvoiceCreditEvent.PdfRequested;
        st.notify(3);
    }
    if st.issued {
        if ui.was_clicked(kui_ui::eid_hash(str(st.id_str,"-undo"))) { st.undo_credit_note(); }
        return;
    }
    if ui.was_clicked(kui_ui::eid_hash(str(st.id_str,"-add"))) { st.append_addon_line(); }
    if st.view != BillingSheetView.CreditNote { return; }
    let reset = ui.was_clicked(kui_ui::eid_hash(str(st.id_str,"-reset")));
    for i in 0..st.credits.len {
        let c .= st.credits[i];
        if reset {
            c.checked = true;
            c.amount = c.max_amount;
            c.normalize(st.decimals);
            continue;
        }
        let name = st.lines[c.index].id;
        if ui.was_clicked(kui_ui::eid_child(c.editor.id,"field")) { ui.set_focus(c.editor.id); }
        if ui.is_focused(c.editor.id) {
            st.editing = i;
            let ev = kui::edit_input(c.editor,ui);
            if ev == kui::EditEvent.Changed { st.read_amount(i,false); }
            if ev == kui::EditEvent.Submitted || ev == kui::EditEvent.Cancelled {
                if ev == kui::EditEvent.Submitted { st.read_amount(i,true); }
                else { c.normalize(st.decimals); }
                ui.clear_focus();
                st.editing = -1;
            }
        }
        if ui.was_clicked(kui_ui::eid_child(c.editor.id,"check")) { st.toggle_credit_line(name); }
        let step = max(1.0,c.max_amount*0.25);
        if ui.was_clicked(kui_ui::eid_hash(str(st.id_str,"-dec-",name))) { st.adjust(i,c.amount-step,true); }
        if ui.was_clicked(kui_ui::eid_hash(str(st.id_str,"-inc-",name))) { st.adjust(i,c.amount+step,true); }
    }
    if ui.was_clicked(kui_ui::eid_hash(str(st.id_str,"-issue"))) { st.issue_credit_note(); }
}

fn toolbar(st: const InvoiceCreditBlock&, ui: kui_ui::Ui&, base: u64, compact: bool, ultra: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let credit = st.view == BillingSheetView.CreditNote;
    let track = kui_ui::eid_child(base,"doc-switch");
    let active = kui_ui::eid_child(base,if credit { "tab-credit" } else { "tab-invoice" });
    var seg = kui_ui::div(ui).id_u64(track).relative().flex_none().flex_row().p(2.0).bg(p.chip).rounded(8.0)
        .child(kui::pro_pill_indicator(ui,track,active,6.0,if p.dark { kui_ui::rgb(0x2c2c2e) } else { kgpui::white() },p.line,true));
    for i in 0..2 {
        let id = kui_ui::eid_child(base,if i == 0 { "tab-invoice" } else { "tab-credit" });
        let label = if i == 0 { kui::tr(ui,"Invoice","账单发票") } else { kui::tr(ui,"Credit note","贷项通知单") };
        let press = kui::pro_snappy(ui,kui_ui::eid_child(id,"press"),ui.is_pressed(id));
        seg = seg.child(kui_ui::div(ui).id_u64(id).role(kgpui::Role.Tab).tab_index(0).aria_label(label)
            .focus_ring(p.focus).selected(active == id).cursor_pointer().h(28.0).px_pad(if ultra { 9.0 } else { 12.0 })
            .rounded(6.0).relative().top(0.5*press).flex_row().items_center().hover_bg(if active == id { kgpui::transparent_black() } else { p.hover })
            .child(kui_ui::text_el(ui,label).text_size(13.0).font_medium().whitespace_nowrap().text_color(if active == id { p.ink } else { p.text })));
    }
    var right = kui_ui::div(ui).flex_none().flex_row().items_center().gap(8.0);
    if !compact {
        let pdf,_ = kui::pro_btn_icon(ui,str(st.id_str,"-pdf"),kui::ProIcon.Download,"PDF",kui::ProBtnStyle.Secondary,28.0);
        right = right.child(pdf);
    }
    let label = if credit { kui::tr(ui,"View invoice","返回原账单") } else if st.issued { kui::tr(ui,"View credit note","查看贷项单") }
        else { kui::tr(ui,"Credit invoice","开具贷项冲抵") };
    let flip,_ = kui::pro_btn_icon(ui,str(st.id_str,"-flip"),if credit { kui::ProIcon.ArrowLeft } else { kui::ProIcon.Undo },label,kui::ProBtnStyle.Secondary,28.0);
    kui_ui::div(ui).w_full().flex_none().flex_row().items_center().justify_between().flex_wrap().gap(8.0).mb(12.0).child(seg).child(right.child(flip))
}

fn roll(st: const InvoiceCreditBlock&, ui: kui_ui::Ui&, id: u64, amount: f64, negative: bool, iso: bool, size: f32, height: f32) -> kui_ui::El {
    let value,dy = kui::pro_rolling_value(ui,id,amount);
    let s = str(if negative { "-" } else { "" },st.currency_sym,kui_series::number(if dy == 0.0 { amount } else { value },st.decimals,false),
        if iso { str(" ",st.currency_iso) } else { str("") });
    kui_ui::text_el(ui,s).relative().top(dy).whitespace_nowrap().text_size(size).line_height(height).font_medium().text_color(kui::pro_palette().ink)
}

fn status(st: const InvoiceCreditBlock&, ui: kui_ui::Ui&, credit: bool, due: f64, total: f64) -> u8[>..] {
    let money = st.money(total);
    if !credit {
        if st.issued {
            if due <= 0.005 { return str(kui::tr(ui,"Credited in full","已全额冲销")); }
            return str(kui::tr(ui,"Balance after ","冲抵 "),money,kui::tr(ui," credit"," 后剩余应付"));
        }
        if st.due_date.len == 0 { return str(kui::tr(ui,"Invoice summary","账单摘要")); }
        return str(kui::tr(ui,"Due ","到期日 "),st.due_date);
    }
    if st.issued {
        if ui.chinese { return str("已于 ",st.invoice_date," 签发冲抵 ",money); }
        if st.invoice_date.len == 0 { return str(money," credited"); }
        return str(money," credited on ",st.invoice_date);
    }
    if total <= 0.0005 { return str(kui::tr(ui,"Select at least one line item to credit","请至少勾选一项明细进行贷记冲抵")); }
    if ui.chinese { return str("草稿 · 拟冲抵 ",money); }
    str("Draft · ",money," to credit on ",st.invoice_no)
}

fn tag(ui: kui_ui::Ui&, text: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    kui_ui::div(ui).flex_row().items_center().h(20.0).px_pad(6.0).rounded(4.0).bg(p.green_soft)
        .child(kui_ui::text_el(ui,text).text_size(11.0).font_medium().text_color(p.green_ink))
}


fn heading(ui: kui_ui::Ui&, title: const u8[:]) -> kui_ui::El {
    kui_ui::text_el(ui,title).text_size(10.5).line_height(16.0).font_medium().text_color(kui::pro_palette().muted)
}

fn header(st: const InvoiceCreditBlock&, ui: kui_ui::Ui&, base: u64, credit: bool, compact: bool, due: f64, total: f64) -> kui_ui::El {
    let p = kui::pro_palette();
    var title = kui_ui::div(ui).h(if credit { 32.0 } else { 39.0 }).flex_row().items_center().gap(10.0);
    if credit {
        title = title.child(kui_ui::text_el(ui,kui::tr(ui,"Credit note","贷项通知单")).text_size(24.0).line_height(32.0).font_medium().text_color(p.strong));
        if st.issued { title = title.child(tag(ui,kui::tr(ui,"Issued","已签发"))); }
    } else {
        title = title.child(st.roll(ui,kui_ui::eid_child(base,"hero"),due,false,false,24.0,39.0).text_color(p.strong));
    }
    var sub = kui_ui::div(ui).mt(4.0).min_h(19.0).flex_row().items_center().gap(8.0).flex_wrap()
        .child(kui::pro_swap_label(ui,kui_ui::eid_child(base,"status"),st.status(ui,credit,due,total),12.0,p.muted));
    if !credit && st.issued { sub = sub.child(tag(ui,str(kui::tr(ui,"Credited · ","已冲抵 · "),st.credit_no))); }
    var head = kui_ui::div(ui).w_full().flex_none().mb(if compact { 22.0 } else { 28.0 });
    if compact { head = head.flex_col().gap(10.0); }
    else { head = head.flex_row().items_start().justify_between().gap(16.0); }
    head.child(kui_ui::div(ui).flex_col().min_w_0().child(title).child(sub)).child(render_seller_brand(ui,st.seller.name,p))
}

fn party_col(ui: kui_ui::Ui&, label: const u8[:], party: InvoiceParty, compact: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    var col = kui_ui::div(ui).min_w_0().flex_col()
        .child(heading(ui,label).mb(6.0))
        .child(kui_ui::text_el(ui,party.name).text_size(13.0).line_height(19.0).font_medium().text_color(p.ink));
    if compact { col = col.w_full().flex_none(); } else { col = col.flex_1(); }
    let addr = [party.line0,party.line1,party.line2,party.line3];
    for row in addr {
        if row.len > 0 { col = col.child(kui_ui::text_el(ui,row).text_size(13.0).line_height(19.0).text_color(p.text)); }
    }
    col
}

fn jump(ui: kui_ui::Ui&, id: u64, label: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    kui_ui::div(ui).id_u64(id).role(kgpui::Role.Button).tab_index(0).aria_label(label).cursor_pointer().focus_ring(p.focus)
        .child(kui_ui::text_el(ui,label).text_size(12.5).font_medium().text_color(p.accent_info))
}

fn terms(st: const InvoiceCreditBlock&, ui: kui_ui::Ui&, base: u64, credit: bool, compact: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let labels = [if credit { kui::tr(ui,"Credit note","贷项单号") } else { kui::tr(ui,"Invoice number","账单编号") },
        if credit { kui::tr(ui,"For invoice","关联账单") } else { kui::tr(ui,"Issue date","开票日期") },
        if credit { kui::tr(ui,"Credit date","冲抵日期") } else { kui::tr(ui,"Due date","到期日期") },
        kui::tr(ui,"Billing period","计费周期")];
    let values = [if credit { st.credit_no } else { st.invoice_no },st.invoice_date,if credit { st.invoice_date } else { st.due_date },st.period];
    var list = kui_ui::div(ui).w_full().flex_col().flex_none().mt(if compact { 3.0 } else { 2.0 }).mb((if compact { 22.0 } else { 26.0 }) - (if credit { 2.0 } else { 0.0 }))
        .child(heading(ui,kui::tr(ui,"TERMS",if credit { "单据条款" } else { "账单条款" })).mb(6.0));
    for i in 0..4 {
        var val = kui_ui::div(ui).flex_1().min_w_0().flex_row().gap(10.0).items_center();
        if credit && i == 1 { val = val.child(jump(ui,kui_ui::eid_child(base,"cn-for-invoice"),st.invoice_no)); }
        else {
            val = val.child(kui_ui::text_el(ui,values[i]).text_size(13.0).text_color(p.ink));
            if i == 0 && st.issued && !credit { val = val.child(jump(ui,kui_ui::eid_child(base,"jump-to-cn"),str("→ ",st.credit_no))); }
        }
        list = list.child(kui_ui::div(ui).w_full().h(20.0).mt(if i == 0 { 0.0 } else { 3.0 }).flex_row().items_center()
            .child(kui_ui::text_el(ui,labels[i]).w(if compact { 124.0 } else { 152.0 }).flex_none().text_size(13.0).text_color(p.muted)).child(val));
    }
    list
}

fn cell(ui: kui_ui::Ui&, text: const u8[:], width: f32, size: f32, color: kgpui::Hsla) -> kui_ui::El {
    kui_ui::text_el(ui,text).w(width).flex_none().whitespace_nowrap().text_right().text_size(size).text_color(color)
}

fn table_header(ui: kui_ui::Ui&, credit: bool, compact: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    var row = kui_ui::div(ui).w_full().flex_row().flex_none().items_center().h(28.0).pb(if credit { 6.0 } else { 2.0 }).mb(4.0).gap(12.0).border_b_1().border_color(p.line);
    if credit {
        row = row.child(kui_ui::div(ui).w(16.0).flex_none()).child(kui_ui::text_el(ui,kui::tr(ui,"Line item","明细项")).flex_1().text_size(11.5).text_color(p.muted));
        if !compact { row = row.child(cell(ui,kui::tr(ui,"Billed","原账单金额"),88.0,11.5,p.muted)); }
        return row.child(cell(ui,kui::tr(ui,"Credit","冲抵金额"),if compact { 116.0 } else { 148.0 },11.5,p.muted));
    }
    row = row.child(kui_ui::text_el(ui,kui::tr(ui,"DESCRIPTION","项目明细")).flex_1().text_size(10.0).font_medium().text_color(p.muted))
        .child(cell(ui,kui::tr(ui,"QTY","数量"),58.0,10.0,p.muted).font_medium());
    if !compact {
        row = row.child(cell(ui,kui::tr(ui,"UNIT PRICE","单价"),76.0,10.0,p.muted).font_medium())
            .child(cell(ui,kui::tr(ui,"TAX","税率"),48.0,10.0,p.muted).font_medium());
    }
    row.child(cell(ui,kui::tr(ui,"AMOUNT","金额"),86.0,10.0,p.muted).font_medium())
}

fn billed_row(st: const InvoiceCreditBlock&, ui: kui_ui::Ui&, item: const InvoiceLine&, compact: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let qty = if is_finite(item.qty) { str(kui_series::number(abs(item.qty),if abs(item.qty-round(item.qty)) < 0.000001 { 0 } else { 2 })) } else { str("—") };
    let amt = if item.has_valid_rate() { st.money(item.subtotal()) } else { str("—") };
    var row = kui_ui::div(ui).w_full().flex_none().flex_row().items_center().min_h(36.0).py_pad(7.0).gap(12.0)
        .child(kui_ui::text_el(ui,item.name).truncate().flex_1().min_w_0().pl(if item.group.len > 0 { 14.0 } else { 0.0 }).text_size(13.0).line_height(19.0).text_color(p.ink))
        .child(cell(ui,qty,58.0,13.0,p.text));
    if !compact {
        let rate = if item.has_valid_rate() { st.money(item.rate) } else { str("—") };
        let tax = if is_finite(item.tax) { str(kui_series::number(max(0.0,item.tax*100.0),0),"%") } else { str("—") };
        row = row.child(cell(ui,rate,76.0,13.0,p.text)).child(cell(ui,tax,48.0,13.0,p.text));
    }
    row.child(cell(ui,amt,86.0,13.0,p.ink))
}

fn amount_box(st: const InvoiceCreditBlock&, ui: kui_ui::Ui&, c: const LineCreditState&, compact: bool, t: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let id = st.lines[c.index].id;
    var box = kui_ui::div(ui).w(if compact { 116.0 } else { 148.0 }).h(28.0).rounded(8.0).bg(p.chip).flex_none().flex_row().items_center();
    if st.issued {
        return box.px_pad(8.0).justify_end()
            .child(kui_ui::text_el(ui,st.money(if c.checked { c.amount } else { 0.0 })).text_size(13.0).text_color(if c.checked { p.ink } else { p.muted }));
    }
    let dec,_ = kui::pro_icon_btn(ui,str(st.id_str,"-dec-",id),kui::ProIcon.Minus,kui::tr(ui,"Decrease credit amount","减少冲抵金额"),20.0);
    let inc,_ = kui::pro_icon_btn(ui,str(st.id_str,"-inc-",id),kui::ProIcon.Plus,kui::tr(ui,"Increase credit amount","增加冲抵金额"),20.0);
    box.px_pad(if compact { 2.0 } else { 4.0 }).gap(if compact { 1.0 } else { 3.0 }).border_1().border_color(if ui.is_focus_visible(c.editor.id) { p.focus } else { p.line }).opacity(0.55+0.45*t)
        .child(dec)
        .child(kui_ui::div(ui).id_u64(kui_ui::eid_child(c.editor.id,"field")).flex_1().min_w_0().h_full().flex_row().items_center().gap(2.0).px_pad(if compact { 0.0 } else { 2.0 }).cursor_text()
            .child(kui_ui::text_el(ui,st.currency_sym).text_size(12.5).text_color(p.muted))
            .child(kui::input_line(ui,c.editor,"0.00",13.0,22.0,p.ink,p.muted,p.accent_soft).aria_label(st.lines[c.index].name)))
        .child(inc)
}

fn credit_row(st: const InvoiceCreditBlock&, ui: kui_ui::Ui&, c: const LineCreditState&, compact: bool) -> kui_ui::El {
    let item = st.lines[c.index];
    let p = kui::pro_palette();
    let id = kui_ui::eid_child(c.editor.id,"check");
    let t = kui::pro_phase(ui,kui_ui::eid_child(id,"fade"),c.checked,0.22,0.22);
    var chk = kui_ui::div(ui).size(if st.issued { 16.0 } else { 20.0 }).flex_none().flex_row().items_center().justify_center()
        .child(kui::pro_check_draw(ui,kui_ui::eid_child(id,"draw"),c.checked,16.0,true,p.accent_info));
    if !st.issued {
        chk = chk.id_u64(id).role(kgpui::Role.CheckBox).tab_index(0).aria_label(str(kui::tr(ui,"Credit ","冲抵 "),item.name)).selected(c.checked).focus_ring(p.focus).cursor_pointer();
    }
    var row = kui_ui::div(ui).w_full().flex_none().min_h(42.0).py_pad(5.0).flex_row().items_center().gap(12.0).child(chk)
        .child(kui_ui::text_el(ui,item.name).truncate().text_size(13.0).line_height(19.0).text_color(p.ink).flex_1().min_w_0().opacity(0.45+0.55*t));
    if !compact { row = row.child(cell(ui,st.money(c.max_amount),88.0,13.0,p.text).opacity(0.45+0.55*t)); }
    row.child(st.amount_box(ui,c,compact,t))
}


fn rows(st: const InvoiceCreditBlock&, ui: kui_ui::Ui&, base: u64, credit: bool, compact: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    var list = kui_ui::div(ui).w_full().flex_col().flex_none();
    if credit { list = list.child(heading(ui,kui::tr(ui,"LINES TO CREDIT","冲抵明细行")).mb(4.0)); }
    list = list.child(table_header(ui,credit,compact));
    let n = if credit { st.credits.len } else { st.lines.len };
    var group: u8[..80] = [];
    for i in 0..n {
        let idx = if credit { st.credits[i].index } else { i };
        let item = st.lines[idx];
        if !credit && item.group.len > 0 && group != item.group {
            group = item.group;
            list = list.child(kui_ui::text_el(ui,group).mt(10.0).mb(2.0).line_height(19.0).text_size(12.0).font_medium().text_color(p.muted));
        }
        var row = if credit { st.credit_row(ui,st.credits[i],compact) } else { st.billed_row(ui,item,compact) };
        if idx >= st.lines.len-st.addon_count {
            let key = kui_ui::eid_child(base,item.id);
            let phase = kui_ui::eid_child(key,"insert");
            if !ui.state_of(phase).initialized { let _ = kui::pro_phase(ui,phase,false,0.25,0.25); }
            let t = kui::pro_phase(ui,phase,true,0.25,0.25);
            row = kui::pro_fold(ui,key,t,38.0,row.relative().top(5.0*(1.0-t)));
        }
        list = list.child(row);
    }
    if !st.issued && st.lines.len < 64 {
        let add,_ = kui::pro_btn_icon(ui,str(st.id_str,"-add"),kui::ProIcon.Plus,kui::tr(ui,"Add line item","添加明细行"),kui::ProBtnStyle.Ghost,28.0);
        list = list.child(kui_ui::div(ui).flex_row().mt(if credit { 4.0 } else { 6.0 }).child(add));
    }
    list
}

fn summary(st: const InvoiceCreditBlock&, ui: kui_ui::Ui&, base: u64, credit: bool, compact: bool, sub: f64, tax: f64, total: f64, adjustment: f64) -> kui_ui::El {
    let p = kui::pro_palette();
    let w = (if compact { 220.0 } else { 256.0 }) + (if credit { 12.0 } else { 0.0 });
    var panel = kui_ui::div(ui).flex_col().w(w).flex_none().gap(5.0);
    let labels = [kui::tr(ui,"Subtotal",if credit { "冲抵小计" } else { "小计" }),kui::tr(ui,"Tax",if credit { "冲抵税额" } else { "税额" }),
        if credit { kui::tr(ui,"Adjustment total","冲抵总额") } else { kui::tr(ui,"Total","合计") }];
    let amounts = [sub,tax,total];
    for i in 0..3 {
        var row = kui_ui::div(ui).w_full().flex_row().items_center().justify_between();
        var label = kui_ui::text_el(ui,labels[i]).text_size(13.0).text_color(p.muted);
        var value = st.roll(ui,kui_ui::eid_index(base,20+i),amounts[i],credit && i == 2 && total > 0.0005,false,13.0,21.0);
        if i == 2 {
            row = row.mt(5.0).pt(10.0).border_t_1().border_color(p.line);
            label = label.text_color(p.ink).font_medium();
            value = value.text_color(p.strong);
        } else { value = value.font_weight(kui_ui::FontWeight.Regular); }
        panel = panel.child(row.child(label).child(value));
    }
    if credit {
        panel = panel.child(kui_ui::div(ui).flex_row().items_center().justify_between()
            .child(kui_ui::text_el(ui,kui::tr(ui,"Applied to invoice","应用于原账单")).text_size(12.0).text_color(p.muted))
            .child(st.roll(ui,kui_ui::eid_child(base,"applied"),total,total > 0.0005,true,12.0,19.0).text_color(p.muted)));
    } else {
        let t = kui::pro_phase(ui,kui_ui::eid_child(base,"expand-credit"),st.issued,0.25,0.20);
        let applied = kui_ui::div(ui).w_full().pt(4.0).flex_row().items_center().justify_between()
            .child(kui_ui::text_el(ui,str(kui::tr(ui,"Credit note","贷项冲抵")," (",st.credit_no,")")).text_size(12.0).text_color(p.green_ink))
            .child(st.roll(ui,kui_ui::eid_child(base,"credited"),adjustment,true,false,12.0,19.0).text_color(p.green_ink));
        panel = panel.child(kui::pro_fold(ui,kui_ui::eid_child(base,"credit-row"),t,24.0,applied));
    }
    kui_ui::div(ui).w_full().mt(16.0).flex_row().justify_end().child(panel)
}

fn actions(st: const InvoiceCreditBlock&, ui: kui_ui::Ui&, base: u64, total: f64) -> kui_ui::El {
    let p = kui::pro_palette();
    var bar = kui_ui::div(ui).w_full().mt(22.0).flex_row().items_center().justify_end().gap(8.0).flex_wrap();
    if st.issued {
        let undo,_ = kui::pro_btn_icon(ui,str(st.id_str,"-undo"),kui::ProIcon.Undo,kui::tr(ui,"Edit credit note","撤回并修改"),kui::ProBtnStyle.Secondary,28.0);
        return bar.child(undo);
    }
    var changed = false;
    for c in st.credits { if !c.checked || abs(c.amount-c.max_amount)>0.005 { changed = true; break; } }
    let t = kui::pro_phase(ui,kui_ui::eid_child(base,"reset-presence"),changed,0.20,0.15);
    if changed || t > 0.001 {
        let reset,_ = kui::pro_btn(ui,str(st.id_str,"-reset"),kui::tr(ui,"Reset full amount","恢复全额"),kui::ProBtnStyle.Ghost,28.0);
        bar = bar.child(reset.relative().top(4.0*(1.0-t)).opacity(t));
    }
    let label = kui::tr(ui,"Issue credit note","签发贷项通知单");
    if total > 0.0005 {
        let issue,_ = kui::pro_btn_icon(ui,str(st.id_str,"-issue"),kui::ProIcon.Check,label,kui::ProBtnStyle.Primary,28.0);
        return bar.child(issue);
    }
    bar.child(kui_ui::div(ui).h(28.0).px_pad(12.0).rounded(8.0).bg(p.primary).opacity(0.40).flex_row().items_center()
        .child(kui_ui::text_el(ui,label).text_size(12.5).font_medium().text_color(p.on_primary)))
}

fn sheet(st: const InvoiceCreditBlock&, ui: kui_ui::Ui&, base: u64, credit: bool, compact: bool) -> kui_ui::El {
    let inv_sub,inv_tax,inv_total = st.invoice_totals();
    let sub,tax,total = st.credit_totals();
    let due = if st.issued { max(0.0,inv_total-total) } else { inv_total };
    var body = kui_ui::div(ui).w_full().flex_col().flex_none().child(st.header(ui,base,credit,compact,due,total));
    if !credit {
        var parties = kui_ui::div(ui).w_full().flex_none();
        if compact { parties = parties.mb(22.0).flex_col().gap(16.0); }
        else { parties = parties.mb(26.0).flex_row().gap(24.0); }
        body = body.child(parties.child(party_col(ui,kui::tr(ui,"FROM","开票方"),st.seller,compact))
            .child(party_col(ui,kui::tr(ui,"TO","收票方"),st.buyer,compact)));
    }
    body = body.child(st.terms(ui,kui_ui::eid_hash(st.id_str),credit,compact)).child(st.rows(ui,base,credit,compact));
    if credit {
        return body.child(st.summary(ui,base,true,compact,sub,tax,total,total)).child(st.actions(ui,base,total));
    }
    body.child(st.summary(ui,base,false,compact,inv_sub,inv_tax,inv_total,total))
}


fn loading_sheet(ui: kui_ui::Ui&, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let motion = !ui.reduced_motion && !kui::disabled_motion();
    if motion { ui.request_animation_frame(); }
    let a = if motion { (0.72+0.28*sin(kui_ui::now_secs()*4.712389)) as f32 } else { 1.0 };
    return kui_ui::div(ui).w_full().py_pad(8.0).flex_col().items_center().gap(14.0).opacity(a)
        .child(kui_ui::div(ui).w(w).flex_row().justify_between()
            .child(kui::pro_skeleton_bar(ui,168.0,28.0)).child(kui::pro_skeleton_bar(ui,148.0,28.0)))
        .child(kui_ui::div(ui).w(w).rounded(8.0).bg(p.card).border_1().border_color(p.line).shadow_sm().p(32.0).flex_col().gap(20.0)
            .child(kui::pro_skeleton_bar(ui,180.0,28.0)).child(kui::pro_skeleton_bar(ui,min(w-66.0,320.0),76.0))
            .child(kui::pro_skeleton_bar(ui,min(w-66.0,480.0),120.0)));
}

fn render(st: InvoiceCreditBlock&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(st.id_str);
    st.update(ui,base);
    let measured = ui.bounds_of(base).size.width;
    if measured <= 10.0 || measured != ui.viewport_w {
        let sensor .= ui.state_of(kui_ui::eid_child(base,"width"));
        if !sensor.initialized || sensor.float_val != measured {
            sensor.float_val = measured;
            sensor.initialized = true;
            ui.request_animation_frame();
        }
    }
    let width = if measured > 10.0 && measured <= ui.viewport_w { measured } else { ui.viewport_w };
    if st.loading { return loading_sheet(ui,min(width,680.0)).id_u64(base); }
    if st.empty || st.lines.len == 0 {
        let button,_ = kui::pro_btn(ui,str(st.id_str,"-restore"),kui::tr(ui,"Load sample invoice","载入示例账单"));
        return kui_ui::div(ui).id_u64(base).w_full().flex_col().items_center().pb(24.0).rounded(8.0).bg(p.panel).border_1().border_color(p.line)
            .child(kui::pro_empty_state(ui,kui::ProIcon.ClipboardDoc,kui::tr(ui,"No invoice lines to display","暂无可显示的账单明细"),
                kui::tr(ui,"Provide billed line items to preview stacked invoice and credit note sheets.","传入账单明细行即可预览叠层账单与贷项通知单据。")))
            .child(button);
    }
    let compact = width <= 560.0;
    let ultra = width <= 400.0;
    let w = min(680.0,width-(if compact { 32.0 } else { 72.0 }));
    let progress = kui::pro_phase(ui,kui_ui::eid_child(base,"flip"),st.view == BillingSheetView.CreditNote,0.40,0.40);
    let credit = progress >= 0.5;
    let depth = if credit { 1.0-progress } else { progress };
    let peek = kui_ui::eid_child(base,"back-sheet-peek");
    let hover = kui::pro_snappy(ui,kui_ui::eid_child(peek,"hover"),ui.is_hovered(peek));
    let back = kui_ui::div(ui).id_u64(peek).role(kgpui::Role.Button).tab_index(-1).cursor_pointer()
        .aria_label(if credit { kui::tr(ui,"Bring Invoice to front","切换至原账单") } else { kui::tr(ui,"Bring Credit note to front","切换至贷项通知单") })
        .absolute().top(12.0*depth-2.5*hover).left(13.0*(1.0-depth)).right(13.0*(1.0-depth)).h(48.0)
        .rounded(8.0).bg(kui::pro_mix_color(p.card,p.subtle,0.55*(1.0-hover))).border_1().border_color(p.line_strong);
    let id = kui_ui::eid_child(base,if credit { "sheet-credit" } else { "sheet-invoice" });
    let front = kui_ui::div(ui).id_u64(id).mt(12.0*(1.0-depth)).ml(13.0*depth).w(w-26.0*depth).flex_col().flex_none()
        .rounded(8.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md()
        .px_pad(if ultra { 16.0 } else if compact { 20.0 } else { 34.0 }).py_pad(if compact { 22.0 } else { 30.0 })
        .child(st.sheet(ui,id,credit,compact).opacity(kui_ui::clamp01(1.0-depth*1.65)));
    var root = kui_ui::div(ui).id_u64(base).relative().w_full().flex_col().flex_none().items_center().py_pad(if compact { 20.0 } else { 32.0 })
        .child(kui_ui::div(ui).w(w).flex_col().flex_none().child(st.toolbar(ui,base,compact,ultra))
            .child(kui_ui::div(ui).relative().w_full().flex_col().flex_none().child(back).child(front)));
    if st.toast_kind > 0 {
        let msg = if st.toast_kind == 1 { str(kui::tr(ui,"Issued credit note ","已签发贷项通知单 "),st.credit_no) }
            else if st.toast_kind == 2 { str(kui::tr(ui,"Reopened credit note for editing","已撤回贷项通知单并恢复编辑")) }
            else if st.toast_kind == 3 { str(kui::tr(ui,"Prepared PDF document export","已准备 PDF 单据导出")) }
            else { str(kui::tr(ui,"Added line item · ","已新增明细项："),st.lines[st.lines.len-1].name) };
        root = root.child(kui::pro_timed_toast(ui,kui_ui::eid_child(base,"toast"),st.timer,msg));
    }
    root
}

var previews: InvoiceCreditBlock[24] = [InvoiceCreditBlock { id_str: "invoice-credit", seller: default_seller(), buyer: default_buyer(), .. }; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let st .= previews[ui.preview_slot];
    if kui_ui::begin_demo(ui,"demo:invoice-credit:session") { st = new(); }
    st.render(ui)
}

