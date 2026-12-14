import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.context_window;

fn capacity_frame(s:kui_context_window::CapacityBands&,ui:kui_ui::Ui&,dl:kui_ui::DrawList&,delta:f64=0.0) {
    kui_ui::advance_test_clock(delta);
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(628.0,980.0);
    let el = s.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_center().child(el);
    kui_ui::finish_frame(ui,dl,root.idx);
    ui.clear_events();
}

fn test_capacity_compaction() {
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true,1.0);
    for reduced in [false,true] {
        var s = kui_context_window::sample(ui);
        s.reserved = 64000;
        ui.reduced_motion = reduced;
        let base = kui_ui::eid_hash(s.id_str);
        capacity_frame(s,ui,dl);
        capacity_frame(s,ui,dl,0.08);
        let bounds = ui.bounds_of(kui_ui::eid_child(base,"capacity-grid"));
        assert(bounds.size.width == 488.0 && bounds.size.height == 249.0);
        assert(s.used() == 427100 && s.painted.len == 200);
        assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,3)));
        capacity_frame(s,ui,dl);
        assert(s.events.len == 1 && s.events[0] == kui_context_window::CapacityAction.Compact && s.used() == 427100);
        s.sample_action(s.events[0]);
        capacity_frame(s,ui,dl);
        capacity_frame(s,ui,dl,0.096);
        if reduced { for cell in s.painted { assert(cell.alpha > 0.99); } }
        else {
            assert(s.wave.first == 28 && s.wave.last == 85);
            assert(s.painted[29].alpha < 0.9 && s.painted[80].alpha > 0.99);
        }
        let used = s.used();
        assert(used == 172475 && s.freed == 254625);
        assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,1)));
        capacity_frame(s,ui,dl);
        s.sample_action(s.events[0]);
        capacity_frame(s,ui,dl,0.028);
        assert(s.used() == used+21000);
        let previous = s.painted;
        s.sample_action(kui_context_window::CapacityAction.Compact);
        capacity_frame(s,ui,dl);
        for i in 0..200 { assert(abs(previous[i].alpha-s.painted[i].alpha) < 0.06); }
        capacity_frame(s,ui,dl,1.6);
        for cell in s.painted { assert(cell.alpha > 0.99); }
        assert(!s.wave.active);
    }
    kui_ui::set_test_clock(false);
}

fn test_capacity_host() {
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true,0.0);
    var s = kui_context_window::new("custom","Assistant",100,[
        kui_context_window::Band {label:"Input",tokens:60,color:kui_ui::rgb(0x996600)},
        kui_context_window::Band {label:"Output",tokens:15,color:kui_ui::rgb(0x336699)},
    ]);
    let base = kui_ui::eid_hash("custom");
    s.reserved = 10;
    capacity_frame(s,ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"15 free"));
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,20)));
    capacity_frame(s,ui,dl);
    assert(s.selected == 0);
    assert(kui_ui::hover_eid(ui,kui_ui::eid_index(base,21)));
    capacity_frame(s,ui,dl);
    assert(s.hovered == 1 && s.selected == 0);
    s.did_compact(75);
    assert(!s.start_wave && s.freed == 0);
    s.bands[0].tokens = 50;
    s.did_compact(75);
    capacity_frame(s,ui,dl);
    assert(s.wave.active && s.freed == 10);
    assert(s.wave.first == 100 && s.wave.last == 149);
    s.capacity = 0;
    s.bands.clear();
    capacity_frame(s,ui,dl,2.0);
    assert(s.used() == 0 && s.selected == -1);
    kui_ui::set_test_clock(false);
}
