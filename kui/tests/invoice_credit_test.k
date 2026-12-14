// Mirrors the example data and adjustment tests in invoice_credit.rs.
import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.invoice_credit;

fn test_billed_lines_and_credit_note() {
    var st = kui_invoice_credit::new();
    let sub,tax,total = st.invoice_totals();
    assert(abs(sub-9466.40)<0.0001 && abs(tax-1893.28)<0.0001 && abs(total-11359.68)<0.0001);
    assert(st.set_credit_amount("plan",25.75));
    assert(st.set_credit_amount("seats",360.0));
    assert(st.toggle_credit_line("api"));
    let adj,vat,credit = st.credit_totals();
    assert(abs(adj-385.75)<0.0001 && abs(vat-77.15)<0.0001 && abs(credit-462.90)<0.0001);
    assert(st.issue_credit_note() && !st.issue_credit_note());
    assert(st.issued_lines.len == 2 && st.issued_lines[1].line_id == "seats" && st.issued_lines[1].tax_amount == 72.0);
    assert(!st.toggle_credit_line("api") && !st.set_credit_amount("plan",0.0) && !st.append_addon_line());
    assert(st.undo_credit_note() && !st.undo_credit_note());
    assert(st.toggle_credit_line("api") && st.credits[2].amount > 7736.0);
    for i in 0..5 { assert(st.append_addon_line()); }
    assert(st.credits.len == 8 && st.lines[7].id == "addon-5" && st.lines[7].rate == 240.0);
}

fn test_invoice_adjustments_and_currency() {
    var st = kui_invoice_credit::new();
    let nan: f64 = 0.0/0.0;
    let data = [kui_invoice_credit::line("discount","Discount",1.0,-12.0,0.2),
        kui_invoice_credit::line("x","Invalid",nan,3.0,0.2),
        kui_invoice_credit::line("valid","Normal",2.5,600.0,-0.1)];
    assert(st.with_lines(data) && st.credits.len == 1);
    assert(!st.set_credit_amount("x",3.0) && !st.toggle_credit_line("discount"));
    let sub,tax,total = st.invoice_totals();
    assert(sub == 1488.0 && abs(tax+2.4)<0.0001 && abs(total-1485.6)<0.0001);
    st.credits[0].editor.set_text("1, 280.60");
    st.read_amount(0,true);
    assert(st.credits[0].editor.value == "1280.60");
    st.with_currency(" jpy ");
    assert(st.money(st.credits[0].amount) == "¥1,281");
    st.with_currency("£");
    assert(st.money(-1280.6) == "-£1,280.60");
    st.set_credit_amount("valid",9000.0);
    assert(st.credits[0].amount == 1500.0);
    st.set_credit_amount("valid",-1.0);
    assert(!st.credits[0].checked && !st.issue_credit_note());
    st.toggle_credit_line("valid");
    assert(st.credits[0].amount == 1500.0);
}

fn draw_invoice(st: kui_invoice_credit::InvoiceCreditBlock&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, w: f32 = 894.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w,1100.0);
    let root = st.render(ui);
    kui_ui::finish_frame(ui,dl,root.idx);
    ui.clear_events();
}

