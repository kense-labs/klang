import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.integration_flow;

fn flow_frame(flow: kui_integration_flow::IntegrationFlow&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, w: f32 = 760.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w,520.0);
    let el = flow.render(ui);
    let root = kui_ui::div(ui).flex_col().child(el);
    kui_ui::finish_frame(ui,dl,root.idx);
    ui.clear_events();
}
fn test_orbit() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    var flow = kui_integration_flow::new();
    flow_frame(flow,ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"Slack"));
}

fn test_flow_hover_selection_and_paused_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true,3.0);
    var flow = kui_integration_flow::new().with_paused(true);
    let base = kui_ui::eid_hash(flow.id_str);
    let upper = kui_ui::eid_index(base,41);
    let middle = kui_ui::eid_index(base,42);
    flow_frame(flow,ui,dl);
    let b = ui.bounds_of(middle);
    assert(abs(b.origin.x-430.67)<0.2 && abs(b.origin.y-226.5)<0.3);
    assert(kui_ui::hover_eid(ui,upper));
    flow_frame(flow,ui,dl);
    assert(flow.hovered_slot == -1 && flow.packets.len == 1);
    kui_ui::advance_test_clock(0.16);
    flow_frame(flow,ui,dl);
    let high,_ = flow.slot_illum[1].value(false);
    assert(high > 0.6 && ui.bounds_of(upper).origin.y < 108.0);
    assert(kui_ui::click_eid(ui,upper));
    flow_frame(flow,ui,dl);
    assert(flow.selected_id == "snowflake" && flow.event == kui_integration_flow::IntegrationFlowEvent.Select);
    assert(flow.is_paused() && ui.is_focused(base));
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(base,"kense-hub")));
    flow_frame(flow,ui,dl);
    assert(flow.is_paused() && flow.packets.len == 5);
    kui_ui::advance_test_clock(0.921);
    flow_frame(flow,ui,dl);
    assert(flow.packets.len == 0);
    kui_ui::press_key(ui,"Space");
    flow_frame(flow,ui,dl);
    assert(!flow.is_paused() && flow.event == kui_integration_flow::IntegrationFlowEvent.PausedChanged);
    kui_ui::press_key(ui,"Return");
    flow_frame(flow,ui,dl);
    assert(flow.is_paused());
    ui.clear_focus();
    kui_ui::press_key(ui,"Space");
    flow_frame(flow,ui,dl);
    assert(flow.is_paused());
    kui_ui::set_test_clock(false);
}

fn test_flow_cycle_loading_empty_custom_and_reduced() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    let initial,shift,beam,progress,charge = kui_integration_flow::evaluate_orbit_cycle(0.55,5);
    assert(initial == 0 && shift == 0.0 && beam && charge > 0.7 && abs(progress-0.5)<0.001);
    let step,part,has,_,_ = kui_integration_flow::evaluate_orbit_cycle(1.72,5);
    assert(step == 0 && !has && part > 0.2 && part < 0.9);
    let next,_,_,_,_ = kui_integration_flow::evaluate_orbit_cycle(2.36,5);
    assert(next == 1);
    let items: kui_integration_flow::IntegrationItem[..64] = [
        kui_integration_flow::item_new("custom","Example").with_title("Project").with_icon("<circle cx=\"12\" cy=\"12\" r=\"5\"/>"),
    ];
    var flow = kui_integration_flow::new("custom").with_items(items).with_hub_title("Analytics").with_hub_subtitle("Overview")
        .with_height(440.0).with_background(kgpui::white()).with_fade_color(kui_ui::rgb(0xc0c0c0)).with_loading(true);
    flow_frame(flow,ui,dl);
    assert(flow.is_loading() && !kui_ui::drawlist_has_text(dl,"Example") && ui.needs_redraw);
    flow.set_loading(false);
    flow.set_empty(true);
    flow_frame(flow,ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"No integrations configured"));
    flow.set_empty(false);
    ui.reduced_motion = true;
    flow_frame(flow,ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"Analytics") && kui_ui::drawlist_has_text(dl,"Project"));
    assert(dl.glows.len == 6 && dl.glows[0].compact_falloff && flow.items().len == 1);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(kui_ui::eid_hash("custom"),42)));
    flow_frame(flow,ui,dl);
    assert(flow.packets.len == 0 && flow.selected_id == "custom");
    flow_frame(flow,ui,dl);
    assert(!ui.needs_redraw);
}

fn test_paused_orbit_reflows_on_first_resize_frame() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    for pass in 0..2 {
        ui.begin_frame(if pass == 0 { 760.0 } else { 390.0 },520.0);
        let root = kui_ui::div(ui).flex_col().child(kui_integration_flow::demo(ui));
        kui_ui::finish_frame(ui,dl,root.idx);
        ui.clear_events();
    }
    let b = ui.bounds_of(kui_ui::eid_index(kui_ui::eid_hash("integration-flow"),42));
    assert(abs(b.origin.x-221.0)<0.2 && abs(b.size.width-106.73)<0.2 && abs(b.origin.y-242.8)<0.3);
}
