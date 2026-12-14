import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.revenue_chat;

fn test_revenue_data() {
    var st = kui_revenue_chat::new();
    assert(st.turns.len == 2 && st.turns[1].series.labels[8] == "W35");
    let t = kui_revenue_chat::synthesize_revenue_reply("split it by region");
    assert(t.groups.len == 4 && t.groups[0].total() == 620000.0);
}

fn test_revenue_brush_and_question() {
    var st = kui_revenue_chat::new();
    let a = st.selection_for_brush(kui_revenue_chat::ActiveBrush { turn: 1, anchor: 7, to: 5, .. });
    assert(a.label == "W32 – W34" && a.detail == "$284K · +18.3% on last year");
    let b = st.selection_for_brush(kui_revenue_chat::ActiveBrush { turn: 1, anchor: 6, to: 9, .. });
    assert(b.label == "W33 – W36" && b.detail == "$428K · +29.3% on last year");
    assert(!st.ask("    "));
    assert(st.ask("What drove these weeks?",a,true));
    assert(st.turns.len == 4 && st.turns[3].focus.label == a.label);
    assert(kui::contains_ci(st.turns[3].text,a.detail));
    assert(st.ask("Forecast Q4"));
    let c = st.selection_for_brush(kui_revenue_chat::ActiveBrush { turn: 5,anchor: 0,to: 4, .. });
    assert(c.label == "W36 – W40" && c.detail == "$532K projected");
    assert(st.ask("Split it by region"));
    let d = st.selection_for_brush(kui_revenue_chat::ActiveBrush { turn: 7,anchor: 1, .. });
    assert(d.label == "North America" && d.detail == "$412K · 33% share");
}

fn draw_revenue(st: kui_revenue_chat::RevenueChatBlock&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, w: f32 = 1152.0, h: f32 = 875.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w,h);
    let root = st.render(ui);
    kui_ui::finish_frame(ui,dl,root.idx);
    ui.clear_events();
}

fn test_revenue_render() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui);
    var st = kui_revenue_chat::new();
    draw_revenue(st,ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"$1.24M"));
}

fn test_revenue_periods_and_live_entrance() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true,10.0);
    var st = kui_revenue_chat::new();
    let root = kui_ui::eid_hash(st.id_str);
    let id = kui_ui::eid_index(root,2);
    draw_revenue(st,ui,dl);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(id,23)));
    draw_revenue(st,ui,dl);
    assert(st.period_idx == 3 && ui.needs_redraw);
    kui_ui::advance_test_clock(0.08);
    draw_revenue(st,ui,dl);
    assert(!kui_ui::drawlist_has_text(dl,"$4.69M") && !kui_ui::drawlist_has_text(dl,"$86K"));
    kui_ui::advance_test_clock(0.7);
    draw_revenue(st,ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"$4.69M") && kui_ui::drawlist_has_text(dl,"$310K"));
    assert(st.ask("Forecast Q4"));
    draw_revenue(st,ui,dl);
    assert(st.turns[3].streaming && st.turns[3].stream_end(kui_ui::now_secs()) == 0);
    kui_ui::advance_test_clock(0.55);
    draw_revenue(st,ui,dl);
    let end = st.turns[3].stream_end(kui_ui::now_secs());
    assert(end > 0 && end < st.turns[3].text.len && !kui_ui::drawlist_has_text(dl,"$1.48M"));
    kui_ui::advance_test_clock(0.44);
    draw_revenue(st,ui,dl);
    assert(!st.turns[3].streaming && kui_ui::drawlist_has_text(dl,"$1.48M"));
    kui_ui::set_test_clock(false);
}

fn test_revenue_keyboard_and_clipboard() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui);
    var st = kui_revenue_chat::new();
    let id = kui_ui::eid_index(kui_ui::eid_hash(st.id_str),2);
    draw_revenue(st,ui,dl);
    kui_ui::press_key(ui,"Return");
    draw_revenue(st,ui,dl);
    assert(st.brush.turn == 1 && st.brush.anchor == 8 && !st.brush.open);
    kui_ui::press_key(ui,"Left");
    draw_revenue(st,ui,dl);
    kui_ui::press_key(ui,"Return");
    draw_revenue(st,ui,dl);
    assert(st.brush.open && st.selection.label == "W34 – W35");
    kui_ui::press_key(ui,"Escape");
    draw_revenue(st,ui,dl);
    assert(st.brush.turn == -1);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(id,50)));
    draw_revenue(st,ui,dl);
    assert(kui::clipboard_read(ui) == st.turns[1].text);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(id,51)));
    draw_revenue(st,ui,dl);
    assert(kui::clipboard_read(ui) == kui_revenue_chat::SAMPLE_CSV);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(id,52)));
    draw_revenue(st,ui,dl);
    assert(st.turns[1].liked);
}

fn test_revenue_reverse_brush_then_followup() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().reduced_motion = true;
    kui::init(ui);
    let defaults = kui_revenue_chat::default_revenue_turns();
    var st = kui_revenue_chat::new();
    assert(st.with_turns(defaults));
    let base = kui_ui::eid_hash(st.id_str);
    let id = kui_ui::eid_index(base,2);
    let chart = kui_ui::eid_child(id,"chart");
    let input = kui_ui::eid_child(base,"compose");
    draw_revenue(st,ui,dl);
    assert(ui.bounds_of(chart).origin.x == 252.0 && ui.bounds_of(chart).origin.y == 255.0);
    assert(ui.bounds_of(chart).size.width == 680.0 && ui.bounds_of(chart).size.height == 266.0);
    assert(ui.bounds_of(input).origin.y == 628.0);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, button: 1,x: 764.0,y: 398.0, .. },"");
    draw_revenue(st,ui,dl);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove,x: 613.0,y: 380.0, .. },"");
    draw_revenue(st,ui,dl);
    assert(st.brush.dragging && !st.brush.open && st.brush.to == 6);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, button: 1,x: 613.0,y: 380.0, .. },"");
    draw_revenue(st,ui,dl);
    assert(st.brush.open && st.selection.detail == "$428K · +29.3% on last year");
    assert(ui.bounds_of(input).origin.y == 684.0);
    draw_revenue(st,ui,dl,390.0,1070.0);
    assert(ui.bounds_of(chart).origin.x == 12.0 && ui.bounds_of(chart).origin.y == 389.0);
    assert(ui.bounds_of(chart).size.height == 380.0 && ui.bounds_of(input).origin.y == 913.0);
    kui_ui::press_key(ui,"Return");
    draw_revenue(st,ui,dl,390.0,1070.0);
    assert(st.turns.len == 4 && st.turns[2].text == "What drove W33 – W36?");
    assert(st.turns[3].focus.detail == "$428K · +29.3% on last year");
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(kui_ui::eid_index(base,4),40)));
    draw_revenue(st,ui,dl,390.0,1070.0);
    assert(st.turns.len == 6 && st.turns[5].kind == kui_revenue_chat::RevenueChartKind.Split);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(kui_ui::eid_index(base,6),31)));
    draw_revenue(st,ui,dl,390.0,1070.0);
    assert(st.brush.open && st.selection.label == "North America" && st.selection.detail == "$412K · 33% share");
}