fn test_invoice_live_layout_and_editing() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui);
    var st = kui_invoice_credit::new();
    draw_invoice(st,ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"$11359.68"));
    let base = kui_ui::eid_hash(st.id_str);
    let inv = kui_ui::eid_child(base,"sheet-invoice");
    let cn = kui_ui::eid_child(base,"sheet-credit");
    assert(ui.bounds_of(inv).origin.x == 107.0 && ui.bounds_of(inv).origin.y == 88.0);
    assert(ui.bounds_of(inv).size.width == 680.0 && ui.bounds_of(inv).size.height == 749.0);
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(base,"tab-credit")));
    draw_invoice(st,ui,dl);
    assert(ui.bounds_of(cn).size.height == 671.0);
    assert(kui_ui::click_id(ui,"invoice-credit-dec-seats"));
    draw_invoice(st,ui,dl);
    assert(st.credits[1].amount == 360.0);
    let api = st.credits[2].editor.id;
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(api,"check")));
    draw_invoice(st,ui,dl);
    assert(!st.credits[2].checked);
    assert(kui_ui::click_eid(ui,st.credits[0].editor.id));
    draw_invoice(st,ui,dl);
    kui_ui::press_key(ui,"a",false,true);
    kui_ui::type_text(ui,"25.75");
    draw_invoice(st,ui,dl);
    assert(st.credits[0].amount == 25.75 && kui_ui::drawlist_has_text(dl,"-$462.90 USD"));
    kui_ui::press_key(ui,"Return");
    draw_invoice(st,ui,dl,390.0);
    assert(st.event == kui_invoice_credit::InvoiceCreditEvent.LineAdjusted);
    assert(ui.bounds_of(cn).origin.x == 16.0 && ui.bounds_of(cn).size.height == 680.0);
    assert(ui.bounds_of(api).size.width >= kui_ui::measure_text_width("7736.40",13.0)+2.0);
    assert(kui_ui::click_id(ui,"invoice-credit-issue"));
    draw_invoice(st,ui,dl,390.0);
    assert(st.issued && kui_ui::drawlist_has_text(dl,"$0.00"));
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(base,"cn-for-invoice")));
    draw_invoice(st,ui,dl,390.0);
    assert(kui_ui::drawlist_has_text(dl,"$10896.78"));
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(base,"jump-to-cn")));
    draw_invoice(st,ui,dl,390.0);
    assert(kui_ui::click_id(ui,"invoice-credit-undo"));
    draw_invoice(st,ui,dl,390.0);
    assert(!st.issued && st.credits[0].amount == 25.75);
    assert(kui_ui::click_id(ui,"invoice-credit-reset"));
    draw_invoice(st,ui,dl,390.0);
    assert(st.credits[2].checked && kui_ui::drawlist_has_text(dl,"-$11359.68 USD"));
}

fn test_invoice_flip_reverse_insert_and_restore() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true,20.0);
    var st = kui_invoice_credit::new();
    let base = kui_ui::eid_hash(st.id_str);
    let inv = kui_ui::eid_child(base,"sheet-invoice");
    draw_invoice(st,ui,dl);
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(base,"tab-invoice")));
    draw_invoice(st,ui,dl);
    kui_ui::press_key(ui,"Right");
    draw_invoice(st,ui,dl);
    kui_ui::set_test_clock(true,20.07);
    draw_invoice(st,ui,dl);
    let y = ui.bounds_of(inv).origin.y;
    assert(y > 82.0 && y < 88.0);
    kui_ui::press_key(ui,"Home");
    draw_invoice(st,ui,dl);
    kui_ui::set_test_clock(true,21.07);
    draw_invoice(st,ui,dl);
    assert(ui.bounds_of(inv).origin.y == 88.0 && st.view == kui_invoice_credit::BillingSheetView.Invoice);
    assert(kui_ui::click_id(ui,"invoice-credit-add"));
    draw_invoice(st,ui,dl);
    let before = ui.bounds_of(inv).size.height;
    kui_ui::set_test_clock(true,21.14);
    draw_invoice(st,ui,dl);
    let middle = ui.bounds_of(inv).size.height;
    kui_ui::set_test_clock(true,22.14);
    draw_invoice(st,ui,dl);
    assert(before < middle && middle < ui.bounds_of(inv).size.height);
    assert(st.lines.len == 4 && kui_ui::drawlist_has_text(dl,"$11647.68"));
    st.empty = true;
    draw_invoice(st,ui,dl);
    assert(kui_ui::click_id(ui,"invoice-credit-restore"));
    draw_invoice(st,ui,dl);
    assert(!st.empty && st.lines.len == 4);
    kui_ui::set_test_clock(false);
}
